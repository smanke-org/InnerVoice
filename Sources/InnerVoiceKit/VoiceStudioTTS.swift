import Foundation

/// VoiceStudio (engine "voicestudio"): a separate, free app (AGPL-3.0) the narrator installs
/// themselves; InnerVoice only talks to its server on this Mac over HTTP and never bundles or
/// links its code. It hosts many speech models, but InnerVoice uses only the ones in
/// `allowed`: their weights permit selling the audio (Apache-2.0). VoiceStudio's own default
/// model (OmniVoice) is non-commercial (CC-BY-NC), so InnerVoice picks the model itself
/// before it speaks and refuses when VoiceStudio reports anything else.
///
/// The whole feature sits behind one switch (Settings › Voices, off by default).
public enum VoiceStudioTTS {
    /// VoiceStudio's server: on this Mac only, so the book's text never leaves it.
    public static let host = URL(string: "http://127.0.0.1:3900")!
    public static let downloadPage = URL(string: "https://github.com/debpalash/VoiceStudio/releases/latest")!
    public static let licensePage = URL(string: "https://github.com/debpalash/VoiceStudio/blob/main/LICENSE-NOTICE.md")!

    /// A model InnerVoice is allowed to speak with: commercial use of its output is
    /// permitted by its license.
    public struct Model: Hashable, Sendable, Identifiable {
        /// Hugging Face repo, as VoiceStudio's catalog names it.
        public let repo: String
        /// VoiceStudio's engine ("backend") that runs it.
        public let backend: String
        /// What InnerVoice's voice IDs start with ("kokoro:", "voxcpm:").
        public let prefix: String
        public let name: String
        public let license: String
        public let licenseURL: URL
        public let developer: String
        /// Developed in China (labeled like Qwen3-TTS).
        public let chineseOrigin: Bool
        public let downloadGB: Double
        /// Times faster than real time, measured on an M-series Mac on 2026-12-05; replaced
        /// by this Mac's own measurement once it has one.
        public let typicalSpeed: Double
        public var id: String { repo }
    }

    public static let kokoro = Model(
        repo: "mlx-community/Kokoro-82M-bf16", backend: "mlx-audio", prefix: "kokoro", name: "Kokoro",
        license: "Apache-2.0", licenseURL: URL(string: "https://huggingface.co/hexgrad/Kokoro-82M")!,
        developer: "hexgrad", chineseOrigin: false, downloadGB: 0.15, typicalSpeed: 16)

    public static let voxcpm2 = Model(
        repo: "openbmb/VoxCPM2", backend: "voxcpm2", prefix: "voxcpm", name: "VoxCPM2",
        license: "Apache-2.0", licenseURL: URL(string: "https://huggingface.co/openbmb/VoxCPM2")!,
        developer: "OpenBMB (Tsinghua University and ModelBest, China)", chineseOrigin: true, downloadGB: 5, typicalSpeed: 1)

    /// The only models InnerVoice speaks with. Before adding one, check its model card: the
    /// weights (not just the code) must allow commercial use, and nothing it loads may be
    /// non-commercial.
    public static let allowed: [Model] = [kokoro, voxcpm2]

    public static func model(for voiceID: String) -> Model? {
        let prefix = voiceID.split(separator: ":", maxSplits: 1).first.map(String.init)
        return allowed.first { $0.prefix == prefix }
    }

    /// The name VoiceStudio knows the voice by ("af_heart"), after the prefix.
    public static func studioVoice(_ voiceID: String) -> String {
        voiceID.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? voiceID
    }

    // MARK: Voices

