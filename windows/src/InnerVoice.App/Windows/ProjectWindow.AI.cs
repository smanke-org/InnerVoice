using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.AI;
using InnerVoice.App.Document;
using InnerVoice.App.UI;
using InnerVoice.Core;
using InnerVoice.Core.AI;

namespace InnerVoice.App.Windows;

/// The Book menu's AI commands and the bar that shows their progress.
public sealed partial class ProjectWindow
{
    AIRunner? runner;
    public AIRunner Runner => runner ??= MakeRunner();
    readonly Border aiHost = new();

    AIRunner MakeRunner()
    {
        var r = new AIRunner(Document);
        r.Changed += RefreshAIBar;
        return r;
    }

    void AddAIMenu(MenuItem book)
    {
        book.Items.Add(Item("_Tag Speakers", "Ctrl+Shift+T", () => _ = TagSpeakers()));
        book.Items.Add(Item("_Build Summaries", "Ctrl+Shift+B", () => _ = BuildSummaries()));
        book.Items.Add(Item("Sto_p", "Ctrl+OemPeriod", () => runner?.Stop()));
        book.Items.Add(new Separator());
        book.Items.Add(Item("Choose a _Model…", null, () => SettingsWindow.Show(this, "AI")));
        // Cloud models, per book: shown once one is chosen or the book has said yes.
        var review = Item("Review AI Changes", null, () =>
        {
            bool on = !Document.Project.Settings.ReviewsCloudAI;
            Document.UpdateSettings("Review Cloud AI Changes", s => s.ReviewCloudAI = on ? null : false);
        });
        review.ToggleType = MenuItemToggleType.CheckBox;
        ToolTip.SetTip(review, "After a cloud model's run, list every line it changed (and its text fixes and recaps) so you can keep or leave out each one");
        var stops = CloudTextServices.All.Select(s => (Service: s, Item: Item($"Stop Sending This Book to {s.Title()}", null, () => Document.SetCloudTextAllowed(false, s)))).ToList();
        book.SubmenuOpened += (_, _) =>
        {
            review.IsVisible = ModelManager.Shared.CloudSelection is not null || CloudTextServices.All.Any(s => Document.Project.Settings.TextAllowed(s) is not null);
            review.IsChecked = Document.Project.Settings.ReviewsCloudAI;
            foreach (var (service, stop) in stops)
            {
                stop.IsVisible = Document.Project.Settings.TextAllowed(service) is not null;
                stop.IsEnabled = !Runner.IsRunning;
            }
        };
        book.Items.Add(review);
        foreach (var (_, stop) in stops) book.Items.Add(stop);
        AddClaudeMenu(book);
    }

    /// Book › Cloud AI: the features only a cloud model does. Each one asks before it sends
    /// anything (the book's permission, then the estimated cost).
    void AddClaudeMenu(MenuItem book)
    {
        var claude = new MenuItem { Header = "Cloud AI" };
        var setUp = Item("Set Up a Cloud Model…", null, () => SettingsWindow.Show(this, "AI"));
        var setUpLine = new Separator();
        claude.Items.Add(setUp);
        claude.Items.Add(setUpLine);
        var jobs = new List<(AIRunner.ClaudeJob Job, MenuItem Item)>();
        foreach (var job in AIRunner.ClaudeJobs)
        {
            var item = Item(AIRunner.Title(job) + "…", null, () => _ = RunClaude(job));
            jobs.Add((job, item));
            claude.Items.Add(item);
        }
        claude.SubmenuOpened += (_, _) =>
        {
            bool ready = CloudText.FeatureModel is not null;
            setUp.IsVisible = setUpLine.IsVisible = !ready;
            foreach (var (job, item) in jobs)
            {
                item.IsVisible = AIRunner.Offered(job, Document.Project);
                item.IsEnabled = ready && !Runner.IsRunning;
            }
        };
        book.Items.Add(claude);
    }

    public async Task RunClaude(AIRunner.ClaudeJob job)
    {
        if (Runner.IsRunning) return;
        if (CloudText.FeatureModel is not { } cloud)
        {
            Runner.Failure = "Set up a cloud model first: Book › Choose a Model…, then Set Up next to Claude, ChatGPT or Gemini.";
            RefreshAIBar();
            return;
        }
        if (Runner.NothingToSend(job) is { } nothing)
        {
            Runner.Finished = nothing;
            RefreshAIBar();
            return;
        }
        if (!await ConfirmCloud(AIRunner.Title(job), cloud.Service, cloud.ModelID, Runner.Estimate(job), AIRunner.What(job))) return;
        await Runner.RunClaude(job);
        if (Runner.Proposals is { } found)
        {
            Runner.Proposals = null;
            await ClaudeProposalsWindow.Show(this, Document, Runner, found);
        }
    }

