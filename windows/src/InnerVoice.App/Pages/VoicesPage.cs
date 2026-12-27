// The Voices page (the Mac's Views/VoicesPage.swift): the engine, the Casting Style, and a
// voice for the narrator, each shared role and every character with lines. Main characters
// first; a red dot marks a voice casting was unsure of. The right side shows the picked one:
// its voice, how to hear it, what the book says about them, the best fits and every voice.

using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.Document;
using InnerVoice.App.Speech;
using InnerVoice.App.UI;
using InnerVoice.Core;
using InnerVoice.Core.Speech;
using InnerVoice.Core.Speech.Neural;

namespace InnerVoice.App.Pages;

/// Who the Voices page is showing: the narrator, a shared role or a character.
public abstract record VoiceTarget
{
    public sealed record NarratorVoice : VoiceTarget;
    public sealed record Role(VoiceRole Value) : VoiceTarget;
    public sealed record Character(Guid Id) : VoiceTarget;
    public static readonly VoiceTarget Narrator = new NarratorVoice();
}

public sealed partial class VoicesPage : Page
{
    public override PageKind Kind => PageKind.Voices;

    readonly ComboBox engineBox = new() { MinWidth = 190 };
    /// VoiceStudio's speeds on this PC, beside the engine menu while the book speaks with it.
    readonly ContentControl studioSpeeds = new() { VerticalAlignment = VerticalAlignment.Center };
    readonly StackPanel toolbar;
    readonly Button playButton;
    string voiceQuery = "";
    // Find a character: at the very top of the list column, above Casting Style (as on the Mac).
    readonly CharacterFindBox find = new();
    readonly StackPanel list = new();
    readonly ContentControl detail = new();
    bool updating;

    public VoiceTarget Target { get; private set; } = VoiceTarget.Narrator;

    /// Ctrl+F on the Voices page: the cursor goes to Find a character.
    public void FocusCharacterFind() => find.FocusField();

    public VoicesPage(ProjectDocument document, Workspace workspace) : base(document, workspace)
    {
        engineBox.SelectionChanged += (_, _) =>
        {
            if (updating || engineBox.SelectedItem is not ComboBoxItem { Tag: VoiceEngine e } || e == Engine) return;
            _ = ChooseEngine(e);
        };
        ToolTip.SetTip(engineBox, "The speech engine the project’s voices use. Each engine keeps its own casting.");
        var castAgain = Ui.Button("Cast Voices Again", () => Document.CastVoicesAgain(),
            tip: "Choose every voice again from the character summaries. Voices you chose stay.");
        var series = Ui.Button("Use Voices from Another Project…", () => { if (TopLevel.GetTopLevel(this) is Window w) _ = Windows.SeriesVoicesWindow.Show(w, Document); },
            tip: "Give characters the voices from a saved cast, an earlier book in the series or an earlier draft. You match the characters first.");
        var saveCast = Ui.Button("Save Cast…", () => { if (TopLevel.GetTopLevel(this) is Window w && CastPreset.CanSave(Document.Project)) _ = Windows.SaveCastWindow.Show(w, Document); },
            tip: "Keep these voices on this PC for the next book in the series or a new draft.");
        playButton = Ui.Button("Play", TogglePlay, tip: "Hear the voice of the one selected");
        var help = Ui.Button("?", () => Help.HelpWindow.Show(Help.HelpTopic.Voices), tip: "Help: Voices & Listening");
        toolbar = Ui.Row(Look.Sm, engineBox, studioSpeeds, castAgain, series, saveCast, playButton, help);
        find.Changed += BuildList;
        SpeechPlayer.Shared.Changed += UpdatePlayButton;
        VoiceHooks.EnginesUpdated += () => Refresh(false);
        DetachedFromVisualTree += (_, _) => SpeechPlayer.Shared.Changed -= UpdatePlayButton;

        var left = new DockPanel { Width = 290 };
        find.Box.Margin = new Thickness(Look.Md, Look.Md, Look.Md, 0);
        DockPanel.SetDock(find.Box, Dock.Top);
        left.Children.Add(find.Box);
        var styleBar = StyleBar();
        DockPanel.SetDock(styleBar, Dock.Top);
        left.Children.Add(styleBar);
        left.Children.Add(Ui.Scroll(list));
        var leftBorder = new Border
        {
            Child = left, BorderBrush = Look.Brush(Look.Separator), BorderThickness = new Thickness(0, 0, 1, 0),
        };
        var body = new DockPanel();
        DockPanel.SetDock(leftBorder, Dock.Left);
        body.Children.Add(leftBorder);
        body.Children.Add(Ui.Scroll(detail));
        Content = body;
        Refresh(true);
    }

