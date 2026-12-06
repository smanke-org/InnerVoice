// Ported from Sources/InnerVoiceKit/VoiceStudioTTS.swift.

using System.Globalization;
using System.Text;
using System.Text.Json.Nodes;

namespace InnerVoice.Core;

/// VoiceStudio (engine "voicestudio"): a separate, free app (AGPL-3.0) the narrator installs
/// themselves; InnerVoice only talks to its server on this PC over HTTP and never bundles or
/// links its code. It hosts many speech models, but InnerVoice uses only the ones in `Allowed`:
/// their weights permit selling the audio (Apache-2.0). VoiceStudio's own default model
/// (OmniVoice) is non-commercial (CC-BY-NC), so InnerVoice picks the model itself before it
/// speaks and refuses when VoiceStudio reports anything else.
///
/// The whole feature sits behind one switch (Settings › Voices, off by default). Pure logic,
/// so the app and the tests share it; the app's `VoiceStudioVoices` sends the requests.
public static class VoiceStudioTTS
{
    /// VoiceStudio's server: on this PC only, so the book's text never leaves it.
    public const string Host = "http://127.0.0.1:3900/";
    public const string HostName = "127.0.0.1";
    public const int Port = 3900;
    public const string DownloadPage = "https://github.com/debpalash/VoiceStudio/releases/latest";
    public const string LicensePage = "https://github.com/debpalash/VoiceStudio/blob/main/LICENSE-NOTICE.md";

    /// A model InnerVoice is allowed to speak with: commercial use of its output is permitted
    /// by its license.
    public sealed record Model(
        /// Hugging Face repo, as VoiceStudio's catalog names it.
        string Repo,
        /// VoiceStudio's engine ("backend") that runs it.
        string Backend,
        /// What InnerVoice's voice IDs start with ("kokoro", "voxcpm").
        string Prefix,
        string Name,
        string License,
        string LicenseUrl,
        string Developer,
        /// Developed in China (labeled like Qwen3-TTS).
        bool ChineseOrigin,
        double DownloadGB,
        /// Times faster than real time, measured on an M-series Mac on 2026-12-05; replaced by
        /// this computer's own measurement once it has one.
        double TypicalSpeed,
        /// VoiceStudio for Windows offers it. Kokoro runs only on VoiceStudio's Apple silicon
        /// engine (mlx-audio, `platforms: [darwin-arm64]` in its catalog, checked 2026-12-06),
        /// so on Windows it's shown but can't be set up yet.
        bool OnWindows)
    {
        public string Id => Repo;
    }

    public static readonly Model Kokoro = new(
        "mlx-community/Kokoro-82M-bf16", "mlx-audio", "kokoro", "Kokoro",
        "Apache-2.0", "https://huggingface.co/hexgrad/Kokoro-82M",
        "hexgrad", ChineseOrigin: false, DownloadGB: 0.15, TypicalSpeed: 16, OnWindows: false);

    public static readonly Model VoxCPM2 = new(
        "openbmb/VoxCPM2", "voxcpm2", "voxcpm", "VoxCPM2",
        "Apache-2.0", "https://huggingface.co/openbmb/VoxCPM2",
        "OpenBMB (Tsinghua University and ModelBest, China)", ChineseOrigin: true, DownloadGB: 5, TypicalSpeed: 1, OnWindows: true);

    /// The only models InnerVoice speaks with. Before adding one, check its model card: the
    /// weights (not just the code) must allow commercial use, and nothing it loads may be
    /// non-commercial.
    public static readonly IReadOnlyList<Model> Allowed = [Kokoro, VoxCPM2];

    /// Whether VoiceStudio here is its Windows build (tests set it, to check both).
    public static bool WindowsBuild { get; set; } = OperatingSystem.IsWindows();

    /// The allowed models VoiceStudio offers on this computer.
    public static IReadOnlyList<Model> AllowedHere => WindowsBuild ? Allowed.Where(m => m.OnWindows).ToList() : Allowed;

