@preconcurrency import AppKit
import AVFoundation
import Foundation
import InnerVoiceKit
import Observation

/// VoiceStudio voices: speech from the separate VoiceStudio app's server on this Mac
/// (`VoiceStudioTTS.host`). The book's text goes to 127.0.0.1 only and never leaves the Mac.
///
/// Everything here sits behind one switch, `isEnabled` (Settings › Voices, off by default):
/// while it's off the engine isn't offered, no book speaks with it, and nothing is sent to
/// VoiceStudio, not even a status check.
///
/// Only `VoiceStudioTTS.allowed` models are used (their licenses allow selling the audio).
/// Before a model speaks, InnerVoice selects it in VoiceStudio and reads back what's active;
/// anything else (VoiceStudio's non-commercial default, say) is refused.
@Observable
@MainActor
final class VoiceStudioVoices {
    static let shared = VoiceStudioVoices()

    static let enabledKey = "voicestudio.enabled"
    private static let readyKey = "voicestudio.readyModels"
    private static let speedsKey = "voicestudio.speeds"
    static let appURL = URL(fileURLWithPath: "/Applications/VoiceStudio.app")

    /// Bumped when anything views show changes.
    private(set) var revision = 0

    /// The URLSession requests go through: a fake one in the self-test.
    var session: URLSession = .shared
    /// Test runs keep everything in memory.
    var testEnabled = false
    private var testReady: Set<String> = []
    private var testSpeeds: [String: Double] = [:]

    private var cachedEnabled: Bool?
    private var cachedReady: Set<String>?
    private var cachedSpeeds: [String: Double]?
    /// When each model was last confirmed as VoiceStudio's choice for its engine.
    private var verified: [String: Date] = [:]

    // MARK: The switch

    /// The one setting for the whole feature. Off by default.
    var isEnabled: Bool {
        _ = revision
        if SystemHooks.isTestRun { return testEnabled }
        if let e = cachedEnabled { return e }
        let e = UserDefaults.standard.bool(forKey: Self.enabledKey)
        cachedEnabled = e
        return e
    }

    func setEnabled(_ on: Bool) {
        if SystemHooks.isTestRun { testEnabled = on } else {
            UserDefaults.standard.set(on, forKey: Self.enabledKey)
            cachedEnabled = on
        }
        if !on { status = .unknown }
        changed()
    }

    // MARK: Setup state

    /// On, and at least one allowed model is ready in VoiceStudio (as last checked).
    var isSetUp: Bool { isEnabled && !readyModels.isEmpty }

    /// Allowed models VoiceStudio had installed when last checked (kept between runs, so
    /// views never wait on the network).
    var readyModels: Set<String> {
        _ = revision
        if SystemHooks.isTestRun { return testReady }
        if let r = cachedReady { return r }
        let r = Set(UserDefaults.standard.stringArray(forKey: Self.readyKey) ?? [])
        cachedReady = r
        return r
    }

    private func setReady(_ models: Set<String>) {
        guard models != readyModels else { return }
        if SystemHooks.isTestRun { testReady = models } else {
            UserDefaults.standard.set(Array(models).sorted(), forKey: Self.readyKey)
            cachedReady = models
        }
        changed()
    }

    var voices: [VoiceInfo] {
        guard isEnabled else { return [] }
        return VoiceStudioTTS.voices(installed: readyModels).map { v in
            var v = v
            if let model = VoiceStudioTTS.model(for: v.voiceID) {
                v.detail += " · " + VoiceStudioTTS.speedLabel(speed(for: model))
            }
            return v
        }
    }

    enum Status: Equatable {
        case unknown, checking, notRunning
        /// Running: VoiceStudio's version and each allowed model's state.
        case running(version: String, catalog: [String: VoiceStudioTTS.CatalogEntry])
    }

    private(set) var status: Status = .unknown

    /// VoiceStudio is looking for its models in InnerVoice's folder: InnerVoice 1.3.3 and
    /// earlier opened it that way. Its own models are fine; it has to be opened again.
    private(set) var usesWrongFolder = false

    /// On, but no model is ready: menus say "Not Set Up" instead of leaving it out.
    var needsSetUp: Bool { isEnabled && !isSetUp }

