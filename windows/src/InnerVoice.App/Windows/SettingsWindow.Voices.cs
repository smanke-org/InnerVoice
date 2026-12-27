using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.Document;
using InnerVoice.App.Speech;
using InnerVoice.App.UI;
using InnerVoice.Core;
using InnerVoice.Core.Import;
using InnerVoice.Core.Speech;
using InnerVoice.Core.Speech.Neural;

namespace InnerVoice.App.Windows;

/// Settings › Voices, the Mac's VoicesSettings: Table Read, Pauses (with Try It), the engines
/// (Windows Voices, the voice models, ElevenLabs, Gemini TTS and Speechify marked Cloud), Cloned Voices,
/// and the saved audio.
public sealed partial class SettingsWindow
{
    bool refreshedElevenLabsVoices;
    /// Try It plays a passage over and over until Stop.
    static bool sampling;

    void AddVoicesTab(TabControl tabs) =>
        tabs.Items.Add(new TabItem { FontSize = 16, Header = "Voices", Content = Ui.Scroll(VoicesPane()) });

    Control VoicesPane()
    {
        var s = AppSettings.Current;
        var pane = Pane();

        pane.Children.Add(VoiceEngineSection());
        pane.Children.Add(EnginesSection());
        if (LocalClones.Shared.All.Count > 0) pane.Children.Add(LocalClonesSection());
        if (ElevenLabsEngine.Shared.IsSetUp && EngineSwitches.Shared.IsOn(VoiceEngine.Elevenlabs)) pane.Children.Add(ClonedVoicesSection());

        // Table Read
        pane.Children.Add(Ui.Headline("Table Read"));
        pane.Children.Add(Choice("Play from Here reads", s.ReadNarration, [("Narration and dialogue", true), ("Dialogue only", false)],
            v => AppSettings.Update(x => x.ReadNarration = v)));
        pane.Children.Add(Check("Follow along in the manuscript", s.FollowAlong, v => AppSettings.Update(x => x.FollowAlong = v)));
        pane.Children.Add(Check("Read written text in the narrator’s voice", s.WrittenByNarrator, v => AppSettings.Update(x => x.WrittenByNarrator = v),
            "Letters, notes and signs a character wrote are read by the narrator. Off: by the character who wrote them."));
        pane.Children.Add(Note("Narration is read in the narrator’s voice, chosen on the Voices page; in a first-person book, the narrator character’s voice. Export Audio asks each time."));

        pane.Children.Add(PausesSection());
        pane.Children.Add(ExportSpeedSection());
        pane.Children.Add(SavedAudioSection());
        return pane;
    }

    /// Settings › Voices › Voice Engine (the Mac's EngineChoice): with a book open that uses AI
    /// voices, that book's one engine, changed for that book only; with none open, the
    /// default every new book starts with. Re-read whenever Settings comes forward.
    Control VoiceEngineSection()
    {
        var section = new StackPanel { Spacing = Look.Sm };
        var body = new StackPanel { Spacing = Look.Sm };
        section.Children.Add(Ui.Headline("Voice Engine"));
        section.Children.Add(body);
        section.Children.Add(Note("Each book speaks with one engine: its previews, table reads and exports all use it. Set up more engines below: the ones that run on this PC first, then the cloud ones."));

        void Fill()
        {
            body.Children.Clear();
            var switches = EngineSwitches.Shared;
            var document = App.Current.FrontProject?.Document is { Project.ShowsVoices: true } d ? d : null;
            var current = document?.Project.EngineInUse() ?? switches.DefaultEngine;
            var choices = switches.Choices.ToList();
            if (!choices.Contains(current)) choices.Add(current);
            var items = Controls.AIPlace.MenuItems(choices, e => new ComboBoxItem
            {
                Content = e.Title() + (e.IsCloud() ? " (Cloud)" : e == VoiceEngine.VoiceStudio ? " (Beta)" : ""), Tag = e,
            });
            var box = new ComboBox { ItemsSource = items, SelectedIndex = Controls.AIPlace.IndexOf(items, current), MinWidth = 300 };
            box.SelectionChanged += async (_, _) =>
            {
                if ((box.SelectedItem as ComboBoxItem)?.Tag is not VoiceEngine e || e == current) return;
                if (document is null) switches.SetDefault(e);
                else
                {
                    document.SetVoiceEngine(e);
                    // A cloud engine the book hasn't allowed stays chosen; ask now.
                    if (e.IsCloud()) await CloudGate.Allows(document, this);
                }
                Fill();
            };
            if (document is null)
            {
                ToolTip.SetTip(box, "New books start with this engine. To change an open book’s engine, use this menu while it’s open, or its Voices page.");
                body.Children.Add(WideRow("Default engine for new books", box));
            }
            else
            {
                ToolTip.SetTip(box, "This book’s engine. It changes only this book; close every book to change the default for new ones.");
                body.Children.Add(WideRow($"Voice engine for “{document.Project.Title}”", box));
            }
        }
        Fill();
        void Activated(object? s, EventArgs e) => Fill();
        section.AttachedToVisualTree += (_, _) => this.Activated += Activated;
        section.DetachedFromVisualTree += (_, _) => this.Activated -= Activated;
        return section;
    }

