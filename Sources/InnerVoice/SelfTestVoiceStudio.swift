import AppKit
import InnerVoiceKit

/// VoiceStudio against a fake server: off by default with nothing sent, one switch turns
/// the whole feature on and off, only allowed models speak, and a VoiceStudio set to a
/// non-commercial model is refused without sending the line.
extension SelfTest {
    static func voiceStudio(_ doc: InnerVoiceDocument, undo: UndoManager) async {
        let vs = VoiceStudioVoices.shared
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeVoiceStudio.self]
        vs.session = URLSession(configuration: config)
        FakeVoiceStudio.reset()
        defer { vs.session = .shared }

        // Every engine is in exactly one section, On This Mac or Cloud.
        check("engine menus group VoiceStudio with the Mac's engines and the services as Cloud",
              AIPlace.mac.holds(.voicestudio) && AIPlace.mac.holds(.apple) && AIPlace.mac.holds(.qwen)
              && VoiceEngine.engines.filter(AIPlace.cloud.holds) == [.elevenlabs, .gemini, .speechify])

        // Off by default: not offered, nothing sent, not even a status check.
        check("VoiceStudio is off by default", !vs.isEnabled && !EngineSwitches.shared.isOn(.voicestudio)
              && !EngineSwitches.shared.choices.contains(.voicestudio) && VoiceCatalog.voices(for: .voicestudio).isEmpty)
        await vs.refresh()
        _ = try? await vs.render(SpeechRequest(text: "Test.", choice: VoiceChoice(engine: .voicestudio, voiceID: "kokoro:af_heart"), tone: .neutral, kind: .spoken))
        check("while VoiceStudio is off, nothing is sent to it", FakeVoiceStudio.requests.isEmpty, FakeVoiceStudio.requests.joined(separator: ", "))

        // On, but nothing set up yet: still not offered.
        vs.setEnabled(true)
        await vs.refresh()
        if case .running(let version, _) = vs.status {
            check("Settings finds VoiceStudio running", version == "9.9.9")
        } else {
            check("Settings finds VoiceStudio running", false, "\(vs.status)")
        }
        check("VoiceStudio isn't offered until a model is set up", !EngineSwitches.shared.isOn(.voicestudio))
        check("a VoiceStudio with no models is marked as not set up", vs.needsSetUp && !vs.usesWrongFolder)

        // InnerVoice must not hand VoiceStudio its own model folder, and notices one that has it.
        let handed = VoicePack.environmentForOtherApps["HF_HUB_CACHE"]
        check("apps InnerVoice opens keep their own model folder", handed != nil && handed != VoicePack.hubCachePath, handed ?? "none")
        FakeVoiceStudio.folder = VoicePack.hubCachePath
        await vs.refresh()
        check("a VoiceStudio using InnerVoice's folder is noticed", vs.usesWrongFolder)
        FakeVoiceStudio.folder = nil
        await vs.refresh()
        check("a reopened VoiceStudio is fine again", !vs.usesWrongFolder)

        // Set Up: download Kokoro and choose it in VoiceStudio.
        do {
            try await vs.install(VoiceStudioTTS.kokoro) { _ in }
            check("Set Up installs Kokoro and selects it", FakeVoiceStudio.installs == [VoiceStudioTTS.kokoro.repo]
                  && FakeVoiceStudio.active == ("mlx-audio", VoiceStudioTTS.kokoro.repo))
        } catch {
            check("Set Up installs Kokoro", false, error.localizedDescription)
        }
        check("once set up, VoiceStudio is offered with Kokoro's voices only",
              EngineSwitches.shared.choices.contains(.voicestudio)
              && VoiceCatalog.voices(for: .voicestudio).count == VoiceStudioTTS.kokoroVoices.count
              && VoiceCatalog.voices(for: .voicestudio).allSatisfy { $0.detail.contains("faster than real time") })

        doc.setVoiceEngine(.voicestudio, undoManager: undo)
        let speaking = doc.project.characters.filter { (doc.index.stats[$0.id]?.lines ?? 0) > 0 }
        check("casting gives every character a VoiceStudio voice", doc.project.engineInUse == .voicestudio && !speaking.isEmpty
              && speaking.allSatisfy { $0.voice(for: .voicestudio)?.choice.engine == .voicestudio })
        let segs = SpeechScript.segments(chapter: 0, project: doc.project, index: doc.index, includeNarration: true)
        let lines = Array(segs.filter { $0.lineID != nil }.prefix(2))
        SpeechRenderer.shared.clearCache()
        let r = VoiceResolver(project: doc.project)
        if let seg = lines.first, let req = r.request(for: seg) {
            do {
                let audio = try await SpeechRenderer.shared.render(req)
                let body = FakeVoiceStudio.speech.last ?? [:]
                check("a line goes to VoiceStudio naming Kokoro's engine, as PCM", body["model"] as? String == "mlx-audio"
                      && body["response_format"] as? String == "pcm" && (body["input"] as? String ?? "").contains(seg.text.prefix(6)),
                      "\(body)")
                check("VoiceStudio's audio comes back and plays", Double(audio.frameLength) / audio.format.sampleRate > 2)
                check("the speed is measured on this Mac", vs.isMeasured(VoiceStudioTTS.kokoro) && vs.speed(for: VoiceStudioTTS.kokoro) > 0)
                check("requests go only to VoiceStudio on this Mac", FakeVoiceStudio.hosts == ["127.0.0.1"], "\(FakeVoiceStudio.hosts)")
            } catch {
                check("a line is sent to VoiceStudio", false, error.localizedDescription)
            }
        }

