using System.Globalization;
using System.Text;

namespace InnerVoice.Core;

/// Follow My Voice: keeps the narrator's place in the Teleprompter's text from what speech
/// recognition hears. The Mac's VoiceFollower (same rules, same tests). No AI model: the script
/// is cut into normalized words, a cursor points at the next word to read, and the latest
/// recognized words are matched against a small window around it.
///
/// - Normalized: case, accents, punctuation and apostrophes go; digits become words ("20" and
///   "twenty" match); Mr/Mrs/Dr match Mister/Missus/Doctor.
/// - Fuzzy: one wrong letter in a word of 4+ letters, two in 8+, still matches.
/// - Forward only on a run: two words in a row near the cursor, three further on. A run behind
///   the cursor (a retake) needs three and moves it back.
/// - Lost: after LostAfter heard words with no run, State is Lost; the window widens until
///   speech matches again.
///
/// Hear takes the recognizer's whole current hypothesis each time; call NewTask when a new
/// phrase or recognition session starts.
public sealed class VoiceFollower
{
    public readonly record struct Word(string Text, int Paragraph, int Start, int End);

    public enum FollowState { Following, Lost }

    public const int Ahead = 40, Behind = 12, LostAhead = 400, LostBehind = 60, LostAfter = 12, Near = 6;
    const int TailLength = 8;

    readonly List<Word> words = [];
    readonly List<int> firstWord = [];
    int heardCount, heardFloor, sinceMatch;

    public IReadOnlyList<Word> Words => words;
    /// The next word to read (Words.Count at the end).
    public int Cursor { get; private set; }
    public FollowState State { get; private set; } = FollowState.Following;

    public VoiceFollower(IReadOnlyList<string> paragraphs, int startParagraph = 0)
    {
        for (int p = 0; p < paragraphs.Count; p++)
        {
            firstWord.Add(words.Count);
            foreach (var (tokenWords, start, end) in Tokens(paragraphs[p]))
                foreach (var w in tokenWords) words.Add(new Word(w, p, start, end));
        }
        JumpToParagraph(startParagraph);
    }

    /// The paragraph the cursor is in (the last one at the end).
    public int Paragraph => Cursor < words.Count ? words[Cursor].Paragraph : Math.Max(0, firstWord.Count - 1);

    /// Where the words still to read start in paragraph p (UTF-16): 0 when none are read, the
    /// text's length when all are; null when the cursor is before it.
    public int? ReadOffset(int p, int length)
    {
        if (Cursor < words.Count && words[Cursor].Paragraph < p) return null;
        if (Cursor < words.Count && words[Cursor].Paragraph == p) return words[Cursor].Start;
        return length;
    }

    /// How far through the cursor's paragraph, 0…1.
    public double FractionThroughParagraph
    {
        get
        {
            int p = Paragraph;
            if (p >= firstWord.Count) return 0;
            int start = firstWord[p], end = p + 1 < firstWord.Count ? firstWord[p + 1] : words.Count;
            if (end <= start) return 0;
            return (double)Math.Clamp(Cursor - start, 0, end - start) / (end - start);
        }
    }

    /// A manual move (the advance key, a click): start of paragraph p; words heard so far no
    /// longer count.
    public void JumpToParagraph(int p)
    {
        p = Math.Clamp(p, 0, Math.Max(0, firstWord.Count - 1));
        Cursor = p < firstWord.Count ? firstWord[p] : 0;
        State = FollowState.Following;
        sinceMatch = 0;
        heardFloor = heardCount;
    }

    /// The recognizer started a new phrase or session: its hypothesis starts empty again.
    public void NewTask() { heardCount = 0; heardFloor = 0; }

    /// The current phrase's whole hypothesis so far. True when the cursor or state changed.
    public bool Hear(string transcript)
    {
        var heard = Tokens(transcript).SelectMany(t => t.Words).ToList();
        if (heard.Count < heardFloor) heardFloor = 0;
        int added = Math.Max(0, heard.Count - heardCount);
        heardCount = heard.Count;
        int from = Math.Max(heardFloor, heard.Count - TailLength);
        if (from >= heard.Count || words.Count == 0) return false;
        var tail = heard.GetRange(from, heard.Count - from);
        var before = (Cursor, State);

        bool lost = State == FollowState.Lost;
        int lo = Math.Max(0, Cursor - (lost ? LostBehind : Behind));
        int hi = Math.Min(words.Count, Cursor + (lost ? LostAhead : Ahead));
        if (BestRun(tail, lo, hi, lost) is { } target)
        {
            Cursor = target;
            State = FollowState.Following;
            sinceMatch = 0;
        }
        else
        {
            sinceMatch += added;
            if (sinceMatch >= LostAfter) State = FollowState.Lost;
        }
        return before != (Cursor, State);
    }

    int? BestRun(List<string> tail, int lo, int hi, bool lost)
    {
        if (hi <= lo) return null;
        int width = hi - lo;
        var previous = new int[width];
        (int I, int Run, int Distance, int Target)? best = null;
        for (int i = 0; i < tail.Count; i++)
        {
            var row = new int[width];
            for (int k = 0; k < width; k++)
            {
                if (!Matches(tail[i], words[lo + k].Text)) continue;
                row[k] = (k > 0 ? previous[k - 1] : 0) + 1;
                int target = lo + k + 1, run = row[k];
                bool back = target < Cursor;
                int needed = lost || back || Math.Abs(target - Cursor) > Near ? 3 : 2;
                if (run < needed) continue;
                // Forward moves win ties over backward ones of the same distance.
                int distance = Math.Abs(target - Cursor) * 2 + (back ? 1 : 0);
                if (best is { } b)
                {
                    // The most recent heard word wins, then the longer run, then the nearer place.
                    if (i < b.I) continue;
                    if (i == b.I && (run < b.Run || (run == b.Run && distance >= b.Distance))) continue;
                }
                best = (i, run, distance, target);
            }
            previous = row;
        }
        return best?.Target;
    }

