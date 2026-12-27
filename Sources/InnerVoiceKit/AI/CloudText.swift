import Foundation

/// The companies whose cloud models can run the AI features. Each has its own key, its own
/// yes in Settings and its own permission in every book: a yes to one never covers another.
public enum CloudTextService: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case claude, openai, gemini

    public var id: String { rawValue }
    /// What the narrator sees: "Claude", "ChatGPT", "Gemini".
    public var title: String {
        switch self {
        case .claude: "Claude"
        case .openai: "ChatGPT"
        case .gemini: "Gemini"
        }
    }
    /// Who gets the text.
    public var company: String {
        switch self {
        case .claude: "Anthropic"
        case .openai: "OpenAI"
        case .gemini: "Google"
        }
    }
    /// Where to look up a price InnerVoice doesn't know.
    public var pricePlace: String {
        switch self {
        case .claude: "in the Claude Console"
        case .openai: "on OpenAI’s pricing page"
        case .gemini: "on Google’s Gemini pricing page"
        }
    }
    public var catalog: CatalogService {
        switch self {
        case .claude: .claude
        case .openai: .openai
        case .gemini: .geminiText
        }
    }
    public var usage: CloudUsageRecord.Service {
        switch self {
        case .claude: .claude
        case .openai: .openai
        case .gemini: .geminiText
        }
    }

    /// The saved model choice: "openai:gpt-6.2-sol".
    public func selection(_ modelID: String) -> String { rawValue + ":" + modelID }

    /// The service and model in a saved choice; nil for a model on this computer.
    public static func parse(_ selection: String) -> (service: CloudTextService, modelID: String)? {
        for s in allCases where selection.hasPrefix(s.rawValue + ":") {
            return (s, String(selection.dropFirst(s.rawValue.count + 1)))
        }
        return nil
    }

    /// Whose model an ID is, from how each company names them.
    public static func owner(of modelID: String) -> CloudTextService? {
        if modelID.hasPrefix("claude-") { return .claude }
        if modelID.hasPrefix("gpt-") { return .openai }
        if modelID.hasPrefix("gemini-") { return .gemini }
        return nil
    }
}

public extension ProjectSettings {
    /// When the narrator allowed this book's text to go to the company behind a cloud model.
    func cloudTextAllowed(_ service: CloudTextService) -> Date? {
        switch service {
        case .claude: cloudTextAllowed
        case .openai: openAITextAllowed
        case .gemini: googleTextAllowed
        }
    }

    mutating func setCloudText(_ service: CloudTextService, allowed: Date?) {
        switch service {
        case .claude: cloudTextAllowed = allowed
        case .openai: openAITextAllowed = allowed
        case .gemini: googleTextAllowed = allowed
        }
    }

    /// Whether the chosen model may read this book: always for one on this computer.
    func allowsText(selection: String) -> Bool {
        guard let cloud = CloudTextService.parse(selection) else { return true }
        return cloudTextAllowed(cloud.service) != nil
    }
}

/// List prices for every cloud text model, in dollars per million tokens. Standard paid
/// rates, checked 2026-12-26: OpenAI's for prompts up to 272,000 tokens and Google's for
/// prompts up to 200,000 (InnerVoice sends a passage at a time, far below both).
public enum TextPricing {
    struct Entry { var input, output, cached: Double }

