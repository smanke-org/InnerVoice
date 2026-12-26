import Foundation
import InnerVoiceKit

/// ChatGPT, Gemini and oMLX against fake servers: each company gets text only with its own
/// key, yes and book permission, and oMLX is only ever this Mac.
extension SelfTest {
    static func cloudTextServices() async {
        let manager = ModelManager.shared
        let before = manager.selection
        defer { manager.selection = before }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeTextServer.self]
        let session = URLSession(configuration: config)
        let voices = GeminiVoices.shared
        ClaudeAccount.shared.save(key: "", consent: false)

        for account in [KeyedTextAccount.openAI, .gemini] {
            let s = account.service
            let doc = InnerVoiceDocument(project: SeedData.project())
            let undo = UndoManager()
            account.session = session
            FakeTextServer.reset()
            func recaps() async {
                doc.claude.finished = nil; doc.claude.failure = nil; doc.claude.pending = nil
                doc.claude.run(.recaps, undoManager: undo)
                for _ in 0..<500 where doc.claude.isRunning { try? await Task.sleep(for: .milliseconds(20)) }
            }

            account.save(key: "", consent: false)
            voices.save(key: "", consent: false)
            manager.selection = s.selection(account.preferredModelID)
            await recaps()
            check("\(s.title): without a key nothing is sent", FakeTextServer.requests.isEmpty && doc.claude.failure?.contains("Set up \(s.title)") == true, doc.claude.failure ?? "")

            if s == .gemini {
                voices.save(key: "voice-key", consent: true)
                check("Gemini: a yes to its voices doesn't set up its text models", !account.isSetUp && account.hasOtherKey)
                account.save(key: "", consent: true)
                check("Gemini: the voices' key works for the text models once allowed", account.isSetUp)
            } else {
                account.save(key: "test-key", consent: true)
            }
            await ServiceCatalogs.shared.refresh(s.catalog)
            let expected = s == .openai ? ["gpt-9-sol", "gpt-6.2-sol"] : ["gemini-9-hydrogen", "gemini-4-hydrogen"]
            check("\(s.title): Refresh adds a new model without an update, text models only, and sends no book text",
                  account.models.map(\.id) == expected && FakeTextServer.requests.isEmpty, account.models.map(\.id).joined(separator: ", "))

            // Every other company's permission is on; this one's isn't.
            for other in CloudTextService.allCases where other != s { doc.setCloudTextAllowed(other, true, undoManager: nil) }
            doc.updateSettings("", undoManager: nil) { $0.googleVoicesAllowed = .now; $0.cloudVoicesAllowed = .now }
            await recaps()
            check("\(s.title): another company's permission doesn't count", FakeTextServer.requests.isEmpty && doc.claude.pending == nil)
            do {
                _ = try await manager.model(bookAllowed: doc.project.settings.allowsText(selection: manager.selection))
                check("\(s.title): Tag Speakers' model refuses the book too", false)
            } catch { check("\(s.title): Tag Speakers' model refuses the book too", (error as? CloudTextError).map { if case .bookNotAllowed = $0 { true } else { false } } == true) }

            doc.setCloudTextAllowed(s, true, undoManager: undo)
            await recaps()
            var found = 0
            if case .recaps(let r)? = doc.claude.pending?.proposals { found = r.count }
            check("\(s.title): writes recaps once the book allows it", found == doc.project.chapters.count - 1, doc.claude.failure ?? doc.claude.finished ?? "")
            check("\(s.title): text goes to \(s.company) only, is not stored, and carries the key in a header",
                  Set(FakeTextServer.hosts) == [s == .openai ? "api.openai.com" : "generativelanguage.googleapis.com"]
                  && FakeTextServer.requests.allSatisfy { $0["store"] as? Bool == false } && FakeTextServer.keys.allSatisfy { $0.hasSuffix(s == .openai ? "test-key" : "voice-key") })
            try? await Task.sleep(for: .milliseconds(50))
            let used = CloudUsageStore.shared.records.filter { $0.service == s.usage && $0.book == doc.project.usageKey }
            check("\(s.title): Cloud Usage counts tokens and cost", used.first.map { $0.inputTokens > 0 && $0.cacheReadTokens > 0 && ($0.cost ?? 0) > 0 } == true, "\(used)")

            doc.claude.pending = nil
            FakeTextServer.refuse = true
            await recaps()
            check("\(s.title): a declined passage is skipped and said", doc.claude.failure == nil && doc.claude.finished?.contains("\(s.title) didn’t answer") == true, doc.claude.failure ?? doc.claude.finished ?? "")
            FakeTextServer.refuse = false

            account.disconnect()
            check("\(s.title): Disconnect forgets it and clears the choice", !account.isSetUp && manager.selection.isEmpty)
            if s == .gemini { check("Gemini: Disconnect leaves the voices set up", voices.isSetUp) }
            voices.save(key: "", consent: false)
            account.session = .shared
        }
    }

    static func omlx() async {
        let server = OMLXServer.shared
        let manager = ModelManager.shared
        let before = manager.selection
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeTextServer.self]
        server.session = URLSession(configuration: config)
        FakeTextServer.reset()
        defer { server.session = .shared; manager.selection = before }
        do { try await server.connect(address: "http://192.168.1.20:8000", key: ""); check("oMLX: another computer's address is refused", false) }
        catch { check("oMLX: another computer's address is refused", FakeTextServer.hosts.isEmpty && !server.isConnected) }
        do {
            try await server.connect(address: "localhost:8000/v1", key: "local-key")
            check("oMLX: lists its language models only", server.models == ["Qwen4-35B-A3B-4bit"], server.models.joined(separator: ", "))
            manager.selection = "omlx:Qwen4-35B-A3B-4bit"
            check("oMLX: ready without any cloud permission", manager.isReady && CloudTextService.parse(manager.selection) == nil)
            let model = try await manager.model()
            let answer = try await model.complete([ChatMessage(.system, RecapPrompt.system), ChatMessage(.user, "x")], grammar: "root ::= \"a\"", maxTokens: 50)
            check("oMLX: answers, trying again without a grammar when the server can't use one", answer.contains("Previously") && FakeTextServer.requests.count == 2
                  && FakeTextServer.requests[0]["guided_grammar"] != nil && FakeTextServer.requests[1]["guided_grammar"] == nil, "\(FakeTextServer.requests.count)")
            check("oMLX: text goes to this Mac only", FakeTextServer.hosts.allSatisfy { $0 == "localhost" })
        } catch { check("oMLX: connects and answers", false, error.localizedDescription) }
        server.disconnect()
        check("oMLX: Disconnect clears the choice", !server.isConnected && manager.selection.isEmpty)
    }
}