    /// Opens VoiceStudio with its own model folder, not InnerVoice's.
    func openApp() async {
        let config = NSWorkspace.OpenConfiguration()
        config.environment = VoicePack.environmentForOtherApps
        _ = try? await NSWorkspace.shared.openApplication(at: Self.appURL, configuration: config)
        // It takes a few seconds to start.
        for _ in 0..<15 {
            try? await Task.sleep(for: .seconds(2))
            await refresh()
            if status != .notRunning { return }
        }
    }

    /// Quits VoiceStudio (it may ask first) and opens it again.
    func reopenApp() async {
        let id = Bundle(url: Self.appURL)?.bundleIdentifier ?? "com.voicestudio.desktop"
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        running.forEach { $0.terminate() }
        for _ in 0..<20 where running.contains(where: { !$0.isTerminated }) {
            try? await Task.sleep(for: .seconds(0.5))
        }
        guard running.allSatisfy(\.isTerminated) else { return }
        await openApp()
    }

    var isInstalledOnMac: Bool { FileManager.default.fileExists(atPath: Self.appURL.path) }

    /// Asks VoiceStudio whether it's running and which allowed models it has. Only while the
    /// switch is on.
    func refresh() async {
        guard isEnabled else { status = .unknown; return }
        status = .checking
        do {
            let (health, _) = try await get("health", timeout: 3)
            let version = (try? JSONSerialization.jsonObject(with: health) as? [String: Any])?["version"] as? String ?? ""
            let (models, _) = try await get("models", timeout: 15)
            let catalog = VoiceStudioTTS.catalog(fromModels: models)
            usesWrongFolder = VoiceStudioTTS.modelFolder(fromModels: models) == VoicePack.hubCachePath
            status = .running(version: version, catalog: catalog)
            setReady(Set(catalog.filter { $0.value.installed && !$0.value.incomplete && !$0.value.nonCommercial }.keys))
        } catch {
            status = .notRunning
        }
        changed()
    }

    /// Downloads an allowed model into VoiceStudio (and VoxCPM2's engine, which VoiceStudio
    /// installs separately), then selects it. `progress` gets a line for the sheet.
    func install(_ model: VoiceStudioTTS.Model, progress: @escaping @MainActor (String) -> Void) async throws {
        guard isEnabled else { throw VoiceStudioError.off }
        if model.backend == VoiceStudioTTS.voxcpm2.backend, try await !backendAvailable(model.backend) {
            progress("Installing VoxCPM2’s engine in VoiceStudio…")
            _ = try await post("engines/sidecar/\(model.backend)/install", json: [:], timeout: 30)
            try await waitUntil(minutes: 20) { try await self.backendAvailable(model.backend) }
        }
        progress("Downloading \(model.name) (about \(Self.sizeText(model.downloadGB)))…")
        _ = try await post("models/install", json: ["repo_id": model.repo], timeout: 30)
        try await waitUntil(minutes: 60) {
            let (data, _) = try await self.get("models", timeout: 15)
            let entry = VoiceStudioTTS.catalog(fromModels: data)[model.repo]
            if entry?.nonCommercial == true { throw VoiceStudioError.notAllowed(model.repo) }
            // VoiceStudio marks a model installed as soon as its first file lands: wait for
            // its install job to finish too.
            let (jobs, _) = try await self.get("models/install/status", timeout: 10)
            let busy = String(decoding: jobs, as: UTF8.self).contains(model.repo)
            return entry?.installed == true && entry?.incomplete == false && !busy
        }
        progress("Choosing \(model.name) in VoiceStudio…")
        verified[model.repo] = nil
        try await prepare(model)
        await refresh()
    }

    static func sizeText(_ gb: Double) -> String { gb < 1 ? "\(Int((gb * 1000).rounded())) MB" : "\(Int(gb.rounded())) GB" }

    private func backendAvailable(_ backend: String) async throws -> Bool {
        let (data, _) = try await get("engines/tts", timeout: 15)
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let backends = json?["backends"] as? [[String: Any]] ?? []
        return backends.first { $0["id"] as? String == backend }?["available"] as? Bool ?? false
    }

