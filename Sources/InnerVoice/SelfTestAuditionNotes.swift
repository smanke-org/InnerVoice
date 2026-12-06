import Foundation
import InnerVoiceKit

extension SelfTest {
    /// Audition Notes: per voice and engine, empty removes, never saved by a test run.
    @MainActor
    static func auditionNotes() {
        let notes = AuditionNotes.shared
        let saved = UserDefaults.standard.string(forKey: AuditionNotes.key)
        notes.set("Warm, a little slow. Good for older men.", engine: .pocket, voiceID: "stock:leo")
        check("Audition Notes keep a note per voice", notes.note(engine: .pocket, voiceID: "stock:leo") == "Warm, a little slow. Good for older men.")
        check("Audition Notes tell engines apart", notes.note(engine: .chatterbox, voiceID: "stock:leo").isEmpty)
        notes.set("  \n", engine: .pocket, voiceID: "stock:leo")
        check("an empty Audition Note is removed", notes.notes[AuditionNotes.id(engine: .pocket, voiceID: "stock:leo")] == nil)
        check("test runs never save Audition Notes", UserDefaults.standard.string(forKey: AuditionNotes.key) == saved)
        check("Audition Notes sync with the other settings", SettingsSync.keys.contains(AuditionNotes.key))
    }
}
