import Foundation
import InnerVoiceKit
import Observation

/// Any AI model that runs in the cloud, so the features can tell it from one on the Mac.
nonisolated protocol CloudTextModel: TextModel {
    var service: CloudTextService { get }
}

/// One company's text models: its key, the narrator's yes, and the model list.
@MainActor
protocol CloudTextAccount: AnyObject {
    var service: CloudTextService { get }
    var models: [ClaudeAccount.Model] { get }
    var isSetUp: Bool { get }
    var preferredModelID: String { get }
    /// A key the narrator already gave this company for something else (Gemini TTS).
    var hasOtherKey: Bool { get }
    var warning: String { get }
    var keysPage: URL { get }
    var privacyHelp: URL { get }
    var keyHint: String { get }
    func name(of id: String) -> String
    func save(key: String, consent: Bool)
    func disconnect()
    func refreshModels() async throws
}

extension ClaudeAccount: CloudTextAccount {
    var service: CloudTextService { .claude }
    var hasOtherKey: Bool { false }
    var warning: String { Self.warning }
    var keysPage: URL { Self.keysPage }
    var privacyHelp: URL { Self.privacyHelp }
    var keyHint: String { "sk-ant-…" }
}

@MainActor
enum CloudText {
    static func account(_ s: CloudTextService) -> any CloudTextAccount {
        switch s {
        case .claude: ClaudeAccount.shared
        case .openai: KeyedTextAccount.openAI
        case .gemini: KeyedTextAccount.gemini
        }
    }

    static func name(of modelID: String) -> String {
        account(CloudTextService.owner(of: modelID) ?? .claude).name(of: modelID)
    }

    static var anySetUp: Bool { CloudTextService.allCases.contains { account($0).isSetUp } }

    /// The model Clean Up Text, recaps, hints and spellings use: the chosen one when it's in
    /// the cloud, otherwise the first service that's set up. nil when none is.
    static var featureModel: (service: CloudTextService, modelID: String)? {
        if let chosen = CloudTextService.parse(ModelManager.shared.selection) { return account(chosen.service).isSetUp ? chosen : nil }
        return CloudTextService.allCases.first { account($0).isSetUp }.map { ($0, account($0).preferredModelID) }
    }

    /// Throws unless the service is set up AND this book allows its company.
    static func model(_ service: CloudTextService, modelID: String, bookAllowed: Bool, book: String?) throws -> any CloudTextModel {
        switch service {
        case .claude: try ClaudeTextModel(modelID: modelID, bookAllowed: bookAllowed, book: book)
        case .openai: try KeyedTextModel(account: .openAI, modelID: modelID, bookAllowed: bookAllowed, book: book)
        case .gemini: try KeyedTextModel(account: .gemini, modelID: modelID, bookAllowed: bookAllowed, book: book)
        }
    }

    nonisolated static func isRefusal(_ error: Error) -> Bool {
        if case ClaudeError.refused = error { return true }
        if case CloudTextError.refused = error { return true }
        return false
    }
}

enum CloudTextError: LocalizedError {
    case notSetUp(CloudTextService), bookNotAllowed(CloudTextService), badKey(CloudTextService), noCredit(CloudTextService)
    case rateLimited(CloudTextService), busy(CloudTextService), refused(CloudTextService), badReply(CloudTextService)
    case server(CloudTextService, Int, String)
    var errorDescription: String? {
        switch self {
        case .notSetUp(let s): "Set up \(s.title) in Settings › AI first."
        case .bookNotAllowed(let s): "This book hasn't been allowed to use \(s.title). Nothing was sent."
        case .badKey(let s): "\(s.company) didn't accept the API key. Check it in Settings › AI."
        case .noCredit(let s): "Your \(s.company) API account has no credit or quota left. Check its billing page. A ChatGPT or Gemini subscription doesn't cover the API."
        case .rateLimited(let s): "\(s.company) asked InnerVoice to slow down. Try again in a minute."
        case .busy(let s): "\(s.title) is busy right now. Try again in a few minutes."
        case .refused(let s): "\(s.title) declined this passage."
        case .badReply(let s): "\(s.title)'s reply couldn't be read."
        case .server(let s, let code, let m): m.isEmpty ? "\(s.company) answered \(code)." : "\(s.company) answered \(code): \(m)"
        }
    }
}

/// ChatGPT (OpenAI) and Gemini's text models (Google). Claude has its own class,
/// `ClaudeAccount`. Gemini shares its key with Gemini TTS (one Google key does both), but
/// has its own yes: allowing the voices never allows the text models, or the other way.
@MainActor @Observable
final class KeyedTextAccount: CloudTextAccount {
    static let openAI = KeyedTextAccount(.openai)
    static let gemini = KeyedTextAccount(.gemini)

    let service: CloudTextService
    private(set) var models: [ClaudeAccount.Model]
    private(set) var revision = 0