    public static Model? ModelFor(string voiceID)
    {
        var prefix = voiceID.Split(':', 2)[0];
        return Allowed.FirstOrDefault(m => m.Prefix == prefix);
    }

    /// The name VoiceStudio knows the voice by ("af_heart"), after the prefix.
    public static string StudioVoice(string voiceID)
    {
        var parts = voiceID.Split(':', 2);
        return parts.Length == 2 ? parts[1] : voiceID;
    }

    // MARK: Voices

    /// Kokoro's English voices (American and British). Quality follows Kokoro's own grades.
    public static readonly IReadOnlyList<VoiceInfo> KokoroVoices = new (string Id, int Quality, string Detail)[]
    {
        ("af_heart", 3, "Warm, natural"), ("af_bella", 3, "Bright, expressive"), ("af_nicole", 2, "Soft, close"),
        ("af_aoede", 1, ""), ("af_kore", 1, ""), ("af_sarah", 1, ""), ("af_alloy", 1, ""), ("af_nova", 1, ""),
        ("af_sky", 1, ""), ("af_jessica", 1, ""), ("af_river", 1, ""),
        ("am_michael", 2, "Steady, warm"), ("am_fenrir", 2, "Deep, firm"), ("am_puck", 2, "Lively"),
        ("am_echo", 1, ""), ("am_eric", 1, ""), ("am_liam", 1, ""), ("am_onyx", 1, "Low"), ("am_adam", 1, ""),
        ("bf_emma", 2, "Clear, poised"), ("bf_isabella", 1, ""), ("bf_alice", 1, ""), ("bf_lily", 1, ""),
        ("bm_george", 2, "Mature, rich"), ("bm_fable", 2, "Storyteller"), ("bm_lewis", 1, ""), ("bm_daniel", 1, ""),
    }.Select(v =>
    {
        var gender = v.Id[1..].StartsWith('f') ? Gender.Female : Gender.Male;
        var accent = v.Id.StartsWith('b') ? "British" : "American";
        var last = v.Id.Split('_')[^1];
        var name = last.Length == 0 ? v.Id : last[..1].ToUpperInvariant() + last[1..];
        return new VoiceInfo(VoiceEngine.VoiceStudio, "kokoro:" + v.Id, name, gender, VoiceAge.Adult, accent, v.Quality,
            v.Detail.Length == 0 ? "Kokoro" : v.Detail + " · Kokoro");
    }).ToList();

    /// VoxCPM2 voices designed from a description. Each has its own seed, sent with every line,
    /// so the same description gives the same voice each time.
    public static readonly IReadOnlyList<VoiceInfo> VoxcpmVoices = new (string Slug, string Name, Gender Gender, VoiceAge Age, string Accent, string Design)[]
    {
        ("narrator-f", "Warm Narrator", Gender.Female, VoiceAge.Adult, "American",
         "middle-aged female narrator, warm and calm, clear American accent, audiobook storytelling pace"),
        ("narrator-m", "Deep Narrator", Gender.Male, VoiceAge.Adult, "American",
         "middle-aged male narrator, deep and resonant, calm, clear American accent, audiobook storytelling pace"),
        ("young-f", "Bright Young Woman", Gender.Female, VoiceAge.Young, "American",
         "young woman in her twenties, bright and lively, clear American accent"),
        ("young-m", "Easygoing Young Man", Gender.Male, VoiceAge.Young, "American",
         "young man in his twenties, relaxed and friendly, clear American accent"),
        ("older-f", "Grand Dame", Gender.Female, VoiceAge.Older, "British",
         "older woman in her seventies, rich and commanding, cultured British accent"),
        ("older-m", "Gruff Old Man", Gender.Male, VoiceAge.Older, "American",
         "old man in his seventies, gravelly and gruff, slow American accent"),
        ("brisk-f", "Brisk Professional", Gender.Female, VoiceAge.Adult, "American",
         "woman in her thirties, crisp and confident, brisk American accent"),
        ("soft-m", "Gentle Man", Gender.Male, VoiceAge.Adult, "British",
         "man in his forties, soft-spoken and gentle, warm British accent"),
    }.Select(v => new VoiceInfo(VoiceEngine.VoiceStudio, "voxcpm:" + v.Slug, v.Name, v.Gender, v.Age, v.Accent, 2,
        "Designed voice · VoxCPM2", v.Design)).ToList();

