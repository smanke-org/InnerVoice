using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Documents;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Interactivity;
using Avalonia.Threading;
using InnerVoice.App.Document;
using InnerVoice.App.Speech;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Pages;

/// The teleprompter for the booth: one paragraph at a time in large type, the speaker's
/// color and voice cue, the next speaker below. The narrator's Next and Previous keys
/// (Settings › Teleprompter; Space and ← unless changed, or a recorded pedal or clicker key) are
/// caught on the way down (tunneling), so they never type or press a focused button. Follow My
/// Voice (VoiceFollow) moves on as the narrator reads; the keys still nudge it. It opens where
/// the narrator left off in this book (remembered on this PC). InnerVoice doesn't record sound.
public sealed class TeleprompterPage : Page
{
    public override PageKind Kind => PageKind.Teleprompter;
    readonly StackPanel toolbar;
    readonly VoiceFollow follow = new();
    Guid? shownParagraph;
    int shownIndex;
    // The parts Follow My Voice updates without rebuilding the page.
    SelectableTextBlock? currentText;
    ScrollViewer? scroller;
    ContentControl? statusHost;
    ToggleButton? followButton;
    List<Line> currentLines = [];
    Paragraph? currentParagraph;

    public TeleprompterPage(ProjectDocument document, Workspace workspace) : base(document, workspace)
    {
        Focusable = true;
        var smaller = Ui.Button("A−", () => AppSettings.Update(s => s.RecordFontSize = Math.Max(18, s.RecordFontSize - 4)), tip: "Smaller text");
        var larger = Ui.Button("A+", () => AppSettings.Update(s => s.RecordFontSize = Math.Min(64, s.RecordFontSize + 4)), tip: "Bigger text");
        toolbar = Ui.Row(Look.Sm, smaller, larger);
        AppSettings.Changed += () => Refresh(false);
        AddHandler(KeyDownEvent, TunnelKeyDown, RoutingStrategies.Tunnel);
        AddHandler(KeyUpEvent, TunnelKeyUp, RoutingStrategies.Tunnel);
        follow.OnParagraph = index =>
        {
            var all = All();
            if (index < all.Count) { Remember(all[index].Paragraph.Id); Refresh(false); }
        };
        follow.Changed += FollowChanged;
        Refresh(true);
    }

    public override Control Toolbar => toolbar;

    /// Every readable paragraph in book order (headings and scene breaks are skipped).
    List<(int Chapter, Paragraph Paragraph)> All() =>
        Document.Project.Chapters.SelectMany((ch, c) => ch.Paragraphs
            .Where(p => p.Style is ParagraphStyle.Body or ParagraphStyle.BlockQuote).Select(p => (c, p))).ToList();

    /// The paragraph shown in this window, else the one the narrator left off at in this book,
    /// else the first.
    int CurrentIndex(List<(int Chapter, Paragraph Paragraph)> all)
    {
        Guid?[] candidates = [Workspace.TeleprompterParagraph, RememberedParagraph()];
        foreach (var candidate in candidates)
        {
            if (candidate is not { } id) continue;
            int i = all.FindIndex(x => x.Paragraph.Id == id);
            if (i >= 0) return i;
        }
        return 0;
    }

    /// The book's key in Settings: projects have no id of their own, so it's the file's path.
    string? PlaceKey => Document.FilePath is { } path ? Path.GetFullPath(path) : null;

    Guid? RememberedParagraph() =>
        PlaceKey is { } key && AppSettings.Current.TeleprompterPlaces.TryGetValue(key, out var id) ? id : null;

    /// Shows a paragraph and remembers it as this book's place on this PC (test runs never save).
    void Remember(Guid paragraphID)
    {
        Workspace.TeleprompterParagraph = paragraphID;
        if (PlaceKey is not { } key) return;
        if (AppSettings.Current.TeleprompterPlaces.TryGetValue(key, out var old) && old == paragraphID) return;
        AppSettings.UpdateQuietly(s => s.TeleprompterPlaces[key] = paragraphID);
    }

