import AppKit
import AVFoundation
import InnerVoiceKit
import Speech

/// Follow My Voice: listens with on-device speech recognition (never Apple's servers:
/// `requiresOnDeviceRecognition`) and moves the Teleprompter as the narrator reads, through
/// the Kit's `VoiceFollower`. Nothing is recorded or kept; the microphone is on only while
/// the Teleprompter is open with Follow My Voice on.
///
/// The recognizer ends a task after about a minute, and after a long silence, so tasks are
/// restarted: at a pause once one is 40 s old, at 55 s regardless, and whenever one ends.
/// Test runs never touch the microphone: `start` only builds the follower, and `hear` feeds it.
@Observable
final class VoiceFollow {
    enum Status: Equatable {
        case off, starting, listening, lost
        case problem(String, privacy: String?)
    }

    private(set) var status: Status = .off
    /// Where the narrator is; changes redraw the highlight.
    private(set) var follower: VoiceFollower?
    /// Called when following moves to another paragraph (an index in the Teleprompter's list).
    @ObservationIgnored var onParagraph: ((Int) -> Void)?

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private let box = RequestBox()
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var generation = 0
    /// Each start; a stop (or a newer start) makes an older one give up at its next await.
    @ObservationIgnored private var startID = 0
    @ObservationIgnored private var taskStarted = Date()
    @ObservationIgnored private var lastHeard = Date()
    @ObservationIgnored private var lastTranscript = ""
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var failures: [Date] = []
    @ObservationIgnored private var names: [String] = []
    @ObservationIgnored private var paragraphTexts: [String] = []

    var isOn: Bool { status != .off }

    /// The Teleprompter's follower in a test run, for snapshots to feed.
    static weak var testCurrent: VoiceFollow?

    // MARK: Start and stop