    static Control Check(string label, bool value, Action<bool> set, string? tip = null)
    {
        var box = new CheckBox { Content = label, IsChecked = value };
        box.IsCheckedChanged += (_, _) => { if ((box.IsChecked == true) != value) set(box.IsChecked == true); };
        if (tip is not null) ToolTip.SetTip(box, tip);
        return box;
    }

    /// A row with room for the longer pause labels.
    static Control WideRow(string label, Control control)
    {
        var grid = new Grid { ColumnDefinitions = new ColumnDefinitions("240,*"), ColumnSpacing = Look.Md };
        var l = Ui.Text(label, 13);
        l.VerticalAlignment = VerticalAlignment.Center;
        grid.Children.Add(l);
        Grid.SetColumn(control, 1);
        control.HorizontalAlignment = HorizontalAlignment.Left;
        grid.Children.Add(control);
        return grid;
    }

    static TextBlock Note(string text) => Ui.Caption(text, TextWrapping.Wrap);

    /// How many lines Export Audio makes at once, per engine (the Mac's Export Speed).
    static Control ExportSpeedSection()
    {
        var section = new StackPanel { Spacing = Look.Sm };
        section.Children.Add(Ui.Headline("Export Speed"));
        foreach (var engine in ExportSpeeds.Engines.Where(EngineSwitches.Shared.Usable))
            section.Children.Add(WideRow(engine.Title(), Export.ExportSpeedPicker.Make(engine)));
        section.Children.Add(Note("One setting for each voice engine. Export Audio can make several lines at once. Slowest makes one at a time and always works; Faster and Fastest save time but might not work correctly with every voice. If an export at a faster speed has trouble with a line, that line is made again on its own. Playing in the app always goes one line at a time."));
        return section;
    }

    /// Where Qwen3-TTS comes from, and that it stays on this PC (the user asked for it to be
    /// marked wherever it's offered, as the Mac's LocalOriginBadge).
    public const string LocalOriginTag = "Developed in China · Runs on this PC";
    public const string LocalOriginDetail = "Qwen3-TTS comes from Alibaba’s Qwen team in China. It runs entirely on this PC from open model files (Apache 2.0): your book’s text and the audio never leave the PC, and it never connects to Alibaba or any server in China. The only network use is the one-time model download from Hugging Face.";
    /// Chatterbox's mark: made in the US, with parts from Alibaba research (the Mac's text, "this PC").
    public const string ChatterboxOriginTag = "Uses parts developed in China · Runs on this PC";
    public const string ChatterboxOriginDetail = "Chatterbox comes from Resemble AI in the US, but its speech tokenizer and part of its voice decoder come from Alibaba’s CosyVoice research, and its speaker encoder from Alibaba’s 3D-Speaker, both in China. It runs entirely on this PC from open model files (MIT): your book’s text and the audio never leave the PC, and it never connects to Resemble, Alibaba or any server in China. The only network use is the one-time model download from Hugging Face.";

    /// The origin mark's words for an engine with parts from China (Qwen3-TTS or Chatterbox).
    public static string OriginTag(VoiceEngine e) => e == VoiceEngine.Chatterbox ? ChatterboxOriginTag : LocalOriginTag;
    public static string OriginDetail(VoiceEngine e) => e == VoiceEngine.Chatterbox ? ChatterboxOriginDetail : LocalOriginDetail;

    /// The green "Developed in China · Runs on this PC" mark beside Qwen3-TTS, or "Uses parts
    /// developed in China · Runs on this PC" beside Chatterbox.
    public static Border LocalOriginBadge(VoiceEngine engine = VoiceEngine.Qwen)
    {
        var pill = Ui.Pill(OriginTag(engine), Look.Recorded);
        ToolTip.SetTip(pill, OriginDetail(engine));
        return pill;
    }

    /// The orange Cloud mark for a cloud voice engine's company ("ElevenLabs", "Google", "Speechify").
    public static Border CompanyCloudBadge(string company) => company switch
    {
        "ElevenLabs" => ElevenLabsCloudBadge(),
        "Speechify" => SpeechifyCloudBadge(),
        _ => GoogleCloudBadge(),
    };

    /// The orange Cloud mark wherever Gemini TTS appears.
    public static Border GoogleCloudBadge()
    {
        var pill = Ui.Pill("Cloud", Look.Retake);
        ToolTip.SetTip(pill, "Made on Google’s computers, not this PC");
        return pill;
    }

    /// The orange Cloud mark wherever Speechify appears.
    public static Border SpeechifyCloudBadge()
    {
        var pill = Ui.Pill("Cloud", Look.Retake);
        ToolTip.SetTip(pill, "Made on Speechify’s computers, not this PC");
        return pill;
    }

    /// The orange Cloud mark wherever ElevenLabs appears.
    public static Border ElevenLabsCloudBadge()
    {
        var pill = Ui.Pill("Cloud", Look.Retake);
        ToolTip.SetTip(pill, "Made on ElevenLabs’ computers, not this PC");
        return pill;
    }

    // MARK: Pauses