    VoiceEngine Engine => Document.Project.EngineInUse();

    public override Control Toolbar => toolbar;

    public override string Subtitle
    {
        get
        {
            var readers = Readers();
            int unsure = Cast().Count(c => readers.GetValueOrDefault(c.Id, VoiceRole.Own) == VoiceRole.Own && Document.Project.VoiceNeedsYou(c, Engine));
            return unsure == 1 ? "1 voice needs you" : unsure > 1 ? $"{unsure} voices need you" : Engine.Title();
        }
    }

    public override void Shown()
    {
        VoiceCastingRun.CastIfNeeded(Document);
        // VoiceStudio may have been set up, or opened, since the last look.
        if (VoiceStudioVoices.Shared.NeedsSetUp) _ = RefreshStudio();
        if (VoiceEngineRegistry.Get(Engine) is { } e) _ = e.Prepare(CancellationToken.None);
        // ElevenLabs' voices, the first time they're needed.
        if (ElevenLabsEngine.Shared.IsSetUp && Engine is VoiceEngine.Elevenlabs or VoiceEngine.Mixed && VoiceEngineRegistry.VoicesOf(VoiceEngine.Elevenlabs).Count == 0)
            _ = RefreshCloudVoices();
    }

    async Task RefreshStudio()
    {
        await VoiceStudioVoices.Shared.Refresh();
        Refresh(false);
    }

    async Task RefreshCloudVoices()
    {
        try { await ElevenLabsEngine.Shared.RefreshVoices(); } catch { }
        Refresh(false);
    }

    public void Show(VoiceTarget target)
    {
        Target = target;
        Refresh(false);
    }

    List<BookCharacter> Cast()
    {
        var index = Document.Index;
        return Document.Project.Characters.Where(c => (index.StatsFor(c.Id)?.Lines ?? 0) > 0)
            .OrderByDescending(c => index.StatsFor(c.Id)?.Lines ?? 0).ToList();
    }

    Dictionary<Guid, VoiceRole> Readers() =>
        Document.Project.Settings.CastingStyle is null ? [] : CastingStyleRules.Readers(Document.Project, Document.Index);

    public override void Refresh(bool textChanged)
    {
        updating = true;
        // One engine per book: the engines ready on this PC, plus the book's own if it isn't.
        var choices = EngineSwitches.Shared.Choices.ToList();
        if (!choices.Contains(Engine)) choices.Add(Engine);
        // Switched on, but it has no voices yet: say so, and open Set Up when picked.
        if (VoiceStudioVoices.Shared.NeedsSetUp && !choices.Contains(VoiceEngine.VoiceStudio)) choices.Add(VoiceEngine.VoiceStudio);
        var items = InnerVoice.App.Controls.AIPlace.MenuItems(choices, e =>
        {
            var item = new ComboBoxItem
            {
                Content = e.Title() + (e.IsCloud() ? " (Cloud)" : e == VoiceEngine.VoiceStudio ? VoiceEngineRegistry.IsReady(e) ? " (Beta)" : " (Not Set Up)" : VoiceEngineRegistry.IsReady(e) || e == VoiceEngine.Mixed ? "" : " (Not Downloaded)"),
                Tag = e,
            };
            // Qwen3-TTS and Chatterbox: where they come from, and that they stay on this PC.
            // VoiceStudio: its models' speeds on this PC (Kokoro's is a selling point).
            if (e == VoiceEngine.VoiceStudio) ToolTip.SetTip(item, VoiceStudioVoices.Shared.EngineSummary);
            if (e.HasChineseOrigin()) ToolTip.SetTip(item, InnerVoice.App.Windows.SettingsWindow.OriginTag(e) + ". " + InnerVoice.App.Windows.SettingsWindow.OriginDetail(e));
            return item;
        });
        engineBox.ItemsSource = items;
        engineBox.SelectedIndex = InnerVoice.App.Controls.AIPlace.IndexOf(items, Engine);
        studioSpeeds.Content = Engine == VoiceEngine.VoiceStudio ? InnerVoice.App.Windows.SettingsWindow.VoiceStudioSpeedBadges() : null;
        updating = false;
        BuildList();
        BuildDetail();
        UpdatePlayButton();
    }

