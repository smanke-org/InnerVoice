using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.Document;
using InnerVoice.App.Pages;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Windows;

/// Book › Text Edits… (the Mac's TextEditsSheet): every paragraph corrected with Allow
/// Editing, newest first, before (struck through) and after, with Show and Revert.
public sealed class TextEditsWindow : Window
{
    readonly ProjectDocument document;
    readonly Workspace workspace;
    readonly TextBlock problem = Ui.Caption("", TextWrapping.Wrap);

    public static TextEditsWindow? Show(Window? owner, ProjectDocument document, Workspace workspace)
    {
        if (owner is null) return null;
        var w = new TextEditsWindow(document, workspace);
        _ = w.ShowDialog(owner);
        return w;
    }

    TextEditsWindow(ProjectDocument document, Workspace workspace)
    {
        this.document = document;
        this.workspace = workspace;
        Title = "Text Edits";
        Width = 640;
        Height = 520;
        FontFamily = Look.UIFamily;
        Background = Look.Brush(Look.Paper);
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        document.Changed += OnChanged;
        Closed += (_, _) => document.Changed -= OnChanged;
        Build();
    }

    void OnChanged(bool _) => Build();

    /// The edits listed now, newest first (for tests).
    public IReadOnlyList<TextEdit> Listed => Enumerable.Reverse(document.Project.TextEdits ?? []).ToList();

    void Build()
    {
        (problem.Parent as Panel)?.Children.Remove(problem);
        var dock = new DockPanel { Margin = new Thickness(Look.Xl) };
        var head = Ui.Column(2, Ui.Headline("Text Edits"),
            Ui.Caption("Paragraphs you corrected in this book, newest first. The imported file is never changed.", TextWrapping.Wrap));
        DockPanel.SetDock(head, Dock.Top);
        dock.Children.Add(head);

        var revertAll = Ui.Button("Revert All", RevertAll, tip: "Put every corrected paragraph back as it was imported");
        revertAll.IsEnabled = Listed.Count > 0;
        var done = new Button { Content = "Done", IsDefault = true, IsCancel = true };
        done.Classes.Add("accent");
        done.Click += (_, _) => Close();
        var buttons = new DockPanel { Margin = new Thickness(0, Look.Md, 0, 0) };
        var right = Ui.Row(Look.Sm, done);
        DockPanel.SetDock(right, Dock.Right);
        buttons.Children.Add(right);
        buttons.Children.Add(Ui.Row(Look.Sm, revertAll, problem));
        problem.MaxWidth = 380;
        DockPanel.SetDock(buttons, Dock.Bottom);
        dock.Children.Add(buttons);

        if (Listed.Count == 0)
        {
            dock.Children.Add(Ui.Empty("No Edits", "Click Allow Editing in the toolbar, then double-click a paragraph to fix a typo."));
        }
        else
        {
            var list = new StackPanel { Spacing = Look.Sm, Margin = new Thickness(0, Look.Md, 0, 0) };
            foreach (var e in Listed) list.Children.Add(Row(e));
            dock.Children.Add(Ui.Scroll(list));
        }
        Content = dock;
    }

    Control Row(TextEdit e)
    {
        var top = new DockPanel();
        var actions = Ui.Row(Look.Sm,
            Ui.Button("Show", () => { workspace.Show(e.ParagraphID); Close(); }, tip: "Show this paragraph in the manuscript"),
            Ui.Button("Revert", () => Revert(e), tip: "Put this paragraph back as it was before this edit"));
        DockPanel.SetDock(actions, Dock.Right);
        top.Children.Add(actions);
        var when = e.Date.ToLocal().ToString("MMM d, yyyy h:mm tt", System.Globalization.CultureInfo.CurrentCulture);
        top.Children.Add(Ui.Row(Look.Sm, Ui.Text(document.Index.TitledReference(e.ParagraphID, document.Project), 13, FontWeight.SemiBold), Ui.Caption(when)));

        var (find, replace) = TextEdits.Narrowest(e.Before, e.After);
        var (before, after) = TextCleanup.Preview(new CleanupFix(e.ParagraphID, find, replace), e.Before);
        var was = Ui.Text(before, 13, brush: Look.Brush(Look.SecondaryInk), wrap: TextWrapping.Wrap);
        was.TextDecorations = TextDecorations.Strikethrough;
        var now = Ui.Text(after, 13, wrap: TextWrapping.Wrap);
        return Ui.Card(Ui.Column(Look.Xs, top, was, now), Look.Md);
    }

    void Revert(TextEdit e)
    {
        problem.Text = document.RevertEdit(e) is { } refused ? TextEdits.RefusalText(refused) : "";
    }

    void RevertAll()
    {
        int failed = document.RevertAllEdits();
        problem.Text = failed == 0 ? "" : $"{failed} paragraphs were kept: putting them back would lose lines you assigned yourself.";
    }
}