    static let openAI: [String: Entry] = [
        "gpt-6.3-astra": Entry(input: 8, output: 40, cached: 0.40),
        "gpt-6.2-astra": Entry(input: 8, output: 40, cached: 0.40),
        "gpt-6-astra": Entry(input: 10, output: 50, cached: 1),
        "gpt-6.2-sol": Entry(input: 2, output: 10, cached: 0.10),
        "gpt-6.1-sol": Entry(input: 2, output: 10, cached: 0.10),
        "gpt-6-sol": Entry(input: 2, output: 10, cached: 0.20),
        "gpt-6.1-terra": Entry(input: 1, output: 5, cached: 0.05),
        "gpt-6-luna": Entry(input: 0.10, output: 0.50, cached: 0.01),
        "gpt-5.6-sol": Entry(input: 5, output: 30, cached: 0.50),
        "gpt-5.6-terra": Entry(input: 2, output: 12, cached: 0.20),
        "gpt-5.6-luna": Entry(input: 0.20, output: 1.20, cached: 0.02),
        "gpt-5.5": Entry(input: 5, output: 30, cached: 0.50),
        "gpt-5.4": Entry(input: 2.50, output: 15, cached: 0.25),
        "gpt-5.4-mini": Entry(input: 0.75, output: 4.50, cached: 0.075),
        "gpt-5.4-nano": Entry(input: 0.20, output: 1.25, cached: 0.02),
        "gpt-5.2": Entry(input: 1.75, output: 14, cached: 0.175),
        "gpt-5.1": Entry(input: 1.25, output: 10, cached: 0.125),
    ]

    static let gemini: [String: Entry] = [
        "gemini-4-carbon": Entry(input: 4, output: 20, cached: 0.20),
        "gemini-4-neon": Entry(input: 3, output: 15, cached: 0.15),
        "gemini-4-hydrogen": Entry(input: 1.50, output: 7.50, cached: 0.075),
        "gemini-helium": Entry(input: 1.50, output: 7.50, cached: 0.075),
        "gemini-3.8-flash": Entry(input: 1.50, output: 7.50, cached: 0.15),
        "gemini-3.6-flash": Entry(input: 1.50, output: 7.50, cached: 0.15),
        "gemini-3.5-flash-lite": Entry(input: 0.30, output: 2.50, cached: 0.03),
        "gemini-3.1-pro-preview": Entry(input: 2, output: 12, cached: 0.20),
        "gemini-3.1-flash-lite": Entry(input: 0.25, output: 1.50, cached: 0.025),
        "gemini-3-flash-preview": Entry(input: 0.50, output: 3, cached: 0.05),
        "gemini-2.5-flash-lite": Entry(input: 0.10, output: 0.40, cached: 0.01),
    ]
    /// Half price until the end of 2026.
    static let halfPriceIn2026: Set<String> = ["gemini-3.8-flash", "gemini-3.6-flash"]
    static let year2027 = Date(timeIntervalSince1970: 1_798_761_600) // 2027-01-01 UTC

    private static func entry(_ modelID: String, on date: Date) -> Entry? {
        if let e = openAI[modelID] { return e }
        guard var e = gemini[modelID] else { return nil }
        if halfPriceIn2026.contains(modelID), date < year2027 { e.input /= 2; e.output /= 2; e.cached /= 2 }
        return e
    }

    public static func price(for modelID: String, on date: Date = .now) -> ClaudePrice? {
        if modelID.hasPrefix("claude-") { return ClaudePricing.price(for: modelID) }
        return entry(modelID, on: date).map { ClaudePrice(input: $0.input, output: $0.output) }
    }

    /// What a cached input token costs, per million.
    public static func cachedPrice(for modelID: String, on date: Date = .now) -> Double? {
        if modelID.hasPrefix("claude-") { return ClaudePricing.price(for: modelID).map { $0.input * 0.1 } }
        return entry(modelID, on: date)?.cached
    }

    /// For a model newer than any listed: the newest listed one of its family, whose price
    /// estimates use until this list has the real one.
    public static func assumed(for modelID: String, on date: Date = .now) -> (modelID: String, price: ClaudePrice)? {
        if modelID.hasPrefix("claude-") { return ClaudePricing.assumed(for: modelID) }
        guard price(for: modelID, on: date) == nil, let family = family(of: modelID) else { return nil }
        let listed = Array(openAI.keys) + Array(gemini.keys)
        guard let newest = listed.filter({ Self.family(of: $0) == family })
                .max(by: { version($0).lexicographicallyPrecedes(version($1)) }),
              version(newest).lexicographicallyPrecedes(version(modelID)),
              let p = price(for: newest, on: date) else { return nil }
        return (newest, p)
    }