    func start(paragraphs: [String], at index: Int, names: [String]) async {
        guard status == .off else { return }
        startID += 1
        let id = startID
        status = .starting
        self.names = Array(names.prefix(60))
        paragraphTexts = paragraphs
        // A whole novel takes a moment to cut into words: off the main thread.
        let built = await Task.detached(priority: .userInitiated) { VoiceFollower(paragraphs: paragraphs, startParagraph: index) }.value
        guard id == startID, status == .starting else { return }
        follower = built
        if SystemHooks.isTestRun { status = .listening; Self.testCurrent = self; return }
        let problem = await Self.permissionProblem()
        guard id == startID, status == .starting else { return }
        if let problem { status = problem; return }
        let locale = Locale.current.language.languageCode == .english ? Locale.current : Locale(identifier: "en-US")
        guard let recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.supportsOnDeviceRecognition else {
            status = .problem("This Mac can't recognize speech on its own yet. In System Settings › Keyboard, turn on Dictation for English, wait for it to download, then try again.", privacy: nil)
            return
        }
        guard recognizer.isAvailable else {
            status = .problem("Speech recognition isn't available right now. Try again in a moment.", privacy: nil)
            return
        }
        self.recognizer = recognizer
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            status = .problem("InnerVoice can't find a microphone. Connect one, or choose it in System Settings › Sound › Input.", privacy: nil)
            return
        }
        Self.installTap(on: input, format: format, box: box)
        do {
            engine.prepare()
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            status = .problem("InnerVoice couldn't start listening: \(error.localizedDescription)", privacy: nil)
            return
        }
        self.engine = engine
        status = .listening
        beginTask()
        watch()
    }

    func stop() {
        startID += 1
        watchdog?.cancel()
        watchdog = nil
        generation += 1
        box.swap(nil)?.endAudio()
        task?.cancel()
        task = nil
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        engine = nil
        recognizer = nil
        follower = nil
        status = .off
    }

    /// A manual move (the advance key, a click): follow on from the start of that paragraph.
    func jump(to index: Int) {
        guard follower != nil else { return }
        follower?.jump(toParagraph: index)
        if status == .lost { status = .listening }
    }

    // MARK: Hearing

    /// The current task's transcript so far (from the recognizer, or the self-test).
    func hear(_ transcript: String) {
        guard var f = follower else { return }
        let before = f.paragraph
        if transcript != lastTranscript { lastHeard = Date() }
        lastTranscript = transcript
        guard f.hear(transcript) else { return }
        follower = f
        if case .problem = status { return }
        status = f.state == .lost ? .lost : .listening
        if f.paragraph != before { onParagraph?(f.paragraph) }
    }

    /// The self-test's stand-in for a recognizer restart.
    func newTask() {
        follower?.newTask()
        lastTranscript = ""
    }

    private func beginTask() {
        guard let recognizer, engine != nil else { return }
        generation += 1
        let gen = generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = false
        request.contextualStrings = contextualStrings()
        box.swap(request)?.endAudio()
        follower?.newTask()
        lastTranscript = ""
        taskStarted = Date()
        lastHeard = Date()
        task?.cancel()
        task = Self.recognize(recognizer, request) { [weak self] text, final, error in
            self?.result(gen: gen, text: text, final: final, error: error)
        }
    }

    private func result(gen: Int, text: String?, final: Bool, error: Error?) {
        // A task this one replaced still reports its last words: they no longer count.
        guard gen == generation, engine != nil else { return }
        if let text { hear(text) }
        if final || error != nil {
            if let error, !Self.isQuietEnd(error) {
                failures = failures.filter { $0.timeIntervalSinceNow > -20 } + [Date()]
                if failures.count >= 4 {
                    let message = error.localizedDescription
                    stop()
                    status = .problem("Follow My Voice stopped: \(message)", privacy: nil)
                    return
                }
            }
            beginTask()
        }
    }

    /// Restarts a task before the recognizer's limit, at a pause when it can.
    private func watch() {
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, self.engine != nil else { return }
                let age = Date().timeIntervalSince(self.taskStarted)
                let quiet = Date().timeIntervalSince(self.lastHeard)
                if age > 55 || (age > 40 && quiet > 0.8) { self.beginTask() }
            }
        }
    }

    /// Names and capitalized words near the place, so the recognizer expects them.
    private func contextualStrings() -> [String] {
        var words = names
        if let f = follower {
            let p = f.paragraph
            for text in paragraphTexts[min(p, paragraphTexts.count)..<min(p + 3, paragraphTexts.count)] {
                for w in text.split(whereSeparator: { !$0.isLetter && $0 != "'" && $0 != "’" }) where w.first?.isUppercase == true && w.count > 3 {
                    words.append(String(w))
                }
            }
        }
        var seen = Set<String>()
        return words.filter { seen.insert($0).inserted }.prefix(100).map { $0 }
    }

    // MARK: Permissions

    /// The text to show when the microphone or speech recognition isn't allowed (asking first,
    /// the first time).
    private static func permissionProblem() async -> Status? {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: break
        case .notDetermined:
            let ok = await withCheckedContinuation { c in requestSpeech { c.resume(returning: $0) } }
            if !ok { return speechDenied }
        default: return speechDenied
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return nil
        case .notDetermined:
            let ok = await AVCaptureDevice.requestAccess(for: .audio)
            return ok ? nil : micDenied
        default: return micDenied
        }
    }

    static let speechDenied = Status.problem(
        "Follow My Voice needs Speech Recognition. Turn on InnerVoice in System Settings › Privacy & Security › Speech Recognition. What you say is recognized on this Mac and never sent anywhere.",
        privacy: "Privacy_SpeechRecognition")
    static let micDenied = Status.problem(
        "Follow My Voice needs the microphone. Turn on InnerVoice in System Settings › Privacy & Security › Microphone. Nothing is recorded or kept.",
        privacy: "Privacy_Microphone")

    static func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(url) }
    }

    // MARK: Off the main thread

    /// "No speech detected" and a cancelled task are ordinary ends, not failures.
    nonisolated private static func isQuietEnd(_ error: Error) -> Bool {
        let e = error as NSError
        return (e.domain == "kAFAssistantErrorDomain" && [203, 216, 301, 1110].contains(e.code)) || e.code == NSUserCancelledError
    }

    nonisolated private static func requestSpeech(_ done: @escaping @Sendable (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { done($0 == .authorized) }
    }

    /// The tap runs on the audio thread: it only hands buffers to whichever request is current.
    nonisolated private static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, box: RequestBox) {
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in box.append(buffer) }
    }

    /// Results arrive on the recognizer's queue; only plain values cross to the main thread.
    nonisolated private static func recognize(_ recognizer: SFSpeechRecognizer, _ request: SFSpeechAudioBufferRecognitionRequest,
                                              _ handle: @escaping @MainActor (String?, Bool, Error?) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal ?? false
            let sendable = error.map { $0 as NSError }
            Task { @MainActor in handle(text, final, sendable) }
        }
    }
}

/// The request the microphone's buffers go to, swapped when a task restarts.
nonisolated final class RequestBox: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    nonisolated func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        request?.append(buffer)
    }

    /// Puts `new` in place and returns the old one.
    nonisolated func swap(_ new: SFSpeechAudioBufferRecognitionRequest?) -> SFSpeechAudioBufferRecognitionRequest? {
        lock.lock(); defer { lock.unlock() }
        let old = request
        request = new
        return old
    }
}