    /// `chapters`: only those (from 0); the agent's `tag start --chapter`.
    public async Task TagSpeakers(IReadOnlyList<int>? chapters = null)
    {
        if (!await EnsureModel() || !await CloudAllowed("Tag Speakers", () => CostEstimator.TagSpeakers(Document.Project))) return;
        await Runner.TagSpeakers(chapters);
        if (Runner.Review is { } r)
        {
            Runner.Review = null;
            await AIReviewWindow.Show(this, Document, r);
        }
    }

    /// "Tag Speakers Again?" after the book left Narrator + Two Voices, where Tag Speakers only
    /// asked the AI about each line's gender.
    async Task AskTagAgain()
    {
        var s = Document.Project.Settings;
        if (await Dialogs.Confirm(this, "Tag Speakers Again?",
                TagAgainText.Message(s.CastingStyle, s.Purpose, TagAgainText.AiTaggedLines(Document.Project)),
                "Tag Speakers Again", destructive: false, cancel: "Not Now"))
            await TagSpeakersAgain();
    }

    /// The AI decides every line it tagged again (the narrator's lines and clear "said Tom"s
    /// stay), for the whole book; picks a model first when none is ready (the Mac's
    /// TagCommand.runAgain).
    public async Task TagSpeakersAgain()
    {
        if (Runner.IsRunning) return;
        if (!await EnsureModel() || !await CloudAllowed("Tag Speakers", () => CostEstimator.TagSpeakers(Document.Project))) return;
        await Runner.Retag(Enumerable.Range(0, Document.Project.Chapters.Count).ToList());
        if (Runner.Review is { } r)
        {
            Runner.Review = null;
            await AIReviewWindow.Show(this, Document, r);
        }
    }

    /// `only`: these characters; the agent's `summaries start --character`. `ask`: the narrator
    /// clicked, so ask which model to use (the agent never asks).
    public async Task BuildSummaries(IReadOnlyCollection<Guid>? only = null, bool ask = true)
    {
        if (ask && !await AskSummariesModel()) return;
        if (!await EnsureModel() || !await CloudAllowed("Build Summaries", () => CostEstimator.BuildSummaries(Document.Project, only?.Count ?? Document.Project.Characters.Count))) return;
        await Runner.BuildSummaries(only);
    }

    /// With a cloud model chosen: a book that hasn't said yes asks once (the narrator just clicked, so
    /// a question is expected), and every whole-book run shows its estimated cost first. Any
    /// other model: always true.
    Task<bool> CloudAllowed(string action, Func<CostEstimate> estimate) =>
        ModelManager.Shared.CloudSelection is { } cloud
            ? ConfirmCloud(action, cloud.Service, cloud.ModelID, estimate())
            : Task.FromResult(true);

    /// The questions before a cloud model's run (the Mac's ClaudeAsk): the book's permission, asked
    /// once with the estimated cost; on later runs the estimated cost again, unless the
    /// narrator turned that off. The estimate is worked out on this PC; nothing is sent to
    /// count tokens. Test runs never say yes to a book, and skip the cost question.
    async Task<bool> ConfirmCloud(string action, CloudTextService service, string modelID, CostEstimate estimate, string what = "the book, a passage at a time")
    {
        var account = CloudText.Account(service);
        var name = account.NameOf(modelID);
        if (Document.Project.Settings.TextAllowed(service) is null)
        {
            if (AppPaths.IsTestRun) return false;
            if (!await Dialogs.Confirm(this, $"Send this book to {service.Title()}?",
                                       $"{account.Warning}\n\n{action} sends {what} to {name}. {estimate.Sentence(modelID)}\n\n" +
                                       $"InnerVoice sends text only when you run an AI feature. To stop, choose Book › Stop Sending This Book to {service.Title()}.",
                                       $"Send to {service.Title()}", destructive: false, cancel: "Don't Send"))
                return false;
            Document.SetCloudTextAllowed(true, service);
            return true;
        }
        if (AppPaths.IsTestRun || AppSettings.Current.SkipClaudeCostQuestion) return true;
        var (ok, skip) = await Dialogs.ConfirmWithCheck(this, $"{action} with {name}?",
            $"This sends {what} to {service.Company()} (Cloud). {estimate.Sentence(modelID)}", action, "Don't show the estimate again");
        if (ok && skip) AppSettings.Update(s => s.SkipClaudeCostQuestion = true);
        return ok;
    }