    private func waitUntil(minutes: Double, _ done: @escaping @MainActor () async throws -> Bool) async throws {
        let end = Date().addingTimeInterval(minutes * 60)
        while Date() < end {
            try Task.checkCancellation()
            if try await done() { return }
            try await Task.sleep(for: .seconds(SystemHooks.isTestRun ? 0.01 : 3))
        }
        throw VoiceStudioError.timedOut
    }

    /// Makes sure VoiceStudio speaks this engine with the allowed model: selects it, then
    /// reads back what's active. Checked again after ten minutes, in case the narrator
    /// changed it in VoiceStudio.
    func prepare(_ model: VoiceStudioTTS.Model) async throws {
        if let at = verified[model.repo], Date().timeIntervalSince(at) < 600 { return }
        let (current, _) = try await get("engines/tts", timeout: 15)
        if !VoiceStudioTTS.isActive(model, enginesResponse: current) {
            _ = try await post("engines/select", json: ["family": "tts", "backend_id": model.backend, "model_id": model.repo], timeout: 30)
            let (after, _) = try await get("engines/tts", timeout: 15)
            guard VoiceStudioTTS.isActive(model, enginesResponse: after) else {
                throw VoiceStudioError.notAllowed(VoiceStudioTTS.active(fromEngines: after)?.model ?? "another model")
            }
        }
        verified[model.repo] = Date()
    }

    /// Checks the model again before the next line (the self-test, and after Set Up).
    func forgetChecks() { verified = [:] }

    // MARK: Speed

    /// Times faster than real time on this Mac: measured from real lines, or the typical
    /// speed until there's a measurement.
    func speed(for model: VoiceStudioTTS.Model) -> Double {
        speeds[model.repo] ?? model.typicalSpeed
    }

    func isMeasured(_ model: VoiceStudioTTS.Model) -> Bool { speeds[model.repo] != nil }

    private var speeds: [String: Double] {
        _ = revision
        if SystemHooks.isTestRun { return testSpeeds }
        if let s = cachedSpeeds { return s }
        let s = UserDefaults.standard.dictionary(forKey: Self.speedsKey) as? [String: Double] ?? [:]
        cachedSpeeds = s
        return s
    }

    private func record(_ model: VoiceStudioTTS.Model, audioSeconds: Double, elapsed: Double) {
        // Short lines are mostly overhead, and the first line after a load is mostly the
        // load: neither says how fast the model speaks.
        guard audioSeconds >= 2, elapsed > 0, elapsed < audioSeconds * 20 else { return }
        var s = speeds
        // Capped: a line served from VoiceStudio's own cache would claim an absurd speed.
        s[model.repo] = VoiceStudioTTS.blend(s[model.repo], min(audioSeconds / elapsed, 100))
        if SystemHooks.isTestRun { testSpeeds = s } else {
            UserDefaults.standard.set(s, forKey: Self.speedsKey)
            cachedSpeeds = s
        }
        changed()
    }

    // MARK: Speech

