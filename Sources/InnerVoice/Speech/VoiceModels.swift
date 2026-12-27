import AppKit
import HuggingFace
import InnerVoiceKit
import MLXAudioCore
import Observation

/// The speech models Pocket TTS, Qwen3-TTS and Orpheus need, downloaded from Hugging Face into
/// Application Support. Downloading is the only time they touch the network; the book's
/// text never leaves the Mac.
nonisolated struct VoicePack: Sendable {
    var engine: VoiceEngine
    /// Hugging Face repositories, in download order.
    var repos: [String]
    var bytes: Int64
    var summary: String

    var sizeDescription: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    static let orpheus = VoicePack(
        engine: .orpheus,
        repos: ["mlx-community/orpheus-3b-0.1-ft-8bit", "mlx-community/snac_24khz"],
        bytes: 3_620_000_000,
        summary: "Eight natural American voices that act out the words, with sighs, laughs and gasps from the speech tags.")

    static let pocket = VoicePack(
        engine: .pocket,
        repos: [VoicePack.pocketRepo],
        bytes: 240_000_000,
        summary: "Kyutai's small, fast model: nine stock voices and the voices you clone on this Mac, kept the same on every line. Uses about 1 GB of memory while it speaks.")

    /// Pocket TTS (Kyutai, CC BY 4.0; mlx-community's MLX copy of kyutai/pocket-tts): one
    /// download holds the speech model, its Mimi audio codec (Kyutai) and its text
    /// tokenizer. It clones a voice from a short clip and speaks the lines.
    static let pocketRepo = "mlx-community/pocket-tts"

    static let qwen = VoicePack(
        engine: .qwen,
        repos: [VoicePack.qwenDesignRepo, VoicePack.qwenCloneRepo],
        bytes: 6_180_000_000,
        summary: "A voice designed for each character from their summary and Voice Notes, kept the same on every line and acted in each tone; it also speaks the voices you clone on this Mac. Uses about 6 GB of memory while it speaks.")

    /// Qwen3-TTS (Alibaba's Qwen team, Apache 2.0; mlx-community's 8-bit MLX copies). The
    /// design model makes a short sample in a voice described in words; the base model
    /// speaks every line from that sample (or from a clip cloned on this Mac).
    static let qwenDesignRepo = "mlx-community/Qwen3-TTS-12Hz-1.7B-VoiceDesign-8bit"
    static let qwenCloneRepo = "mlx-community/Qwen3-TTS-12Hz-1.7B-Base-8bit"

    static let chatterbox = VoicePack(
        engine: .chatterbox,
        repos: [VoicePack.chatterboxRepo, VoicePack.chatterboxTokenizerRepo],
        bytes: 3_192_000_000,
        summary: "Resemble AI’s expressive model: ten stock voices and the voices you clone on this Mac, kept the same on every line and acted in each tone with its emotion setting. Uses about 4 GB of memory while it speaks.")

    /// Chatterbox (Resemble AI, MIT; mlx-community's fp16 MLX copy): clones a voice from a
    /// short clip and speaks the lines.
    static let chatterboxRepo = "mlx-community/Chatterbox-TTS-fp16"
    /// The speech tokenizer Chatterbox reads a clip with (from Alibaba's CosyVoice 2, which
    /// is why Chatterbox carries the "Uses parts developed in China" label).
    static let chatterboxTokenizerRepo = "mlx-community/S3TokenizerV2"

    static func pack(for engine: VoiceEngine) -> VoicePack? {
        switch engine {
        case .apple, .mixed, .elevenlabs, .gemini, .speechify, .voicestudio: nil
        case .orpheus: orpheus
        case .pocket: pocket
        case .qwen: qwen
        case .chatterbox: chatterbox
        }
    }

    /// Parts of mlx-audio read files from its default Hugging Face cache, which is
    /// ~/.cache/huggingface unless `HF_HUB_CACHE` says otherwise: point it at the voice
    /// models, so anything it looks up there is the copy downloaded with a pack and nothing is
    /// fetched elsewhere. Called at launch, before anything reads the default cache.
    static func pinHubCache() {
        originalHubCache = ProcessInfo.processInfo.environment["HF_HUB_CACHE"]
        let base = ProcessInfo.processInfo.environment["APP_VOICE_MODELS"].map { URL(fileURLWithPath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "Inner Voice/Voice Models")
        // Reopened by our own updater, InnerVoice can inherit the value it set itself.
        if originalHubCache == base.path { originalHubCache = nil }
        setenv("HF_HUB_CACHE", base.path, 1)
    }

    /// The folder `pinHubCache` set.
    static var hubCachePath: String? { ProcessInfo.processInfo.environment["HF_HUB_CACHE"] }

    /// What `HF_HUB_CACHE` was before `pinHubCache`.
    nonisolated(unsafe) private static var originalHubCache: String?

    /// For opening another app: macOS hands it InnerVoice's environment, and with our
    /// `HF_HUB_CACHE` VoiceStudio looks for its models in InnerVoice's folder and finds none.
    static var environmentForOtherApps: [String: String] {
        let env = ProcessInfo.processInfo.environment
        let home = env["HF_HOME"].map { URL(fileURLWithPath: $0) }
            ?? URL.homeDirectory.appending(path: ".cache/huggingface")
        return ["HF_HUB_CACHE": originalHubCache ?? home.appending(path: "hub").path]
    }

    /// Where the models live. `APP_VOICE_MODELS` points test runs somewhere else.
    static var folder: URL {
        let base = ProcessInfo.processInfo.environment["APP_VOICE_MODELS"].map { URL(fileURLWithPath: $0) }
            ?? URL.applicationSupportDirectory.appending(path: "Inner Voice/Voice Models")
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static var cache: HubCache { HubCache(cacheDirectory: folder) }

    /// The folder one repository downloads into (mlx-audio's layout).
    static func directory(_ repo: String) -> URL {
        folder.appending(path: "mlx-audio/" + repo.replacingOccurrences(of: "/", with: "_"))
    }

    static func isDownloaded(_ repo: String) -> Bool {
        let dir = directory(repo)
        guard FileManager.default.fileExists(atPath: dir.appending(path: "config.json").path),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]) else { return false }
        return files.contains { $0.pathExtension == "safetensors" && ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) > 0 }
    }

    var isInstalled: Bool { repos.allSatisfy(Self.isDownloaded) }
}