    /// The name without its version: "gpt-sol" for "gpt-6.2-sol". nil without a version.
    public static func family(of modelID: String) -> String? {
        if modelID.hasPrefix("claude-") { return ClaudePricing.family(of: modelID) }
        guard CloudTextService.owner(of: modelID) != nil else { return nil }
        let parts = modelID.split(separator: "-")
        let words = parts.filter { $0.first?.isNumber != true }
        return words.count == parts.count ? nil : words.joined(separator: "-")
    }

    static func version(_ modelID: String) -> [Int] {
        guard let v = modelID.split(separator: "-").first(where: { $0.first?.isNumber == true }) else { return [] }
        return v.split(separator: ".").compactMap { Int($0) }
    }

    /// Newest version first; the services' lists come in no useful order.
    static func newestFirst(_ ids: [String]) -> [String] {
        ids.enumerated().sorted { a, b in
            let va = version(a.element), vb = version(b.element)
            return va == vb ? a.offset < b.offset : vb.lexicographicallyPrecedes(va)
        }.map(\.element)
    }
}

/// One reply from a cloud or local server model: its text and what it used.
public struct TextReply: Equatable, Sendable {
    public var text = ""
    /// The service declined the passage.
    public var refused = false
    /// Tokens billed at the full input price (cached ones are counted apart).
    public var inputTokens = 0
    public var cachedTokens = 0
    public var outputTokens = 0
    public init() {}
}

/// OpenAI's Responses API (`POST v1/responses`), docs read 2026-12-26.
public enum OpenAIText {
    public static let host = URL(string: "https://api.openai.com/v1")!
    public static let defaultModelID = "gpt-6.2-sol"
    public static let builtIn = ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"]

    /// Not text models, or ones that don't take the low reasoning effort InnerVoice asks for.
    private static let other: Set<String> = ["audio", "image", "realtime", "transcribe", "tts", "search", "codex", "chat",
                                             "live", "instruct", "pro", "translate", "whisper", "embedding", "moderation"]

    /// The text models in `GET v1/models`, newest first. The list has IDs only: no names,
    /// kinds or prices, so the kind comes from the ID. Dated copies are left out.
    public static func models(_ data: Data) -> [String]? {
        struct Reply: Decodable { struct M: Decodable { var id: String }; var data: [M] }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        return TextPricing.newestFirst(r.data.map(\.id).filter(isTextModel))
    }

    static func isTextModel(_ id: String) -> Bool {
        guard id.hasPrefix("gpt-"), let major = TextPricing.version(id).first, major >= 5,
              id.dropFirst(4).first?.isNumber == true,
              id.range(of: #"-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) == nil else { return false }
        return !id.split(separator: "-").contains { other.contains(String($0)) }
    }

    /// "GPT-6.3 Astra" for "gpt-6.3-astra".
    public static func name(of id: String) -> String {
        let parts = id.split(separator: "-").map(String.init)
        guard parts.count >= 2, parts[0] == "gpt" else { return id }
        return (["GPT-" + parts[1]] + parts.dropFirst(2).map(\.capitalized)).joined(separator: " ")
    }

    public static func body(model: String, messages: [ChatMessage], maxTokens: Int) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "input": messages.filter { $0.role != .system }.map { ["role": $0.role == .assistant ? "assistant" : "user", "content": $0.content] },
            "max_output_tokens": max(4096, maxTokens * 4),
            "reasoning": ["effort": "low"],
            // Nothing is kept for later requests.
            "store": false,
        ]
        let system = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n\n")
        if !system.isEmpty { body["instructions"] = system }
        return body
    }

    public static func reply(_ data: Data) -> TextReply? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let output = json["output"] as? [[String: Any]] else { return nil }
        var r = TextReply()
        for part in output.filter({ $0["type"] as? String == "message" }).flatMap({ $0["content"] as? [[String: Any]] ?? [] }) {
            if part["type"] as? String == "refusal" { r.refused = true } else { r.text += part["text"] as? String ?? "" }
        }
        if (json["incomplete_details"] as? [String: Any])?["reason"] as? String == "content_filter" { r.refused = true }
        let usage = json["usage"] as? [String: Any] ?? [:]
        r.cachedTokens = (usage["input_tokens_details"] as? [String: Any])?["cached_tokens"] as? Int ?? 0
        r.inputTokens = max(0, (usage["input_tokens"] as? Int ?? 0) - r.cachedTokens)
        r.outputTokens = usage["output_tokens"] as? Int ?? 0
        return r
    }
}