    Control PausesSection()
    {
        var col = Ui.Column(Look.Sm, Ui.Headline("Pauses"));
        var current = PauseSettings.Current;
        var presets = Ui.Row(Look.Xs);
        var preset = VoiceSetup.Preset(current);
        foreach (var (name, settings) in VoiceSetup.Presets)
        {
            var b = new ToggleButton { Content = name, IsChecked = preset == name, Padding = new Thickness(10, 3) };
            b.Click += (_, _) => { VoiceSetup.SetPauses(settings); };
            presets.Children.Add(b);
        }
        col.Children.Add(WideRow("Presets", presets));
        col.Children.Add(Check("Set the pause between sentences", current.SplitSentences, v => VoiceSetup.SetPauses(PauseSettings.Current with { SplitSentences = v }),
            "Speak one sentence at a time with the pause below. Off: each voice decides the pause between sentences itself."));
        col.Children.Add(PauseSlider("Between sentences", p => p.Sentence, (p, v) => p with { Sentence = v }, 1.5, current.SplitSentences));
        col.Children.Add(PauseSlider("Between a line and the narration", p => p.Line, (p, v) => p with { Line = v }, 1.5));
        col.Children.Add(PauseSlider("Between paragraphs", p => p.Paragraph, (p, v) => p with { Paragraph = v }, 3));
        col.Children.Add(PauseSlider("After a chapter title", p => p.Heading, (p, v) => p with { Heading = v }, 3));
        col.Children.Add(PauseSlider("At a scene break", p => p.SceneBreak, (p, v) => p with { SceneBreak = v }, 5));
        col.Children.Add(PauseSlider("Between chapters", p => p.Chapter, (p, v) => p with { Chapter = v }, 8));

        var speeds = new[] { 0.75, 1.0, 1.25, 1.5, 2.0 };
        var speedRow = Ui.Row(Look.Xs);
        double speed = SpeechPlayer.Shared.Speed;
        foreach (var v in speeds)
        {
            var b = new ToggleButton { Content = SpeedTitle(v), IsChecked = Math.Abs(speed - v) < 0.01, Padding = new Thickness(10, 3) };
            b.Click += (_, _) => SpeechPlayer.Shared.Speed = v;
            speedRow.Children.Add(b);
        }
        ToolTip.SetTip(speedRow, "How fast Play plays, pauses included. Export Audio always saves at normal speed.");
        col.Children.Add(WideRow("Playback speed", speedRow));

        var tryIt = Ui.Button(sampling && SpeechPlayer.Shared.IsPlaying ? "Stop" : "Try It", () =>
        {
            if (sampling && SpeechPlayer.Shared.IsPlaying) StopSample(); else StartSample();
            Build();
        }, tip: "Play a passage over and over while you change the pauses and speed");
        col.Children.Add(WideRow("Try it", tryIt));
        col.Children.Add(Note("Seconds at normal speed. Changes apply to the next pause, even while playing, and to Export Audio. Each voice’s own silence before and after the words is trimmed, so these are the pauses you hear."));
        return col;
    }

    Control PauseSlider(string label, Func<PauseSettings, double> get, Func<PauseSettings, double, PauseSettings> with, double max, bool enabled = true)
    {
        double value = get(PauseSettings.Current);
        var slider = new Slider { Minimum = 0, Maximum = max, Value = value, Width = 180, IsEnabled = enabled, SmallChange = 0.05, LargeChange = 0.25 };
        var shown = Ui.Caption($"{value:0.00} s");
        shown.Width = 56;
        shown.TextAlignment = TextAlignment.Right;
        shown.VerticalAlignment = VerticalAlignment.Center;
        // Kept while dragging without rebuilding the pane: the player looks the pause up per gap.
        slider.ValueChanged += (_, e) =>
        {
            double v = Math.Round(e.NewValue * 20) / 20;
            shown.Text = $"{v:0.00} s";
            PauseSettings.Current = with(PauseSettings.Current, v);
            if (!AppPaths.IsTestRun) AppSettings.UpdateQuietly(x => x.Pauses = PauseSettings.Current);
        };
        return WideRow(label, Ui.Row(Look.Sm, slider, shown));
    }

    public static string SpeedTitle(double s) => s == Math.Floor(s) ? $"{(int)s}×" : $"{s:0.##}×";

    static void StartSample()
    {
        var document = App.Current.FrontProject?.Document ?? SampleDocument();
        VoiceCastingRun.CastIfNeeded(document);
        var project = document.Project;
        var index = document.Index;
        // About three paragraphs from the first one with dialogue.
        var chapter = project.Chapters.FirstOrDefault(c => c.Paragraphs.Any(p => index.LinesIn(p.Id).Count > 0));
        if (chapter is null) return;
        var paras = chapter.Paragraphs;
        int start = Math.Max(0, paras.FindIndex(p => index.LinesIn(p.Id).Count > 0));
        var segs = paras.Skip(Math.Max(0, start - 1)).Take(start - Math.Max(0, start - 1) + 3)
            .SelectMany(p => SpeechScript.Segments(p, project, index, includeNarration: true)).ToList();
        sampling = true;
        PlaySample(segs, VoiceSetup.Resolver(document));
    }

    static void PlaySample(List<SpeechSegment> segs, VoiceResolver resolver) =>
        SpeechPlayer.Shared.Play(segs, resolver, onFinish: async () =>
        {
            // Over and over until Stop, so every change is heard soon.
            if (!sampling) return;
            await Task.Delay(TimeSpan.FromSeconds(PauseSettings.Current.Paragraph));
            if (sampling) PlaySample(segs, resolver);
        });

