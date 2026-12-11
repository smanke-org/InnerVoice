// Unfamiliar Words on the Pronunciations page (the Mac's PronunciationsPage.unfamiliarRow):
// the book's language, how unfamiliar words are found, Find Unfamiliar Words, and the
// Export Prep Sheet… shortcut to the Pronunciation Guide export.

using Avalonia.Controls;
using Avalonia.Layout;
using InnerVoice.App.Document;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Pages;

public sealed partial class PronunciationsPage
{
    ComboBox? languageBox, modeBox;
    Button? findUnfamiliar;

    /// The pickers (for tests).
    public ComboBox? BookLanguageBox => languageBox;
    public ComboBox? UnfamiliarModeBox => modeBox;

    Control UnfamiliarRow()
    {
        languageBox = new ComboBox
        {
            ItemsSource = BookLanguages.All.Select(l => l.Name).ToList(),
            VerticalAlignment = VerticalAlignment.Center,
        };
        ToolTip.SetTip(languageBox, "The language and region the book is written for. Words its dictionary doesn’t know are unfamiliar, and the AI judges what a listener there would know.");
        Avalonia.Automation.AutomationProperties.SetName(languageBox, "Book Language");
        languageBox.SelectionChanged += (_, _) =>
        {
            if (updating || languageBox.SelectedIndex < 0) return;
            var id = BookLanguages.All[languageBox.SelectedIndex].Id;
            if (id == Document.Project.Settings.Language) return;
            Document.UpdateSettings("Change Book Language", s => s.BookLanguage = id);
        };
        modeBox = new ComboBox
        {
            ItemsSource = UnfamiliarWordsModes.All.Select(m => m.Title()).ToList(),
            VerticalAlignment = VerticalAlignment.Center,
        };
        Avalonia.Automation.AutomationProperties.SetName(modeBox, "Unfamiliar Words");
        modeBox.SelectionChanged += (_, _) =>
        {
            if (updating || modeBox.SelectedIndex < 0) return;
            var mode = UnfamiliarWordsModes.All[modeBox.SelectedIndex];
            if (mode == Document.Project.Settings.UnfamiliarMode) return;
            Document.UpdateSettings("Change Unfamiliar Words", s => s.UnfamiliarWords = mode);
        };
        findUnfamiliar = Ui.Button("Find Unfamiliar Words", () => _ = FindUnfamiliar());
        var export = Ui.Button("Export Prep Sheet…", () =>
        {
            if (Window is { } w) _ = InnerVoice.App.Export.ExportWindow.Show(w, Document, InnerVoice.App.Export.Exporter.Kind.Pronunciations);
        }, tip: "Export every term with how to say it, where it comes from and where it’s first used, as PDF, Word or CSV");
        var row = new DockPanel { LastChildFill = false };
        var left = Ui.Row(Look.Md,
            Ui.Row(Look.Xs, Labeled("Book Language"), languageBox),
            Ui.Row(Look.Xs, Labeled("Unfamiliar Words"), modeBox),
            findUnfamiliar);
        DockPanel.SetDock(left, Dock.Left);
        row.Children.Add(left);
        DockPanel.SetDock(export, Dock.Right);
        row.Children.Add(export);
        UpdateUnfamiliar();
        return row;
    }

    static TextBlock Labeled(string text)
    {
        var t = Ui.Caption(text);
        t.VerticalAlignment = VerticalAlignment.Center;
        return t;
    }

    void UpdateUnfamiliar()
    {
        if (languageBox is null || modeBox is null || findUnfamiliar is null) return;
        var settings = Document.Project.Settings;
        bool was = updating;
        updating = true;
        int lang = BookLanguages.All.ToList().FindIndex(l => l.Id == settings.Language);
        languageBox.SelectedIndex = lang;
        if (lang < 0) languageBox.PlaceholderText = BookLanguages.Name(settings.Language);
        modeBox.SelectedIndex = Array.IndexOf(UnfamiliarWordsModes.All, settings.UnfamiliarMode);
        updating = was;
        ToolTip.SetTip(modeBox, settings.UnfamiliarMode.Detail() + " Marked words get a dotted underline in the manuscript until they have a Say It As.");
        findUnfamiliar.IsEnabled = settings.UnfamiliarMode != UnfamiliarWordsMode.Off && Window?.Runner.IsRunning != true;
        ToolTip.SetTip(findUnfamiliar, settings.UnfamiliarMode == UnfamiliarWordsMode.Ai
            ? "Find words the dictionary doesn’t know, then have the AI model keep the ones a listener wouldn’t know, with where each comes from and a suggested Say It As"
            : "Find words the dictionary for the book’s language doesn’t know");
    }

    /// Find Unfamiliar Words (through the window, which runs the AI and owns the progress bar).
    public async Task FindUnfamiliar()
    {
        if (Window is { } w) await w.FindUnfamiliarWords();
    }
}