/// OpenAI, Google and oMLX, faked.
nonisolated final class FakeTextServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [[String: Any]] = []
    nonisolated(unsafe) static var hosts: [String] = []
    nonisolated(unsafe) static var keys: [String] = []
    nonisolated(unsafe) static var refuse = false
    static func reset() { requests = []; hosts = []; keys = []; refuse = false }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let url = request.url!
        let host = url.host ?? ""
        Self.hosts.append(host)
        Self.keys.append(request.value(forHTTPHeaderField: "Authorization") ?? request.value(forHTTPHeaderField: "x-goog-api-key") ?? "")
        var status = 200
        var out = ""
        if url.path.hasSuffix("/models") {
            out = switch host {
            case "api.openai.com": #"{"data":[{"id":"gpt-6.2-sol"},{"id":"gpt-6.2-sol-2026-10-01"},{"id":"gpt-image-3"},{"id":"gpt-9-sol"},{"id":"gpt-4o"},{"id":"gpt-6-realtime"}]}"#
            case "localhost": #"{"data":[{"id":"Qwen4-35B-A3B-4bit","model_type":"vlm"},{"id":"bge","model_type":"embedding"},{"id":"snac_24khz","model_type":"llm"}]}"#
            default: #"{"models":[{"name":"models/gemini-4-hydrogen"},{"name":"models/gemini-3.8-flash-tts"},{"name":"models/gemini-9-hydrogen"},{"name":"models/gemma-4-31b-it"}]}"#
            }
        } else {
            var data = request.httpBody ?? Data()
            if data.isEmpty, let stream = request.httpBodyStream {
                stream.open()
                var buf = [UInt8](repeating: 0, count: 65536)
                while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
                stream.close()
            }
            let body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            Self.requests.append(body)
            let recap = #"{\"recap\":\"Previously… Tom met Mara at the harbor.\"}"#
            switch host {
            case "api.openai.com":
                let content = Self.refuse ? #"{"type":"refusal","refusal":"No."}"# : #"{"type":"output_text","text":"\#(recap)"}"#
                out = #"{"status":"completed","output":[{"type":"reasoning","summary":[]},{"type":"message","role":"assistant","content":[\#(content)]}],"usage":{"input_tokens":1000,"input_tokens_details":{"cached_tokens":400},"output_tokens":90}}"#
            case "localhost":
                if body["guided_grammar"] != nil { status = 400; out = #"{"detail":"Structured output requires xgrammar."}"# }
                else { out = #"{"choices":[{"message":{"role":"assistant","content":"<think></think>\#(recap)"}}]}"# }
            default:
                let steps = Self.refuse ? "" : #"{"type":"thought"},{"type":"model_output","content":[{"type":"text","text":"\#(recap)"}]}"#
                out = #"{"status":"\#(Self.refuse ? "failed" : "completed")","steps":[\#(steps)],"usage":{"total_input_tokens":1000,"total_cached_tokens":400,"total_output_tokens":60,"total_thought_tokens":30,"total_tokens":1090}}"#
            }
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(out.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
