namespace InnerVoice.Core;

/// Follow My Voice on Windows: the phrases the recognizer is steered to, taken from the text
/// around the narrator's place. SAPI's dictation alone mishears a lot; a grammar of short
/// overlapping phrases from the page (every run of `Length` words starting near the cursor,
/// in any order and repeated, so an utterance can start mid-sentence) makes it hear the script.
/// Dictation stays loaded at a lower weight so ad-libs don't get forced into script words.
/// The grammar is rebuilt as the place moves (`NeedsRebuild`).
public static class ScriptPhrases
{
    public const int Behind = 20, Ahead = 200, Length = 3, RebuildAfter = 60;

    /// The words as they're said: the text itself ("don't", "Hale"), except numbers, which are
    /// spelled out as the follower has them ("1984" → "nineteen eighty four").
    public static List<string> Spoken(VoiceFollower f, IReadOnlyList<string> paragraphs, int from, int to)
    {
        var said = new List<string>();
        for (int i = Math.Max(0, from); i < Math.Min(to, f.Words.Count); i++)
        {
            var w = f.Words[i];
            var raw = paragraphs[w.Paragraph][w.Start..w.End];
            bool number = raw.Length > 0 && char.IsAsciiDigit(raw[0]);
            // A spelled-out number is several words sharing one range: each is said as spelled.
            said.Add(number ? w.Text : raw);
        }
        return said;
    }

    /// The phrases for a grammar around the cursor (distinct, in book order).
    public static List<string> Build(VoiceFollower f, IReadOnlyList<string> paragraphs)
    {
        var words = Spoken(f, paragraphs, f.Cursor - Behind, f.Cursor + Ahead);
        var phrases = new List<string>();
        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        for (int i = 0; i < words.Count; i++)
        {
            var phrase = string.Join(' ', words.Skip(i).Take(Length));
            if (seen.Add(phrase)) phrases.Add(phrase);
        }
        return phrases;
    }

    /// True when the cursor has moved far enough from where the grammar was built.
    public static bool NeedsRebuild(int builtAt, int cursor) => Math.Abs(cursor - builtAt) >= RebuildAfter;
}