    static void StopSample()
    {
        if (!sampling) return;
        sampling = false;
        SpeechPlayer.Shared.Stop();
    }

    static ProjectDocument SampleDocument()
    {
        var blocks = PlainTextReader.Blocks(SampleStory.Markdown, markdown: true);
        var chapters = ChapterDetector.Chapters(blocks, SampleStory.Title);
        return ProjectDocument.Unsaved(ProjectBuilder.Make(new ImportedBook(SampleStory.Title, SampleStory.Author, chapters), "Sample Story.md"));
    }

    // MARK: Engines

    Control EnginesSection()
    {
        var col = Ui.Column(Look.Sm, Controls.AIPlace.Header(false, "Voices on This PC",
            "Your book’s text never leaves this PC. Downloading a voice engine is the only time it uses the internet."));

        // Windows Voices
        var windows = VoiceEngineRegistry.Get(VoiceEngine.Apple) as WindowsVoices;
        var voices = windows?.Voices ?? [];
        var wTitle = Ui.Row(Look.Sm, Ui.Text("Windows Voices", 14, FontWeight.SemiBold), Ui.Caption("Built in"));
        var wCol = Ui.Column(Look.Xs, wTitle,
            Ui.Text(voices.Count > 0
                ? $"{voices.Count} English {(voices.Count == 1 ? "voice" : "voices")} on this PC: {string.Join(", ", voices.Take(6).Select(v => v.Name))}{(voices.Count > 6 ? "…" : "")}. Instant, with no download; they can’t act out a tone, so a tone only changes their speed, pitch and loudness."
                : windows?.NotReadyReason ?? "Windows Voices need Windows.", 12, wrap: TextWrapping.Wrap));
        var wActions = Ui.Row(Look.Sm);
        if (windows is not null)
            wActions.Children.Add(Ui.Button("Reload Voices", () => { windows.Reload(); Build(); },
                tip: "Look again for voices added in Windows Settings › Time & language › Speech"));
        wActions.Children.Add(Ui.Button("Get More Voices…", () => _ = Launcher.LaunchUriAsync(new Uri("ms-settings:speech")),
            tip: "Add voices in Windows Settings › Time & language › Speech"));
        wCol.Children.Add(wActions);
        col.Children.Add(Ui.Card(wCol, Look.Md));

        // Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus: downloaded voice models that run on this PC.
        foreach (var pack in VoicePacks.Packs) col.Children.Add(LocalModelCard(pack));
        col.Children.Add(HardwareCard());
        // VoiceStudio: a separate app on this PC, behind one switch (off by default).
        col.Children.Add(VoiceStudioRow());

        var cloudHeader = Controls.AIPlace.Header(true, "Cloud Voices",
            "The text these voices speak is sent to the company that makes them. Each one needs its own API key, and every book asks before anything is sent.");
        cloudHeader.Margin = new Avalonia.Thickness(0, Look.Lg, 0, 0);
        col.Children.Add(cloudHeader);
        col.Children.Add(ElevenLabsRow());
        col.Children.Add(GeminiRow());
        col.Children.Add(SpeechifyRow());
        if (CatalogsCard() is { } catalogsCard) col.Children.Add(catalogsCard);
        return col;
    }

    Control ElevenLabsRow()
    {
        var eleven = ElevenLabsEngine.Shared;
        var title = Ui.Row(Look.Sm, Ui.Text("ElevenLabs", 14, FontWeight.SemiBold), ElevenLabsCloudBadge());
        if (eleven.IsSetUp) title.Children.Add(Ui.Pill("Connected", Look.Gray));
        var col = Ui.Column(Look.Xs, title,
            Ui.Text("Natural voices made on ElevenLabs’ servers. The text they speak is sent to ElevenLabs, and uses your plan’s credits.", 12, wrap: TextWrapping.Wrap));
        var actions = Ui.Row(Look.Sm);
        if (eleven.IsSetUp)
        {
            actions.Children.Add(Ui.Button("Change…", () => _ = ElevenLabsSetupDialog().ShowDialog(this)));
            if (!refreshedElevenLabsVoices)
            {
                refreshedElevenLabsVoices = true;
                if (!AppPaths.IsTestRun || ElevenLabsEngine.TestHttp is not null) { _ = RefreshElevenLabsVoices(); _ = RefreshElevenLabsModels(); }
            }
        }
        else actions.Children.Add(Ui.Button("Set Up…", () => _ = ElevenLabsSetupDialog().ShowDialog(this),
            tip: "Connect your ElevenLabs account. Its voices are made in the cloud."));
        col.Children.Add(actions);
        if (eleven.IsSetUp) col.Children.Add(ElevenLabsModelPicker());
        return Ui.Card(col, Look.Md);
    }

    /// The last "unable to get the models" message, kept across the window's rebuilds.
    static string? elevenLabsModelsFailure;

