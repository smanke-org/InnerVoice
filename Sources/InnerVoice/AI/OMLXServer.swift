import Foundation
import InnerVoiceKit
import Observation

/// oMLX on this Mac: another way to run local models, instead of the built-in llama.cpp
/// engine. It's a separate app with its own model downloads and memory settings. Nothing
/// is asked of it until the narrator connects it, and only this Mac's address is accepted.
@MainActor @Observable
final class OMLXServer {
    static let shared = OMLXServer()

    enum Failure: LocalizedError {
        case notThisMac, notRunning, badKey, noModels, badReply, server(Int, String)
        var errorDescription: String? {
            switch self {
            case .notThisMac: "Use an address on this Mac, such as \(OMLX.defaultAddress). InnerVoice doesn’t send your book to another computer."
            case .notRunning: "oMLX isn’t answering. Open the oMLX app, start its server, and check the address in Settings › AI."
            case .badKey: "oMLX didn’t accept the API key. Copy it from oMLX’s settings into Settings › AI."
            case .noModels: "oMLX has no language models yet. Download one in oMLX, then click Refresh."
            case .badReply: "oMLX’s reply couldn’t be read."
            case .server(let code, let m): m.isEmpty ? "oMLX answered \(code)." : "oMLX answered \(code): \(m)"
            }
        }
    }

    private(set) var models: [String] = []
    private(set) var isRefreshing = false
    private(set) var problem: String?
    private var saved: URL?
    private var revision = 0

    @ObservationIgnored var session: URLSession = .shared
    @ObservationIgnored private var testKey: String?
    @ObservationIgnored private var cachedKey: String??

    private init() {
        guard !SystemHooks.isTestRun else { return }
        saved = UserDefaults.standard.string(forKey: "omlx.address").flatMap(OMLX.server)
        models = UserDefaults.standard.stringArray(forKey: "omlx.models") ?? []
    }

    var isConnected: Bool { saved != nil }
    var address: String { saved?.absoluteString ?? OMLX.defaultAddress }

    private var apiKey: String? {
        _ = revision
        if SystemHooks.isTestRun { return testKey }
        if let k = cachedKey { return k }
        let k = Keychain.read(account: "omlx")
        cachedKey = .some(k)
        return k
    }

    /// Checks the server by listing its models (no book text is sent), then remembers it.
    func connect(address: String, key: String) async throws {
        guard let url = OMLX.server(address) else { throw Failure.notThisMac }
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = try await list(url, key: key.isEmpty ? nil : key)
        guard !found.isEmpty else { throw Failure.noModels }
        if SystemHooks.isTestRun { testKey = key.isEmpty ? nil : key } else {
            if key.isEmpty { Keychain.delete(account: "omlx") } else { Keychain.write(key, account: "omlx") }
            cachedKey = .some(key.isEmpty ? nil : key)
            UserDefaults.standard.set(url.absoluteString, forKey: "omlx.address")
        }
        saved = url
        keep(found)
        revision += 1
    }

    func disconnect() {
        if SystemHooks.isTestRun { testKey = nil } else {
            Keychain.delete(account: "omlx")
            cachedKey = .some(nil)
            UserDefaults.standard.removeObject(forKey: "omlx.address")
        }
        saved = nil
        keep([])
        revision += 1
        if ModelManager.shared.selection.hasPrefix("omlx:") { ModelManager.shared.selection = "" }
    }

    func refresh() async {
        guard let saved, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do { keep(try await list(saved, key: apiKey)) } catch { problem = error.localizedDescription }
    }

    private func keep(_ found: [String]) {
        models = found
        problem = nil
        if !SystemHooks.isTestRun { UserDefaults.standard.set(found, forKey: "omlx.models") }
    }

    private func list(_ server: URL, key: String?) async throws -> [String] {
        var request = URLRequest(url: server.appending(path: "v1/models"))
        request.timeoutInterval = 10
        if let key { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let data: Data, response: URLResponse
        do { (data, response) = try await session.data(for: request) } catch is URLError { throw Failure.notRunning }
        try Self.throwIfFailed(response, data)
        guard let ids = OMLX.models(data) else { throw Failure.badReply }
        return ids
    }

    func model(_ id: String) throws -> OMLXTextModel {
        guard let saved else { throw Failure.notRunning }
        return OMLXTextModel(id: id, server: saved, key: apiKey, session: session)
    }

    nonisolated static func throwIfFailed(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw Failure.badReply }
        switch http.statusCode {
        case 200..<300: return
        case 401, 403: throw Failure.badKey
        default: throw Failure.server(http.statusCode, OMLX.errorMessage(data) ?? "")
        }
    }
}

/// A model run by oMLX on this Mac. It gets the same prompts and grammars as the built-in
/// engine's models.
nonisolated final class OMLXTextModel: TextModel, @unchecked Sendable {
    let id: String
    var displayName: String { id }
    let passageWords = 900
    private let server: URL
    private let key: String?
    private let runner: RequestRunner
    private let lock = NSLock()
    private var skipGrammar = false

    init(id: String, server: URL, key: String?, session: URLSession) {
        self.id = id
        self.server = server
        self.key = key
        runner = RequestRunner(session)
    }

    func complete(_ messages: [ChatMessage], grammar: String?, maxTokens: Int) async throws -> String {
        let grammar = lock.withLock { skipGrammar } ? nil : grammar
        do {
            return try await send(messages, grammar: grammar, maxTokens: maxTokens)
        } catch OMLXServer.Failure.server(400, _) where grammar != nil {
            // Some oMLX installs and model types can't hold a model to a grammar. The parsers
            // cope without one, as they do for cloud models.
            let text = try await send(messages, grammar: nil, maxTokens: maxTokens)
            lock.withLock { skipGrammar = true }
            return text
        }
    }

    private func send(_ messages: [ChatMessage], grammar: String?, maxTokens: Int) async throws -> String {
        var request = URLRequest(url: server.appending(path: "v1/chat/completions"))
        request.httpMethod = "POST"
        // The first request also loads the model.
        request.timeoutInterval = 900
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: OMLX.body(model: id, messages: messages, maxTokens: maxTokens, grammar: grammar))
        let data: Data, response: URLResponse
        do { (data, response) = try await runner.send(request) } catch is URLError { throw OMLXServer.Failure.notRunning }
        try OMLXServer.throwIfFailed(response, data)
        guard let text = OMLX.reply(data) else { throw OMLXServer.Failure.badReply }
        return text
    }

    func cancel() { runner.cancel() }
}
