import AppKit
import InnerVoiceKit

extension SelfTest {
    /// The Teleprompter's keys (the narrator's choice, caught before anything types) and Follow
    /// My Voice fed with a made-up transcript of the sample book (no microphone in test runs).
    @MainActor
    static func teleprompter(_ doc: InnerVoiceDocument) async {
        let store = TeleprompterPrefs.store
        func key(_ code: UInt16, _ chars: String = "", mods: NSEvent.ModifierFlags = [], window: NSWindow? = nil, repeats: Bool = false) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                             context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: repeats, keyCode: code)!
        }
        check("the Teleprompter moves on with Space and back with ← by default",
              TeleprompterPrefs.action(for: key(TeleprompterKeys.space, " ")) == .next && TeleprompterPrefs.action(for: key(TeleprompterKeys.left)) == .back)
        store.set("return", forKey: TeleprompterPrefs.nextKey)
        store.set("none", forKey: TeleprompterPrefs.backKey)
        check("with Return chosen, Return moves on and Space does nothing",
              TeleprompterPrefs.action(for: key(TeleprompterKeys.returnKey, "\r")) == .next && TeleprompterPrefs.action(for: key(TeleprompterKeys.space, " ")) == nil)
        check("with no Previous key, ← does nothing", TeleprompterPrefs.action(for: key(TeleprompterKeys.left)) == nil)
        let f13 = TeleprompterKey(keyCode: 105, name: "F13")
        store.set(f13.stored, forKey: TeleprompterPrefs.customNext)
        store.set("custom", forKey: TeleprompterPrefs.nextKey)
        check("a recorded pedal key (F13) moves on", TeleprompterPrefs.action(for: key(105)) == .next && TeleprompterPrefs.nextName == "F13")

        // The catcher: swallows the key in its own window, lets it through while editing text.
        let window = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let catcher = TeleprompterKeyCatcher.CatcherView(frame: window.contentView!.bounds)
        catcher.requiresKeyWindow = false
        var moved: [TeleprompterKeys.Action] = []
        catcher.onAction = { moved.append($0) }
        let field = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 20))
        window.contentView!.addSubview(catcher)
        window.contentView!.addSubview(field)
        window.orderFront(nil)
        window.makeFirstResponder(nil)
        let swallowed = catcher.handle(key(105, window: window)) == nil
        let held = catcher.handle(key(105, window: window, repeats: true)) == nil
        let other = catcher.handle(key(0, "a", window: window)) != nil
        check("the chosen key is caught and never typed; a held key moves once; other keys go on",
              swallowed && held && other && moved == [.next], "\(swallowed) \(held) \(other) \(moved)")
        window.makeFirstResponder(field)
        check("while a text field is being edited, the key types as usual", catcher.handle(key(105, window: window)) != nil)
        window.close()
        for k in [TeleprompterPrefs.nextKey, TeleprompterPrefs.backKey, TeleprompterPrefs.customNext] { store.removeObject(forKey: k) }

        // Follow My Voice on the sample book.
        let paragraphs = doc.project.chapters.flatMap { $0.paragraphs.filter { $0.style == .body || $0.style == .blockQuote } }.map(\.text)
        guard paragraphs.count > 5 else { check("the sample book has paragraphs to follow", false); return }
        let follow = VoiceFollow()
        var reached: [Int] = []
        follow.onParagraph = { reached.append($0) }
        await follow.start(paragraphs: paragraphs, at: 0, names: doc.project.characters.map(\.name))
        check("Follow My Voice starts without the microphone in test runs", follow.status == .listening && follow.follower != nil)
        // Read the first paragraph aloud, skipping a word and with one word misheard, a word at a time.
        var words = paragraphs[0].split(separator: " ").map(String.init)
        if words.count > 8 { words.remove(at: 3); words[5] = words[5] + "s" }
        var said: [String] = []
        for w in words { said.append(w); follow.hear(said.joined(separator: " ")) }
        check("reading the first paragraph aloud moves to the second", reached == [1], "\(reached), \(follow.follower?.cursor ?? -1)")
        follow.newTask()
        said = []
        for w in "so anyway where was I let me just get a glass of water before we go again".split(separator: " ") {
            said.append(String(w)); follow.hear(said.joined(separator: " "))
        }
        check("talking off the page shows Lost My Place", follow.status == .lost)
        follow.newTask()
        said = []
        for w in paragraphs[3].split(separator: " ").prefix(8) { said.append(String(w)); follow.hear(said.joined(separator: " ")) }
        check("reading on from a later paragraph finds the place again", follow.status == .listening && reached.contains(3) && reached.last! >= 3, "\(reached)")
        follow.jump(to: 5)
        check("Next by hand moves Follow My Voice along too", follow.follower?.paragraph == 5)
        follow.stop()
        check("stopping turns it off", follow.status == .off && follow.follower == nil)
    }
}