    /// Settings › Voices › ElevenLabs: which model speaks, with what each costs. The list
    /// comes from the account, so new models appear without an update (the Mac's
    /// ElevenLabsModelPicker).
    Control ElevenLabsModelPicker()
    {
        var eleven = ElevenLabsEngine.Shared;
        var models = eleven.Models.ToList();
        var current = eleven.CurrentModel;
        if (!models.Any(m => m.Id == current.Id)) models.Add(current);
        var fresh = ServiceCatalogs.Shared.State(CatalogService.Elevenlabs).NewModels;
        var box = new ComboBox { ItemsSource = models.Select(m => $"{m.Name} — {m.RateText}" + (fresh.Contains(m.Id) ? " — New" : "")).ToList(), Width = 360 };
        box.SelectedIndex = models.FindIndex(m => m.Id == current.Id);
        box.SelectionChanged += (_, _) =>
        {
            if (box.SelectedIndex >= 0 && models[box.SelectedIndex].Id != eleven.CurrentModel.Id) eleven.SetModel(models[box.SelectedIndex].Id);
        };
        ToolTip.SetTip(box, "Which ElevenLabs model speaks. Your account's own list, with what each costs.");
        var refresh = Ui.Button("Refresh", () => _ = RefreshElevenLabsModels(),
            tip: "Get the list of models from your ElevenLabs account again");
        var row = Ui.Row(Look.Sm, box, refresh);
        var col = Ui.Column(Look.Xs, WideRow("ElevenLabs model", row),
            Note($"{current.Detail}. About {current.Credits(500_000):N0} credits for a 90,000-word novel; each book’s Export Audio shows its own estimate. "
                 + "Changing the model makes lines again the next time they play, using credits."
                 + (current.SupportsAudioTags ? "" : " This model doesn’t understand tones, sounds or delivery hints, so they’re left out.")));
        if (elevenLabsModelsFailure is { } failure) col.Children.Add(Ui.Text(failure, 12, brush: Look.Brush(Look.Attention), wrap: TextWrapping.Wrap));
        return col;
    }

    static async Task RefreshElevenLabsModels()
    {
        try { await ElevenLabsEngine.Shared.RefreshModels(); elevenLabsModelsFailure = null; }
        catch (Exception e) { elevenLabsModelsFailure = $"Unable to get the model list: {e.Message}"; ElevenLabsEngine.Shared.NotifyChanged(); }
    }

    static async Task RefreshElevenLabsVoices()
    {
        try { await ElevenLabsEngine.Shared.RefreshVoices(); } catch { } // keep the list we have
    }

    /// Setting up ElevenLabs: what it means for the book's privacy, getting a key, checking it,
    /// and the narrator's yes. Checking the key reads the plan only; no book text is sent.
    public static Window ElevenLabsSetupDialog()
    {
        var eleven = ElevenLabsEngine.Shared;
        var dialog = new Window
        {
            Title = "Set Up ElevenLabs", Width = 520, SizeToContent = SizeToContent.Height, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false,
            FontFamily = Look.UIFamily, Background = Look.Brush(Look.Paper),
        };
        var privacy = new Button { Content = "ElevenLabs Privacy Policy", Classes = { "link" }, Padding = new Thickness(0), Background = Brushes.Transparent };
        privacy.Click += (_, _) => _ = dialog.Launcher.LaunchUriAsync(new Uri(ElevenLabsEngine.PrivacyPage));
        var warning = new Border
        {
            Background = Look.Brush(Look.Retake.WithAlpha(Look.IsDark ? 0.18 : 0.08)),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(Look.Md),
            Child = Ui.Column(Look.Xs,
                Ui.Text("ElevenLabs sends your book to the cloud", 13, FontWeight.SemiBold),
                Ui.Text("Everything else in InnerVoice happens on this PC. ElevenLabs doesn’t: its voices are made on ElevenLabs’ servers. Every line you play or export with an ElevenLabs voice is sent there as text, so a table read or an exported book sends the whole manuscript to ElevenLabs, a third party, under its own terms.", 13, wrap: TextWrapping.Wrap),
                Ui.Text("Each book asks before its text is sent the first time.", 13, wrap: TextWrapping.Wrap),
                privacy),
        };
        var key = new TextBox { PasswordChar = '•', PlaceholderText = "API key", Text = eleven.ApiKey ?? "" };
        var openKeys = new Button { Content = "Open API Keys Page", Classes = { "link" }, Padding = new Thickness(0), Background = Brushes.Transparent };
        openKeys.Click += (_, _) => _ = dialog.Launcher.LaunchUriAsync(new Uri(ElevenLabsEngine.KeysPage));
        var signUp = new Button { Content = "Create a Free Account", Classes = { "link" }, Padding = new Thickness(0), Background = Brushes.Transparent };
        signUp.Click += (_, _) => _ = dialog.Launcher.LaunchUriAsync(new Uri(ElevenLabsEngine.SignUpPage));
        var agree = new CheckBox
        {
            Content = new TextBlock { Text = "I understand that when I use ElevenLabs voices, the text they speak from my books is sent to ElevenLabs.", TextWrapping = TextWrapping.Wrap },
            IsChecked = eleven.Consented is not null,
        };
        var status = Ui.Text("", 12, wrap: TextWrapping.Wrap);
        status.IsVisible = false;
        var turnOn = new Button { Content = "Turn On ElevenLabs", IsDefault = true, IsEnabled = false };
        turnOn.Classes.Add("accent");
        var cancel = new Button { Content = "Cancel", IsCancel = true };
        cancel.Click += (_, _) => dialog.Close();
        var disconnect = new Button { Content = "Disconnect", IsVisible = eleven.IsSetUp };
        ToolTip.SetTip(disconnect, "Forget the key. Nothing more is sent to ElevenLabs.");
        disconnect.Click += (_, _) => { eleven.Disconnect(); dialog.Close(); };
        void Update() => turnOn.IsEnabled = !string.IsNullOrWhiteSpace(key.Text) && agree.IsChecked == true;
        key.TextChanged += (_, _) => Update();
        agree.IsCheckedChanged += (_, _) => Update();
        Update();
        turnOn.Click += async (_, _) =>
        {
            turnOn.IsEnabled = false;
            turnOn.Content = "Checking…";
            status.IsVisible = false;
            try
            {
                var credits = await ElevenLabsEngine.Check(key.Text ?? "");
                eleven.Save(key.Text ?? "", consent: true);
                EngineSwitches.Shared.Set(VoiceEngine.Elevenlabs, true);
                _ = RefreshElevenLabsVoices();
                dialog.Close();
            }
            catch (Exception e)
            {
                status.Text = e.Message;
                status.Foreground = Look.Brush(Look.Attention);
                status.IsVisible = true;
                turnOn.Content = "Turn On ElevenLabs";
                Update();
            }
        };
        var buttons = Ui.Row(Look.Sm, disconnect, cancel, turnOn);
        buttons.HorizontalAlignment = HorizontalAlignment.Right;
        dialog.Content = new StackPanel
        {
            Margin = new Thickness(Look.Xl), Spacing = Look.Md,
            Children =
            {
                Ui.Row(Look.Sm, Ui.Title("Set Up ElevenLabs"), ElevenLabsCloudBadge()),
                warning,
                Ui.Text("In ElevenLabs, create an API key (Text to Speech, read access to User, and access to Voices: read, or write to clone voices), then copy it. A free account works to try it; cloning voices needs a paid plan.", 13, wrap: TextWrapping.Wrap),
                Ui.Row(Look.Md, openKeys, signUp),
                Ui.Column(Look.Xs, Ui.Headline("API key"), key),
                agree, status, buttons,
            },
        };
        return dialog;
    }

