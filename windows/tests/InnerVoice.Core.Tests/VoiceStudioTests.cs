using System.Text;
using System.Text.Json.Nodes;

namespace InnerVoice.Core.Tests;

/// VoiceStudioTTS, the shapes the Mac's Kit uses (Sources/InnerVoiceKit/VoiceStudioTTS.swift):
/// only the allowed (Apache-2.0) models, the engine always named, PCM back, the same seeds,
/// designs and tone instructions, and the speed words.
public class VoiceStudioTTSTests
{
    static JsonObject Body(string text, string voiceID, string? design, Tone tone, LineKind? kind) =>
        (JsonObject)JsonNode.Parse(VoiceStudioTTS.RequestBody(text, voiceID, design, tone, kind)!)!;

    [Fact]
    public void EngineIdAndTitle()
    {
        Assert.Equal("voicestudio", VoiceEngine.VoiceStudio.Raw());
        Assert.Equal(VoiceEngine.VoiceStudio, VoiceEngines.FromFile("voicestudio"));
        Assert.Equal("VoiceStudio", VoiceEngine.VoiceStudio.Title());
        Assert.False(VoiceEngine.VoiceStudio.IsCloud());
        Assert.True(VoiceEngine.VoiceStudio.NeedsSetUp());
        Assert.Contains(VoiceEngine.VoiceStudio, VoiceEngines.Engines);
    }

    [Fact]
    public void OnlyCommerciallyUsableModels()
    {
        Assert.Equal(["mlx-community/Kokoro-82M-bf16", "openbmb/VoxCPM2"], VoiceStudioTTS.Allowed.Select(m => m.Repo));
        Assert.All(VoiceStudioTTS.Allowed, m => Assert.Equal("Apache-2.0", m.License));
        Assert.Equal(VoiceStudioTTS.Kokoro, VoiceStudioTTS.ModelFor("kokoro:af_heart"));
        Assert.Equal(VoiceStudioTTS.VoxCPM2, VoiceStudioTTS.ModelFor("voxcpm:narrator-f"));
        Assert.Null(VoiceStudioTTS.ModelFor("omnivoice:default"));
        // A voice from another model never gets a request body.
        Assert.Null(VoiceStudioTTS.RequestBody("Hi.", "omnivoice:default", null, Tone.Neutral, LineKind.Spoken));
        Assert.Equal("http://127.0.0.1:3900/", VoiceStudioTTS.Host);
    }

    [Fact]
    public void KokoroIsMacOnlyInVoiceStudio()
    {
        var was = VoiceStudioTTS.WindowsBuild;
        try
        {
            VoiceStudioTTS.WindowsBuild = true;
            Assert.Equal([VoiceStudioTTS.VoxCPM2], VoiceStudioTTS.AllowedHere);
            VoiceStudioTTS.WindowsBuild = false;
            Assert.Equal(VoiceStudioTTS.Allowed, VoiceStudioTTS.AllowedHere);
        }
        finally { VoiceStudioTTS.WindowsBuild = was; }
    }

    [Fact]
    public void Voices()
    {
        Assert.Equal(27, VoiceStudioTTS.KokoroVoices.Count);
        Assert.Equal(8, VoiceStudioTTS.VoxcpmVoices.Count);
        var heart = VoiceStudioTTS.KokoroVoices[0];
        Assert.Equal(("kokoro:af_heart", "Heart", Gender.Female, "American", 3, "Warm, natural · Kokoro"),
            (heart.VoiceID, heart.Name, heart.Gender, heart.Accent, heart.Quality, heart.Detail));
        var george = VoiceStudioTTS.KokoroVoices.Single(v => v.VoiceID == "kokoro:bm_george");
        Assert.True(george is { Gender: Gender.Male, Accent: "British" });
        Assert.Equal("Kokoro", VoiceStudioTTS.KokoroVoices.Single(v => v.VoiceID == "kokoro:af_sky").Detail);
        var grand = VoiceStudioTTS.VoxcpmVoices.Single(v => v.VoiceID == "voxcpm:older-f");
        Assert.True(grand is { Name: "Grand Dame", Age: VoiceAge.Older, Accent: "British", Detail: "Designed voice · VoxCPM2" });
        Assert.Equal("older woman in her seventies, rich and commanding, cultured British accent", grand.Choice.Design);
        Assert.Equal(8, VoiceStudioTTS.Voices(new HashSet<string> { "openbmb/VoxCPM2" }).Count);
        Assert.Equal(35, VoiceStudioTTS.Voices(VoiceStudioTTS.Allowed.Select(m => m.Repo).ToHashSet()).Count);
        Assert.Empty(VoiceStudioTTS.Voices(new HashSet<string>()));
    }

