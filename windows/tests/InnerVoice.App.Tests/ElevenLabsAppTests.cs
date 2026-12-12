using System.Net;
using System.Text;
using System.Text.Json.Nodes;
using Avalonia.Headless;
using Avalonia.Headless.XUnit;
using Avalonia.Threading;
using Xunit;
using InnerVoice.App.Document;
using InnerVoice.App.Speech;
using InnerVoice.App.Windows;
using InnerVoice.Core;
using InnerVoice.Core.Speech;

namespace InnerVoice.App.Tests;

/// ElevenLabs against a fake server (the Mac's FakeElevenLabs): nothing is sent without a key,
/// the narrator's yes and the book's own allowance; lines carry eleven_v4 and the audio tags;
/// cloning sends only the recordings and the name; usage is counted.
[Collection("Model choice")]
public class ElevenLabsAppTests
{
    const string ModelsJson = """[{"model_id":"eleven_flash_v2_5","name":"Eleven Flash v2.5","can_do_text_to_speech":true,"model_rates":{"character_cost_multiplier":0.5}},{"model_id":"eleven_v4","name":"Eleven v4","can_do_text_to_speech":true,"model_rates":{"character_cost_multiplier":1.0}}]""";

    sealed class FakeElevenLabs : HttpMessageHandler
    {
        public List<(HttpMethod Method, string Path, string Body)> Sent { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            var body = request.Content is null ? "" : await request.Content.ReadAsStringAsync(ct);
            var path = request.RequestUri!.PathAndQuery;
            Assert.Equal("api.elevenlabs.io", request.RequestUri.Host);
            Assert.True(request.Headers.Contains("xi-api-key"));
            lock (Sent) Sent.Add((request.Method, path, body));
            string json;
            if (path.StartsWith("/v1/text-to-speech/"))
            {
                // Half a second of a 220 Hz tone, 16-bit PCM at 24 kHz.
                var pcm = new byte[24000];
                for (int i = 0; i < 12000; i++)
                {
                    short s = (short)(8000 * Math.Sin(2 * Math.PI * 220 * i / 24000.0));
                    pcm[2 * i] = (byte)s;
                    pcm[2 * i + 1] = (byte)(s >> 8);
                }
                return new HttpResponseMessage(HttpStatusCode.OK) { Content = new ByteArrayContent(pcm) };
            }
            if (path.StartsWith("/v1/user/subscription"))
                json = """{"tier":"starter","character_count":1200,"character_limit":30000,"can_use_instant_voice_cloning":true,"voice_slots_used":2,"voice_limit":10}""";
            else if (path.StartsWith("/v2/voices"))
                json = """{"voices":[{"voice_id":"prem1","name":"Rachel - calm narrator","category":"premade","labels":{"gender":"female","age":"young","accent":"american","description":"calm"}},{"voice_id":"mine1","name":"Grandad","category":"cloned","labels":{}}],"has_more":false}""";
            else if (path == "/v1/voices/add") json = """{"voice_id":"clone2"}""";
            else if (path == "/v1/text-to-voice/design") json = """{"previews":[{"generated_voice_id":"gen1"}]}""";
            else if (path == "/v1/text-to-voice") json = """{"voice_id":"designed1"}""";
            else if (path == "/v1/models") json = ModelsJson;
            else json = "{}";
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(json, Encoding.UTF8, "application/json") };
        }
    }

    static void Pump()
    {
        for (int i = 0; i < 5; i++) Dispatcher.UIThread.RunJobs();
    }

    static FakeElevenLabs Start()
    {
        var fake = new FakeElevenLabs();
        ElevenLabsEngine.TestHttp = new HttpClient(fake);
        ElevenLabsEngine.Shared.Disconnect();
        Pump();
        return fake;
    }

    static SpeechRequest Request(bool allowed) => new()
    {
        Text = "Not here.", Choice = new VoiceChoice(VoiceEngine.Elevenlabs, "prem1"), Tone = Tone.Sad, Kind = LineKind.Spoken,
        Delivery = "barely audible", Sound = VocalSound.Sigh, CloudAllowed = allowed, UsageBook = "Placeholder Book|1",
    };

    [AvaloniaFact]
    public async Task NothingIsSentWithoutKeyConsentAndTheBooksYes()
    {
        var fake = Start();
        var eleven = ElevenLabsEngine.Shared;
        try
        {
            Assert.False(eleven.IsSetUp);
            await Assert.ThrowsAsync<SpeechException>(() => eleven.Render(Request(true), default));
            eleven.Save("xi-test-key", consent: false);
            Assert.False(eleven.IsSetUp);
            await Assert.ThrowsAsync<SpeechException>(() => eleven.Render(Request(true), default));
            eleven.Save("xi-test-key", consent: true);
            Assert.True(eleven.IsSetUp);
            // The book hasn't allowed ElevenLabs: still nothing leaves.
            var refused = await Assert.ThrowsAsync<SpeechException>(() => eleven.Render(Request(false), default));
            Assert.Contains("hasn’t been allowed", refused.Message);
            Assert.Empty(fake.Sent);
            // A book that hasn't said yes keeps ElevenLabs chosen, but nothing plays until it does.
            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            doc.Change("Purpose", p => { p.Settings.Purpose = ProjectPurpose.AiVoices; p.Settings.VoiceEngine = VoiceEngine.Elevenlabs; });
            Assert.Equal(VoiceEngine.Elevenlabs, doc.Project.EngineInUse());
            Assert.True(CloudGate.NeedsAsk(doc));
            Assert.False(await CloudGate.Allows(doc));
            Assert.False(CloudInUse.ElevenLabs(doc.Project));
            Assert.False(ElevenLabsEngine.CloningOffered(doc.Project));
            doc.SetCloudVoicesAllowed(true);
            Assert.Equal(VoiceEngine.Elevenlabs, doc.Project.EngineInUse());
            Assert.False(CloudGate.NeedsAsk(doc));
            Assert.True(CloudInUse.ElevenLabs(doc.Project));
            Assert.True(ElevenLabsEngine.CloningOffered(doc.Project));
            Assert.DoesNotContain(fake.Sent, s => s.Path.StartsWith("/v1/text-to-speech"));

            // Allowed: one request, eleven_v4, tone and hint in one bracket, then the sound.
            int before = CloudUsageStore.Shared.Records.Where(r => r.Service == CloudService.Elevenlabs).Sum(r => (int)r.Characters);
            var audio = await eleven.Render(Request(true), default);
            Pump();
            Assert.InRange(SpeechAudio.Seconds(audio), 0.45, 0.55);
            var (method, path, body) = Assert.Single(fake.Sent);
            Assert.Equal(HttpMethod.Post, method);
            Assert.Equal("/v1/text-to-speech/prem1?output_format=pcm_24000", path);
            var json = JsonNode.Parse(body)!;
            Assert.Equal("eleven_v4", (string?)json["model_id"]);
            Assert.Equal("[sad, barely audible] [sighs] Not here.", (string?)json["text"]);
            Assert.InRange((long)json["seed"]!, 0, 2_147_483_646);
            int after = CloudUsageStore.Shared.Records.Where(r => r.Service == CloudService.Elevenlabs).Sum(r => (int)r.Characters);
            Assert.Equal("[sad, barely audible] [sighs] Not here.".Length, after - before);
            Assert.Contains(CloudUsageStore.Shared.Records, r => r.Service == CloudService.Elevenlabs && r.Book == "Placeholder Book|1" && r.Model == "eleven_v4");
            // Narration gets no tone tag; a piece with no words isn't sent.
            Assert.Equal("Hello.", ElevenLabsEngine.TextFor(Request(true) with { Kind = null, Sound = null, Text = "Hello." }));
            Assert.False(ElevenLabsEngine.HasWords("[sad] …"));
        }
        finally
        {
            eleven.Disconnect();
            ElevenLabsEngine.TestHttp = null;
            Pump();
        }
    }

    [AvaloniaFact]
    public async Task VoicesClonesAndDesign()
    {
        var fake = Start();
        var eleven = ElevenLabsEngine.Shared;
        var wav = Path.Combine(Path.GetTempPath(), $"iv-clone-{Guid.NewGuid():N}.wav");
        WavFile.Write(wav, SpeechAudio.Silence(12));
        try
        {
            eleven.Save("xi-test-key", consent: true);
            var voices = await eleven.RefreshVoices();
            // Clones first, never castable; names shortened; labels read.
            Assert.Equal(["Grandad", "Rachel"], voices.Select(v => v.Name));
            Assert.True(voices[0].Cloned);
            Assert.Equal(Gender.Female, voices[1].Gender);
            Assert.Equal(["prem1"], VoiceInfo.Castable(voices).Select(v => v.VoiceID));

            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            doc.Change("Purpose", p => { p.Settings.Purpose = ProjectPurpose.AiVoices; p.Settings.VoiceEngine = VoiceEngine.Elevenlabs; });
            var mara = doc.Project.Characters.First(c => c.Name.StartsWith("Mara"));
            doc.Change("Notes", p => p.Character(mara.Id)!.VoiceNotes = "Bright and quick, a little breathless.");
            fake.Sent.Clear();

            // Designing: refused for a book that hasn't allowed ElevenLabs.
            await Assert.ThrowsAsync<SpeechException>(() => eleven.DesignVoice(doc.Project.Character(mara.Id)!, doc.Project, default));
            Assert.Empty(fake.Sent);
            doc.SetCloudVoicesAllowed(true);
            var designed = await eleven.DesignVoice(doc.Project.Character(mara.Id)!, doc.Project, default);
            Assert.Equal("designed1", designed.VoiceID);
            Assert.Equal(["/v1/text-to-voice/design", "/v1/text-to-voice"], fake.Sent.Select(s => s.Path));
            Assert.Contains("Bright and quick", fake.Sent[0].Body);
            Assert.Contains("eleven_ttv_v3", fake.Sent[0].Body);
            fake.Sent.Clear();

            // Cloning: nothing until the rights box; then only the name and the recordings.
            var window = new CloneVoiceWindow(doc);
            window.Show();
            Pump();
            window.AddRecordings([wav]);
            window.Prepare("Placeholder Voice", rights: false, useFor: mara.Id);
            await window.Clone();
            Assert.DoesNotContain(fake.Sent, s => s.Path == "/v1/voices/add");
            await Assert.ThrowsAsync<SpeechException>(() => eleven.CloneVoice("Placeholder Voice", [wav], rightsConfirmed: false, default));
            window.Prepare("Placeholder Voice", rights: true, useFor: mara.Id);
            await window.Clone();
            Pump();
            var add = Assert.Single(fake.Sent, s => s.Path == "/v1/voices/add");
            Assert.Contains("name=name", add.Body.Replace("\"", ""));
            Assert.Contains("Placeholder Voice", add.Body);
            Assert.Contains("filename=", add.Body);
            foreach (var p in doc.Project.Chapters.SelectMany(c => c.Paragraphs).Where(p => p.Text.Length > 20))
                Assert.DoesNotContain(p.Text, add.Body);
            Assert.Equal("clone2", doc.Project.Character(mara.Id)!.Voice(VoiceEngine.Elevenlabs)?.Choice.VoiceID);
            Assert.Contains(eleven.Clones, v => v.VoiceID == "clone2");
            window.Close();

            // Rename and delete reach the account.
            await eleven.RenameVoice("clone2", "Placeholder Two");
            Assert.Contains(eleven.Voices, v => v.Name == "Placeholder Two");
            await eleven.DeleteVoice("clone2");
            Assert.DoesNotContain(eleven.Voices, v => v.VoiceID == "clone2");
            Assert.Contains(fake.Sent, s => s.Method == HttpMethod.Delete && s.Path == "/v1/voices/clone2");

            // Settings › Voices with ElevenLabs connected.
            if (Environment.GetEnvironmentVariable("INNERVOICE_SNAP_DIR") is { } dir)
            {
                var settings = SettingsWindow.Show(null, "Voices");
                settings.Height = 2000;
                Pump();
                Directory.CreateDirectory(dir);
                settings.CaptureRenderedFrame()?.Save(Path.Combine(dir, "Settings-Voices-ElevenLabs.png"), (int?)null);
                settings.Close();
                Snap(SettingsWindow.ElevenLabsSetupDialog(), Path.Combine(dir, "ElevenLabsSetup.png"));
                var clone = new CloneVoiceWindow(doc);
                Snap(clone, Path.Combine(dir, "CloneVoice.png"));
            }
        }
        finally
        {
            File.Delete(wav);
            eleven.Disconnect();
            ElevenLabsEngine.TestHttp = null;
            Pump();
        }
    }

    static void Snap(Avalonia.Controls.Window w, string file)
    {
        w.Show();
        Pump();
        w.CaptureRenderedFrame()?.Save(file, (int?)null);
        w.Close();
    }

    [AvaloniaFact]
    public async Task ExportAudioEstimatesTheCredits()
    {
        var fake = Start();
        var eleven = ElevenLabsEngine.Shared;
        var cache = Path.Combine(Path.GetTempPath(), "iv-credits-" + Guid.NewGuid().ToString("N"));
        var shared = SpeechRenderer.Shared;
        SpeechRenderer.Shared = new SpeechRenderer(cache);
        try
        {
            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            doc.Change("Purpose", p => { p.Settings.Purpose = ProjectPurpose.AiVoices; p.Settings.VoiceEngine = VoiceEngine.Elevenlabs; });
            doc.SetCloudVoicesAllowed(true);
            // Not set up: no estimate, nothing asked.
            var w = new Export.AudioExportWindow(doc);
            await w.CreditsEstimate;
            Pump();
            Assert.Null(w.Credits);
            Assert.Empty(fake.Sent);
            w.Close();

            eleven.Save("xi-test-key", consent: true);
            await eleven.RefreshVoices();
            Pump();
            w = new Export.AudioExportWindow(doc);
            await w.CreditsEstimate;
            Pump();
            var c = Assert.NotNull(w.Credits);
            Assert.True(c.Needed > 0 && c.Lines > 0);
            Assert.Equal(28_800, c.Left);   // 30,000 less 1,200 used
            // Only the plan was asked: no book text left the PC.
            Assert.Single(fake.Sent, s => s.Path.StartsWith("/v1/user/subscription"));
            Assert.DoesNotContain(fake.Sent, s => s.Path.StartsWith("/v1/text-to-speech"));
            Assert.All(fake.Sent, s => Assert.Equal("", s.Body));
            w.Close();

            Assert.Equal(("About 1,234 ElevenLabs credits for 56 lines not made yet. Your plan has 28,800 left.", (string?)null),
                         Export.AudioExportWindow.CreditsText(1234, 56, 28_800));
            Assert.Equal("About 10 ElevenLabs credits for 1 line not made yet.", Export.AudioExportWindow.CreditsText(10, 1, null).Line);
            Assert.StartsWith("That’s more than your plan has left", Export.AudioExportWindow.CreditsText(30_000, 400, 28_800).Warning);
        }
        finally
        {
            SpeechRenderer.Shared = shared;
            try { Directory.Delete(cache, true); } catch { }
            eleven.Disconnect();
            ElevenLabsEngine.TestHttp = null;
        }
    }

    [AvaloniaFact]
    public async Task TheModelChoiceChangesWhatIsSentAndTheCacheKey()
    {
        var fake = Start();
        var eleven = ElevenLabsEngine.Shared;
        try
        {
            eleven.Save("xi-test-key", consent: true);
            await eleven.RefreshModels();
            Assert.Equal(["eleven_flash_v2_5", "eleven_v4"], eleven.Models.Select(m => m.Id).Order());
            Assert.Single(fake.Sent, s => s.Path == "/v1/models");
            Assert.Equal(ElevenLabsModel.DefaultId, eleven.ModelID);
            var v4Key = Request(true).CacheKey;
            // Flash: the plain line (no tags) under its own cache key, with half the credits.
            eleven.SetModel("eleven_flash_v2_5");
            Assert.False(eleven.CurrentModel.SupportsAudioTags);
            Assert.Equal(0.5, eleven.CurrentModel.CreditsPerCharacter);
            var flashText = ElevenLabsEngine.TextFor(Request(true), eleven.CurrentModel.SupportsAudioTags);
            Assert.DoesNotContain("[", flashText);
            Assert.NotEqual(v4Key, Request(true).CacheKey);
            await eleven.Render(Request(true), default);
            Pump();
            var json = JsonNode.Parse(Assert.Single(fake.Sent, s => s.Path.StartsWith("/v1/text-to-speech")).Body)!;
            Assert.Equal("eleven_flash_v2_5", (string?)json["model_id"]);
            Assert.Equal("Not here.", (string?)json["text"]);
            Assert.Contains(CloudUsageStore.Shared.Records, r => r.Service == CloudService.Elevenlabs && r.Model == "eleven_flash_v2_5");
            // Eleven v4 keeps the key it always had.
            eleven.SetModel(ElevenLabsModel.DefaultId);
            Assert.Equal(v4Key, Request(true).CacheKey);
            Assert.Equal("About 5 ElevenLabs credits (Eleven Flash v2.5) for 1 line not made yet.",
                         Export.AudioExportWindow.CreditsText(5, 1, null, "Eleven Flash v2.5").Line);
        }
        finally
        {
            eleven.SetModel(ElevenLabsModel.DefaultId);
            eleven.Disconnect();
            ElevenLabsEngine.TestHttp = null;
            Pump();
        }
    }

    [AvaloniaFact]
    public void ErrorsSayWhatToDo()
    {
        Assert.Equal(ElevenLabsErrors.OutOfCredits, ElevenLabsEngine.Failure(402, "/x", []).Message);
        // Busy (429) can be tried again (Export Audio does); running out of credits can't.
        Assert.True(ElevenLabsEngine.Failure(429, "/x", "{\"detail\":{\"status\":\"too_many_concurrent_requests\"}}"u8.ToArray()).Busy);
        Assert.Equal(ElevenLabsErrors.Busy, ElevenLabsEngine.Failure(429, "/x", []).Message);
        Assert.False(ElevenLabsEngine.Failure(402, "/x", []).Busy);
        Assert.False(ElevenLabsEngine.Failure(401, "/x", "{\"detail\":{\"status\":\"quota_exceeded\"}}"u8.ToArray()).Busy);
        Assert.Equal(ElevenLabsErrors.BadKey, ElevenLabsEngine.Failure(401, "/x", "{\"detail\":{\"status\":\"invalid_api_key\"}}"u8.ToArray()).Message);
        Assert.Equal(ElevenLabsErrors.VoiceSlotsFull, ElevenLabsEngine.Failure(400, "/x", "{\"detail\":{\"status\":\"voice_limit_reached\",\"message\":\"x\"}}"u8.ToArray()).Message);
        Assert.Contains("text: field required", ElevenLabsEngine.Failure(422, "/x", "{\"detail\":[{\"loc\":[\"body\",\"text\"],\"msg\":\"field required\"}]}"u8.ToArray()).Message);
        Assert.Equal(2, ElevenLabsEngine.Chunks(string.Join(" ", Enumerable.Repeat("A short sentence here.", 120)), 2000).Count);
    }

    [AvaloniaFact]
    public void ABlockedLineNamesTheLineAndTheVoice()
    {
        var blocked = ElevenLabsEngine.Failure(403, "/v1/text-to-speech/v1",
            "{\"detail\":{\"status\":\"content_against_policy\",\"message\":\"The text you are trying to use may violate our Terms of Service and has been blocked. You have been partially refunded for this request.\"}}"u8.ToArray());
        Assert.True(blocked.ContentBlocked);
        Assert.False(blocked.Busy);
        var m = ElevenLabsErrors.Blocked("“Stay back,” Mara said, raising the lamp.", "Alice", liveModeration: true);
        Assert.Contains("Alice", m);
        Assert.Contains("Stay back", m);
        Assert.Contains("Live Moderation", m);
        Assert.DoesNotContain("Live Moderation", ElevenLabsErrors.Blocked("Hello.", "Bram", false));
        Assert.DoesNotContain("..", ElevenLabsErrors.Server(403, "Blocked."));
        Assert.EndsWith("…", ElevenLabsErrors.Excerpt(new string('a', 200)));
        Assert.True(ElevenLabsEngine.LiveModeration((JsonObject)JsonNode.Parse("{\"sharing\":{\"live_moderation_enabled\":true}}")!));
        Assert.Null(ElevenLabsEngine.LiveModeration((JsonObject)JsonNode.Parse("{\"sharing\":null}")!));
    }
}