    // MARK: Words

    public static bool Matches(string a, string b)
    {
        if (a == b) return true;
        int shorter = Math.Min(a.Length, b.Length);
        if (shorter < 4) return false;
        int allowed = shorter >= 8 ? 2 : 1;
        if (Math.Abs(a.Length - b.Length) > allowed) return false;
        return EditDistance(a, b, allowed) <= allowed;
    }

    static int EditDistance(string a, string b, int limit)
    {
        var row = Enumerable.Range(0, b.Length + 1).ToArray();
        for (int i = 1; i <= a.Length; i++)
        {
            var next = new int[b.Length + 1];
            next[0] = i;
            int smallest = i;
            for (int j = 1; j <= b.Length; j++)
            {
                next[j] = Math.Min(Math.Min(row[j] + 1, next[j - 1] + 1), row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
                smallest = Math.Min(smallest, next[j]);
            }
            if (smallest > limit) return limit + 1;
            row = next;
        }
        return row[b.Length];
    }

    /// The words of text, normalized, each with its UTF-16 range (a number spelled out into
    /// several words shares its range).
    public static List<(List<string> Words, int Start, int End)> Tokens(string text)
    {
        var output = new List<(List<string>, int, int)>();
        int i = 0;
        static bool IsWord(char c) => char.IsLetterOrDigit(c) || char.IsSurrogate(c) || CharUnicodeInfo.GetUnicodeCategory(c) is UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark;
        static bool IsApostrophe(char c) => c is '\'' or '’';
        while (i < text.Length)
        {
            if (!IsWord(text[i])) { i++; continue; }
            int start = i;
            while (i < text.Length)
            {
                if (IsWord(text[i])) { i++; continue; }
                // Inside a word: it's, don't, 1,000 and 3.5 stay one token.
                if (i + 1 < text.Length && IsWord(text[i + 1])
                    && (IsApostrophe(text[i]) || ((text[i] is ',' or '.') && char.IsAsciiDigit(text[i - 1]) && char.IsAsciiDigit(text[i + 1]))))
                { i++; continue; }
                break;
            }
            var normalized = Normalize(text[start..i]);
            if (normalized.Count > 0) output.Add((normalized, start, i));
        }
        return output;
    }

    static readonly Dictionary<string, string> Sayings = new() { ["mister"] = "mr", ["missus"] = "mrs", ["doctor"] = "dr", ["saint"] = "st", ["okay"] = "ok" };

    /// One raw token → its normalized words (several for a number).
    public static List<string> Normalize(string raw)
    {
        var folded = new StringBuilder();
        foreach (var c in raw.ToLowerInvariant().Normalize(NormalizationForm.FormD))
        {
            if (CharUnicodeInfo.GetUnicodeCategory(c) is UnicodeCategory.NonSpacingMark or UnicodeCategory.SpacingCombiningMark) continue;
            if (c is '\'' or '’') continue;
            folded.Append(c);
        }
        var s = folded.ToString().Normalize(NormalizationForm.FormC);
        if (s.Length > 0 && char.IsAsciiDigit(s[0]))
        {
            var digits = s.Replace(",", "");
            int dot = digits.IndexOf('.');
            if (dot > 0 && long.TryParse(digits[..dot], out var whole))
                return [.. Spell(whole), "point", .. digits[(dot + 1)..].Where(char.IsAsciiDigit).SelectMany(d => Spell(d - '0'))];
            var number = new string(digits.TakeWhile(char.IsAsciiDigit).ToArray());
            var suffix = digits[number.Length..];
            if (long.TryParse(number, out var n))
            {
                var spoken = Spell(n);
                if (suffix is "st" or "nd" or "rd" or "th" && spoken.Count > 0) spoken[^1] = Ordinal(spoken[^1]);
                return spoken;
            }
        }
        return [Sayings.TryGetValue(s, out var said) ? said : s];
    }

    static readonly string[] Ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
        "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"];
    static readonly string[] TensWords = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"];

    /// A number as it's usually said: 1984 "nineteen eighty four", 2005 "two thousand five".
    public static List<string> Spell(long n)
    {
        if (n < 20) return [Ones[Math.Max(0, n)]];
        if (n < 100) return n % 10 == 0 ? [TensWords[n / 10]] : [TensWords[n / 10], Ones[n % 10]];
        if (n < 1000) return [Ones[n / 100], "hundred", .. (n % 100 == 0 ? new List<string>() : Spell(n % 100))];
        if (n < 10000 && n % 1000 != 0 && n is not (>= 2000 and < 2010))
        {
            // Year style: 1984, 1905 (nineteen oh five), 1900 (nineteen hundred), 2024.
            long low = n % 100;
            List<string> rest = low == 0 ? ["hundred"] : low < 10 ? ["oh", Ones[low]] : Spell(low);
            return [.. Spell(n / 100), .. rest];
        }
        if (n < 1_000_000) return [.. Spell(n / 1000), "thousand", .. (n % 1000 == 0 ? new List<string>() : Spell(n % 1000))];
        return n.ToString(CultureInfo.InvariantCulture).Select(d => Ones[d - '0']).ToList();
    }

    static string Ordinal(string word) => word switch
    {
        "one" => "first", "two" => "second", "three" => "third", "five" => "fifth",
        "eight" => "eighth", "nine" => "ninth", "twelve" => "twelfth",
        _ when word.EndsWith('y') => word[..^1] + "ieth",
        _ => word + "th",
    };
}