        // VoiceStudio switched to a non-commercial model, and won't switch back.
        FakeVoiceStudio.active = ("mlx-audio", "mlx-community/Llama-OuteTTS-1.0-1B-4bit")
        FakeVoiceStudio.refuseSelect = true
        vs.forgetChecks()
        let sent = FakeVoiceStudio.speech.count
        SpeechRenderer.shared.clearCache()
        if let seg = lines.last, let req = r.request(for: seg) {
            do { _ = try await SpeechRenderer.shared.render(req); check("a non-commercial model in VoiceStudio is refused", false) } catch {
                check("a non-commercial model in VoiceStudio is refused, with how to fix it",
                      error.localizedDescription.contains("sell") && FakeVoiceStudio.speech.count == sent, error.localizedDescription)
            }
        }
        FakeVoiceStudio.refuseSelect = false

        // VoiceStudio closed.
        FakeVoiceStudio.down = true
        vs.forgetChecks()
        SpeechRenderer.shared.clearCache()
        if let seg = lines.last, let req = r.request(for: seg) {
            do { _ = try await SpeechRenderer.shared.render(req); check("a closed VoiceStudio says so", false) } catch {
                check("a closed VoiceStudio says so", error.localizedDescription.contains("isn’t running"), error.localizedDescription)
            }
        }
        FakeVoiceStudio.down = false

        // The one switch turns everything off.
        vs.setEnabled(false)
        let before = FakeVoiceStudio.requests.count
        SpeechRenderer.shared.clearCache()
        for seg in lines { _ = try? await SpeechRenderer.shared.render(VoiceResolver(project: doc.project).request(for: seg)!) }
        _ = try? await vs.render(SpeechRequest(text: "Test.", choice: VoiceChoice(engine: .voicestudio, voiceID: "kokoro:af_heart"), tone: .neutral, kind: .spoken))
        check("turning VoiceStudio off stops it everywhere: not offered, the book falls back, nothing sent",
              !EngineSwitches.shared.choices.contains(.voicestudio) && doc.project.engineInUse != .voicestudio
              && VoiceCatalog.voices(for: .voicestudio).isEmpty && FakeVoiceStudio.requests.count == before)
        check("the book keeps its VoiceStudio choice for when it's turned back on", doc.project.settings.engine == .voicestudio)
        // Set Up makes VoiceStudio the default for new books; switched off, the book must still fall back.
        let oldDefault = EngineSwitches.shared.defaultEngine
        EngineSwitches.shared.setDefault(.voicestudio)
        check("a book still falls back when VoiceStudio is the default and switched off",
              doc.project.engineInUse == .apple, "\(doc.project.engineInUse)")
        EngineSwitches.shared.setDefault(oldDefault)
        vs.setEnabled(true)
        check("turning it back on brings the book's VoiceStudio voices back", doc.project.engineInUse == .voicestudio)
        vs.setEnabled(false)
        doc.setVoiceEngine(.apple, undoManager: undo)
        SpeechRenderer.shared.clearCache()
    }
}