    void UpdatePlayButton()
    {
        bool playing = SpeechPlayer.Shared.IsPlaying;
        playButton.Content = playing ? "Stop" : "Play";
        ToolTip.SetTip(playButton, playing ? "Stop Playing" : "Hear the voice of the one selected");
    }

    void TogglePlay()
    {
        if (SpeechPlayer.Shared.IsPlaying) { SpeechPlayer.Shared.Stop(); return; }
        var (choice, character) = CurrentChoice();
        if (choice is not null) Audition.Play(choice, character, Document, shade: character is { } c ? Shades().GetValueOrDefault(c.Id) : null);
    }

    Dictionary<Guid, Shade> Shades() => VoiceSetup.Resolver(Document).Shades;

    /// The voice of the one shown, as it would speak.
    (VoiceChoice? Choice, BookCharacter? Character) CurrentChoice()
    {
        var p = Document.Project;
        var resolver = VoiceSetup.Resolver(Document);
        return Target switch
        {
            VoiceTarget.Character ch when p.Character(ch.Id) is { } c =>
                (resolver.Characters.GetValueOrDefault(c.Id) ?? resolver.Narrator, c),
            VoiceTarget.Role r => (p.Settings.RoleVoice(r.Value, Engine)?.Choice ?? resolver.Narrator, null),
            _ => (resolver.Narrator, null),
        };
    }

    /// The first time a book uses a cloud engine, ask before any of its text is sent to that
    /// company.
    async Task ChooseEngine(VoiceEngine e)
    {
        if (e == VoiceEngine.VoiceStudio && VoiceStudioVoices.Shared.NeedsSetUp)
        {
            if (TopLevel.GetTopLevel(this) is Window owner)
                await InnerVoice.App.Windows.SettingsWindow.VoiceStudioSetupDialog().ShowDialog(owner);
            if (!VoiceStudioVoices.Shared.IsSetUp)
            {
                Refresh(false);
                return;
            }
        }
        if (!Document.Project.Settings.AllowsCloud(e))
        {
            if (!await AskCloud(e))
            {
                Refresh(false);
                return;
            }
            Document.SetCloudAllowed(e, true);
        }
        // Pocket TTS, Qwen3-TTS, Chatterbox and Orpheus run on this PC: offer the download, and say first if it's too weak for them.
        bool local = VoicePacks.For(e) is not null;
        if (local && !VoiceModels.Shared.IsInstalled(e))
            await VoiceModels.Shared.OfferDownload(this, e);
        else if (local && !await VoiceModels.Shared.ConfirmHardware(this, e, downloading: false))
        {
            Refresh(false);
            return;
        }
        Document.SetVoiceEngine(e);
    }

    /// Asks before a book's text is first sent to a cloud engine's company (the Mac's
    /// CloudPermissionAlert).
    internal async Task<bool> AskCloud(VoiceEngine service)
    {
        var company = service.CloudCompany() ?? "the cloud";
        var a = "AEIOU".Contains(service.Title()[0]) ? "an" : "a";
        var servers = company.EndsWith('s') ? company + "’" : company + "’s";
        return await Dialogs.Confirm(this, $"Send This Book to {company}?",
            $"{service.Title()} makes its voices on {servers} servers. Every line of “{Document.Project.Title}” that {a} {service.Title()} voice speaks is sent there as text; a table read or an exported book sends the whole manuscript. Allow it only if you have the right to share this book. You can stop it at any time on the Voices page.",
            $"Send to {company}", destructive: false);
    }