    /// Requests go through this session; the self-test swaps in a fake server.
    @ObservationIgnored var session: URLSession = .shared
    @ObservationIgnored private var testKey: String?
    @ObservationIgnored private var testConsent: Date?
    @ObservationIgnored private var cachedKey: String??
    @ObservationIgnored private var cachedConsent: Date??

    private var consentKey: String { service == .openai ? "openai.consent" : "gemini.text.consent" }
    private var modelsKey: String { service == .openai ? "openai.models" : "gemini.text.models" }

    private init(_ service: CloudTextService) {
        self.service = service
        let builtIn = service == .openai ? OpenAIText.builtIn : GeminiText.builtIn
        models = builtIn.map { ClaudeAccount.Model(id: $0, name: Self.title($0)) }
        if !SystemHooks.isTestRun, let data = UserDefaults.standard.data(forKey: modelsKey),
           let saved = try? JSONDecoder().decode([ClaudeAccount.Model].self, from: data), !saved.isEmpty {
            models = saved
        }
    }

    private static func title(_ id: String) -> String { id.hasPrefix("gpt-") ? OpenAIText.name(of: id) : GeminiText.name(of: id) }

    func name(of id: String) -> String { models.first { $0.id == id }?.name ?? Self.title(id) }

    /// The default model, or the newest of its family once the company no longer lists it.
    var preferredModelID: String {
        let wanted = service == .openai ? OpenAIText.defaultModelID : GeminiText.defaultModelID
        if models.contains(where: { $0.id == wanted }) { return wanted }
        return ServiceCatalog.suggestion(for: wanted, in: models.map(\.id)) ?? wanted
    }

    var isSetUp: Bool { apiKey != nil && consented != nil }
    var hasOtherKey: Bool { service == .gemini && GeminiVoices.shared.apiKey != nil }

    var consented: Date? {
        _ = revision
        if SystemHooks.isTestRun { return testConsent }
        if let c = cachedConsent { return c }
        let c = UserDefaults.standard.object(forKey: consentKey) as? Date
        cachedConsent = .some(c)
        return c
    }

    /// Cached: views ask `isSetUp` on every redraw, and a keychain read is a round trip.
    var apiKey: String? {
        _ = revision
        if service == .gemini { return GeminiVoices.shared.apiKey }
        if SystemHooks.isTestRun { return testKey }
        if let k = cachedKey { return k }
        let k = Keychain.read(account: "openai")
        cachedKey = .some(k)
        return k
    }

    /// For Gemini an empty key keeps the one its voices use.
    func save(key: String, consent: Bool) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = consent ? Date() : nil
        if SystemHooks.isTestRun { testConsent = date } else {
            UserDefaults.standard.set(date, forKey: consentKey)
            cachedConsent = .some(date)
        }
        if service == .gemini {
            if !key.isEmpty { GeminiVoices.shared.saveKey(key) } else if !consent, GeminiVoices.shared.consented == nil { GeminiVoices.shared.saveKey("") }
        } else if SystemHooks.isTestRun {
            testKey = key.isEmpty ? nil : key
        } else {
            if key.isEmpty { Keychain.delete(account: "openai") } else { Keychain.write(key, account: "openai") }
            cachedKey = .some(key.isEmpty ? nil : key)
        }
        revision += 1
    }

    /// Forgets the yes, and the key unless Gemini's voices still use it. Books keep their
    /// permission, but nothing is sent until it's set up again.
    func disconnect() {
        save(key: "", consent: false)
        if CloudTextService.parse(ModelManager.shared.selection)?.service == service { ModelManager.shared.selection = "" }
    }

    var warning: String {
        switch service {
        case .gemini: "Gemini runs in the cloud: the book text you send goes to Google. With a paid API key Google doesn't use it to improve its products; with a free key it does, and people may read it. Use a key from a project with billing on for a book you don't own outright."
        default: "ChatGPT runs in the cloud: the book text you send goes to OpenAI. OpenAI doesn't train on API data unless your organization has opted in, and may keep it for up to 30 days to check for abuse. The API is billed apart from a ChatGPT subscription."
        }
    }
    var keysPage: URL { URL(string: service == .openai ? "https://platform.openai.com/api-keys" : "https://aistudio.google.com/apikey")! }
    var privacyHelp: URL { URL(string: service == .openai ? "https://developers.openai.com/api/docs/guides/your-data" : "https://ai.google.dev/gemini-api/terms")! }
    var keyHint: String { service == .openai ? "sk-…" : (hasOtherKey ? "Leave empty to use the key your Gemini voices use" : "AIza…") }

    /// Asks which models the key can use (no book text is sent).
    func refreshModels() async throws {
        guard let key = apiKey else { throw CloudTextError.notSetUp(service) }
        var url = Self.host(service).appending(path: "models")
        if service == .gemini { url = url.appending(queryItems: [URLQueryItem(name: "pageSize", value: "1000")]) }
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        Self.headers(&request, service: service, key: key)
        let (data, response) = try await session.data(for: request)
        try Self.throwIfFailed(response, data, service: service)
        guard let ids = service == .openai ? OpenAIText.models(data) : GeminiText.models(data) else { throw CloudTextError.badReply(service) }
        guard !ids.isEmpty else { return }
        models = ids.map { ClaudeAccount.Model(id: $0, name: Self.title($0)) }
        if !SystemHooks.isTestRun, let data = try? JSONEncoder().encode(models) { UserDefaults.standard.set(data, forKey: modelsKey) }
    }

    nonisolated static func host(_ s: CloudTextService) -> URL { s == .openai ? OpenAIText.host : GeminiTTS.host }

    nonisolated static func headers(_ request: inout URLRequest, service: CloudTextService, key: String) {
        if service == .openai { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        else { request.setValue(key, forHTTPHeaderField: "x-goog-api-key") }
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }

    nonisolated static func throwIfFailed(_ response: URLResponse, _ data: Data, service: CloudTextService) throws {
        guard let http = response as? HTTPURLResponse else { throw CloudTextError.badReply(service) }
        guard !(200..<300).contains(http.statusCode) else { return }
        let error = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? [String: Any]
        let message = (service == .gemini ? GeminiTTS.errorMessage(data)?.message : nil) ?? error?["message"] as? String ?? ""
        switch http.statusCode {
        case 401: throw CloudTextError.badKey(service)
        case 400 where message.localizedCaseInsensitiveContains("API key"): throw CloudTextError.badKey(service)
        case 429:
            let code = error?["code"] as? String ?? error?["type"] as? String
            let out = service == .openai ? code == "insufficient_quota" : GeminiTTS.isOutOfQuota(data)
            throw out ? CloudTextError.noCredit(service) : CloudTextError.rateLimited(service)
        case 500..<600: throw CloudTextError.busy(service)
        default: throw CloudTextError.server(service, http.statusCode, message)
        }
    }
}