/// Google's Interactions API with a text model (`POST v1beta/interactions`), docs read
/// 2026-12-26. Gemini TTS uses the same endpoint (`GeminiTTS`).
public enum GeminiText {
    public static let defaultModelID = "gemini-4-hydrogen"
    public static let builtIn = ["gemini-4-carbon", "gemini-4-neon", "gemini-4-hydrogen", "gemini-3.8-flash", "gemini-3.5-flash-lite"]

    private static let other: Set<String> = ["tts", "image", "live", "embedding", "audio", "robotics", "computer", "omni", "veo",
                                             "transcribe", "translate", "customtools", "native", "video", "exp", "latest"]

    /// The text models in `GET v1beta/models`, newest first.
    public static func models(_ data: Data) -> [String]? {
        struct Reply: Decodable { struct M: Decodable { var name: String }; var models: [M]? }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        let ids = (r.models ?? []).map { $0.name.hasPrefix("models/") ? String($0.name.dropFirst(7)) : $0.name }
        return TextPricing.newestFirst(ids.filter { id in
            id.hasPrefix("gemini-") && !id.split(separator: "-").contains { other.contains(String($0)) }
                && id.range(of: #"-\d{3}$|-\d{2}-\d{2,4}$"#, options: .regularExpression) == nil
        })
    }

    /// "Gemini 3.8 Flash" for "gemini-3.8-flash".
    public static func name(of id: String) -> String { id.split(separator: "-").map { $0.capitalized }.joined(separator: " ") }

    public static func body(model: String, messages: [ChatMessage], maxTokens: Int) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "input": messages.filter { $0.role != .system }.map {
                ["type": $0.role == .assistant ? "model_output" : "user_input", "content": [["type": "text", "text": $0.content]]] as [String: Any]
            },
            "generation_config": ["thinking_level": "low", "max_output_tokens": max(4096, maxTokens * 4)] as [String: Any],
            "store": false,
        ]
        let system = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n\n")
        if !system.isEmpty { body["system_instruction"] = system }
        return body
    }

    public static func reply(_ data: Data) -> TextReply? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              json["status"] != nil || json["steps"] != nil else { return nil }
        var r = TextReply()
        let steps = json["steps"] as? [[String: Any]] ?? []
        r.text = steps.filter { $0["type"] as? String == "model_output" }.flatMap { $0["content"] as? [[String: Any]] ?? [] }
            .filter { ($0["type"] as? String ?? "text") == "text" }.compactMap { $0["text"] as? String }.joined()
        // Google stops a passage it won't answer without any text.
        r.refused = r.text.isEmpty && ["failed", "incomplete"].contains(json["status"] as? String)
        let u = json["usage"] as? [String: Any] ?? [:]
        func n(_ key: String) -> Int { u[key] as? Int ?? 0 }
        r.cachedTokens = n("total_cached_tokens")
        r.inputTokens = max(0, n("total_input_tokens") - r.cachedTokens)
        // Thinking is billed as output. The total settles whether the output count has it.
        r.outputTokens = max(n("total_output_tokens"), n("total_tokens") - n("total_input_tokens") - n("total_tool_use_tokens"))
        if n("total_tokens") == 0 { r.outputTokens = n("total_output_tokens") + n("total_thought_tokens") }
        return r
    }
}

/// oMLX, a separate app that runs MLX models on this Mac behind an OpenAI-style server
/// (github.com/jundot/omlx, Apache 2.0). InnerVoice only talks to it on this Mac: any other
/// address is refused, so the book never leaves the computer.
public enum OMLX {
    public static let defaultAddress = "http://localhost:8000"
    public static let website = URL(string: "https://omlx.ai")!