    /// One line in a VoiceStudio voice. Nothing is sent while the switch is off.
    func render(_ request: SpeechRequest) async throws -> AVAudioPCMBuffer {
        guard isEnabled else { throw VoiceStudioError.off }
        guard let model = VoiceStudioTTS.model(for: request.choice.voiceID) else {
            throw SpeechError.voiceMissing(VoiceCatalog.name(of: request.choice))
        }
        guard readyModels.contains(model.repo) else { throw VoiceStudioError.modelMissing(model.name) }
        try await prepare(model)
        let design = request.choice.design ?? VoiceStudioTTS.voxcpmVoices.first { $0.voiceID == request.choice.voiceID }?.design
        var pieces: [Data] = []
        let gapCount = Int(SpeechAudio.format.sampleRate * 0.18)
        let started = Date()
        for piece in ModelSpeech.chunks(request.text, limit: VoiceStudioTTS.chunkLimit) where ElevenLabs.hasWords(piece) {
            try Task.checkCancellation()
            guard let body = VoiceStudioTTS.requestBody(text: piece, voiceID: request.choice.voiceID, design: design,
                                                        tone: request.tone, kind: request.kind) else { throw VoiceStudioError.notAllowed(model.repo) }
            // A slow model loads on its first line; VoxCPM2 can take minutes for a long one.
            let (data, _) = try await post("v1/audio/speech", body: body, timeout: model == VoiceStudioTTS.voxcpm2 ? 600 : 180)
            pieces.append(data)
        }
        if pieces.isEmpty { return try ModelSpeech.buffer([Float](repeating: 0, count: Int(SpeechAudio.format.sampleRate * 0.2))) }
        let audioSeconds = Double(pieces.reduce(0) { $0 + $1.count } / 2) / 24_000
        record(model, audioSeconds: audioSeconds, elapsed: Date().timeIntervalSince(started))
        let leveled = await Task.detached(priority: .userInitiated) { () -> [Float] in
            var samples: [Float] = []
            for (n, data) in pieces.enumerated() {
                if n > 0 { samples += [Float](repeating: 0, count: gapCount) }
                samples += ElevenLabs.pcm16(data)
            }
            return ModelSpeech.level(samples)
        }.value
        // Kokoro has no speed or pitch setting: the narrator's speed and the voice's shade
        // are applied afterwards (SpeechRenderer), as for Gemini.
        return try ModelSpeech.buffer(leveled, volume: request.kind == .thought ? 0.85 : 1)
    }

    // MARK: HTTP

    private func get(_ path: String, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: VoiceStudioTTS.host.appending(path: path))
        req.timeoutInterval = timeout
        return try await send(req)
    }

    private func post(_ path: String, json: [String: Any], timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        try await post(path, body: try JSONSerialization.data(withJSONObject: json), timeout: timeout)
    }

    private func post(_ path: String, body: Data, timeout: TimeInterval) async throws -> (Data, HTTPURLResponse) {
        var req = URLRequest(url: VoiceStudioTTS.host.appending(path: path))
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        return try await send(req)
    }

    private func send(_ req: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // The one place a request leaves InnerVoice for VoiceStudio, and only to this Mac.
        guard isEnabled, req.url?.host == VoiceStudioTTS.host.host else { throw VoiceStudioError.off }
        let reply: (Data, URLResponse)
        do {
            reply = try await session.data(for: req)
        } catch let e as URLError where e.code == .timedOut {
            throw VoiceStudioError.timedOut
        } catch let e as URLError where e.code != .cancelled {
            if status != .notRunning { status = .notRunning; changed() }
            throw VoiceStudioError.notRunning
        }
        guard let http = reply.1 as? HTTPURLResponse else { throw VoiceStudioError.notRunning }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: reply.0) as? [String: Any])?["detail"]
            let message = (detail as? String) ?? String(decoding: reply.0.prefix(300), as: UTF8.self)
            throw VoiceStudioError.server(http.statusCode, message)
        }
        return (reply.0, http)
    }

    private func changed() {
        revision &+= 1
        cachedEnabled = nil
        cachedReady = nil
        cachedSpeeds = nil
    }
}

enum VoiceStudioError: LocalizedError, Equatable {
    case off, notRunning, timedOut
    case modelMissing(String)
    case notAllowed(String)
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .off: "VoiceStudio voices are turned off in Settings › Voices."
        case .notRunning: "VoiceStudio isn’t running. Open the VoiceStudio app, then try again."
        case .timedOut: "VoiceStudio didn’t answer in time. If it’s loading a model for the first time, try again in a minute. If it keeps happening, a firewall (such as Little Snitch) may be blocking VoiceStudio’s speech engine from starting: allow it, or quit and reopen VoiceStudio."
        case .modelMissing(let name): "\(name) isn’t set up in VoiceStudio. Click Set Up in Settings › Voices › VoiceStudio."
        case .notAllowed(let what): "VoiceStudio is set to a model InnerVoice doesn’t use (\(what)). InnerVoice only speaks with models whose licenses let you sell the audio. Click Set Up in Settings › Voices › VoiceStudio."
        case .server(let code, let message): "VoiceStudio couldn’t make the line (\(code)): \(message)"
        }
    }
}
