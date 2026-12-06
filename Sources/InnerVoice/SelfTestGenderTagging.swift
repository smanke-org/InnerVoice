import Foundation
import InnerVoiceKit

extension SelfTest {
    /// Narrator + Two Voices tags for gender; leaving it says why to tag again.
    @MainActor
    static func genderTagging() {
        let text = TagAgainText.message(style: .fullCast, purpose: .aiVoices, lines: 42)
        check("the Tag Speakers Again question explains the switch",
              text.contains("Narrator + Two Voices") && text.contains("Full Cast") && text.contains("42 lines")
              && text.contains("man or a woman") && text.contains("Undo"), text)
        var s = ProjectSettings()
        s.castingStyle = .shared
        check("Narrator + Two Voices tags for gender", s.tagsForGender && !s.tagsForCharacters)
        s.castingStyle = .fullCast
        check("Full Cast tags for each character", s.tagsForCharacters && !s.tagsForGender)
    }
}