extension SelfTest {
    /// APP_SELFTEST_VOICESTUDIO_LIVE=1: the real VoiceStudio on this Mac (must be running with
    /// Kokoro and/or VoxCPM2 set up) reads the sample's opening with the cast it picks; the
    /// audio goes to APP_SELFTEST_AUDIO_OUT. Test runs keep the switch and speeds in memory.
    static func voiceStudioLive(_ doc: InnerVoiceDocument, undo: UndoManager) async {
        guard ProcessInfo.processInfo.environment["APP_SELFTEST_VOICESTUDIO_LIVE"] == "1" else { return }
        let vs = VoiceStudioVoices.shared
        vs.session = .shared
        vs.setEnabled(true)
        vs.forgetChecks()
        await vs.refresh()
        check("live: VoiceStudio is running with an allowed model", vs.isSetUp, "\(vs.status) ready: \(vs.readyModels)")
        guard vs.isSetUp else { vs.setEnabled(false); return }
        doc.setVoiceEngine(.voicestudio, undoManager: undo)
        let dir = ProcessInfo.processInfo.environment["APP_SELFTEST_AUDIO_OUT"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appending(path: "iv-voicestudio")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let resolver = VoiceResolver(project: doc.project, index: doc.index)
        let segs = Array(SpeechScript.segments(chapter: 0, project: doc.project, index: doc.index, includeNarration: true).prefix(12))
        for seg in segs where seg.lineID != nil {
            if let c = resolver.request(for: seg)?.choice { print("CAST \(doc.project.character(seg.speakerID)?.firstName ?? "?"): \(VoiceCatalog.name(of: c)) [\(c.voiceID)]") }
        }
        SpeechRenderer.shared.clearCache()
        let start = Date()
        do {
            let urls = try await AudioExporter.write([AudioExporter.Part(name: "voicestudio-opening", segments: segs)], to: dir, format: .wav, resolver: resolver) { _, _, _ in }
            check("live: VoiceStudio reads the opening with the cast", !urls.isEmpty, String(format: "%.0f s, %@", Date().timeIntervalSince(start), urls.first?.path ?? ""))
        } catch {
            check("live: VoiceStudio reads the opening with the cast", false, error.localizedDescription)
        }
        for m in VoiceStudioTTS.allowed where vs.readyModels.contains(m.repo) {
            print("SPEED \(m.name): \(String(format: "%.1f", vs.speed(for: m)))× measured=\(vs.isMeasured(m))")
        }
        vs.setEnabled(false)
        doc.setVoiceEngine(.apple, undoManager: undo)
        SpeechRenderer.shared.clearCache()
    }
}

/// A stand-in for VoiceStudio's server on 127.0.0.1:3900.
nonisolated final class FakeVoiceStudio: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requests: [String] = []
    nonisolated(unsafe) static var hosts: Set<String> = []
    nonisolated(unsafe) static var speech: [[String: Any]] = []
    nonisolated(unsafe) static var installs: [String] = []
    nonisolated(unsafe) static var installed: Set<String> = []
    nonisolated(unsafe) static var active: (String, String?) = ("omnivoice", "k2-fsa/OmniVoice")
    nonisolated(unsafe) static var refuseSelect = false
    nonisolated(unsafe) static var down = false
    /// The model folder it reports.
    nonisolated(unsafe) static var folder: String?

    static func reset() {
        requests = []; hosts = []; speech = []; installs = []; installed = []
        active = ("omnivoice", "k2-fsa/OmniVoice"); refuseSelect = false; down = false; folder = nil
    }

    override class func canInit(with request: URLRequest) -> Bool { request.url?.port == 3900 }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    private func bodyJSON() -> [String: Any] {
        var data = request.httpBody ?? Data()
        if data.isEmpty, let stream = request.httpBodyStream {
            stream.open()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buf, maxLength: buf.count); if n <= 0 { break }; data.append(buf, count: n) }
            stream.close()
        }
        return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }

    private func reply(_ status: Int, _ body: Data) {
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    private func json(_ object: Any) { reply(200, (try? JSONSerialization.data(withJSONObject: object)) ?? Data()) }

    override func startLoading() {
        let path = request.url?.path ?? ""
        Self.requests.append((request.httpMethod ?? "GET") + " " + path)
        Self.hosts.insert(request.url?.host ?? "")
        if Self.down {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        switch path {
        case "/health": json(["status": "ok", "version": "9.9.9"])
        case "/models":
            let models: [[String: Any]] = [
                ["repo_id": "k2-fsa/OmniVoice", "installed": true, "incomplete": false,
                 "license_info": ["license": "CC-BY-NC", "license_category": "noncommercial", "commercial_inference": "restricted"]],
            ] + VoiceStudioTTS.allowed.map {
                ["repo_id": $0.repo, "installed": Self.installed.contains($0.repo), "incomplete": false,
                 "license_info": ["license": "apache-2.0", "license_category": "permissive", "commercial_inference": "unknown"]]
            }
            json(["models": models, "hf_cache_dir": Self.folder ?? "/tmp/hub"])
        case "/models/install":
            let repo = bodyJSON()["repo_id"] as? String ?? ""
            Self.installs.append(repo)
            Self.installed.insert(repo)
            json(["status": "install_started"])
        case "/models/install/status": json(["jobs": []])
        case "/engines/tts":
            json(["active": Self.active.0, "active_model": Self.active.1 as Any,
                  "backends": [["id": "mlx-audio", "available": true], ["id": "voxcpm2", "available": true]]])
        case "/engines/select":
            let b = bodyJSON()
            if !Self.refuseSelect { Self.active = (b["backend_id"] as? String ?? "", b["model_id"] as? String) }
            json(["active": Self.active.0])
        case "/v1/audio/speech":
            Self.speech.append(bodyJSON())
            // 3 s of a quiet tone, raw 16-bit PCM at 24 kHz.
            var pcm = Data()
            for i in 0..<(24_000 * 3) {
                var s = Int16(sin(Double(i) * 0.05) * 3000).littleEndian
                withUnsafeBytes(of: &s) { pcm.append(contentsOf: $0) }
            }
            reply(200, pcm)
        default: reply(404, Data(#"{"detail":"Not Found"}"#.utf8))
        }
    }

    override func stopLoading() {}
}
