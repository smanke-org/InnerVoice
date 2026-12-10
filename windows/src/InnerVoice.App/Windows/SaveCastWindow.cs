// Save Cast (the Mac's Views/SaveCastSheet.swift): keeps this book's voices (characters,
// narrator, shared role voices, engine) as a saved cast on this PC, new or replacing one, for
// Use Voices from Another Project.

using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using InnerVoice.App.Document;
using InnerVoice.App.Speech;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Windows;

public sealed class SaveCastWindow : Window
{
    readonly ProjectDocument document;
    readonly List<CastPreset> presets = CastPresetLibrary.Store.All();
    readonly ComboBox saveAs = new() { Width = 300 };
    readonly TextBox nameBox = new() { PlaceholderText = "Series name", Width = 300 };
    readonly TextBlock error = Ui.Text("", brush: Look.Brush(Look.Attention), wrap: Avalonia.Media.TextWrapping.Wrap);

    public static async Task Show(Window owner, ProjectDocument document) => await new SaveCastWindow(document).ShowDialog(owner);

    public SaveCastWindow(ProjectDocument document)
    {
        this.document = document;
        Title = "Save Cast";
        Width = 520;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        Icon = Look.WindowIcon;
        Background = Look.Brush(Look.Paper);

        var choices = new List<string> { "A New Saved Cast" };
        choices.AddRange(presets.Select(p => $"Replace “{p.Name}”"));
        saveAs.ItemsSource = choices;
        saveAs.SelectedIndex = 0;
        nameBox.Text = document.Project.Title;
        var save = Ui.Button("Save", Save, primary: true);
        saveAs.SelectionChanged += (_, _) =>
        {
            var p = Replacing;
            nameBox.Text = p?.Name ?? document.Project.Title;
            save.Content = p is null ? "Save" : "Replace";
        };
        error.IsVisible = false;

        var column = new StackPanel { Spacing = Look.Md };
        column.Children.Add(Ui.Title("Save Cast"));
        column.Children.Add(Ui.Caption($"Keeps the voices in “{document.Project.Title}” on this PC: every character with a voice, the narrator and the shared voices. Use them in the next book of the series, or a new draft of this one, with Use Voices from Another Project.", Avalonia.Media.TextWrapping.Wrap));
        column.Children.Add(Ui.Row(Look.Sm, Ui.Text("Save as"), saveAs));
        column.Children.Add(Ui.Row(Look.Sm, Ui.Text("Name"), nameBox));
        column.Children.Add(Ui.Caption(new CastPreset("", document.Project, document.Index).Summary));
        column.Children.Add(error);
        var buttons = Ui.Row(Look.Sm, Ui.Button("?", () => Help.HelpWindow.Show(Help.HelpTopic.Voices), tip: "Help: Voices & Listening"),
            Ui.Button("Cancel", Close), save);
        buttons.HorizontalAlignment = HorizontalAlignment.Right;
        column.Children.Add(buttons);
        Content = new Border { Padding = new Thickness(Look.Xl), Child = column };
        KeyDown += (_, e) => { if (e.Key == Avalonia.Input.Key.Escape) Close(); else if (e.Key == Avalonia.Input.Key.Enter) Save(); };
    }

    CastPreset? Replacing => saveAs.SelectedIndex > 0 ? presets[saveAs.SelectedIndex - 1] : null;

    void Save()
    {
        var name = (nameBox.Text ?? "").Trim();
        if (name.Length == 0) { Show("Type a name for the saved cast."); return; }
        try
        {
            CastPresetLibrary.Store.Save(new CastPreset(name, document.Project, document.Index, Replacing?.Id));
            Close();
        }
        catch (Exception e) { Show($"Unable to save the cast: {e.Message}"); }
    }

    void Show(string message) { error.Text = message; error.IsVisible = true; }
}
