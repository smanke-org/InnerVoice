// Ported from Sources/InnerVoiceKit/UnfamiliarWords.swift: Unfamiliar Words (the dictionary
// pass, the AI's guess at origin and Say It As, the manuscript's marks) and Text Edits
// (Allow Editing's paragraph corrections, kept so they can be put back).

using System.Globalization;
using System.Text;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;
using InnerVoice.Core.AI;

namespace InnerVoice.Core;

/// How Unfamiliar Words finds words a narrator may not know how to say. JSON: "off",
/// "dictionary", "ai" (the Mac's raw values).
public enum UnfamiliarWordsMode
{
    /// Not tagged in the manuscript; Find Terms still works as before.
    Off,
    /// Words the book language's dictionary doesn't know.
    Dictionary,
    /// The dictionary's words, then the AI keeps the ones a listener wouldn't know, says
    /// where each comes from and suggests a Say It As.
    Ai,
}

public static class UnfamiliarWordsModes
{
    public static readonly UnfamiliarWordsMode[] All = [UnfamiliarWordsMode.Off, UnfamiliarWordsMode.Dictionary, UnfamiliarWordsMode.Ai];

    public static string Raw(this UnfamiliarWordsMode m) => m switch
    {
        UnfamiliarWordsMode.Off => "off",
        UnfamiliarWordsMode.Dictionary => "dictionary",
        _ => "ai",
    };

    public static UnfamiliarWordsMode? Parse(string? raw) => (raw ?? "").Trim().ToLowerInvariant() switch
    {
        "off" => UnfamiliarWordsMode.Off,
        "dictionary" => UnfamiliarWordsMode.Dictionary,
        "ai" => UnfamiliarWordsMode.Ai,
        _ => null,
    };

    public static string Title(this UnfamiliarWordsMode m) => m switch
    {
        UnfamiliarWordsMode.Off => "Off",
        UnfamiliarWordsMode.Dictionary => "Dictionary",
        _ => "AI Guess",
    };

    public static string Detail(this UnfamiliarWordsMode m) => m switch
    {
        UnfamiliarWordsMode.Off => "Unfamiliar words aren’t marked in the manuscript.",
        UnfamiliarWordsMode.Dictionary => "Marks words the dictionary for the book’s language doesn’t know. Fast, and nothing leaves this PC.",
        _ => "Starts from the dictionary, then the AI model keeps the words a listener wouldn’t know, says which language each comes from and suggests how to say it.",
    };
}

/// Book languages offered in the picker: locale ID and name.
public static class BookLanguages
{
    public static readonly IReadOnlyList<(string Id, string Name)> All =
    [
        ("en_US", "English (United States)"), ("en_GB", "English (United Kingdom)"),
        ("en_AU", "English (Australia)"), ("en_CA", "English (Canada)"), ("en_IN", "English (India)"),
        ("en_ZA", "English (South Africa)"), ("en_NG", "English (Nigeria)"), ("en_KE", "English (Kenya)"),
        ("fr_FR", "French (France)"), ("fr_CA", "French (Canada)"), ("de_DE", "German"),
        ("es_ES", "Spanish (Spain)"), ("es_MX", "Spanish (Mexico)"), ("it_IT", "Italian"),
        ("pt_BR", "Portuguese (Brazil)"), ("pt_PT", "Portuguese (Portugal)"), ("nl_NL", "Dutch"),
    ];

    public static string Name(string id) => All.FirstOrDefault(l => l.Id == id).Name ?? id;

    /// The spell checker's language for a locale ID: "en_US" → "en-US" on Windows.
    public static string SpellLanguage(string id) => id.Replace('_', '-');
    public static string BaseLanguage(string id) => id.Length >= 2 ? id[..2] : id;
}

/// Finds unfamiliar words (through `PronunciationFinder`, so they land in the pronunciation
/// guide), asks the AI about them and says which entries to mark in the manuscript.
public static class UnfamiliarWords
{
    /// Adds every word the dictionary doesn't know (lowercase ones even when they appear only
    /// once: a foreign word often does) to the pronunciation guide.
    public static void Refresh(Project project, Func<string, bool> isKnownWord) =>
        PronunciationFinder.Refresh(project, isKnownWord, minLowercaseCount: 1);