    // MARK: Local voice models

    static readonly Color Caution = Color.Parse("#B8860B");

    /// Pocket TTS, Qwen3-TTS, Chatterbox or Orpheus: what it does, Download (with progress,
    /// Cancel) or Installed (Remove), where it runs, and the hardware warning when this PC is
    /// weak for it. Qwen3-TTS and Chatterbox say where they come from and that they stay on this
    /// PC (LocalOriginBadge).
    Control LocalModelCard(VoicePack pack)
    {
        var models = VoiceModels.Shared;
        var e = pack.Engine;
        var title = Ui.Row(Look.Sm, Ui.Text(pack.Title, 14, FontWeight.SemiBold),
                           e.HasChineseOrigin() ? LocalOriginBadge(e) : Ui.Caption("Runs on this PC"));
        if (models.IsInstalled(e)) title.Children.Add(Ui.Pill("Installed", Look.Gray));
        var col = Ui.Column(Look.Xs, title, Ui.Text(pack.Summary, 12, wrap: TextWrapping.Wrap));
        if (e.HasChineseOrigin()) col.Children.Add(Ui.Caption(OriginDetail(e), TextWrapping.Wrap));
        var actions = Ui.Row(Look.Sm);
        switch (models.States.GetValueOrDefault(e))
        {
            case VoiceModels.State.Downloading d:
                var bar = new ProgressBar { Minimum = 0, Maximum = 1, Value = d.Fraction, Width = 160, VerticalAlignment = VerticalAlignment.Center };
                actions.Children.Add(bar);
                actions.Children.Add(Ui.Caption(d.Verifying ? "Checking…" : $"{(int)(d.Fraction * 100)}% of {pack.SizeDescription}"));
                actions.Children.Add(Ui.Button("Cancel", () => models.Cancel(e), tip: "Stop the download. Download again later to pick up where it stopped."));
                break;
            case VoiceModels.State.Failed f:
                actions.Children.Add(Ui.Text(f.Message, 12, brush: Look.Brush(Caution), wrap: TextWrapping.Wrap));
                actions.Children.Add(Ui.Button("Download", () => _ = StartDownload(e)));
                break;
            default:
                if (models.IsInstalled(e))
                {
                    actions.Children.Add(Ui.Button("Remove…", async () =>
                    {
                        if (await Dialogs.Confirm(this, $"Remove {pack.Title}?",
                            $"Its models ({pack.SizeDescription}) are deleted from this PC{(e == VoiceEngine.Qwen ? ", with the voice samples made from them" : "")}. Books cast with it keep their voices and can download it again.", "Remove"))
                            models.Remove(e);
                    }, tip: $"Delete the {pack.Title} models from this PC ({pack.SizeDescription})"));
                }
                else actions.Children.Add(Ui.Button($"Download ({pack.SizeDescription})", () => _ = StartDownload(e), tip: $"Download {pack.Title} from Hugging Face"));
                break;
        }
        col.Children.Add(actions);
        if (models.HardwareKnown && models.Warning(e) is { } why)
            col.Children.Add(Ui.Text(why, 12, brush: Look.Brush(Caution), wrap: TextWrapping.Wrap));
        if (NeuralModels.Shared.IsLoaded(e)) col.Children.Add(Ui.Caption($"Loaded, running on the {(Onnx.LastDevice == "CPU" ? "processor" : "graphics card")}."));
        return Ui.Card(col, Look.Md);
    }

