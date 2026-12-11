// Read-only manuscripts (the Mac's Views/TextEditing.swift): each window's manuscript opens
// locked; Allow Editing unlocks it so the narrator can fix a typo (double-click a paragraph,
// or right-click › Edit Paragraph…) or delete text. Corrected paragraphs are listed in Text
// Edits, where they can be put back.

using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.Document;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Pages;

public sealed partial class ManuscriptPage
{
    public const string LockedMessage = "The manuscript is read-only. Click Allow Editing in the toolbar to change it.";
    public const string EditorHint = "Speakers, tones and delivery stay with each line. The change is listed in Text Edits, where you can put it back.";

    Button lockButton = null!, editsButton = null!;
    /// The open Edit Paragraph window, if any (for tests).
    public Window? ParagraphEditor { get; private set; }

    void AddEditingButtons()
    {
        lockButton = Ui.Button("Allow Editing", () => Workspace.EditingAllowed = !Workspace.EditingAllowed);
        editsButton = Ui.Button("Text Edits", () => InnerVoice.App.Windows.TextEditsWindow.Show(TopLevel.GetTopLevel(this) as Window, Document, Workspace));
        toolbar.Children.Insert(0, editsButton);
        toolbar.Children.Insert(0, lockButton);
        Workspace.EditingChanged += () =>
        {
            UpdateEditing();
            if (Workspace.EditingAllowed && lockedNotice) { lockedNotice = false; HideNotice(); }
        };
        Canvas.ParagraphDoubleClicked += p =>
        {
            if (Workspace.EditingAllowed && p.Style is not (ParagraphStyle.Heading or ParagraphStyle.SceneBreak)) _ = EditParagraph(p.Id);
        };
        UpdateEditing();
    }

    bool lockedNotice;

    void UpdateEditing()
    {
        bool open = Workspace.EditingAllowed;
        lockButton.Content = open ? "Lock Text" : "Allow Editing";
        ToolTip.SetTip(lockButton, open
            ? "Editing is allowed: double-click a paragraph to fix it, or select text and press Delete. Click to lock the text again."
            : "The manuscript is read-only. Click to allow editing, to fix typos (Ctrl+Alt+E).");
        Avalonia.Automation.AutomationProperties.SetName(lockButton, open ? "Lock Text" : "Allow Editing");
        int edits = Document.Project.TextEdits?.Count ?? 0;
        editsButton.IsVisible = edits > 0;
        ToolTip.SetTip(editsButton, edits == 1 ? "1 paragraph you corrected: see it or put it back" : $"{edits} paragraphs you corrected: see them or put them back");
    }

    /// Delete Text while locked: nothing changes; say how to unlock (the Mac beeps too).
    void SayLocked()
    {
        lockedNotice = true;
        ShowNotice(LockedMessage,
            Ui.Button("Allow Editing", () => Workspace.EditingAllowed = true),
            Ui.Button("Dismiss", () => { lockedNotice = false; HideNotice(); }));
    }

    /// Whether the locked notice shows (for tests).
    public bool ShowsLockedNotice => lockedNotice && notice.IsVisible;

    /// Edit Paragraph…: the paragraph's text in an editor; Save replaces it (one undo step).
    public async Task EditParagraph(Guid id)
    {
        if (!Workspace.EditingAllowed) { SayLocked(); return; }
        if (Document.Project.Paragraph(id, Document.Index) is not { } para || para.Style is ParagraphStyle.Heading or ParagraphStyle.SceneBreak) return;
        if (TopLevel.GetTopLevel(this) is not Window owner) return;
        var box = new TextBox
        {
            Text = para.Text, AcceptsReturn = true, TextWrapping = TextWrapping.Wrap, MinHeight = 120, MaxHeight = 360,
        };
        Avalonia.Automation.AutomationProperties.SetName(box, "Paragraph text");
        var problem = Ui.Caption(EditorHint, TextWrapping.Wrap);
        var dialog = new Window
        {
            Title = "Edit Paragraph", Width = 520, SizeToContent = SizeToContent.Height, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false,
            FontFamily = Look.UIFamily, Background = Look.Brush(Look.Paper),
        };
        var save = new Button { Content = "Save", IsDefault = false };
        save.Classes.Add("accent");
        void Save()
        {
            var text = box.Text ?? "";
            if (Document.EditParagraph(id, text) is { } refused && refused != TextEdits.Refusal.Unchanged)
            {
                problem.Text = "⚠ " + TextEdits.RefusalText(refused);
                problem.Foreground = Look.Brush(Look.Ink);
                return;
            }
            dialog.Close();
        }
        save.Click += (_, _) => Save();
        box.TextChanged += (_, _) => save.IsEnabled = (box.Text ?? "").Trim().Length > 0;
        var cancel = new Button { Content = "Cancel", IsCancel = true };
        cancel.Click += (_, _) => dialog.Close();
        var buttons = Ui.Row(Look.Sm, cancel, save);
        buttons.HorizontalAlignment = HorizontalAlignment.Right;
        var heading = new DockPanel();
        var where = Ui.Caption(Document.Index.TitledReference(id, Document.Project));
        DockPanel.SetDock(where, Dock.Right);
        heading.Children.Add(where);
        heading.Children.Add(Ui.Headline("Edit Paragraph"));
        dialog.Content = new StackPanel
        {
            Margin = new Thickness(Look.Xl), Spacing = Look.Md,
            Children = { heading, box, problem, buttons },
        };
        ParagraphEditor = dialog;
        dialog.Closed += (_, _) => ParagraphEditor = null;
        // Ctrl+Enter saves; Enter types a new line (paragraphs can hold line breaks).
        dialog.KeyDown += (_, e) =>
        {
            if (e.Key == Avalonia.Input.Key.Enter && e.KeyModifiers.HasFlag(Avalonia.Input.KeyModifiers.Control)) { Save(); e.Handled = true; }
        };
        dialog.Opened += (_, _) => box.Focus();
        await dialog.ShowDialog(owner);
    }
}