    /// Build Summaries asks which model to use every time, with the one in Settings › AI first,
    /// ready to confirm (the Mac's ModelSheet). Picking another changes it in Settings too.
    async Task<bool> AskSummariesModel()
    {
        var m = ModelManager.Shared;
        var options = new List<(string Label, string Selection)>();
        if (m.IsReady) options.Add(($"Use {m.SelectionName} (in use)", m.Selection));
        foreach (var c in ModelCatalog.All.Where(c => m.Downloaded.Contains(c.Id) && "catalog:" + c.Id != m.Selection))
            options.Add(($"Use {c.Name}", "catalog:" + c.Id));
        var labels = options.Select(o => o.Label).Append("Choose in Settings…").ToArray();
        var message = m.IsReady
            ? $"In use: {m.SelectionName}. Keep it, or pick another (it changes in Settings › AI too)."
            : $"{m.SelectionName} isn't ready yet. Pick a downloaded model, or choose one in Settings › AI.";
        int i = await Dialogs.Choose(this, "Choose a Model for Build Summaries", message, labels,
                                     defaultIndex: options.Count > 0 ? 0 : labels.Length - 1, stacked: true);
        if (i < 0) return false;
        if (i == options.Count) { SettingsWindow.Show(this, "AI"); return false; }
        m.Selection = options[i].Selection;
        return true;
    }

    /// No model yet: say so and open Settings › AI.
    async Task<bool> EnsureModel()
    {
        if (ModelManager.Shared.IsReady) return true;
        if (await Dialogs.Confirm(this, "Choose a Model First", "Tag Speakers and Build Summaries need an AI model. Settings › AI lists the ones that suit this PC, with one marked Best for this PC, and Claude, ChatGPT and Gemini, which run in the cloud.", "Choose a Model", destructive: false))
            SettingsWindow.Show(this, "AI");
        return false;
    }

    /// Progress for the run in progress, and the result once it ends.
    void RefreshAIBar()
    {
        var r = runner;
        if (r is null) return;
        if (r.Current is { } s)
        {
            var bar = new ProgressBar { Minimum = 0, Maximum = 1, Value = s.Progress, Width = 260, VerticalAlignment = VerticalAlignment.Center };
            var text = Ui.Text(s.Message, 13, maxLines: 1);
            text.VerticalAlignment = VerticalAlignment.Center;
            var row = new DockPanel { Margin = new Thickness(Look.Lg, Look.Sm) };
            bool unfamiliar = s.Job == AIRunner.Job.Unfamiliar;
            if (unfamiliar) ToolTip.SetTip(text, "Which words a listener wouldn’t know, where each comes from, and how to say it");
            var right = Ui.Row(Look.Md, bar, Ui.Button("Stop", r.Stop,
                tip: unfamiliar ? "Stop. Words looked up so far are kept. (Ctrl+.)" : "Stop and keep what's done (Ctrl+.)"));
            DockPanel.SetDock(right, Dock.Right);
            row.Children.Add(right);
            row.Children.Add(text);
            aiHost.Child = new Border { Child = row, Background = Look.Brush(Look.Accent.WithAlpha(Look.IsDark ? 0.18 : 0.08)) };
        }
        else if (r.Failure is { } f)
        {
            aiHost.Child = Banner(f, Look.Attention, () => { r.Failure = null; aiHost.Child = null; }, extra: f.Contains("Settings") ? Ui.Button("Open Settings", () => SettingsWindow.Show(this, "AI")) : null);
        }
        else if (r.Finished is { } done)
        {
            aiHost.Child = Banner(done, Look.Recorded, () => { r.Finished = null; aiHost.Child = null; },
                extra: r.LastJob == AIRunner.Job.Unfamiliar
                    ? Ui.Button("Show Unfamiliar Words", () => { r.Finished = null; aiHost.Child = null; ShowUnfamiliarWords(); })
                    : Document.Project.LinesNeedingYou > 0 ? Ui.Button("Review", () => Workspace.Go(Pages.PageKind.Review)) : null);
        }
        else aiHost.Child = null;
        RefreshChrome();
    }

    static Control Banner(string text, Color color, Action dismiss, Control? extra = null)
    {
        var row = new DockPanel { Margin = new Thickness(Look.Lg, Look.Sm) };
        var right = Ui.Row(Look.Sm);
        if (extra is not null) right.Children.Add(extra);
        right.Children.Add(Ui.Button("OK", dismiss));
        DockPanel.SetDock(right, Dock.Right);
        row.Children.Add(right);
        var t = Ui.Text(text, 13, wrap: TextWrapping.Wrap);
        t.VerticalAlignment = VerticalAlignment.Center;
        row.Children.Add(t);
        return new Border { Child = row, Background = Look.Brush(color.WithAlpha(Look.IsDark ? 0.22 : 0.10)) };
    }
}