    /// Entries to mark in the manuscript: found automatically, not dismissed, and no Say It As yet.
    public static List<Pronunciation> Marked(Project project)
    {
        if (project.Settings.UnfamiliarMode == UnfamiliarWordsMode.Off) return [];
        return project.Pronunciations.Where(p => !p.Dismissed && !p.AddedByUser && p.SayItAs.Trim(' ', '\t').Length == 0).ToList();
    }

    /// Ranges of marked words in a paragraph's text (whole words, any case, with "’s").
    public static List<TextSpan> Ranges(IEnumerable<string> terms, string text)
    {
        var list = terms.Where(t => t.Length > 0).OrderByDescending(t => t.Length).ToList();
        if (list.Count == 0) return [];
        var pattern = @"(?<![\p{L}])(?:" + string.Join("|", list.Select(Regex.Escape)) + @")(?![\p{L}])";
        var re = new Regex(pattern, RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
        return re.Matches(text).Select(m => new TextSpan(m.Index, m.Length)).ToList();
    }

    /// A ready matcher for many paragraphs (the manuscript's underline), or null when there are
    /// no terms.
    public static Regex? Matcher(IEnumerable<string> terms)
    {
        var list = terms.Where(t => t.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase).OrderByDescending(t => t.Length).ToList();
        if (list.Count == 0) return null;
        return new Regex(@"(?<![\p{L}])(?:" + string.Join("|", list.Select(Regex.Escape)) + @")(?![\p{L}])",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);
    }
}

/// The AI's pass over unfamiliar words: which a listener in the book's language wouldn't
/// know, where each comes from, and a Say It As.
public static class UnfamiliarPrompt
{
    public static string System(string language) =>
        $"You help an audiobook narrator prepare a book written in {BookLanguages.Name(language)}. " +
        "For each word, decide whether an ordinary listener of that language would know how to " +
        "say it. Names, places and words from other languages (for example Swahili, Zulu, " +
        "Yoruba, Afrikaans, Amharic, Arabic) are usually unfamiliar; everyday words, common " +
        "names and plain spelling variants are familiar. For unfamiliar words give the language " +
        "or origin in a few words and a respelling with hyphens between syllables and the " +
        "stressed syllable in capitals, like \"oo-BOON-too\". Answer with JSON only.";

    public sealed record Chunk(Dictionary<string, Guid> Labels, List<ChatMessage> Messages);

    sealed class Reply
    {
        [JsonPropertyName("id")] public string Id { get; set; } = "";
        [JsonPropertyName("unfamiliar")] public bool Unfamiliar { get; set; }
        [JsonPropertyName("origin")] public string? Origin { get; set; }
        [JsonPropertyName("sayItAs")] public string? SayItAs { get; set; }
    }

    sealed class Wrapper { [JsonPropertyName("words")] public List<Reply>? Words { get; set; } }

    /// Entries the AI hasn't looked at yet: found automatically, not dismissed, no origin and
    /// no Say It As.
    public static bool Wanted(Pronunciation p) =>
        !p.Dismissed && !p.AddedByUser && !p.Confirmed && p.Origin is null && p.SayItAs.Trim(' ', '\t').Length == 0;

    public static List<Chunk> Chunks(Project project, BookIndex index, int perRequest = 40)
    {
        var terms = project.Pronunciations.Where(Wanted).ToList();
        var output = new List<Chunk>();
        for (int start = 0; start < terms.Count; start += perRequest)
        {
            var labels = new Dictionary<string, Guid>();
            var list = new StringBuilder();
            foreach (var (t, k) in terms.Skip(start).Take(perRequest).Select((t, k) => (t, k)))
            {
                labels[$"W{k + 1}"] = t.Id;
                var ctx = SpellingPrompt.Context(t, project, index);
                list.Append($"[W{k + 1}] {t.Term}").Append(ctx.Length == 0 ? "" : $" — “{ctx}”").Append('\n');
            }
            var user = $"Book: {project.Title}\n\nWords, each with the sentence it first appears in:\n{list}\n" +
                "Reply as {\"words\":[{\"id\":\"W1\",\"unfamiliar\":true,\"origin\":\"Swahili\",\"sayItAs\":\"oo-BOON-too\"}]}";
            output.Add(new Chunk(labels, [new(ChatRole.System, System(project.Settings.Language)), new(ChatRole.User, user)]));
        }
        return output;
    }

