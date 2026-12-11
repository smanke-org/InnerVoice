import AppKit
import InnerVoiceKit
import SwiftUI

/// The Teleprompter's settings, per Mac (a pedal belongs to this Mac), in `ReadingStyle.store`
/// so test runs never change the narrator's own. `record.` names are from when the
/// Teleprompter recorded; kept so earlier choices stay.
enum TeleprompterPrefs {
    static let nextKey = "record.nextKey"
    static let backKey = "teleprompter.backKey"
    static let customNext = "teleprompter.customNextKey"
    static let customBack = "teleprompter.customBackKey"
    static let followVoice = "teleprompter.followVoice"
    static let fontSize = "record.fontSize"

    static var store: UserDefaults { ReadingStyle.store }

    static var next: String { store.string(forKey: nextKey) ?? TeleprompterKeys.defaultNext }
    static var back: String { store.string(forKey: backKey) ?? TeleprompterKeys.defaultBack }
    static var recordedNext: TeleprompterKey? { store.string(forKey: customNext).flatMap(TeleprompterKey.init(stored:)) }
    static var recordedBack: TeleprompterKey? { store.string(forKey: customBack).flatMap(TeleprompterKey.init(stored:)) }

    static func action(for event: NSEvent) -> TeleprompterKeys.Action? {
        TeleprompterKeys.action(keyCode: event.keyCode, modifiers: event.modifierFlags.rawValue, next: next, back: back,
                                customNext: recordedNext, customBack: recordedBack)
    }

    static var nextName: String { TeleprompterKeys.name(next: next, custom: recordedNext) }
    static var backName: String? { TeleprompterKeys.name(back: back, custom: recordedBack) }
}

/// Catches the Teleprompter's keys before anything else in its window sees them, so the
/// chosen key moves the text and never types, presses a focused button or scrolls. Keys go on
/// as usual while a text field is being edited or a sheet is up. A held key (auto-repeat)
/// moves only once.
struct TeleprompterKeyCatcher: NSViewRepresentable {
    var onAction: (TeleprompterKeys.Action) -> Void

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.onAction = onAction
        return view
    }

    func updateNSView(_ view: CatcherView, context: Context) { view.onAction = onAction }

    final class CatcherView: NSView {
        var onAction: ((TeleprompterKeys.Action) -> Void)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        /// The self-test's window can't always be key.
        var requiresKeyWindow = true

        /// nil when the key was the Teleprompter's (it goes no further).
        func handle(_ event: NSEvent) -> NSEvent? {
            guard let window, event.window === window, window.isKeyWindow || !requiresKeyWindow,
                  window.attachedSheet == nil, !Self.editingText(in: window),
                  let action = TeleprompterPrefs.action(for: event) else { return event }
            if !event.isARepeat { onAction?(action) }
            return nil
        }

        override func removeFromSuperview() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            super.removeFromSuperview()
        }

        static func editingText(in window: NSWindow) -> Bool {
            (window.firstResponder as? NSTextView)?.isEditable == true
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

/// Settings › Teleprompter › Keys: Next and Back, each a list of common keys plus Record Key…
struct TeleprompterKeySettings: View {
    @AppStorage(TeleprompterPrefs.nextKey, store: ReadingStyle.store) private var nextKey = TeleprompterKeys.defaultNext
    @AppStorage(TeleprompterPrefs.backKey, store: ReadingStyle.store) private var backKey = TeleprompterKeys.defaultBack
    @AppStorage(TeleprompterPrefs.customNext, store: ReadingStyle.store) private var customNext = ""
    @AppStorage(TeleprompterPrefs.customBack, store: ReadingStyle.store) private var customBack = ""
    @State private var recording: Bool?   // true: Next, false: Back

    var body: some View {
        Section {
            keyPicker("Next paragraph", selection: $nextKey, choices: TeleprompterKeys.nextChoices, recorded: TeleprompterKey(stored: customNext), next: true)
            keyPicker("Previous paragraph", selection: $backKey, choices: TeleprompterKeys.backChoices, recorded: TeleprompterKey(stored: customBack), next: false)
        } header: {
            Text("Keys")
        } footer: {
            Text("Pick a quiet key, or choose Record Key… and press the key your foot pedal or presenter clicker sends. The Teleprompter keeps these keys to itself: they never type or press buttons while it's open. Right Arrow also moves on, unless it's your Previous key.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .sheet(isPresented: Binding(get: { recording != nil }, set: { if !$0 { recording = nil } })) {
            if let next = recording {
                KeyRecorder(next: next,
                            otherChoice: next ? backKey : nextKey,
                            otherCustom: TeleprompterKey(stored: next ? customBack : customNext)) { key in
                    if let key {
                        if next { customNext = key.stored; nextKey = "custom" } else { customBack = key.stored; backKey = "custom" }
                    }
                    recording = nil
                }
            }
        }
    }

    private func keyPicker(_ title: String, selection: Binding<String>, choices: [(tag: String, name: String)], recorded: TeleprompterKey?, next: Bool) -> some View {
        Picker(title, selection: Binding(get: { selection.wrappedValue }, set: { value in
            if value == "record" { recording = next } else { selection.wrappedValue = value }
        })) {
            ForEach(choices, id: \.tag) { Text($0.name).tag($0.tag) }
            if let recorded { Text(recorded.name).tag("custom") }
            Divider()
            Text("Record Key…").tag("record")
        }
    }
}

/// "Press the key": the next key down becomes the Teleprompter's key. Esc cancels.
struct KeyRecorder: View {
    let next: Bool
    let otherChoice: String
    let otherCustom: TeleprompterKey?
    let done: (TeleprompterKey?) -> Void
    @State private var problem: String?
    @State private var monitor: Any?

    var body: some View {
        VStack(spacing: Space.lg) {
            Image(systemName: "keyboard").font(.system(size: 34)).foregroundStyle(.secondary)
            Text(next ? "Press the Key for Next Paragraph" : "Press the Key for Previous Paragraph").font(.headline)
            Text("Press a key, or your foot pedal or clicker. Esc cancels.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let problem {
                Text(problem).font(.callout).foregroundStyle(Color(nsColor: .attention)).multilineTextAlignment(.center)
            }
            Button("Cancel", role: .cancel) { finish(nil) }
        }
        .padding(Space.section)
        .frame(width: 360)
        .onAppear {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == TeleprompterKeys.escape { finish(nil); return nil }
                let mods = event.modifierFlags.rawValue & TeleprompterKeys.modifierMask
                if let why = TeleprompterKeys.refusal(keyCode: event.keyCode, modifiers: mods, otherChoice: otherChoice,
                                                      otherCustom: otherCustom, recordingNext: next) {
                    problem = why
                    return nil
                }
                let name = TeleprompterKeys.keyName(keyCode: event.keyCode, modifiers: mods, characters: event.charactersIgnoringModifiers)
                finish(TeleprompterKey(keyCode: event.keyCode, modifiers: mods, name: name))
                return nil
            }
        }
        .onDisappear { stop() }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func finish(_ key: TeleprompterKey?) {
        stop()
        done(key)
    }
}
