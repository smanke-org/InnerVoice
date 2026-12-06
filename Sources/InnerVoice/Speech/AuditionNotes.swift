import Foundation
import InnerVoiceKit
import Observation

/// Audition Notes: the narrator's own notes on a voice (any engine), written while
/// auditioning on the Voices page and shown beside the voice every time it's listed. They
/// belong to the narrator, not a book: kept in the app's preferences as JSON and synced to
/// their other Macs with the other settings (settings sync). Test runs keep them in memory.
@Observable
@MainActor
final class AuditionNotes {
    static let shared = AuditionNotes()
    static let key = "voices.auditionNotes"

    /// "<engine>|<voiceID>" → note. Voice IDs alone can repeat across engines.
    private(set) var notes: [String: String]

    private init() {
        notes = SystemHooks.isTestRun ? [:] : Self.load()
    }

    static func id(engine: VoiceEngine, voiceID: String) -> String { "\(engine.rawValue)|\(voiceID)" }

    func note(engine: VoiceEngine, voiceID: String) -> String {
        notes[Self.id(engine: engine, voiceID: voiceID)] ?? ""
    }

    /// Empty (or only spaces) removes the note.
    func set(_ text: String, engine: VoiceEngine, voiceID: String) {
        let k = Self.id(engine: engine, voiceID: voiceID)
        var n = notes
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { n[k] = nil } else { n[k] = text }
        guard n != notes else { return }
        notes = n
        Self.write(n)
    }

    private static func load() -> [String: String] {
        guard let s = UserDefaults.standard.string(forKey: key),
              let n = try? JSONDecoder().decode([String: String].self, from: Data(s.utf8)) else { return [:] }
        return n
    }

    private static func write(_ notes: [String: String]) {
        guard !SystemHooks.isTestRun, let d = try? JSONEncoder().encode(notes) else { return }
        UserDefaults.standard.set(String(decoding: d, as: UTF8.self), forKey: key)
    }

    /// Notes follow the narrator's other Macs (none is the default when there's nothing to adopt).
    static func registerSync() { SettingsSync.register([key: ""]) }

    /// Another Mac's notes arrived through settings sync.
    func reload() {
        guard !SystemHooks.isTestRun else { return }
        let n = Self.load()
        if n != notes { notes = n }
    }
}