    (int Chapter, Paragraph Paragraph)? Current()
    {
        var all = All();
        return all.Count == 0 ? null : all[CurrentIndex(all)];
    }

    public override string Subtitle
    {
        get
        {
            int n = All().Count;
            return $"{n:N0} {(n == 1 ? "paragraph" : "paragraphs")}";
        }
    }

    public override void Refresh(bool textChanged)
    {
        var all = All();
        if (textChanged && follow.IsOn)
        {
            // The text changed under the follower: cut it into words again.
            follow.Stop();
            if (AppSettings.Current.TeleprompterFollowVoice) StartFollowing();
        }
        if (all.Count == 0)
        {
            shownParagraph = null;
            Content = Ui.Empty("Nothing to Read", "This manuscript has no paragraphs to read.");
            return;
        }
        int i = CurrentIndex(all);
        var chapterIndex = all[i].Chapter;
        shownParagraph = all[i].Paragraph.Id;
        shownIndex = i;

        var root = new DockPanel { Background = Look.Brush(Look.Paper) };
        var header = PositionHeader(all, i, chapterIndex);
        DockPanel.SetDock(header, Dock.Top);
        root.Children.Add(header);
        var controls = Controls();
        DockPanel.SetDock(controls, Dock.Bottom);
        root.Children.Add(controls);
        root.Children.Add(Prompter(all, i));
        Content = root;
    }