    /// Kokoro's English voices (American and British). Quality follows Kokoro's own grades.
    public static let kokoroVoices: [VoiceInfo] = {
        let list: [(String, Int, String)] = [
            ("af_heart", 3, "Warm, natural"), ("af_bella", 3, "Bright, expressive"), ("af_nicole", 2, "Soft, close"),
            ("af_aoede", 1, ""), ("af_kore", 1, ""), ("af_sarah", 1, ""), ("af_alloy", 1, ""), ("af_nova", 1, ""),
            ("af_sky", 1, ""), ("af_jessica", 1, ""), ("af_river", 1, ""),
            ("am_michael", 2, "Steady, warm"), ("am_fenrir", 2, "Deep, firm"), ("am_puck", 2, "Lively"),
            ("am_echo", 1, ""), ("am_eric", 1, ""), ("am_liam", 1, ""), ("am_onyx", 1, "Low"), ("am_adam", 1, ""),
            ("bf_emma", 2, "Clear, poised"), ("bf_isabella", 1, ""), ("bf_alice", 1, ""), ("bf_lily", 1, ""),
            ("bm_george", 2, "Mature, rich"), ("bm_fable", 2, "Storyteller"), ("bm_lewis", 1, ""), ("bm_daniel", 1, ""),
        ]
        return list.map { id, quality, detail in
            let gender: VoiceGender = id.dropFirst().hasPrefix("f") ? .female : .male
            let accent = id.hasPrefix("b") ? "British" : "American"
            let name = id.split(separator: "_").last.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? id
            return VoiceInfo(engine: .voicestudio, voiceID: "kokoro:" + id, name: name, gender: gender,
                             accent: accent, quality: quality, detail: detail.isEmpty ? "Kokoro" : detail + " · Kokoro")
        }
    }()

    /// VoxCPM2 voices designed from a description. Each has its own seed, sent with every
    /// line, so the same description gives the same voice each time.
    public static let voxcpmVoices: [VoiceInfo] = {
        let list: [(String, String, VoiceGender, VoiceAge, String, String)] = [
            ("narrator-f", "Warm Narrator", .female, .adult, "American",
             "middle-aged female narrator, warm and calm, clear American accent, audiobook storytelling pace"),
            ("narrator-m", "Deep Narrator", .male, .adult, "American",
             "middle-aged male narrator, deep and resonant, calm, clear American accent, audiobook storytelling pace"),
            ("young-f", "Bright Young Woman", .female, .young, "American",
             "young woman in her twenties, bright and lively, clear American accent"),
            ("young-m", "Easygoing Young Man", .male, .young, "American",
             "young man in his twenties, relaxed and friendly, clear American accent"),
            ("older-f", "Grand Dame", .female, .older, "British",
             "older woman in her seventies, rich and commanding, cultured British accent"),
            ("older-m", "Gruff Old Man", .male, .older, "American",
             "old man in his seventies, gravelly and gruff, slow American accent"),
            ("brisk-f", "Brisk Professional", .female, .adult, "American",
             "woman in her thirties, crisp and confident, brisk American accent"),
            ("soft-m", "Gentle Man", .male, .adult, "British",
             "man in his forties, soft-spoken and gentle, warm British accent"),
        ]
        return list.map { slug, name, gender, age, accent, design in
            VoiceInfo(engine: .voicestudio, voiceID: "voxcpm:" + slug, name: name, gender: gender, age: age,
                      accent: accent, quality: 2, detail: "Designed voice · VoxCPM2", design: design)
        }
    }()

    /// The voices of the models VoiceStudio has ready.
    public static func voices(installed: Set<String>) -> [VoiceInfo] {
        (installed.contains(kokoro.repo) ? kokoroVoices : []) + (installed.contains(voxcpm2.repo) ? voxcpmVoices : [])
    }

    /// A fixed seed per voice: the same line in the same voice comes out the same.
    public static func seed(for voiceID: String) -> Int {
        // FNV-1a: stable across launches (Swift's hashValue isn't).
        var h: UInt32 = 2_166_136_261
        for b in voiceID.utf8 { h = (h ^ UInt32(b)) &* 16_777_619 }
        return Int(h % 100_000) + 1
    }

    // MARK: Requests

    /// VoxCPM2 takes a free-form style instruction; Kokoro has none (its speed and pitch are
    /// applied after, like Gemini's).
    public static func instruction(tone: Tone, kind: LineKind?) -> String? {
        if kind == .thought { return "Speak softly and inwardly, as a private thought." }
        switch tone {
        case .neutral: return nil
        case .excited: return "Speak with excitement and energy."
        case .confused: return "Speak with puzzled uncertainty."
        case .sad: return "Speak sadly, quietly and slowly."
        case .angry: return "Speak angrily, with force."
        case .whispered: return "Whisper."
        case .scared: return "Speak fearfully, with a trembling voice."
        case .tender: return "Speak tenderly and warmly."
        case .sarcastic: return "Speak sarcastically, with a dry edge."
        }
    }