    /// Grammar for llama.cpp: the reply's JSON shape.
    public const string Grammar = """
        root ::= "{\"words\":[" item ("," item)* "]}"
        item ::= "{\"id\":\"W" [0-9]+ "\",\"unfamiliar\":" ("true" | "false") ",\"origin\":" str ",\"sayItAs\":" str "}"
        str ::= "\"" [^"\\\n]{0,40} "\""
        """;

    public readonly record struct Answer(Guid PronunciationID, bool Unfamiliar, string Origin, string SayItAs);

    public static List<Answer>? Parse(string text, Chunk chunk)
    {
        int start = text.IndexOf('{'), end = text.LastIndexOf('}');
        if (start < 0 || end < start) return null;
        if (Replies.Decode<Wrapper>(text[start..(end + 1)])?.Words is not { } words) return null;
        var output = new List<Answer>();
        foreach (var r in words)
            if (chunk.Labels.TryGetValue(r.Id, out var id))
                output.Add(new Answer(id, r.Unfamiliar, (r.Origin ?? "").Trim(' ', '\t'), (r.SayItAs ?? "").Trim(' ', '\t')));
        return output;
    }

    /// Familiar words are dismissed (Show Dismissed brings them back); unfamiliar ones get
    /// their origin and, when the narrator hasn't typed one, the suggested Say It As (left
    /// unconfirmed). Returns how many stayed unfamiliar.
    public static int Apply(IEnumerable<Answer> answers, Project p)
    {
        int kept = 0;
        foreach (var a in answers)
        {
            if (p.Pronunciations.Find(x => x.Id == a.PronunciationID) is not { } pr) continue;
            if (a.Unfamiliar)
            {
                pr.Origin = a.Origin.Length == 0 ? "Unknown" : a.Origin;
                if (pr.SayItAs.Trim().Length == 0 && a.SayItAs.Length > 0 && a.SayItAs.ToLowerInvariant() != pr.Term.ToLowerInvariant())
                    pr.SayItAs = a.SayItAs;
                kept++;
            }
            else pr.Dismissed = true;
        }
        return kept;
    }
}

/// One paragraph the narrator corrected with Allow Editing.
public sealed class TextEdit : ModelObject
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public Guid ParagraphID { get; set; }
    public string Before { get; set; } = "";
    public string After { get; set; } = "";
    public AppleDate Date { get; set; } = AppleDate.Now;

    public TextEdit Copy() => new() { Id = Id, ParagraphID = ParagraphID, Before = Before, After = After, Date = Date, Extra = CopyExtra() };
}

/// Edits to the manuscript's text, one paragraph at a time. Lines in the paragraph are found
/// again (speakers, tones and delivery kept where the words match, through `TextCleanup`).
public static class TextEdits
{
    public enum Refusal
    {
        NotFound,
        /// Headings and scene breaks are changed with Rename Chapter and Delete Text, not here.
        NotEditable,
        Unchanged,
        Empty,
        WouldLoseYourLine,
    }

    /// What the app says when an edit is refused (the Mac's `TextLock.refusalText`).
    public static string RefusalText(Refusal r) => r switch
    {
        Refusal.NotFound => "That paragraph isn’t in the book anymore.",
        Refusal.NotEditable => "Chapter titles and scene breaks can’t be edited here. Rename a chapter in the sidebar, or select it and press Delete.",
        Refusal.Unchanged => "Nothing changed.",
        Refusal.Empty => "A paragraph can’t be empty. To remove it, select its text and press Delete.",
        _ => "This change would lose a line you assigned yourself, so the text was kept as it was. Keep the words inside quotation marks, or mark the line as narration first.",
    };

    static Paragraph? Find(Project p, Guid id) => p.Chapters.SelectMany(c => c.Paragraphs).FirstOrDefault(x => x.Id == id);