    /// The voices of the models VoiceStudio has ready.
    public static IReadOnlyList<VoiceInfo> Voices(IReadOnlySet<string> installed) =>
        [.. installed.Contains(Kokoro.Repo) ? KokoroVoices : [], .. installed.Contains(VoxCPM2.Repo) ? VoxcpmVoices : []];

    /// A fixed seed per voice: the same line in the same voice comes out the same. FNV-1a over
    /// the UTF-8 bytes, as the Mac's (stable across launches and platforms).
    public static int Seed(string voiceID)
    {
        uint h = 2_166_136_261;
        foreach (var b in Encoding.UTF8.GetBytes(voiceID)) h = unchecked((h ^ b) * 16_777_619);
        return (int)(h % 100_000) + 1;
    }

    // MARK: Requests

    /// VoxCPM2 takes a free-form style instruction; Kokoro has none (its speed and pitch are
    /// applied after, like Gemini's).
    public static string? Instruction(Tone tone, LineKind? kind)
    {
        if (kind == LineKind.Thought) return "Speak softly and inwardly, as a private thought.";
        return tone switch
        {
            Tone.Neutral => null,
            Tone.Excited => "Speak with excitement and energy.",
            Tone.Confused => "Speak with puzzled uncertainty.",
            Tone.Sad => "Speak sadly, quietly and slowly.",
            Tone.Angry => "Speak angrily, with force.",
            Tone.Whispered => "Whisper.",
            Tone.Scared => "Speak fearfully, with a trembling voice.",
            Tone.Tender => "Speak tenderly and warmly.",
            Tone.Sarcastic => "Speak sarcastically, with a dry edge.",
            _ => null,
        };
    }

    /// The body of `POST /v1/audio/speech`. Raw 16-bit PCM at 24 kHz comes back whatever the
    /// model's own rate. The engine is always named (never "tts-1", which means "whatever
    /// VoiceStudio has active"). Keys sorted, as the Mac sends them.
    public static byte[]? RequestBody(string text, string voiceID, string? design, Tone tone, LineKind? kind)
    {
        if (ModelFor(voiceID) is not { } model) return null;
        var body = new SortedDictionary<string, JsonNode?>(StringComparer.Ordinal)
        {
            ["model"] = model.Backend,
            ["input"] = text,
            ["response_format"] = "pcm",
            ["seed"] = Seed(voiceID),
        };
        if (model == VoxCPM2)
        {
            body["voice"] = "default";
            if (!string.IsNullOrEmpty(design)) body["description"] = design;
            if (Instruction(tone, kind) is { } instruct) body["instruct"] = instruct;
        }
        else body["voice"] = StudioVoice(voiceID);
        var json = new JsonObject();
        foreach (var (k, v) in body) json[k] = v;
        return Encoding.UTF8.GetBytes(json.ToJsonString());
    }

    /// The most text one request carries.
    public const int ChunkLimit = 1_500;

    // MARK: Reading VoiceStudio's answers

    /// What `GET /engines/tts` says is active: the engine and its model.
    public static (string Backend, string? Model)? Active(byte[] enginesResponse)
    {
        if (Parse(enginesResponse) is not JsonObject json || Str(json, "active") is not { } backend) return null;
        return (backend, Str(json, "active_model"));
    }

    /// Whether `GET /engines/tts` reports this backend installed and ready to run.
    public static bool BackendAvailable(byte[] enginesResponse, string backend) =>
        Parse(enginesResponse) is JsonObject json && json["backends"] is JsonArray list
        && list.OfType<JsonObject>().FirstOrDefault(b => Str(b, "id") == backend) is { } entry
        && entry["available"] is JsonValue v && v.TryGetValue<bool>(out var on) && on;

