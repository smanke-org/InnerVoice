using System.Text.Json;
using System.Text.Json.Serialization;

namespace InnerVoice.App;

public enum Appearance { System, Light, Dark }
public enum LineSpacing { Single, Double }
public enum MarginNames { Initials, FirstName, FullName }
public enum NextKey { Space, Down, PageDown, Return, Right, Custom }
public enum BackKey { LeftOrUp, Left, Up, PageUp, None, Custom }

/// The app's own settings (not the book's): one JSON file in AppPaths.Support, like the
/// Mac's UserDefaults. Test runs never save.
public sealed class AppSettings
{
    public static AppSettings Current { get; private set; } = Load();
    public static event Action? Changed;

    public Appearance Appearance { get; set; } = Appearance.System;
    public double ReadingFontSize { get; set; } = 16;
    public bool ReadingSerif { get; set; } = true;
    public LineSpacing LineSpacing { get; set; } = LineSpacing.Single;
    public MarginNames MarginNames { get; set; } = MarginNames.Initials;
    /// The Teleprompter's text size and the key that moves on (named for its old page, Record).
    public double RecordFontSize { get; set; } = 30;
    public NextKey RecordNextKey { get; set; } = NextKey.Space;
    /// The key that goes back a paragraph, and the keys recorded for Next and Back (a pedal or
    /// clicker's key), all on this PC only (TeleprompterKeys in the Core).
    public BackKey TeleprompterBackKey { get; set; } = BackKey.LeftOrUp;
    public InnerVoice.Core.TeleprompterKey? TeleprompterRecordedNext { get; set; }
    public InnerVoice.Core.TeleprompterKey? TeleprompterRecordedBack { get; set; }
    /// Follow My Voice: the Teleprompter moves on as the narrator reads (off unless turned on).
    public bool TeleprompterFollowVoice { get; set; }
    /// The paragraph each book's Teleprompter was last on, by the project file's full path.
    public Dictionary<string, Guid> TeleprompterPlaces { get; set; } = new();
    /// Each book's window place and size, by `Project.UsageKey` (the Mac's
    /// windows.projectFrames).
    public Dictionary<string, InnerVoice.App.Windows.ProjectWindowFrame> ProjectFrames { get; set; } = new();
    public bool StepsHidden { get; set; }
    /// Paragraphs shown before and after each line on the Review page (0–5).
    public int ReviewContext { get; set; } = 2;
    public string? ModelID { get; set; }
    public string? ModelsFolder { get; set; }
    /// When the narrator agreed that book text sent to Claude goes to Anthropic (Set Up Claude).
    /// The key itself is in Windows Credential Manager, never here.
    public DateTime? ClaudeConsent { get; set; }
    /// The Claude models the key can use, from Anthropic's model list (no book text is sent).
    public List<InnerVoice.Core.AI.ClaudeModelInfo>? ClaudeModels { get; set; }
    /// The same for ChatGPT (OpenAI) and Gemini's text models (Google).
    public DateTime? OpenAIConsent { get; set; }
    public DateTime? GeminiTextConsent { get; set; }
    public List<InnerVoice.Core.AI.ClaudeModelInfo>? OpenAITextModels { get; set; }
    public List<InnerVoice.Core.AI.ClaudeModelInfo>? GeminiTextModels { get; set; }
    /// The narrator checked "Don't show the estimate again" before a cloud model's run.
    public bool SkipClaudeCostQuestion { get; set; }
    public List<string> RecentProjects { get; set; } = [];

