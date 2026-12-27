using System.Net;
using System.Text;
using System.Text.Json.Nodes;
using Avalonia.Controls;
using Avalonia.Headless.XUnit;
using Avalonia.LogicalTree;
using Avalonia.Threading;
using Xunit;
using InnerVoice.App.Document;
using InnerVoice.App.Export;
using InnerVoice.App.Speech;
using InnerVoice.App.Windows;
using InnerVoice.Core;
using InnerVoice.Core.Speech;

namespace InnerVoice.App.Tests;

/// VoiceStudio against a fake server (the Mac's SelfTestVoiceStudio and FakeVoiceStudio): off
/// by default with nothing sent, one switch turns the whole feature on and off, only allowed
/// models speak, and a VoiceStudio set to a non-commercial model is refused without sending
/// the line.
[Collection("Model choice")]
public class VoiceStudioAppTests
{
    /// A stand-in for VoiceStudio's server on 127.0.0.1:3900.
    sealed class FakeVoiceStudio : HttpMessageHandler
    {
        public List<string> Requests { get; } = [];
        public HashSet<string> Hosts { get; } = [];
        public List<JsonObject> Speech { get; } = [];
        public List<string> Installs { get; } = [];
        public List<string> Sidecars { get; } = [];
        public HashSet<string> Installed { get; } = [];
        public bool VoxcpmEngine;
        public (string Backend, string? Model) Active = ("omnivoice", "k2-fsa/OmniVoice");
        public bool RefuseSelect;
        public bool Down;

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            var uri = request.RequestUri!;
            var path = uri.AbsolutePath;
            lock (Requests) Requests.Add(request.Method.Method + " " + path);
            lock (Hosts) Hosts.Add(uri.Host + ":" + uri.Port);
            if (Down) throw new HttpRequestException("Connection refused");
            JsonObject Body() => request.Content is null ? [] : JsonNode.Parse(request.Content.ReadAsStringAsync(ct).Result) as JsonObject ?? [];
            HttpResponseMessage Json(JsonNode node) => new(HttpStatusCode.OK) { Content = new StringContent(node.ToJsonString(), Encoding.UTF8, "application/json") };
            await Task.Yield();
            switch (path)
            {
                case "/health": return Json(new JsonObject { ["status"] = "ok", ["version"] = "9.9.9" });
                case "/models":
                    var models = new JsonArray
                    {
                        new JsonObject
                        {
                            ["repo_id"] = "k2-fsa/OmniVoice", ["installed"] = true, ["incomplete"] = false,
                            ["license_info"] = new JsonObject { ["license"] = "CC-BY-NC", ["license_category"] = "noncommercial", ["commercial_inference"] = "restricted" },
                        },
                    };
                    foreach (var m in VoiceStudioTTS.Allowed)
                        models.Add(new JsonObject
                        {
                            ["repo_id"] = m.Repo, ["installed"] = Installed.Contains(m.Repo), ["incomplete"] = false,
                            ["license_info"] = new JsonObject { ["license"] = "apache-2.0", ["license_category"] = "permissive", ["commercial_inference"] = "unknown" },
                        });
                    return Json(new JsonObject { ["models"] = models });
                case "/models/install":
                    var repo = (string?)Body()["repo_id"] ?? "";
                    Installs.Add(repo);
                    Installed.Add(repo);
                    return Json(new JsonObject { ["status"] = "install_started" });
                case "/models/install/status": return Json(new JsonObject { ["jobs"] = new JsonArray() });
                case "/engines/sidecar/voxcpm2/install":
                    Sidecars.Add("voxcpm2");
                    VoxcpmEngine = true;
                    return Json(new JsonObject { ["status"] = "started" });
                case "/engines/tts":
                    return Json(new JsonObject
                    {
                        ["active"] = Active.Backend, ["active_model"] = Active.Model,
                        ["backends"] = new JsonArray(
                            new JsonObject { ["id"] = "voxcpm2", ["available"] = VoxcpmEngine },
                            new JsonObject { ["id"] = "omnivoice", ["available"] = true }),
                    });
                case "/engines/select":
                    var b = Body();
                    if (!RefuseSelect) Active = ((string?)b["backend_id"] ?? "", (string?)b["model_id"]);
                    return Json(new JsonObject { ["active"] = Active.Backend });
                case "/v1/audio/speech":
                    lock (Speech) Speech.Add(Body());
                    // 3 s of a quiet tone, raw 16-bit PCM at 24 kHz.
                    var pcm = new byte[24_000 * 3 * 2];
                    for (int i = 0; i < 24_000 * 3; i++) BitConverter.TryWriteBytes(pcm.AsSpan(i * 2), (short)(Math.Sin(i * 0.05) * 3000));
                    return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(pcm) };
                default:
                    return new HttpResponseMessage(HttpStatusCode.NotFound) { Content = new StringContent("""{"detail":"Not Found"}""") };
            }
        }
    }

    static void Pump()
    {
        for (int i = 0; i < 5; i++) Dispatcher.UIThread.RunJobs();
    }

    static SpeechRequest Request(string voiceID = "voxcpm:narrator-f") => new()
    {
        Text = "Test line for the studio.", Choice = new VoiceChoice(VoiceEngine.VoiceStudio, voiceID), Tone = Tone.Neutral, Kind = LineKind.Spoken,
    };

    [AvaloniaFact]
    public async Task OffByDefaultLicensedModelsOnlyAndOneSwitch()
    {
        VoiceSetup.Start();
        var fake = new FakeVoiceStudio();
        VoiceStudioVoices.TestHttp = new HttpClient(fake);
        var vs = VoiceStudioVoices.Shared;
        vs.ResetForTests();
        var wasWindows = VoiceStudioTTS.WindowsBuild;
        // VoiceStudio for Windows: Kokoro isn't in it (Apple silicon only), VoxCPM2 is.
        VoiceStudioTTS.WindowsBuild = true;
        var switches = EngineSwitches.Shared;
        var renderer = SpeechRenderer.Shared;
        Pump();
        try
        {
            // Off by default: not offered, no voices, nothing sent, not even a status check.
            Assert.False(vs.IsEnabled);
            Assert.False(switches.IsOn(VoiceEngine.VoiceStudio));
            Assert.DoesNotContain(VoiceEngine.VoiceStudio, switches.Choices);
            Assert.Empty(switches.VoicesFor(VoiceEngine.VoiceStudio));
            await vs.Refresh();
            var off = await Assert.ThrowsAsync<SpeechException>(() => vs.Render(Request(), default));
            Assert.Contains("turned off", off.Message);
            await Assert.ThrowsAsync<SpeechException>(() => renderer.Render(Request()));
            Assert.Empty(fake.Requests);

            // On, but nothing set up yet: still not offered.
            vs.SetEnabled(true);
            await vs.Refresh();
            Pump();
            Assert.Equal("9.9.9", Assert.IsType<VoiceStudioVoices.StudioStatus.Running>(vs.Status).Version);
            Assert.False(switches.IsOn(VoiceEngine.VoiceStudio));
            Assert.Empty(vs.ReadyModels);
            Assert.True(vs.NeedsSetUp);
            // The Voices menu names it as not set up, instead of leaving it out.
            var engines = new InnerVoice.App.Pages.VoicesPage(ProjectDocument.Unsaved(TestApp.Sample()), new InnerVoice.App.Pages.Workspace()).Toolbar.GetLogicalDescendants().OfType<ComboBox>().First();
            Assert.Contains(engines.Items.OfType<ComboBoxItem>(), i => i.Content as string == "VoiceStudio (Not Set Up)");
            // Grouped under headings that can't be picked; the engine in use is selected.
            Assert.Contains(engines.Items.OfType<ComboBoxItem>(), i => i is { Content: "On This PC", IsEnabled: false });
            Assert.Equal(VoiceEngine.Apple, (engines.SelectedItem as ComboBoxItem)?.Tag);

            // Kokoro isn't in VoiceStudio for Windows: Set Up refuses it without sending anything.
            int sentBefore = fake.Requests.Count;
            var kokoro = await Assert.ThrowsAsync<SpeechException>(() => vs.Install(VoiceStudioTTS.Kokoro, _ => { }));
            Assert.Contains("isn’t in VoiceStudio for Windows", kokoro.Message);
            Assert.Equal(sentBefore, fake.Requests.Count);

            // Set Up: VoxCPM2's engine, then the model, then it's chosen in VoiceStudio.
            var steps = new List<string>();
            await vs.Install(VoiceStudioTTS.VoxCPM2, steps.Add);
            Pump();
            Assert.Equal(["voxcpm2"], fake.Sidecars);
            Assert.Equal(["openbmb/VoxCPM2"], fake.Installs);
            Assert.Equal(("voxcpm2", "openbmb/VoxCPM2"), fake.Active);
            Assert.Contains(fake.Requests, r => r == "POST /engines/select");
            Assert.Contains(steps, s => s.StartsWith("Downloading VoxCPM2"));
            Assert.Equal(new HashSet<string> { "openbmb/VoxCPM2" }, vs.ReadyModels);

            // Once set up: offered, with VoxCPM2's eight voices, each with its speed.
            Assert.True(switches.IsOn(VoiceEngine.VoiceStudio));
            Assert.Contains(VoiceEngine.VoiceStudio, switches.Choices);
            var voices = switches.VoicesFor(VoiceEngine.VoiceStudio);
            Assert.Equal(VoiceStudioTTS.VoxcpmVoices.Count, voices.Count);
            Assert.All(voices, v => Assert.Contains("real time", v.Detail));

            // A book speaks with it: casting gives every speaking character a VoiceStudio voice.
            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            doc.Change("Purpose", p => { p.Settings.Purpose = ProjectPurpose.AiVoices; });
            doc.SetVoiceEngine(VoiceEngine.VoiceStudio);
            Assert.Equal(VoiceEngine.VoiceStudio, doc.Project.EngineInUse());
            var speaking = doc.Project.Characters.Where(c => (doc.Index.StatsFor(c.Id)?.Lines ?? 0) > 0).ToList();
            Assert.NotEmpty(speaking);
            Assert.All(speaking, c => Assert.Equal(VoiceEngine.VoiceStudio, c.Voice(VoiceEngine.VoiceStudio)?.Choice.Engine));

            // A line goes to VoiceStudio naming VoxCPM2's engine (never "tts-1"), as PCM, with
            // the voice's description and seed; the audio plays; the speed is measured.
            var segs = SpeechScript.Segments([0], doc.Project, doc.Index, includeNarration: true);
            var lines = segs.Where(s => s.LineID is not null).Take(3).ToList();
            renderer.ClearCache();
            var r = VoiceSetup.Resolver(doc);
            var req = r.RequestFor(lines[0])!;
            Assert.False(req.CloudAllowed);
            var audio = await renderer.Render(req);
            Pump();
            var body = fake.Speech[^1];
            Assert.Equal("voxcpm2", (string?)body["model"]);
            Assert.Equal("pcm", (string?)body["response_format"]);
            Assert.Equal("default", (string?)body["voice"]);
            Assert.Equal(VoiceStudioTTS.Seed(req.Choice.VoiceID), (int?)body["seed"]);
            Assert.False(string.IsNullOrEmpty((string?)body["description"]));
            Assert.Contains(lines[0].Text.Trim()[..Math.Min(6, lines[0].Text.Trim().Length)], (string?)body["input"] ?? "");
            Assert.All(fake.Speech, s => Assert.NotEqual("tts-1", (string?)s["model"]));
            Assert.True(SpeechAudio.Seconds(audio) > 2);
            Assert.True(vs.IsMeasured(VoiceStudioTTS.VoxCPM2));
            Assert.True(vs.Speed(VoiceStudioTTS.VoxCPM2) > 0);
            Assert.Equal(["127.0.0.1:3900"], fake.Hosts);

            // A thought gets VoxCPM2's inward instruction.
            fake.Speech.Clear();
            await vs.Render(Request() with { Kind = LineKind.Thought }, default);
            Assert.Equal("Speak softly and inwardly, as a private thought.", (string?)fake.Speech.Single()["instruct"]);

            // Export Audio: the making time at this PC's speed.
            var estimate = AudioExportWindow.StudioTimeText(new Dictionary<string, long> { ["openbmb/VoxCPM2"] = 54_000 })!.Value;
            Assert.Contains("of audio with VoiceStudio takes", estimate.Text);
            Assert.Contains("VoxCPM2,", estimate.Text);
            Assert.Null(AudioExportWindow.StudioTimeText(new Dictionary<string, long>()));
            var counted = AudioExportWindow.StudioCharactersNeeded(AudioExporter.Parts(doc.Project, doc.Index, [0], true, false, true, r, null), r, renderer);
            Assert.True(counted.GetValueOrDefault("openbmb/VoxCPM2") > 0);
            Assert.False(counted.ContainsKey("mlx-community/Kokoro-82M-bf16"));

            // VoiceStudio switched to a non-commercial model, and won't switch back: refused,
            // with how to fix it, and the line isn't sent.
            fake.Active = ("omnivoice", "k2-fsa/OmniVoice");
            fake.RefuseSelect = true;
            vs.ForgetChecks();
            renderer.ClearCache();
            int spoken = fake.Speech.Count;
            var refused = await Assert.ThrowsAsync<SpeechException>(() => renderer.Render(r.RequestFor(lines[^1])!));
            Assert.Contains("sell", refused.Message);
            Assert.Contains("k2-fsa/OmniVoice", refused.Message);
            Assert.Equal(spoken, fake.Speech.Count);
            fake.RefuseSelect = false;

            // VoiceStudio closed.
            fake.Down = true;
            vs.ForgetChecks();
            renderer.ClearCache();
            var closed = await Assert.ThrowsAsync<SpeechException>(() => renderer.Render(r.RequestFor(lines[^1])!));
            Assert.Contains("isn’t running", closed.Message);
            fake.Down = false;

            // Set Up made VoiceStudio the default for new books (as the Mac's sheet does).
            switches.SetDefault(VoiceEngine.VoiceStudio);

            // The one switch turns everything off: not offered, the book falls back but keeps
            // its choice, new books don't start with it, and nothing is sent.
            vs.SetEnabled(false);
            Pump();
            int before = fake.Requests.Count;
            renderer.ClearCache();
            var after = VoiceSetup.Resolver(doc);
            foreach (var seg in lines) try { if (after.RequestFor(seg) is { } q) await renderer.Render(q); } catch (SpeechException) { }
            try { await vs.Render(Request(), default); } catch (SpeechException) { }
            await vs.Refresh();
            Assert.DoesNotContain(VoiceEngine.VoiceStudio, switches.Choices);
            Assert.NotEqual(VoiceEngine.VoiceStudio, doc.Project.EngineInUse());
            Assert.NotEqual(VoiceEngine.VoiceStudio, after.Engine);
            Assert.Empty(switches.VoicesFor(VoiceEngine.VoiceStudio));
            Assert.Equal(before, fake.Requests.Count);
            Assert.Equal(VoiceEngine.VoiceStudio, doc.Project.Settings.Engine);
            Assert.NotEqual(VoiceEngine.VoiceStudio, switches.StartingEngine);
            doc.Change("Mixed", p => { p.Settings.VoiceEngine = VoiceEngine.Mixed; });
            Assert.Equal(VoiceEngine.Apple, doc.Project.EngineInUse());
            doc.SetVoiceEngine(VoiceEngine.VoiceStudio);

            // Turning it back on brings the book's VoiceStudio voices back.
            vs.SetEnabled(true);
            Assert.Equal(VoiceEngine.VoiceStudio, doc.Project.EngineInUse());
            vs.SetEnabled(false);
        }
        finally
        {
            vs.ResetForTests();
            switches.SetDefault(VoiceEngine.Apple);
            VoiceStudioTTS.WindowsBuild = wasWindows;
            VoiceStudioVoices.TestHttp = null;
            renderer.ClearCache();
            Pump();
        }
    }

    [AvaloniaFact]
    public async Task KokoroOnTheMacBuildIsTheFastOne()
    {
        VoiceSetup.Start();
        var fake = new FakeVoiceStudio();
        VoiceStudioVoices.TestHttp = new HttpClient(fake);
        var vs = VoiceStudioVoices.Shared;
        vs.ResetForTests();
        var wasWindows = VoiceStudioTTS.WindowsBuild;
        VoiceStudioTTS.WindowsBuild = false;
        try
        {
            vs.SetEnabled(true);
            await vs.Install(VoiceStudioTTS.Kokoro, _ => { });
            Assert.Empty(fake.Sidecars);
            Assert.Equal(("mlx-audio", "mlx-community/Kokoro-82M-bf16"), fake.Active);
            await vs.Render(Request("kokoro:af_heart"), default);
            var body = fake.Speech.Single();
            Assert.Equal("mlx-audio", (string?)body["model"]);
            Assert.Equal("af_heart", (string?)body["voice"]);
            Assert.Null(body["instruct"]);
            // Kokoro's typical speed is fast: the estimate says so.
            var estimate = AudioExportWindow.StudioTimeText(new Dictionary<string, long> { ["mlx-community/Kokoro-82M-bf16"] = 540_000 })!.Value;
            Assert.True(estimate.Fast);
            Assert.StartsWith("⚡ Making about 10 hours of audio with VoiceStudio takes", estimate.Text);
            Assert.Contains("Kokoro", vs.EngineSummary);
        }
        finally
        {
            vs.ResetForTests();
            VoiceStudioTTS.WindowsBuild = wasWindows;
            VoiceStudioVoices.TestHttp = null;
            Pump();
        }
    }

    [AvaloniaFact]
    public void SettingsShowTheSwitchAndTheSetUpWindow()
    {
        VoiceSetup.Start();
        var vs = VoiceStudioVoices.Shared;
        vs.ResetForTests();
        var wasWindows = VoiceStudioTTS.WindowsBuild;
        VoiceStudioTTS.WindowsBuild = true;
        try
        {
            // The Set Up window: Kokoro shown (with its speed and Fastest) but not offered on
            // Windows; VoxCPM2 can be chosen; the license note.
            var dialog = SettingsWindow.VoiceStudioSetupDialog();
            var texts = dialog.GetLogicalDescendants().OfType<TextBlock>().Select(t => t.Text ?? "").ToList();
            Assert.Contains(texts, t => t.Contains("Not in VoiceStudio for Windows yet"));
            Assert.Contains("Fastest", texts);
            Assert.Contains(texts, t => t.Contains("16× faster than real time"));
            Assert.Contains("Audio you can sell", texts);
            var boxes = dialog.GetLogicalDescendants().OfType<CheckBox>().ToList();
            Assert.Equal(2, boxes.Count);
            Assert.False(boxes[0].IsEnabled);
            Assert.True(boxes[1].IsEnabled);
            Assert.True(boxes[1].IsChecked);
            Assert.DoesNotContain(dialog.GetLogicalDescendants().OfType<Button>(), b => b.Content is "Download and Set Up" && b.IsEnabled);
        }
        finally
        {
            VoiceStudioTTS.WindowsBuild = wasWindows;
            vs.ResetForTests();
            Pump();
        }
    }
}