    /// The body of `POST /v1/audio/speech`. Raw 16-bit PCM at 24 kHz comes back whatever the
    /// model's own rate. The engine is always named (never "tts-1", which means "whatever
    /// VoiceStudio has active").
    public static func requestBody(text: String, voiceID: String, design: String?, tone: Tone, kind: LineKind?) -> Data? {
        guard let model = model(for: voiceID) else { return nil }
        var body: [String: Any] = [
            "model": model.backend,
            "input": text,
            "response_format": "pcm",
            "seed": seed(for: voiceID),
        ]
        if model == voxcpm2 {
            body["voice"] = "default"
            if let design, !design.isEmpty { body["description"] = design }
            if let instruct = instruction(tone: tone, kind: kind) { body["instruct"] = instruct }
        } else {
            body["voice"] = studioVoice(voiceID)
        }
        return try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
    }

    /// The most text one request carries.
    public static let chunkLimit = 1_500

    // MARK: Reading VoiceStudio's answers

    /// What `GET /engines/tts` says is active: the engine and its model.
    public static func active(fromEngines data: Data) -> (backend: String, model: String?)? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let backend = json["active"] as? String else { return nil }
        return (backend, json["active_model"] as? String)
    }

    public struct CatalogEntry: Equatable, Sendable {
        public var installed: Bool
        public var incomplete: Bool
        /// VoiceStudio's own license reading (`license_info`).
        public var license: String
        public var nonCommercial: Bool
    }

    /// `GET /models`: each allowed model's install state and VoiceStudio's license reading.
    public static func catalog(fromModels data: Data) -> [String: CatalogEntry] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = json["models"] as? [[String: Any]] else { return [:] }
        var out: [String: CatalogEntry] = [:]
        for m in models {
            guard let repo = m["repo_id"] as? String, allowed.contains(where: { $0.repo == repo }) else { continue }
            let info = m["license_info"] as? [String: Any] ?? [:]
            let category = (info["license_category"] as? String ?? "").lowercased()
            let inference = (info["commercial_inference"] as? String ?? "").lowercased()
            out[repo] = CatalogEntry(installed: m["installed"] as? Bool ?? false,
                                     incomplete: m["incomplete"] as? Bool ?? false,
                                     license: info["license"] as? String ?? "",
                                     nonCommercial: category.contains("noncommercial") || inference == "restricted")
        }
        return out
    }

    /// `GET /models`: the folder VoiceStudio looks for its models in.
    public static func modelFolder(fromModels data: Data) -> String? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["hf_cache_dir"] as? String
    }

    /// Whether VoiceStudio is speaking with exactly this allowed model now.
    public static func isActive(_ model: Model, enginesResponse data: Data) -> Bool {
        guard let a = active(fromEngines: data), a.backend == model.backend else { return false }
        // VoxCPM2's engine has one model and reports none.
        return a.model == model.repo || (a.model == nil && model == voxcpm2)
    }

    // MARK: Speed

    /// Narrated speech runs about 150 words a minute, about 15 characters a second.
    public static let charactersPerSecond = 15.0

    public static func audioSeconds(characters: Int) -> Double { Double(characters) / charactersPerSecond }

    /// Seconds to make the audio at `speed` times real time.
    public static func makingSeconds(characters: Int, speed: Double) -> Double {
        audioSeconds(characters: characters) / max(speed, 0.05)
    }

    /// "16× faster than real time", "About real time", "Slower than real time".
    public static func speedLabel(_ speed: Double) -> String {
        if speed >= 1.5 { return "\(Int(speed.rounded()))× faster than real time" }
        if speed >= 0.8 { return "About real time" }
        return "Slower than real time"
    }

    /// Whether to show the speed as a highlight ("Fastest").
    public static func isFast(_ speed: Double) -> Bool { speed >= 5 }

    /// "about 38 minutes", "about 10 hours", "under a minute".
    public static func durationText(_ seconds: Double) -> String {
        if seconds < 60 { return "under a minute" }
        let minutes = seconds / 60
        if minutes < 90 { return "about \(Int(minutes.rounded())) minutes" }
        let hours = minutes / 60
        if hours < 10 {
            let half = (hours * 2).rounded() / 2
            return "about " + (half == half.rounded() ? "\(Int(half))" : String(format: "%.1f", half)) + " hours"
        }
        return "about \(Int(hours.rounded())) hours"
    }

    /// A rolling speed: the new measurement counts for a quarter, so one slow line (the model
    /// loading) doesn't swing it.
    public static func blend(_ old: Double?, _ new: Double) -> Double {
        guard let old else { return new }
        return old * 0.75 + new * 0.25
    }
}
