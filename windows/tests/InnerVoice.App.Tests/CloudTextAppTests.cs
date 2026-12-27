using InnerVoice.App.Pages;
using Avalonia.Headless;
using System.Net;
using System.Text.Json.Nodes;
using Avalonia.Controls;
using Avalonia.Headless.XUnit;
using Avalonia.Interactivity;
using Avalonia.Threading;
using Avalonia.VisualTree;
using Xunit;
using InnerVoice.App.AI;
using InnerVoice.App.Document;
using InnerVoice.App.Speech;
using InnerVoice.App.Windows;
using InnerVoice.Core;
using InnerVoice.Core.AI;

namespace InnerVoice.App.Tests;

/// ChatGPT and Gemini against a fake server: each company gets text only with its own key,
/// yes and book permission. The Mac's SelfTestCloudText.
[Collection("Model choice")]
public class CloudTextAppTests
{
    sealed class FakeServer : HttpMessageHandler
    {
        public List<(string Host, string Path, string Body)> Sent { get; } = [];
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken ct)
        {
            var path = r.RequestUri!.AbsolutePath;
            bool openAI = r.RequestUri.Host == "api.openai.com";
            string reply;
            if (path.EndsWith("/models"))
                reply = openAI ? """{"data":[{"id":"gpt-6.2-sol"},{"id":"gpt-image-3"},{"id":"gpt-9-sol"}]}"""
                    : """{"models":[{"name":"models/gemini-4-hydrogen"},{"name":"models/gemini-3.8-flash-tts"},{"name":"models/gemini-9-hydrogen"}]}""";
            else
            {
                lock (Sent) Sent.Add((r.RequestUri.Host, path, ""));
                Assert.False(JsonNode.Parse(await r.Content!.ReadAsStringAsync(ct))!["store"]!.GetValue<bool>());
                var text = new JsonObject { ["recap"] = "Previously… Mara waited at the harbor." }.ToJsonString();
                reply = openAI
                    ? new JsonObject { ["output"] = new JsonArray(new JsonObject { ["type"] = "message", ["content"] = new JsonArray(new JsonObject { ["type"] = "output_text", ["text"] = text }) }), ["usage"] = new JsonObject { ["input_tokens"] = 100, ["output_tokens"] = 50 } }.ToJsonString()
                    : new JsonObject { ["status"] = "completed", ["steps"] = new JsonArray(new JsonObject { ["type"] = "model_output", ["content"] = new JsonArray(new JsonObject { ["type"] = "text", ["text"] = text }) }), ["usage"] = new JsonObject { ["total_input_tokens"] = 100, ["total_output_tokens"] = 50, ["total_tokens"] = 150 } }.ToJsonString();
            }
            return new HttpResponseMessage(HttpStatusCode.OK) { Content = new StringContent(reply) };
        }
    }

    /// "Never leaves this PC" only with a model on this PC; a cloud model gets the warning, and
    /// changing the model in Settings changes what the open window says.
    [AvaloniaFact]
    public void TheManuscriptWarnsWhileACloudModelIsChosen()
    {
        var mm = ModelManager.Shared;
        var before = mm.Selection;
        try
        {
            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            doc.Project.LastTagged = null;
            var w = new ProjectWindow(doc) { Width = 1280, Height = 820 };
            mm.Selection = "catalog:gemma-4-e2b";
            w.Show();
            w.Workspace.Go(PageKind.Manuscript);
            string Shown()
            {
                for (int i = 0; i < 5; i++) Avalonia.Threading.Dispatcher.UIThread.RunJobs();
                return string.Join("\n", w.GetVisualDescendants().OfType<Avalonia.Controls.TextBlock>().Where(t => t.IsEffectivelyVisible).Select(t => t.Text));
            }
            void Snap(string name)
            {
                if (Environment.GetEnvironmentVariable("INNERVOICE_SNAP_DIR") is { } dir) w.CaptureRenderedFrame()?.Save(Path.Combine(dir, name + ".png"), (int?)null);
            }
            Assert.Contains("never leaves this PC", Shown());
            Snap("Tag-local");
            foreach (var s in new[] { CloudTextService.Claude, CloudTextService.Openai, CloudTextService.Gemini })
            {
                mm.Selection = s.Selection(CloudText.Account(s).PreferredModelID);
                var text = Shown();
                Assert.DoesNotContain("never leaves", text);
                Assert.Contains(TextPrivacy.CloudTitle(s), text);
                Assert.Contains("Choose AI Model…", text);
            }
            Snap("Tag-cloud");
            mm.Selection = "catalog:gemma-4-e2b";
            Assert.DoesNotContain("cloud AI", Shown());
            w.Close();
        }
        finally { mm.Selection = before; }
    }

    [AvaloniaTheory]
    [InlineData(CloudTextService.Openai, "api.openai.com", "gpt-9-sol")]
    [InlineData(CloudTextService.Gemini, "generativelanguage.googleapis.com", "gemini-9-hydrogen")]
    public async Task SendsOnlyWithItsOwnKeyYesAndPermission(CloudTextService service, string host, string newest)
    {
        var fake = new FakeServer();
        KeyedTextAccount.TestHttp = new HttpClient(fake);
        var account = CloudText.Account(service);
        var mm = ModelManager.Shared;
        var before = mm.Selection;
        try
        {
            ClaudeAccount.Shared.Save("", false);
            GeminiVoices.Shared.Save("", false);
            account.Save("", false);
            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            var w = new ProjectWindow(doc) { Width = 1280, Height = 820 };
            w.Show();
            var runner = w.Runner;
            Assert.NotEmpty(RecapPrompt.Jobs(doc.Project));
            mm.Selection = service.Selection(account.PreferredModelID);
            await runner.RunClaude(AIRunner.ClaudeJob.Recaps);
            Assert.Contains("Set up", runner.Failure);

            if (service == CloudTextService.Gemini)
            {
                // A yes to Gemini's voices doesn't set up its text models; the key is shared.
                GeminiVoices.Shared.Save("voice-key", true);
                Assert.False(account.IsSetUp);
                Assert.True(account.HasOtherKey);
                account.Save("", true);
            }
            else account.Save("k", true);
            Assert.True(account.IsSetUp);

            await ServiceCatalogs.Shared.Refresh(service.Catalog());
            Assert.Equal(2, account.Models.Count);
            Assert.Equal(newest, account.Models[0].Id); // new without an update
            Assert.Empty(fake.Sent);

            foreach (var other in CloudTextServices.All.Where(s => s != service)) doc.SetCloudTextAllowed(true, other);
            doc.UpdateSettings("Voices", s => { s.GoogleVoicesAllowed = AppleDate.Now; s.CloudVoicesAllowed = AppleDate.Now; });
            await runner.RunClaude(AIRunner.ClaudeJob.Recaps);
            Assert.Contains("hasn't been allowed", runner.Failure);
            await Assert.ThrowsAsync<CloudTextException>(() => mm.Model(doc.Project.Settings.AllowsText(mm.Selection)));
            Assert.Empty(fake.Sent);

            doc.SetCloudTextAllowed(true, service);
            Assert.Equal($"Allow {service.Title()}", doc.UndoName);
            await runner.RunClaude(AIRunner.ClaudeJob.Recaps);
            Assert.Null(runner.Failure);
            Assert.Equal(RecapPrompt.Jobs(doc.Project).Count, runner.Proposals!.Recaps.Count);
            Assert.All(fake.Sent, s => Assert.Equal(host, s.Host));
            Dispatcher.UIThread.RunJobs();
            Assert.Contains(CloudUsageStore.Shared.Records, r => r.Service == service.Usage() && r.Cost > 0);
            Assert.True(w.CloudUsageButtonShown);

            account.Disconnect();
            Assert.Equal("", mm.Selection);
            Assert.False(account.IsSetUp);
            if (service == CloudTextService.Gemini) Assert.True(GeminiVoices.Shared.IsSetUp);
            w.Close();
        }
        finally
        {
            KeyedTextAccount.TestHttp = null;
            GeminiVoices.Shared.Save("", false);
            account.Save("", false);
            mm.Selection = before;
            AppSettings.Update(s => { s.OpenAITextModels = null; s.GeminiTextModels = null; });
            CloudUsageStore.Shared.ReplaceForTesting([]);
        }
    }

    [AvaloniaFact]
    public void TheGearOpensSettings()
    {
        var w = new ProjectWindow(ProjectDocument.Unsaved(TestApp.Sample())) { Width = 1280, Height = 820 };
        w.Show();
        var gear = w.GetVisualDescendants().OfType<Button>().Single(b => b.Name == "SettingsGear");
        Assert.True(gear.IsEffectivelyVisible);
        gear.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        Dispatcher.UIThread.RunJobs();
        Assert.True(SettingsWindow.IsShown);
        SettingsWindow.CloseShown();
        w.Close();
    }
}