    public sealed record CatalogEntry(bool Installed, bool Incomplete, string License, bool NonCommercial);

    /// `GET /models`: each allowed model's install state and VoiceStudio's license reading.
    public static Dictionary<string, CatalogEntry> Catalog(byte[] modelsResponse)
    {
        var out_ = new Dictionary<string, CatalogEntry>();
        if (Parse(modelsResponse) is not JsonObject json || json["models"] is not JsonArray models) return out_;
        foreach (var m in models.OfType<JsonObject>())
        {
            if (Str(m, "repo_id") is not { } repo || !Allowed.Any(a => a.Repo == repo)) continue;
            var info = m["license_info"] as JsonObject ?? [];
            var category = (Str(info, "license_category") ?? "").ToLowerInvariant();
            var inference = (Str(info, "commercial_inference") ?? "").ToLowerInvariant();
            out_[repo] = new CatalogEntry(Bool(m, "installed"), Bool(m, "incomplete"), Str(info, "license") ?? "",
                category.Contains("noncommercial") || inference == "restricted");
        }
        return out_;
    }

    /// Whether VoiceStudio is speaking with exactly this allowed model now.
    public static bool IsActive(Model model, byte[] enginesResponse)
    {
        if (Active(enginesResponse) is not { } a || a.Backend != model.Backend) return false;
        // VoxCPM2's engine has one model and may report none.
        return a.Model == model.Repo || (a.Model is null && model == VoxCPM2);
    }

    // MARK: Speed

    /// Narrated speech runs about 150 words a minute, about 15 characters a second.
    public const double CharactersPerSecond = 15.0;

    public static double AudioSeconds(long characters) => characters / CharactersPerSecond;

    /// Seconds to make the audio at `speed` times real time.
    public static double MakingSeconds(long characters, double speed) => AudioSeconds(characters) / Math.Max(speed, 0.05);

    /// "16× faster than real time", "About real time", "Slower than real time".
    public static string SpeedLabel(double speed)
    {
        if (speed >= 1.5) return $"{(int)Math.Round(speed, MidpointRounding.AwayFromZero)}× faster than real time";
        if (speed >= 0.8) return "About real time";
        return "Slower than real time";
    }

    /// Whether to show the speed as a highlight ("Fastest").
    public static bool IsFast(double speed) => speed >= 5;

    /// "about 38 minutes", "about 10 hours", "under a minute".
    public static string DurationText(double seconds)
    {
        if (seconds < 60) return "under a minute";
        var minutes = seconds / 60;
        if (minutes < 90) return $"about {(int)Math.Round(minutes, MidpointRounding.AwayFromZero)} minutes";
        var hours = minutes / 60;
        if (hours < 10)
        {
            var half = Math.Round(hours * 2, MidpointRounding.AwayFromZero) / 2;
            return "about " + (half == Math.Round(half) ? ((int)half).ToString(CultureInfo.InvariantCulture) : half.ToString("0.0", CultureInfo.InvariantCulture)) + " hours";
        }
        return $"about {(int)Math.Round(hours, MidpointRounding.AwayFromZero)} hours";
    }

    /// A rolling speed: the new measurement counts for a quarter, so one slow line (the model
    /// loading) doesn't swing it.
    public static double Blend(double? old, double @new) => old is { } o ? o * 0.75 + @new * 0.25 : @new;

    /// "150 MB", "5 GB".
    public static string SizeText(double gb) => gb < 1 ? $"{(int)Math.Round(gb * 1000)} MB" : $"{(int)Math.Round(gb)} GB";

    static JsonNode? Parse(byte[] data)
    {
        try { return JsonNode.Parse(data); }
        catch (System.Text.Json.JsonException) { return null; }
    }

    static string? Str(JsonObject o, string key) => o[key] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;
    static bool Bool(JsonObject o, string key) => o[key] is JsonValue v && v.TryGetValue<bool>(out var b) && b;
}