    Control PositionHeader(List<(int Chapter, Paragraph Paragraph)> all, int i, int chapterIndex)
    {
        var p = Document.Project;
        var bar = new ProgressBar { Minimum = 0, Maximum = Math.Max(1, all.Count), Value = i + 1, Width = 220, VerticalAlignment = VerticalAlignment.Center };
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("*,Auto"), Margin = new Thickness(Look.Xl, Look.Md) };
        grid.Children.Add(Ui.Column(2, Ui.Headline(p.Chapters[chapterIndex].ShownTitle()), Ui.Caption($"Paragraph {i + 1:N0} of {all.Count:N0}")));
        Grid.SetColumn(bar, 1);
        grid.Children.Add(bar);
        return new Border { Child = grid, BorderBrush = Look.Brush(Look.Separator), BorderThickness = new Thickness(0, 0, 0, 1), Background = Look.Brush(Look.Chrome) };
    }

    Control Prompter(List<(int Chapter, Paragraph Paragraph)> all, int i)
    {
        var p = Document.Project;
        var index = Document.Index;
        var current = all[i].Paragraph;
        var lines = index.LinesIn(current.Id).Select(x => p.Lines[x]).ToList();
        var next = i + 1 < all.Count ? all[i + 1].Paragraph : null;
        double size = AppSettings.Current.RecordFontSize;
        var family = Look.ReadingFamily(AppSettings.Current.ReadingSerif);
        var col = new StackPanel { Spacing = Look.Xxl, Margin = new Thickness(Look.Section * 2, Look.Section), MaxWidth = 960, HorizontalAlignment = HorizontalAlignment.Center };
        if (i > 0)
            col.Children.Add(new TextBlock { Text = all[i - 1].Paragraph.Text, FontFamily = family, FontSize = size * 0.55, Foreground = Look.Brush(Look.TertiaryInk), TextWrapping = TextWrapping.Wrap, MaxLines = 3, TextTrimming = TextTrimming.WordEllipsis });
        var speakers = UniqueSpeakers(lines);
        if (speakers.Count > 0)
        {
            var chips = new WrapPanel { ItemSpacing = Look.Sm, LineSpacing = Look.Sm };
            foreach (var id in speakers) chips.Children.Add(SpeakerChip(id));
            col.Children.Add(chips);
        }
        currentParagraph = current;
        currentLines = lines;
        currentText = Colored(current, lines, size, family, ReadTo(i, current));
        col.Children.Add(currentText);
        if (next is not null)
        {
            var nextSpeakers = UniqueSpeakers(index.LinesIn(next.Id).Select(x => p.Lines[x]).ToList());
            col.Children.Add(Ui.Column(Look.Xs,
                Ui.Text(nextSpeakers.Count == 0 ? "Next: narration" : "Next: " + string.Join(", ", nextSpeakers.Select(s => p.Character(s)?.Name
                    + (p.Settings.CastingStyle is not null && Document.Shades().TryGetValue(s, out var sh) && sh.Cue is { } cue ? $" ({cue})" : ""))), 12, FontWeight.SemiBold, Look.Brush(Look.SecondaryInk)),
                new TextBlock { Text = next.Text, FontFamily = family, FontSize = size * 0.55, Foreground = Look.Brush(Look.TertiaryInk), TextWrapping = TextWrapping.Wrap, MaxLines = 2, TextTrimming = TextTrimming.WordEllipsis }));
        }
        scroller = Ui.Scroll(col);
        return scroller;
    }

    /// Follow My Voice: where the words still to read start in the shown paragraph.
    int? ReadTo(int index, Paragraph p) => follow.Follower?.ReadOffset(index, p.Text.Length);

    static List<Guid> UniqueSpeakers(List<Line> lines)
    {
        var seen = new List<Guid>();
        foreach (var l in lines) if (l.SpeakerID is { } s && !seen.Contains(s)) seen.Add(s);
        return seen;
    }

    Control SpeakerChip(Guid id)
    {
        var c = Document.Project.Character(id);
        // Casting Style: how to shade them first ("Shade: lower, gravelly"), then the summary.
        var shade = c is not null && Document.Project.Settings.CastingStyle is not null && Document.Shades().TryGetValue(c.Id, out var s) ? s.Cue : null;
        var cue = string.Join(" · ", new[] { shade is null ? null : "Shade: " + shade, c is null ? null : ProjectActions.VoiceCue(c) }.Where(x => !string.IsNullOrEmpty(x)));
        var inner = Ui.Row(Look.Sm, Ui.Avatar(c?.ColorHex, c?.Initials ?? "?", 26),
            Ui.Column(0, Ui.Headline(c?.Name ?? ""), Ui.Text(cue, 11, brush: Look.Brush(Look.SecondaryInk), maxLines: 1)));
        return new Border
        {
            Child = inner,
            Padding = new Thickness(Look.Md, Look.Sm),
            CornerRadius = new CornerRadius(20),
            Background = Look.Brush(Look.Hex(c?.ColorHex).WithAlpha(0.14)),
            MaxWidth = 480,
        };
    }

    /// The paragraph with each line tinted in its speaker's color.
    SelectableTextBlock Colored(Paragraph p, List<Line> lines, double size, FontFamily family, int? readTo)
    {
        var tb = new SelectableTextBlock { FontFamily = family, FontSize = size, TextWrapping = TextWrapping.Wrap, LineHeight = size * 1.35, Foreground = Look.Brush(Look.Ink) };
        tb.Inlines = Inlines(p, lines, readTo);
        return tb;
    }

    /// Each line tinted in its speaker's color; with Follow My Voice, the words already read gray.
    InlineCollection Inlines(Paragraph p, List<Line> lines, int? readTo)
    {
        int read = Math.Clamp(readTo ?? 0, 0, p.Text.Length);
        var gray = Look.Brush(Look.SecondaryInk);
        var inlines = new InlineCollection();
        // Splits a stretch at the read point so the part already said is gray.
        void Add(int start, int end, IBrush? background, bool italic)
        {
            foreach (var (a, b, isRead) in new[] { (start, Math.Min(end, Math.Max(start, read)), true), (Math.Max(start, read), end, false) })
            {
                if (b <= a) continue;
                var run = new Run(p.Text[a..b]);
                if (background is not null) run.Background = background;
                if (italic) run.FontStyle = FontStyle.Italic;
                if (isRead) run.Foreground = gray;
                inlines.Add(run);
            }
        }
        var project = Document.Project;
        int cursor = 0;
        foreach (var line in lines.OrderBy(l => l.Range.Location))
        {
            int start = Math.Clamp(line.Range.Location, 0, p.Text.Length), end = Math.Clamp(line.Range.End, start, p.Text.Length);
            if (start < cursor) continue;
            if (start > cursor) Add(cursor, start, null, false);
            var color = project.NeedsYou(line) ? Look.Attention : Look.Hex(project.Character(line.SpeakerID)?.ColorHex);
            Add(start, end, Look.Brush(color.WithAlpha(0.22)), line.Kind == LineKind.Thought);
            cursor = end;
        }
        if (cursor < p.Text.Length) Add(cursor, p.Text.Length, null, false);
        return inlines;
    }

    Control Controls()
    {
        var s = AppSettings.Current;
        var back = TeleprompterKeys.BackName(s.TeleprompterBackKey.ToString(), s.TeleprompterRecordedBack);
        var previous = Ui.Button("‹ Previous", () => Move(-1), tip: back is null ? "Go back a paragraph" : $"Go back a paragraph ({back})");
        var next = Ui.Button("Next ›", () => Move(1), primary: true, tip: $"Next paragraph ({TeleprompterKeys.NextName(s.RecordNextKey.ToString(), s.TeleprompterRecordedNext)})");
        var row = new DockPanel { Margin = new Thickness(Look.Xl, Look.Md) };
        var left = Ui.Row(Look.Md, previous, next);
        DockPanel.SetDock(left, Dock.Left);
        row.Children.Add(left);
        followButton = new ToggleButton
        {
            Content = "Follow My Voice", IsChecked = s.TeleprompterFollowVoice, Focusable = false,
            VerticalAlignment = VerticalAlignment.Center,
        };
        ToolTip.SetTip(followButton, "Move on as you read aloud, using speech recognition on this PC. Nothing is recorded or sent.");
        followButton.IsCheckedChanged += (_, _) =>
        {
            bool on = followButton.IsChecked == true;
            if (on != AppSettings.Current.TeleprompterFollowVoice) AppSettings.Update(x => x.TeleprompterFollowVoice = on);
            if (on && !follow.IsOn) StartFollowing();
            else if (!on && follow.IsOn) follow.Stop();
        };
        statusHost = new ContentControl { VerticalAlignment = VerticalAlignment.Center, Content = FollowStatus() };
        var right = Ui.Row(Look.Md, statusHost, followButton);
        right.HorizontalAlignment = HorizontalAlignment.Right;
        row.Children.Add(right);
        return new Border { Child = row, BorderBrush = Look.Brush(Look.Separator), BorderThickness = new Thickness(0, 1, 0, 0), Background = Look.Brush(Look.Chrome) };
    }

    void Move(int delta)
    {
        var all = All();
        if (all.Count == 0) return;
        int next = Math.Clamp(CurrentIndex(all) + delta, 0, all.Count - 1);
        Remember(all[next].Paragraph.Id);
        follow.Jump(next);
        Refresh(false);
        Focus();
    }

    /// What a key does here under the narrator's settings (Next, Back or nothing).
    public static TeleprompterKeys.Action? ActionFor(Key key, KeyModifiers modifiers)
    {
        var s = AppSettings.Current;
        return TeleprompterKeys.ActionFor(key.ToString(), (int)modifiers, s.RecordNextKey.ToString(), s.TeleprompterBackKey.ToString(),
            s.TeleprompterRecordedNext, s.TeleprompterRecordedBack);
    }

    /// The Teleprompter's keys, caught before the focused control sees them (a TextBox being
    /// typed in keeps its keys). Held keys move once.
    readonly HashSet<Key> held = [];

    void TunnelKeyDown(object? sender, KeyEventArgs e)
    {
        if (e.Source is TextBox || ActionFor(e.Key, e.KeyModifiers) is not { } action) return;
        e.Handled = true;
        if (!held.Add(e.Key)) return;
        Move(action == TeleprompterKeys.Action.Next ? 1 : -1);
    }

    void TunnelKeyUp(object? sender, KeyEventArgs e)
    {
        // A focused button clicks on Space's key up: swallow that too.
        if (held.Remove(e.Key)) e.Handled = true;
    }

    // MARK: Follow My Voice

    void StartFollowing()
    {
        var all = All();
        if (all.Count == 0) return;
        _ = follow.Start(all.Select(x => x.Paragraph.Text).ToList(), CurrentIndex(all));
    }

    /// The test's way in (no microphone in test runs).
    public VoiceFollow Follow => follow;

    void FollowChanged()
    {
        if (statusHost is not null) statusHost.Content = FollowStatus();
        if (followButton is not null && followButton.IsChecked != AppSettings.Current.TeleprompterFollowVoice)
            followButton.IsChecked = AppSettings.Current.TeleprompterFollowVoice;
        if (currentText is null || currentParagraph is null) return;
        currentText.Inlines = Inlines(currentParagraph, currentLines, ReadTo(shownIndex, currentParagraph));
        // A long paragraph scrolls along as it's read.
        if (scroller is { } sv && follow.Follower is { } f && f.Paragraph == shownIndex)
        {
            double fraction = f.FractionThroughParagraph;
            Dispatcher.UIThread.Post(() =>
            {
                double room = sv.Extent.Height - sv.Viewport.Height;
                if (room <= 0 || currentText.Bounds.Height <= sv.Viewport.Height) return;
                double top = currentText.Bounds.Top + (currentText.Bounds.Height - sv.Viewport.Height) * fraction;
                sv.Offset = new Vector(sv.Offset.X, Math.Clamp(top, 0, room));
            }, DispatcherPriority.Background);
        }
    }

    /// What Follow My Voice is doing, or the keys when it's off.
    Control FollowStatus()
    {
        var s = AppSettings.Current;
        switch (follow.Status)
        {
            case VoiceFollow.FollowStatus.Starting:
                return Ui.Caption("Starting…");
            case VoiceFollow.FollowStatus.Listening:
                var listening = Ui.Text("● Listening", 12, FontWeight.SemiBold, Look.Brush(Look.Accent));
                ToolTip.SetTip(listening, $"Following your voice on this PC. {TeleprompterKeys.NextName(s.RecordNextKey.ToString(), s.TeleprompterRecordedNext)} or Next still moves on by hand.");
                return listening;
            case VoiceFollow.FollowStatus.Lost:
                var lost = Ui.Text("Lost My Place", 12, FontWeight.SemiBold, Look.Brush(Look.SecondaryInk));
                ToolTip.SetTip(lost, "What it hears doesn't match the text near your place. Keep reading: it moves again as soon as it hears a few words in a row from the page. Next and Previous move it by hand.");
                return lost;
            case VoiceFollow.FollowStatus.Problem:
                var text = Ui.Text(follow.ProblemText ?? "", 12, brush: Look.Brush(Look.SecondaryInk), wrap: TextWrapping.Wrap);
                text.MaxWidth = 420;
                if (follow.SettingsUri is not { } uri) return text;
                var open = Ui.Button("Open Settings", () =>
                {
                    if (TopLevel.GetTopLevel(this) is { } top) _ = top.Launcher.LaunchUriAsync(new Uri(uri));
                });
                return Ui.Row(Look.Sm, text, open);
            default:
                var next = TeleprompterKeys.NextName(s.RecordNextKey.ToString(), s.TeleprompterRecordedNext);
                var back = TeleprompterKeys.BackName(s.TeleprompterBackKey.ToString(), s.TeleprompterRecordedBack);
                return Ui.Caption(back is null ? $"{next}: next" : $"{next}: next · {back}: back");
        }
    }

    public override void Hidden() => follow.Stop();

    public override void Shown()
    {
        // Opening the page (from the sidebar, a shortcut or Open Teleprompter Here) keeps its place.
        if (Current() is { } c)
        {
            Remember(c.Paragraph.Id);
            if (c.Paragraph.Id != shownParagraph) Refresh(false);
        }
        if (AppSettings.Current.TeleprompterFollowVoice && !follow.IsOn) StartFollowing();
        Focus();
    }
}