    // MARK: Casting Style

    Control StyleBar()
    {
        var box = new ComboBox { HorizontalAlignment = HorizontalAlignment.Stretch };
        var styles = new (CastingStyle? Style, string Title)[]
        {
            (null, "Not Chosen"), (CastingStyle.OneVoice, CastingStyle.OneVoice.Title(ProjectPurpose.AiVoices)),
            (CastingStyle.Shared, CastingStyle.Shared.Title(ProjectPurpose.AiVoices)),
            (CastingStyle.FirstPerson, CastingStyle.FirstPerson.Title(ProjectPurpose.AiVoices)), (CastingStyle.FullCast, CastingStyle.FullCast.Title(ProjectPurpose.AiVoices)),
        };
        box.ItemsSource = styles.Select(s => s.Title).ToList();
        box.SelectedIndex = Array.FindIndex(styles, s => s.Style == Document.Project.Settings.CastingStyle);
        box.SelectionChanged += (_, _) =>
        {
            if (box.SelectedIndex < 0 || styles[box.SelectedIndex].Style == Document.Project.Settings.CastingStyle) return;
            Document.SetCastingStyle(styles[box.SelectedIndex].Style);
            VoiceCastingRun.CastIfNeeded(Document);
        };
        Document.Changed += _ => box.SelectedIndex = Array.FindIndex(styles, s => s.Style == Document.Project.Settings.CastingStyle);
        ToolTip.SetTip(box, "How voices are shared: one voice for everyone, a narrator plus voices for men, women and others, the same plus the “I” character of a first-person book, or a voice per character. Changing it keeps every voice.");
        var column = Ui.Column(Look.Xs, Ui.Caption("Casting Style"), box);
        column.Margin = new Thickness(Look.Md, Look.Md, Look.Md, 0);
        return column;
    }

    // MARK: The list

    void BuildList()
    {
        list.Children.Clear();
        var p = Document.Project;
        var engine = Engine;
        var resolver = VoiceSetup.Resolver(Document);
        var readers = Readers();
        var q = find.Query;
        // Every casting style lists through here, so the search reaches all of them.
        var cast = Cast().Where(find.Matches).ToList();

        list.Children.Add(Header("Narration"));
        var pov = VoiceResolver.PovNarrator(p, engine, EngineSwitches.Shared);
        string narratorCaption = pov is not null && p.Settings.NarratorVoice(engine)?.Source != VoiceSource.User
            ? $"{pov.FirstName}’s voice (first person)"
            : resolver.Narrator is { } nv ? VoiceNames.Name(nv) : "No voice";
        list.Children.Add(Row("Narrator", null, narratorCaption, false, Target is VoiceTarget.NarratorVoice, () => Show(VoiceTarget.Narrator)));
        foreach (var r in CastingStyleRules.SharedRolesNeeded(p.Settings))
        {
            // While searching, a shared voice nobody found is read with is left out; the Narrator always stays.
            if (q.Length > 0 && !cast.Any(c => readers.GetValueOrDefault(c.Id, VoiceRole.Own) == r)) continue;
            var v = p.Settings.RoleVoice(r, engine);
            list.Children.Add(Row(r.VoiceTitle(), null, v is null ? "No voice yet" : VoiceNames.Name(v.Choice), v is null,
                                  Target is VoiceTarget.Role rr && rr.Value == r, () => Show(new VoiceTarget.Role(r))));
        }

        if (cast.Count == 0)
        {
            list.Children.Add(Header("Characters"));
            list.Children.Add(Pad(Ui.Caption(q.Length > 0 ? find.NoMatchText : "Characters with lines show here after Tag Speakers.", TextWrapping.Wrap)));
            return;
        }
        // First-Person Narrator: the "I" character (and anyone telling a chapter) first.
        var tellers = p.Settings.CastingStyle == CastingStyle.FirstPerson ? FirstPersonRules.Tellers(p.Settings) : [];
        if (cast.Any(c => tellers.Contains(c.Id)))
        {
            list.Children.Add(Header("First-Person Character"));
            var mode = p.Settings.FirstPerson?.VoiceMode ?? FirstPersonVoice.Variant;
            foreach (var c in cast.Where(c => tellers.Contains(c.Id)))
            {
                var id = c.Id;
                string caption = mode switch
                {
                    FirstPersonVoice.Same => "The narrator’s voice",
                    FirstPersonVoice.Variant => "The narrator’s voice, shaded" + (p.Settings.FirstPerson?.VariantShade.Cue is { } cue ? $": {cue}" : ""),
                    _ => c.Voice(engine) is { } v ? VoiceNames.Name(v.Choice) : "No voice yet",
                };
                bool needs = mode == FirstPersonVoice.Different && p.VoiceNeedsYou(c, engine);
                list.Children.Add(Row(c.Name, c.ColorHex, caption, needs, Target is VoiceTarget.Character ch && ch.Id == c.Id,
                                      () => Show(new VoiceTarget.Character(id))));
            }
            cast = cast.Where(c => !tellers.Contains(c.Id)).ToList();
            if (cast.Count == 0) return;
        }
        list.Children.Add(Header("Characters"));
        foreach (var c in cast)
        {
            var reader = readers.GetValueOrDefault(c.Id, VoiceRole.Own);
            string caption = reader switch
            {
                VoiceRole.Narrator => "Played by the Narrator" + (resolver.Shades.GetValueOrDefault(c.Id)?.Cue is { } cue ? $", {cue}" : ""),
                VoiceRole.Men or VoiceRole.Women or VoiceRole.Other => $"Read in the {reader.VoiceCaption().ToLowerInvariant()}",
                _ => c.Voice(engine) is { } v ? VoiceNames.Name(v.Choice) : "No voice yet",
            };
            bool needs = reader == VoiceRole.Own && p.VoiceNeedsYou(c, engine);
            var id = c.Id;
            list.Children.Add(Row(c.Name, c.ColorHex, caption, needs, Target is VoiceTarget.Character ch && ch.Id == c.Id,
                                  () => Show(new VoiceTarget.Character(id))));
        }
    }