    [Fact]
    public void SeedsMatchTheMac()
    {
        // From the Mac's VoiceStudioTTS.seed (FNV-1a), run on 2026-12-06.
        Assert.Equal(57885, VoiceStudioTTS.Seed("kokoro:af_heart"));
        Assert.Equal(17541, VoiceStudioTTS.Seed("voxcpm:narrator-f"));
        Assert.Equal(81329, VoiceStudioTTS.Seed("voxcpm:soft-m"));
    }

    [Fact]
    public void KokoroRequestNamesTheEngine()
    {
        var b = Body("Hello there.", "kokoro:af_heart", null, Tone.Angry, LineKind.Spoken);
        Assert.Equal("mlx-audio", (string?)b["model"]);
        Assert.Equal("af_heart", (string?)b["voice"]);
        Assert.Equal("pcm", (string?)b["response_format"]);
        Assert.Equal("Hello there.", (string?)b["input"]);
        Assert.Equal(57885, (int?)b["seed"]);
        Assert.Null(b["instruct"]);
        Assert.Null(b["description"]);
    }

    [Fact]
    public void VoxcpmRequestSendsDesignSeedAndTone()
    {
        var design = VoiceStudioTTS.VoxcpmVoices[0].Design;
        var b = Body("Go!", "voxcpm:narrator-f", design, Tone.Excited, LineKind.Spoken);
        Assert.Equal("voxcpm2", (string?)b["model"]);
        Assert.Equal("default", (string?)b["voice"]);
        Assert.Equal(design, (string?)b["description"]);
        Assert.Equal("Speak with excitement and energy.", (string?)b["instruct"]);
        Assert.Equal(17541, (int?)b["seed"]);
        // Keys sorted, as the Mac sends them; never "tts-1".
        Assert.Equal(["description", "input", "instruct", "model", "response_format", "seed", "voice"], b.Select(p => p.Key));
        Assert.DoesNotContain("tts-1", Encoding.UTF8.GetString(VoiceStudioTTS.RequestBody("x", "voxcpm:soft-m", null, Tone.Neutral, null)!));
        Assert.Null(Body("Hm.", "voxcpm:soft-m", null, Tone.Neutral, LineKind.Spoken)["instruct"]);
    }

    [Fact]
    public void Instructions()
    {
        Assert.Equal("Speak softly and inwardly, as a private thought.", VoiceStudioTTS.Instruction(Tone.Angry, LineKind.Thought));
        Assert.Null(VoiceStudioTTS.Instruction(Tone.Neutral, LineKind.Spoken));
        Assert.Equal("Whisper.", VoiceStudioTTS.Instruction(Tone.Whispered, null));
        Assert.All(Enum.GetValues<Tone>().Where(t => t != Tone.Neutral), t => Assert.NotNull(VoiceStudioTTS.Instruction(t, LineKind.Spoken)));
    }