    /// Replaces a paragraph's text and records the edit. Refuses when it would drop a line
    /// the narrator assigned (the text stays as it was). Returns the refusal, or null with `edit` set.
    public static Refusal? Edit(Guid paragraphID, string newText, Project p, out TextEdit? edit, AppleDate? date = null)
    {
        edit = null;
        if (Find(p, paragraphID) is not { } para) return Refusal.NotFound;
        if (para.Style is ParagraphStyle.Heading or ParagraphStyle.SceneBreak) return Refusal.NotEditable;
        var trimmed = newText.Trim();
        if (trimmed.Length == 0) return Refusal.Empty;
        if (trimmed == para.Text) return Refusal.Unchanged;
        var before = para.Text;
        var (original, replacement) = Narrowest(before, trimmed);
        var fix = new CleanupFix(paragraphID, original, replacement, CleanupIssue.Other, "Edited");
        if (TextCleanup.Apply([fix], p).Count == 0) return Refusal.WouldLoseYourLine;
        edit = new TextEdit { ParagraphID = paragraphID, Before = before, After = trimmed, Date = date ?? AppleDate.Now };
        (p.TextEdits ??= []).Add(edit);
        return null;
    }

    /// Puts a paragraph back as it was before `edit` (and drops that edit and any later ones
    /// to the same paragraph). Returns the refusal, or null.
    public static Refusal? Revert(TextEdit edit, Project p)
    {
        if (!(p.TextEdits ?? new()).Any(e => e.Id == edit.Id)) return Refusal.NotFound;
        if (Find(p, edit.ParagraphID) is not { } para) return Refusal.NotFound;
        if (para.Text != edit.Before)
        {
            var (original, replacement) = Narrowest(para.Text, edit.Before);
            var fix = new CleanupFix(edit.ParagraphID, original, replacement, CleanupIssue.Other, "Reverted");
            if (TextCleanup.Apply([fix], p).Count == 0) return Refusal.WouldLoseYourLine;
        }
        var all = p.TextEdits ?? [];
        int at = all.FindIndex(e => e.Id == edit.Id);
        if (at < 0) return null;
        p.TextEdits = all.Where((e, i) => i < at || e.ParagraphID != edit.ParagraphID).ToList();
        if (p.TextEdits.Count == 0) p.TextEdits = null;
        return null;
    }

    /// Puts back every edited paragraph that can be (the first edit of each paragraph holds its
    /// text before any edit). Returns how many couldn't.
    public static int RevertAll(Project p)
    {
        int failed = 0;
        var seen = new HashSet<Guid>();
        foreach (var e in (p.TextEdits ?? []).ToList())
            if (seen.Add(e.ParagraphID) && Revert(e, p) is not null) failed++;
        return failed;
    }

    /// The smallest change from `old` to `new`, as text to find (its first match is where the
    /// change is) and its replacement, so italics outside the change stay where they are.
    public static (string Find, string Replace) Narrowest(string old, string @new)
    {
        int pre = 0;
        while (pre < old.Length && pre < @new.Length && old[pre] == @new[pre]) pre++;
        int suf = 0;
        while (suf < old.Length - pre && suf < @new.Length - pre && old[old.Length - 1 - suf] == @new[@new.Length - 1 - suf]) suf++;
        int start = pre, end = old.Length - suf;
        // Grow until the text to find first occurs right here and isn't empty.
        while (true)
        {
            var found = old[start..end];
            if (found.Length > 0 && old.IndexOf(found, StringComparison.Ordinal) == start) break;
            if (start == 0 && end == old.Length) break;
            if (start > 0) start--;
            if (end < old.Length) end++;
        }
        // Keep whole characters (surrogate pairs, accents) together.
        (start, end) = Composed(old, start, end);
        int delta = @new.Length - old.Length;
        return (old[start..end], @new.Substring(start, end + delta - start));
    }

    /// The range widened to whole text elements, like NSString's
    /// `rangeOfComposedCharacterSequences(for:)`.
    static (int Start, int End) Composed(string s, int start, int end)
    {
        if (s.Length == 0 || end <= start) return (start, end);
        var bounds = StringInfo.ParseCombiningCharacters(s);
        int newStart = 0, newEnd = s.Length;
        foreach (var b in bounds) { if (b <= start) newStart = b; else break; }
        foreach (var b in bounds) if (b >= end) { newEnd = b; break; }
        return (newStart, newEnd);
    }
}