    static Control Header(string text)
    {
        var t = Ui.Text(text.ToUpperInvariant(), 11, FontWeight.SemiBold, Look.Brush(Look.SecondaryInk));
        t.Margin = new Thickness(Look.Md, Look.Md, Look.Md, Look.Xs);
        return t;
    }

    static Control Pad(Control c)
    {
        c.Margin = new Thickness(Look.Md, Look.Xs);
        return c;
    }

    Control Row(string name, string? color, string caption, bool needs, bool selected, Action open)
    {
        var dot = color is null ? (Control)new Border { Width = 10 } : Ui.Dot(color);
        dot.VerticalAlignment = VerticalAlignment.Top;
        dot.Margin = new Thickness(0, 4, 0, 0);
        var text = Ui.Column(1, Ui.Text(name, 13, FontWeight.Medium, maxLines: 1), Ui.Caption(caption));
        var row = new DockPanel();
        if (needs)
        {
            var mark = Ui.Dot(CharacterPalette.AttentionHex, 8);
            ToolTip.SetTip(mark, "Casting wasn’t sure of this voice. Listen, then confirm it or choose another.");
            mark.VerticalAlignment = VerticalAlignment.Center;
            DockPanel.SetDock(mark, Dock.Right);
            row.Children.Add(mark);
        }
        DockPanel.SetDock(dot, Dock.Left);
        row.Children.Add(dot);
        text.Margin = new Thickness(Look.Sm, 0, 0, 0);
        row.Children.Add(text);
        var button = new Button
        {
            Content = row, HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch,
            Background = selected ? Look.Brush(Look.Accent.WithAlpha(Look.IsDark ? 0.35 : 0.14)) : Brushes.Transparent,
            BorderThickness = new Thickness(0), Padding = new Thickness(Look.Md, Look.Sm), CornerRadius = new CornerRadius(6),
            Margin = new Thickness(Look.Xs, 1),
        };
        button.Click += (_, _) => open();
        return button;
    }
}
