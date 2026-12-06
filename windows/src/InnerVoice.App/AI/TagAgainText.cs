using System.Globalization;
using InnerVoice.Core;

namespace InnerVoice.App.AI;

/// Why Tag Speakers should run again after a book leaves Narrator + Two Voices (the Mac's
/// TagAgainText).
public static class TagAgainText
{
    /// Ask after the casting style changes from Narrator + Two Voices to a style where who
    /// speaks decides the voice, when Tag Speakers ran for gender and the AI tagged a line.
    /// (The window never asks in test runs.)
    public static bool ShouldAsk(CastingStyle? old, ProjectSettings now, int aiTaggedLines) =>
        old == CastingStyle.Shared && now.TagsForCharacters && now.TaggedForGender == true && aiTaggedLines > 0;

    /// Lines the AI tagged (not the narrator's, not a clear "said Tom").
    public static int AiTaggedLines(Project p) => p.Lines.Count(l => l.Source == AssignmentSource.Ai);

    public static string Message(CastingStyle? style, ProjectPurpose? purpose, int lines)
    {
        var from = CastingStyle.Shared.Title(purpose);
        var to = style?.Title(purpose) ?? "every character in their own voice";
        var count = lines == 1 ? "1 line" : $"{lines.ToString("N0", CultureInfo.GetCultureInfo("en-US"))} lines";
        return $"While this book used {from}, only whether a man or a woman says each line decided its voice, so Tag Speakers asked the AI mainly for that. Where it was sure of the gender but not of which man or woman spoke, it didn't send the line to Review.\n\n" +
               $"{to} gives characters their own voices, so who exactly speaks matters now. Tagging again asks the AI about the {count} it tagged, this time for each character. Lines you confirmed and clear ones like “said Tom” stay as they are. One Undo puts the old tags back.";
    }
}
