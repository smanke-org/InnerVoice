// Ported from the Mac's Speech/AuditionNotes.swift.

using InnerVoice.Core;

namespace InnerVoice.App.Speech;

/// Audition Notes: the narrator's own notes on a voice (any engine), written while auditioning
/// on the Voices page and shown beside the voice every time it's listed. They belong to the
/// narrator, not a book: kept in the app's settings (`AuditionNotes` in settings.json, the
/// Mac's `voices.auditionNotes`). The Mac syncs them with its other settings; Windows has no
/// settings sync, so they stay on this PC. Test runs keep them in memory.
public sealed class AuditionNotes
{
    public static AuditionNotes Shared { get; } = new();

    readonly Lock gate = new();
    Dictionary<string, string> testNotes = [];

    /// Notes changed (a voice row redraws its note).
    public event Action? Changed;

    /// "<engine>|<voiceID>": voice IDs alone can repeat across engines.
    public static string Id(VoiceEngine engine, string voiceID) => engine.Raw() + "|" + voiceID;

    /// Every note, by `Id`.
    public IReadOnlyDictionary<string, string> Notes
    {
        get
        {
            lock (gate) return new Dictionary<string, string>(AppPaths.IsTestRun ? testNotes : AppSettings.Current.AuditionNotes ?? []);
        }
    }

    public string Note(VoiceEngine engine, string voiceID) => Notes.GetValueOrDefault(Id(engine, voiceID), "");

    /// Empty (or only spaces) removes the note.
    public void Set(string text, VoiceEngine engine, string voiceID)
    {
        var k = Id(engine, voiceID);
        var n = new Dictionary<string, string>(Notes);
        if (string.IsNullOrWhiteSpace(text)) n.Remove(k); else n[k] = text;
        if (n.Count == Notes.Count && n.All(p => Notes.TryGetValue(p.Key, out var v) && v == p.Value)) return;
        lock (gate)
        {
            if (AppPaths.IsTestRun) testNotes = n;
        }
        // Saved quietly: only the voice rows show notes, and they listen to Changed.
        if (!AppPaths.IsTestRun) AppSettings.UpdateQuietly(s => s.AuditionNotes = n);
        Changed?.Invoke();
    }

    /// Whether a voice's note contains the search (the voice list also finds notes).
    public bool Matches(VoiceInfo v, string query)
    {
        var q = query.Trim();
        return q.Length > 0 && Note(v.Engine, v.VoiceID).Contains(q, StringComparison.CurrentCultureIgnoreCase);
    }

    /// Test runs: no notes.
    public void ResetForTests()
    {
        if (!AppPaths.IsTestRun) return;
        lock (gate) testNotes = [];
        Changed?.Invoke();
    }
}