    /// The server's root for what the narrator typed ("localhost:8000", ".../v1"); nil
    /// unless it's this computer.
    public static func server(_ address: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { text = defaultAddress }
        if !text.contains("://") { text = "http://" + text }
        guard let c = URLComponents(string: text), let scheme = c.scheme?.lowercased(), ["http", "https"].contains(scheme),
              c.user == nil, c.password == nil, let host = c.host?.lowercased(),
              ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else { return nil }
        var root = URLComponents()
        root.scheme = scheme
        root.host = host
        root.port = c.port
        return root.url
    }

    /// The models that can read a book, from `GET v1/models` (it also lists speech,
    /// embedding and ranking models).
    public static func models(_ data: Data) -> [String]? {
        struct Reply: Decodable { struct M: Decodable { var id: String; var model_type: String? }; var data: [M] }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        return r.data.filter { m in
            // oMLX calls speech codecs and speculative-decoding helpers "llm" too.
            let helper = ["snac", "dflash", "drafter"].contains { m.id.lowercased().contains($0) }
            return ["llm", "vlm", nil].contains(m.model_type) && !m.id.hasPrefix("claude-") && !helper
        }.map(\.id)
    }

    /// The same settings the built-in engine uses. The grammar keeps replies in the shape
    /// the app reads; thinking is off, as it is there.
    /// oMLX's grammar engine crawls through long counted repeats: "{0,140}" ran at 3 tokens a
    /// second instead of 150 (measured 2026-12-26). They become "*"; `max_tokens` still ends a
    /// reply that runs on.
    static func quickGrammar(_ grammar: String) -> String {
        grammar.replacingOccurrences(of: #"\{0,\d{2,}\}"#, with: "*", options: .regularExpression)
    }

    public static func body(model: String, messages: [ChatMessage], maxTokens: Int, grammar: String?) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            // Room for a model that thinks first whatever it's told.
            "max_tokens": maxTokens * 2,
            "temperature": 0.1, "top_p": 0.9, "top_k": 40,
            "enable_thinking": false,
            "stream": false,
        ]
        if let grammar { body["guided_grammar"] = quickGrammar(grammar) }
        return body
    }

    public static func reply(_ data: Data) -> String? {
        struct Reply: Decodable {
            struct Choice: Decodable { struct M: Decodable { var content: String? }; var message: M }
            var choices: [Choice]
        }
        guard let r = try? JSONDecoder().decode(Reply.self, from: data), let text = r.choices.first?.message.content else { return nil }
        guard let end = text.range(of: "</think>", options: .backwards) else { return text }
        return String(text[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The server's own explanation of a failure ("detail" or OpenAI's error.message).
    public static func errorMessage(_ data: Data) -> String? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        return (json["error"] as? [String: Any])?["message"] as? String ?? json["detail"] as? String
    }
}

/// What the app says about where a book's text goes, from the chosen model. "Never leaves this
/// Mac" is said only when a model on this Mac is chosen.
public enum TextPrivacy {
    /// Under "InnerVoice found … lines"; nil with a cloud model, which gets the warning instead.
    public static func tagNote(selection: String) -> String? {
        if CloudTextService.parse(selection) != nil { return nil }
        if selection.isEmpty { return "Tag Speakers finds who says each one. It asks which AI model to use first." }
        return "Tag Speakers uses the AI on this Mac to find who says each one. Your manuscript never leaves this Mac."
    }

    public static func cloudTitle(_ service: CloudTextService) -> String {
        "You’re using a cloud AI: this book’s text goes to \(service.company)"
    }

    public static func cloudDetail(_ service: CloudTextService, model: String) -> String {
        "\(model) doesn’t run on this Mac. Tag Speakers and Build Summaries send the manuscript to \(service.company), which charges for it. To keep the book on this Mac, choose a model that runs here."
    }
}
