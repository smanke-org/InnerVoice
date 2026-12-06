import InnerVoiceKit

/// Why Tag Speakers should run again after a book leaves Narrator + Two Voices.
enum TagAgainText {
    static func message(style: CastingStyle?, purpose: ProjectPurpose?, lines: Int) -> String {
        let from = CastingStyle.shared.title(for: purpose)
        let to = style?.title(for: purpose) ?? "every character in their own voice"
        let count = lines == 1 ? "1 line" : "\(lines.formatted()) lines"
        return """
        While this book used \(from), only whether a man or a woman says each line decided its voice, so Tag Speakers asked the AI mainly for that. Where it was sure of the gender but not of which man or woman spoke, it didn't send the line to Review.

        \(to) gives characters their own voices, so who exactly speaks matters now. Tagging again asks the AI about the \(count) it tagged, this time for each character. Lines you confirmed and clear ones like “said Tom” stay as they are. One Undo puts the old tags back.
        """
    }
}