    async Task StartDownload(VoiceEngine e)
    {
        if (await VoiceModels.Shared.ConfirmHardware(this, e, downloading: true)) VoiceModels.Shared.Download(e);
    }

    /// What this PC has, and what makes the local voices fast.
    Control HardwareCard()
    {
        var models = VoiceModels.Shared;
        var hw = models.Hardware;
        var col = Ui.Column(Look.Xs, Ui.Text("This PC", 14, FontWeight.SemiBold));
        if (!models.HardwareKnown) col.Children.Add(Ui.Caption("Checking the graphics card and memory…"));
        else
        {
            col.Children.Add(Ui.Text(VoiceHardwareCheck.UsesGpu(hw)
                ? $"Graphics card: {hw.GpuName}, {hw.GpuMemoryGB:0.#} GB of video memory (DirectX 12)."
                : hw.HasGpu ? $"Graphics card: {hw.GpuName}, with {hw.GpuMemoryGB:0.#} GB of video memory of its own, so the voice models run on the processor."
                : models.GpuUnknown ? "Graphics card: InnerVoice couldn’t check it, so the voice models run on the processor."
                : "Graphics card: none that runs DirectX 12 with memory of its own, so the voice models run on the processor.", 12, wrap: TextWrapping.Wrap));
            col.Children.Add(Ui.Text($"Memory: {hw.MemoryGB} GB. Processor: {hw.CpuName} ({hw.CpuThreads} threads, {hw.Architecture}).", 12, wrap: TextWrapping.Wrap));
        }
        col.Children.Add(Ui.Caption(VoiceHardwareCheck.Recommended, TextWrapping.Wrap));
        return Ui.Card(col, Look.Md);
    }

    // MARK: Voices cloned on this PC

    Control LocalClonesSection()
    {
        var store = LocalClones.Shared;
        var col = Ui.Column(Look.Sm, Ui.Headline("Voices Cloned on This PC"));
        foreach (var c in store.All)
        {
            var rename = Ui.Button("Rename…", async () =>
            {
                var name = await Dialogs.Ask(this, "Rename Voice", "The new name shows in every project.", "Rename", c.Name, "Name");
                if (!string.IsNullOrWhiteSpace(name)) { store.Rename(c.Id, name); Build(); }
            }, tip: "Change the name it has in every project");
            var delete = Ui.Button("Delete…", async () =>
            {
                if (await Dialogs.Confirm(this, $"Delete “{c.Name}”?",
                    "The voice and its recording are removed from this PC. Characters that use it, in any book, will need another voice. This can’t be undone.", "Delete"))
                { store.Delete(c.Id); Build(); }
            }, tip: "Delete the voice and its recording from this PC");
            var row = new DockPanel();
            var actions = Ui.Row(Look.Sm, rename, delete);
            DockPanel.SetDock(actions, Dock.Right);
            row.Children.Add(actions);
            var label = Ui.Column(0, Ui.Text(c.Name, 13),
                Ui.Caption($"{c.Gender} · {(int)c.Seconds / 60}:{(int)c.Seconds % 60:00} clip · {c.Created.ToLocalTime():MMM d, yyyy}"));
            label.VerticalAlignment = VerticalAlignment.Center;
            row.Children.Add(label);
            col.Children.Add(row);
        }
        col.Children.Add(Note("Pocket TTS, Qwen3-TTS and Chatterbox speak these from a short recording kept on this PC, so every project here can use them. Casting never chooses them on its own."));
        return col;
    }

    // MARK: Cloned Voices