    // Voices (Settings › Voices), kept per PC like the Mac's.
    /// Engines turned off (raw values: "apple", "elevenlabs"…).
    /// Before 2026-11-15: engines switched off (read once, to pick the default below).
    public List<string> VoicesOffEngines { get; set; } = [];
    /// The voice engine new books start with (Settings › Voices › Voice Engine).
    public string? VoicesDefaultEngine { get; set; }
    /// Pauses between pieces of speech; null is Natural.
    public InnerVoice.Core.PauseSettings? Pauses { get; set; }
    /// Play's speed, 0.5× to 2×. Export Audio is always 1×.
    public double PlaybackSpeed { get; set; } = 1;
    /// Table reads read the narration too.
    public bool ReadNarration { get; set; } = true;
    /// Play from Here selects each line as it's read.
    public bool FollowAlong { get; set; } = true;
    /// Letters, signs and other written text are read by the narrator.
    public bool WrittenByNarrator { get; set; } = true;
    /// Local voice models ("pocket", "qwen", "orpheus") whose slow-hardware warning the narrator has seen.
    public List<string> VoiceModelsWarned { get; set; } = [];
    /// When the narrator agreed to send book text to ElevenLabs (the key is in Credential Manager).
    public DateTime? ElevenLabsConsent { get; set; }
    /// ElevenLabs' voice list as last fetched, so the Voices page shows it without asking.
    public List<CachedVoice>? ElevenLabsVoices { get; set; }
    /// ElevenLabs voices with Live Moderation (the Mac's `elevenlabs.moderated`).
    public List<string>? ElevenLabsModerated { get; set; }
    /// The ElevenLabs text-to-speech model the narrator chose; null: Eleven v4.
    public string? ElevenLabsModelID { get; set; }
    /// ElevenLabs' model list (with credit rates) as last fetched, so Settings shows it without asking.
    public List<InnerVoice.Core.ElevenLabsModel>? ElevenLabsModels { get; set; }
    /// When the narrator agreed to send book text to Google for Gemini TTS (the key is in
    /// Credential Manager).
    public DateTime? GeminiConsent { get; set; }
    /// The Gemini TTS model ("gemini-3.8-flash-tts" or the Flash-Lite one); null: Flash.
    public string? GeminiModel { get; set; }
    /// Each cloud service's last model and voice refresh ("elevenlabs", "speechify", "gemini"),
    /// for Settings › Voices › Cloud Models and Voices (ServiceCatalogs).
    public Dictionary<string, InnerVoice.Core.CatalogState>? CatalogStates { get; set; }
    /// When the narrator agreed to send book text to Speechify (the key is in Credential Manager).
    public DateTime? SpeechifyConsent { get; set; }
    /// Speechify's voice list as last fetched (each page of GET /v1/voices, as sent), so the
    /// Voices page shows it without asking.
    public List<string>? SpeechifyVoicePages { get; set; }
    /// Audition Notes: the narrator's own notes on voices, "<engine>|<voiceID>" → note (the
    /// Mac's voices.auditionNotes). Stay on this PC: Windows has no settings sync.
    public Dictionary<string, string>? AuditionNotes { get; set; }
    /// VoiceStudio's one switch (the Mac's `voicestudio.enabled`): off by default. While off,
    /// nothing is sent to VoiceStudio.
    public bool VoiceStudioEnabled { get; set; }
    /// The allowed models VoiceStudio had ready when last checked (repos).
    public List<string>? VoiceStudioReadyModels { get; set; }
    /// Each VoiceStudio model's speed on this PC (times real time), measured from real lines.
    public Dictionary<string, double>? VoiceStudioSpeeds { get; set; }
    /// Export Audio's last choices.
    public string? ExportAudioFormat { get; set; }
    public bool ExportAudioSeparateVoices { get; set; }
    public bool ExportAudioRecaps { get; set; }
    /// Export Speed per engine (raw engine name → speed); a missing engine uses its standard
    /// speed (the cloud engines Fastest, the others Slowest).
    public Dictionary<string, InnerVoice.Core.Speech.ExportSpeed> ExportSpeedByEngine { get; set; } = new();
    public double WindowWidth { get; set; } = 1280;
    public double WindowHeight { get; set; } = 820;
    /// The color chooser's last tab (Palette, Wheel, Honeycomb, Basic), like the Mac's colors.tab.
    public string ColorTab { get; set; } = "Palette";
    /// Custom Colors (#RRGGBB, newest first, at most 16), on every book; the Mac's colors.custom.
    public List<string> CustomColors { get; set; } = [];
    /// Settings › Manuscript › Open manuscripts with editing allowed (off: every window opens
    /// locked); the Mac's manuscript.openUnlocked.
    public bool OpenManuscriptsUnlocked { get; set; }

    public const double MinReadingSize = 12, MaxReadingSize = 26;

    static string FilePath => Path.Combine(AppPaths.Support, "settings.json");
    static readonly JsonSerializerOptions Json = new() { WriteIndented = true, Converters = { new JsonStringEnumConverter() } };

    static AppSettings Load()
    {
        if (AppPaths.IsTestRun) return new AppSettings();
        try
        {
            if (File.Exists(FilePath)) return JsonSerializer.Deserialize<AppSettings>(File.ReadAllText(FilePath), Json) ?? new();
        }
        catch { }
        return new AppSettings();
    }

    /// Changes settings and saves them.
    public static void Update(Action<AppSettings> change)
    {
        change(Current);
        Changed?.Invoke();
        Save();
    }

    /// Changes settings and saves them without redrawing anything, for values only one place
    /// reads (the Teleprompter's place in each book).
    public static void UpdateQuietly(Action<AppSettings> change)
    {
        change(Current);
        Save();
    }

    static void Save()
    {
        if (AppPaths.IsTestRun) return;
        try { File.WriteAllText(FilePath, JsonSerializer.Serialize(Current, Json)); } catch { }
    }

    public static void AddRecent(string path)
    {
        Update(s =>
        {
            s.RecentProjects.RemoveAll(p => string.Equals(p, path, StringComparison.OrdinalIgnoreCase));
            s.RecentProjects.Insert(0, path);
            if (s.RecentProjects.Count > 12) s.RecentProjects.RemoveRange(12, s.RecentProjects.Count - 12);
        });
    }
}

/// A voice remembered between runs (ElevenLabs' list).
public sealed record CachedVoice(string VoiceID, string Name, string Gender, string Age, string Accent, string Detail, string? Category = null);