/// Downloads and removes the voice packs; Settings › Voices shows its state.
@Observable
@MainActor
final class VoiceModelManager {
    static let shared = VoiceModelManager()

    enum State: Equatable {
        case downloading(Double)
        case failed(String)
    }

    private(set) var states: [VoiceEngine: State] = [:]
    /// Bumped when a pack is installed or removed, so views that ask `isInstalled` update.
    private(set) var revision = 0
    @ObservationIgnored private var tasks: [VoiceEngine: Task<Void, Never>] = [:]

    func isInstalled(_ engine: VoiceEngine) -> Bool {
        _ = revision
        if engine == .elevenlabs { return ElevenLabs.shared.isSetUp }
        if engine == .gemini { return GeminiVoices.shared.isSetUp }
        if engine == .speechify { return SpeechifyVoices.shared.isSetUp }
        if engine == .voicestudio { return VoiceStudioVoices.shared.isSetUp }
        if engine == .apple || engine == .mixed { return true }
        // Checking lists the model folders on disk, and views ask on every redraw: the answer
        // is kept until a pack is downloaded or removed (`revision` changes).
        if let hit = installedCache[engine], hit.revision == revision { return hit.value }
        let value = VoicePack.pack(for: engine)?.isInstalled ?? false
        installedCache[engine] = (revision, value)
        return value
    }

    @ObservationIgnored private var installedCache: [VoiceEngine: (revision: Int, value: Bool)] = [:]

    func download(_ engine: VoiceEngine) {
        guard let pack = VoicePack.pack(for: engine) else { return }
        download(pack)
    }

    /// Downloads a pack's repositories (the self-test passes a small one).
    func download(_ pack: VoicePack) {
        let engine = pack.engine
        guard tasks[engine] == nil else { return }
        let free = (try? VoicePack.folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? Int64.max
        if free < pack.bytes + 1_000_000_000 {
            states[engine] = .failed("Not enough free space: \(pack.sizeDescription) needed.")
            return
        }
        states[engine] = .downloading(0)
        tasks[engine] = Task {
            defer { tasks[engine] = nil }
            do {
                let cache = VoicePack.cache
                let client = HubClient(cache: cache)
                // Each repository's share of the bar, by size (the codec is tiny).
                let weights = pack.repos.map { $0.contains("snac") ? 0.02 : 1.0 }
                let total = weights.reduce(0, +)
                var done = 0.0
                for (i, repo) in pack.repos.enumerated() {
                    try Task.checkCancellation()
                    guard let id = Repo.ID(rawValue: repo) else { continue }
                    let before = done
                    let share = weights[i] / total
                    _ = try await ModelUtils.resolveOrDownloadModel(
                        client: client, cache: cache, repoID: id, requiredExtension: "safetensors",
                        progressHandler: { [weak self] p in
                            guard let self, case .downloading = self.states[engine] else { return }
                            self.states[engine] = .downloading(min(1, before + share * p.fractionCompleted))
                        })
                    done += share
                }
                states[engine] = nil
                revision += 1
            } catch is CancellationError {
                states[engine] = nil
            } catch {
                states[engine] = Task.isCancelled ? nil : .failed(Self.describe(error))
            }
        }
    }

    /// Waits for a download to finish (self-test).
    func waitForDownload(_ engine: VoiceEngine) async {
        await tasks[engine]?.value
    }

    func cancel(_ engine: VoiceEngine) {
        tasks[engine]?.cancel()
        tasks[engine] = nil
        states[engine] = nil
    }

    /// Moves the pack's models to the Trash (they can come back from there).
    func remove(_ engine: VoiceEngine) {
        guard let pack = VoicePack.pack(for: engine) else { return }
        remove(pack)
    }

    func remove(_ pack: VoicePack) {
        Task { await ModelSpeech.unload() }
        // Test runs delete outright, so their downloads don't land in the person's Trash.
        func trash(_ url: URL) {
            if SystemHooks.isTestRun { try? FileManager.default.removeItem(at: url) } else { try? FileManager.default.trashItem(at: url, resultingItemURL: nil) }
        }
        for repo in pack.repos {
            // The model folder and the Hugging Face cache it was cloned from.
            trash(VoicePack.directory(repo))
            let hub = VoicePack.folder.appending(path: "models--" + repo.replacingOccurrences(of: "/", with: "--"))
            trash(hub)
        }
        if pack.engine == .pocket { PocketClips.forget() }
        if pack.engine == .qwen {
            trash(VoicePack.folder.appending(path: "Samples"))
            QwenSamples.forget()
        }
        revision += 1
    }

    static func describe(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "Unable to download: check the internet connection, then try again." }
        return "Unable to download: \(error.localizedDescription)"
    }
}