/// Runs requests that `cancel()` can stop.
nonisolated final class RequestRunner: @unchecked Sendable {
    private let session: URLSession
    private let lock = NSLock()
    private var tasks: [URLSessionTask] = []
    init(_ session: URLSession) { self.session = session }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error { continuation.resume(throwing: (error as? URLError)?.code == .cancelled ? CancellationError() : error) }
                else if let data, let response { continuation.resume(returning: (data, response)) }
                else { continuation.resume(throwing: URLError(.badServerResponse)) }
            }
            lock.withLock {
                tasks.removeAll { $0.state == .completed }
                tasks.append(task)
            }
            task.resume()
        }
    }

    func cancel() { lock.withLock { tasks.forEach { $0.cancel() }; tasks.removeAll() } }
}

/// One ChatGPT or Gemini model answering the AI features' prompts. Grammars are for models
/// on the Mac and ignored here; replies go through the same parsers.
nonisolated final class KeyedTextModel: CloudTextModel, @unchecked Sendable {
    let service: CloudTextService
    let modelID: String
    let displayName: String
    let passageWords = 2500
    private let key: String
    private let book: String
    private let runner: RequestRunner

    @MainActor init(account: KeyedTextAccount, modelID: String, bookAllowed: Bool, book: String? = nil) throws {
        service = account.service
        guard let key = account.apiKey, account.consented != nil else { throw CloudTextError.notSetUp(account.service) }
        guard bookAllowed else { throw CloudTextError.bookNotAllowed(account.service) }
        self.modelID = modelID
        self.key = key
        self.book = book ?? ""
        displayName = account.name(of: modelID)
        runner = RequestRunner(account.session)
    }

    func complete(_ messages: [ChatMessage], grammar: String?, maxTokens: Int) async throws -> String {
        let openAI = service == .openai
        var request = URLRequest(url: KeyedTextAccount.host(service).appending(path: openAI ? "responses" : "interactions"))
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        KeyedTextAccount.headers(&request, service: service, key: key)
        request.httpBody = try JSONSerialization.data(withJSONObject: openAI
            ? OpenAIText.body(model: modelID, messages: messages, maxTokens: maxTokens)
            : GeminiText.body(model: modelID, messages: messages, maxTokens: maxTokens))
        let (data, response) = try await runner.send(request)
        try KeyedTextAccount.throwIfFailed(response, data, service: service)
        guard let reply = openAI ? OpenAIText.reply(data) : GeminiText.reply(data) else { throw CloudTextError.badReply(service) }
        recordUsage(reply)
        if reply.refused { throw CloudTextError.refused(service) }
        return reply.text
    }

    /// Counts what the request used for Cloud Usage (numbers only).
    private func recordUsage(_ reply: TextReply) {
        var r = CloudUsageRecord(day: CloudUsageRecord.day(), book: book, service: service.usage, model: modelID)
        r.inputTokens = reply.inputTokens
        r.cacheReadTokens = reply.cachedTokens
        r.outputTokens = reply.outputTokens
        r.requests = 1
        Task { @MainActor in CloudUsageStore.shared.add(r) }
    }

    func cancel() { runner.cancel() }
}