    Control ClonedVoicesSection()
    {
        var eleven = ElevenLabsEngine.Shared;
        var refresh = Ui.Button("Refresh", () => { }, tip: "Get the list from your ElevenLabs account again");
        var openSite = Ui.Button("Open ElevenLabs", () => _ = Launcher.LaunchUriAsync(new Uri(ClonedVoicesPage)), tip: "Open your voices at elevenlabs.io");
        var col = Ui.Column(Look.Sm, Ui.Row(Look.Sm, Ui.Headline("Cloned Voices"), ElevenLabsCloudBadge(), refresh, openSite));
        var clones = eleven.Clones;
        if (clones.Count == 0)
            col.Children.Add(Ui.Text("None yet. To clone a voice with ElevenLabs, choose Book › Clone a Voice… and ElevenLabs (Cloud).", 13, brush: Look.Brush(Look.SecondaryInk), wrap: TextWrapping.Wrap));
        var problem = Ui.Text("", 12, brush: Look.Brush(Look.Attention), wrap: TextWrapping.Wrap);
        problem.IsVisible = false;
        async Task Run(Func<Task> work)
        {
            problem.IsVisible = false;
            try { await work(); }
            catch (Exception e) { problem.Text = e.Message; problem.IsVisible = true; }
        }
        refresh.Click += async (_, _) => { refresh.IsEnabled = false; await Run(() => eleven.RefreshVoices()); refresh.IsEnabled = true; Build(); };
        foreach (var v in clones)
        {
            bool playing = playingClone == v.VoiceID && SpeechPlayer.Shared.IsPlaying;
            var play = Ui.Button(playing ? "■" : "▶", () =>
            {
                if (playing) StopClone();
                else if (!PlayClone(v.VoiceID)) { problem.Text = "The book has no passage to read."; problem.IsVisible = true; }
                Build();
            }, tip: playing ? "Stop" : $"Hear {v.Name} read a random passage from {CloneSampleSource()}");
            var rename = Ui.Button("Rename…", async () =>
            {
                var name = await Dialogs.Ask(this, "Rename Voice", "The new name shows in every project and at elevenlabs.io.", "Rename", v.Name, "Name");
                if (!string.IsNullOrWhiteSpace(name) && name.Trim() != v.Name) await Run(() => eleven.RenameVoice(v.VoiceID, name));
            }, tip: "Change the name it has in every project and at elevenlabs.io");
            var delete = Ui.Button("Delete…", async () =>
            {
                if (await Dialogs.Confirm(this, $"Delete “{v.Name}”?",
                    "It’s removed from your ElevenLabs account, which frees a voice slot. Characters that use it, in any book, will need another voice. This can’t be undone.", "Delete"))
                    await Run(() => eleven.DeleteVoice(v.VoiceID));
            }, tip: "Delete it from your ElevenLabs account and free its voice slot");
            var row = new DockPanel();
            var actions = Ui.Row(Look.Sm, rename, delete);
            DockPanel.SetDock(actions, Dock.Right);
            row.Children.Add(actions);
            var name = Ui.Text(v.Name, 13);
            name.VerticalAlignment = VerticalAlignment.Center;
            var label = Ui.Row(Look.Sm, play, name);
            row.Children.Add(label);
            col.Children.Add(row);
        }
        col.Children.Add(problem);
        col.Children.Add(Note("To add a voice, choose Book › Clone a Voice… in a book with voices and pick ElevenLabs (Cloud), or clone one at elevenlabs.io (Voices › Add a new voice › Instant or Professional Voice Clone), then click Refresh. Voices you clone are kept in your ElevenLabs account, so every project can use them. Casting never chooses them on its own. Play reads a random passage, which uses a few of your plan’s credits."));
        return col;
    }

    const string ClonedVoicesPage = "https://elevenlabs.io/app/voice-lab";
    static string? playingClone;

    /// The front book when it lets ElevenLabs read it; otherwise the sample book, so no
    /// book text is sent without that book's yes.
    static ProjectDocument CloneSampleDocument()
    {
        if (App.Current.FrontProject?.Document is { } d && d.Project.Settings.CloudVoicesAllowed is not null) return d;
        var sample = SampleDocument();
        sample.Project.Settings.CloudVoicesAllowed = AppleDate.Now;
        return sample;
    }

    static string CloneSampleSource() =>
        App.Current.FrontProject?.Document is { } d && d.Project.Settings.CloudVoicesAllowed is not null ? $"“{d.Project.Title}”" : "the sample book";

    /// A random paragraph of 15 to 70 words, every part read in this one voice.
    static bool PlayClone(string voiceID)
    {
        var document = CloneSampleDocument();
        var project = document.Project;
        var index = document.Index;
        var candidates = project.Chapters.SelectMany(c => c.Paragraphs)
            .Select(p => SpeechScript.Segments(p, project, index, includeNarration: true).ToList())
            .Where(segs => segs.Count > 0 && Words.Count(string.Join(" ", segs.Select(x => x.Text))) is >= 15 and <= 70)
            .ToList();
        if (candidates.Count == 0) return false;
        var segs = candidates[Random.Shared.Next(candidates.Count)].Select(x => x with { SpeakerID = null, LineID = null }).ToList();
        segs[^1].Pause = PauseKind.None;
        var resolver = new VoiceResolver(project, VoiceEngine.Elevenlabs, index) { Narrator = new VoiceChoice(VoiceEngine.Elevenlabs, voiceID) };
        resolver.Characters.Clear();
        SpeechPlayer.Shared.Stop();
        playingClone = voiceID;
        SpeechPlayer.Shared.Play(segs, resolver, onFinish: () => { if (playingClone == voiceID) playingClone = null; });
        return true;
    }

    static void StopClone()
    {
        if (playingClone is null) return;
        playingClone = null;
        SpeechPlayer.Shared.Stop();
    }

    // MARK: Saved audio

    Control SavedAudioSection()
    {
        var renderer = SpeechRenderer.Shared;
        long size = renderer.CacheSize;
        var shown = Ui.Caption(FileSize(size));
        shown.VerticalAlignment = VerticalAlignment.Center;
        var clear = Ui.Button("Clear", () => { renderer.ClearCache(); Build(); }, tip: "Remove the saved audio. Lines are made again the next time they play.");
        clear.IsEnabled = size > 0;
        return Ui.Column(Look.Sm, Ui.Headline("Saved Audio"),
            Row("Saved audio", Ui.Row(Look.Sm, shown, clear)),
            Note("Lines are saved after they’re first made, so they play at once next time. The oldest go when it passes 1 GB."));
    }

    public static string FileSize(long bytes) => bytes switch
    {
        < 1000 => $"{bytes} bytes",
        < 1_000_000 => $"{bytes / 1000.0:0} KB",
        < 1_000_000_000 => $"{bytes / 1_000_000.0:0.#} MB",
        _ => $"{bytes / 1_000_000_000.0:0.##} GB",
    };
}