    [Fact]
    public void ReadsVoiceStudiosAnswers()
    {
        var models = """
            {"models":[
              {"repo_id":"k2-fsa/OmniVoice","installed":true,"incomplete":false,"license_info":{"license":"CC-BY-NC","license_category":"noncommercial","commercial_inference":"restricted"}},
              {"repo_id":"mlx-community/Kokoro-82M-bf16","installed":true,"incomplete":false,"license_info":{"license":"apache-2.0","license_category":"permissive","commercial_inference":"unknown"}},
              {"repo_id":"openbmb/VoxCPM2","installed":true,"incomplete":true,"license_info":{"license":"apache-2.0","license_category":"permissive","commercial_inference":"restricted"}}
            ]}
            """u8.ToArray();
        var catalog = VoiceStudioTTS.Catalog(models);
        Assert.Equal(2, catalog.Count);
        Assert.DoesNotContain("k2-fsa/OmniVoice", catalog.Keys);
        Assert.Equal(new VoiceStudioTTS.CatalogEntry(true, false, "apache-2.0", false), catalog["mlx-community/Kokoro-82M-bf16"]);
        Assert.True(catalog["openbmb/VoxCPM2"] is { Incomplete: true, NonCommercial: true });
        Assert.Empty(VoiceStudioTTS.Catalog("not json"u8.ToArray()));

        var omni = """{"active":"omnivoice","active_model":"k2-fsa/OmniVoice","backends":[{"id":"voxcpm2","available":true},{"id":"mlx-audio","available":false}]}"""u8.ToArray();
        Assert.Equal(("omnivoice", "k2-fsa/OmniVoice"), VoiceStudioTTS.Active(omni));
        Assert.False(VoiceStudioTTS.IsActive(VoiceStudioTTS.Kokoro, omni));
        Assert.False(VoiceStudioTTS.IsActive(VoiceStudioTTS.VoxCPM2, omni));
        Assert.True(VoiceStudioTTS.BackendAvailable(omni, "voxcpm2"));
        Assert.False(VoiceStudioTTS.BackendAvailable(omni, "mlx-audio"));
        Assert.False(VoiceStudioTTS.BackendAvailable(omni, "kokoro"));
        // VoxCPM2's engine may report no model; Kokoro's must name it.
        Assert.True(VoiceStudioTTS.IsActive(VoiceStudioTTS.VoxCPM2, """{"active":"voxcpm2","active_model":null}"""u8.ToArray()));
        Assert.False(VoiceStudioTTS.IsActive(VoiceStudioTTS.Kokoro, """{"active":"mlx-audio","active_model":null}"""u8.ToArray()));
        Assert.False(VoiceStudioTTS.IsActive(VoiceStudioTTS.Kokoro, """{"active":"mlx-audio","active_model":"mlx-community/Llama-OuteTTS-1.0-1B-4bit"}"""u8.ToArray()));
        Assert.True(VoiceStudioTTS.IsActive(VoiceStudioTTS.Kokoro, """{"active":"mlx-audio","active_model":"mlx-community/Kokoro-82M-bf16"}"""u8.ToArray()));
    }

    [Fact]
    public void SpeedWords()
    {
        Assert.Equal("16× faster than real time", VoiceStudioTTS.SpeedLabel(16));
        Assert.Equal("3× faster than real time", VoiceStudioTTS.SpeedLabel(2.5));
        Assert.Equal("About real time", VoiceStudioTTS.SpeedLabel(1));
        Assert.Equal("Slower than real time", VoiceStudioTTS.SpeedLabel(0.5));
        Assert.True(VoiceStudioTTS.IsFast(16));
        Assert.False(VoiceStudioTTS.IsFast(1));
        Assert.Equal("under a minute", VoiceStudioTTS.DurationText(59));
        Assert.Equal("about 38 minutes", VoiceStudioTTS.DurationText(38 * 60));
        Assert.Equal("about 2.5 hours", VoiceStudioTTS.DurationText(2.4 * 3600));
        Assert.Equal("about 2 hours", VoiceStudioTTS.DurationText(2.1 * 3600));
        Assert.Equal("about 10 hours", VoiceStudioTTS.DurationText(10.2 * 3600));
        // A 10-hour book (540,000 characters) at 16×: well under an hour.
        Assert.Equal("about 38 minutes", VoiceStudioTTS.DurationText(VoiceStudioTTS.MakingSeconds(540_000, 16)));
        Assert.Equal(10, VoiceStudioTTS.Blend(null, 10));
        Assert.Equal(12.5, VoiceStudioTTS.Blend(10, 20));
        Assert.Equal("150 MB", VoiceStudioTTS.SizeText(0.15));
        Assert.Equal("5 GB", VoiceStudioTTS.SizeText(5));
    }
}
