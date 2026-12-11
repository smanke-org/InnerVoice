namespace InnerVoice.Core;

/// A key the narrator recorded for the Teleprompter (a quiet key, or what a foot pedal or
/// presenter clicker sends): Avalonia's key name, the modifiers held (Avalonia's KeyModifiers
/// values: Alt 1, Control 2, Shift 4, Meta 8), and the name shown.
public sealed record TeleprompterKey(string Key, int Modifiers, string Name)
{
    public bool MatchesKey(string key, int modifiers) =>
        TeleprompterKeys.Canonical(Key) == TeleprompterKeys.Canonical(key) && Modifiers == (modifiers & TeleprompterKeys.ModifierMask);
}

/// Which keys move the Teleprompter on and back: the Mac's TeleprompterKeys with Windows key
/// names. Next is "space", "return", "right", "down", "pagedown" or "custom"; Back is "leftorup"
/// (the default), "left", "up", "pageup", "none" or "custom". Right Arrow always moves on too,
/// unless it's the Back key.
public static class TeleprompterKeys
{
    public enum Action { Next, Back }

    public const int Alt = 1, Control = 2, Shift = 4, Meta = 8, ModifierMask = Alt | Control | Shift | Meta;

    /// Avalonia gives some keys two names (Enter/Return, PageDown/Next, PageUp/Prior).
    public static string Canonical(string key) => key switch
    {
        "Return" => "Enter",
        "Next" => "PageDown",
        "Prior" => "PageUp",
        _ => key,
    };

    public static IReadOnlyList<string> Keys(string nextOrBack, bool next) => (next, nextOrBack.ToLowerInvariant()) switch
    {
        (true, "return") => ["Enter"],
        (true, "right") => ["Right"],
        (true, "down") => ["Down"],
        (true, "pagedown") => ["PageDown"],
        (true, "custom" or "none") => [],
        (true, _) => ["Space"],
        (false, "left") => ["Left"],
        (false, "up") => ["Up"],
        (false, "pageup") => ["PageUp"],
        (false, "none" or "custom") => [],
        (false, _) => ["Left", "Up", "PageUp"],
    };

    /// What a key press does in the Teleprompter, or null (it goes on to the rest of the app).
    public static Action? ActionFor(string key, int modifiers, string next, string back, TeleprompterKey? customNext, TeleprompterKey? customBack)
    {
        int mods = modifiers & ModifierMask;
        key = Canonical(key);
        if (next.Equals("custom", StringComparison.OrdinalIgnoreCase) && customNext is not null && customNext.MatchesKey(key, mods)) return Action.Next;
        if (back.Equals("custom", StringComparison.OrdinalIgnoreCase) && customBack is not null && customBack.MatchesKey(key, mods)) return Action.Back;
        if (mods != 0) return null;
        if (Keys(next, true).Contains(key)) return Action.Next;
        if (Keys(back, false).Contains(key)) return Action.Back;
        // Right Arrow has always moved on.
        return key == "Right" ? Action.Next : null;
    }

    /// Why a recorded key can't be used, or null when it can.
    public static string? Refusal(string key, int modifiers, string otherChoice, TeleprompterKey? otherCustom, bool recordingNext)
    {
        int mods = modifiers & ModifierMask;
        key = Canonical(key);
        if ((mods & Control) != 0)
            return "Keys with Ctrl are menu shortcuts. Choose a key without Ctrl.";
        if (recordingNext)
        {
            if (ActionFor(key, mods, "none", otherChoice, null, otherCustom) == Action.Back) return "That key already goes back a paragraph.";
        }
        else
        {
            bool usedForNext = otherChoice.Equals("custom", StringComparison.OrdinalIgnoreCase)
                ? otherCustom?.MatchesKey(key, mods) ?? false
                : mods == 0 && Keys(otherChoice, true).Contains(key);
            if (usedForNext) return "That key already moves on.";
        }
        return null;
    }

    static readonly Dictionary<string, string> Names = new()
    {
        ["Space"] = "Space", ["Enter"] = "Enter", ["Tab"] = "Tab", ["Back"] = "Backspace", ["Delete"] = "Delete",
        ["Left"] = "Left Arrow", ["Right"] = "Right Arrow", ["Up"] = "Up Arrow", ["Down"] = "Down Arrow",
        ["PageUp"] = "Page Up", ["PageDown"] = "Page Down", ["Home"] = "Home", ["End"] = "End",
        ["MediaPlayPause"] = "Play/Pause", ["MediaNextTrack"] = "Next Track", ["MediaPreviousTrack"] = "Previous Track",
    };

    /// A recorded key's name: modifiers, then the key ("F13", "Alt+B", "Page Down").
    public static string KeyName(string key, int modifiers)
    {
        int mods = modifiers & ModifierMask;
        key = Canonical(key);
        var parts = new List<string>();
        if ((mods & Control) != 0) parts.Add("Ctrl");
        if ((mods & Alt) != 0) parts.Add("Alt");
        if ((mods & Shift) != 0) parts.Add("Shift");
        if ((mods & Meta) != 0) parts.Add("Win");
        string name = Names.TryGetValue(key, out var n) ? n
            : key.Length == 2 && key[0] == 'D' && char.IsAsciiDigit(key[1]) ? key[1..]
            : key.StartsWith("NumPad", StringComparison.Ordinal) ? "Num " + key[6..]
            : key;
        parts.Add(name);
        return string.Join("+", parts);
    }

    public static readonly (string Tag, string Name)[] NextChoices =
        [("space", "Space"), ("return", "Enter"), ("right", "Right Arrow"), ("down", "Down Arrow"), ("pagedown", "Page Down")];
    public static readonly (string Tag, string Name)[] BackChoices =
        [("leftorup", "Left or Up Arrow"), ("left", "Left Arrow"), ("up", "Up Arrow"), ("pageup", "Page Up"), ("none", "None")];

    public static string NextName(string choice, TeleprompterKey? custom) =>
        choice.Equals("custom", StringComparison.OrdinalIgnoreCase) ? custom?.Name ?? "Space"
        : NextChoices.FirstOrDefault(c => c.Tag == choice.ToLowerInvariant()).Name ?? "Space";

    public static string? BackName(string choice, TeleprompterKey? custom) =>
        choice.ToLowerInvariant() switch
        {
            "none" => null,
            "custom" => custom?.Name,
            var c => BackChoices.FirstOrDefault(x => x.Tag == c).Name ?? "Left or Up Arrow",
        };
}
