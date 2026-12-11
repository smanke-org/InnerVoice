using System.Text.RegularExpressions;
using Avalonia.Controls;
using Avalonia.Headless.XUnit;
using Avalonia.Interactivity;
using Avalonia.Threading;
using Avalonia.VisualTree;
using InnerVoice.App.Controls;
using InnerVoice.App.Document;
using InnerVoice.App.Pages;
using InnerVoice.App.Windows;
using InnerVoice.Core;
using Xunit;

namespace InnerVoice.App.Tests;

/// 1.2.7's features in the app: the color chooser, Find Unfamiliar Words in Dictionary mode
/// with its underlines, and read-only manuscripts (locked Delete, Edit Paragraph, Undo,
/// Text Edits' Revert).
public class TextAndColorAppTests
{
    static void Pump()
    {
        for (int i = 0; i < 5; i++) Dispatcher.UIThread.RunJobs();
    }

    static ProjectWindow Open(ProjectDocument doc, PageKind kind)
    {
        var w = new ProjectWindow(doc) { Width = 1280, Height = 820 };
        w.Show();
        w.Workspace.Go(kind);
        Pump();
        return w;
    }

    static void Click(Button b) => b.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));

    [AvaloniaFact]
    public void SuggestDistinctPicksADistinctColorThatIsNeverRed()
    {
        var doc = ProjectDocument.Unsaved(TestApp.Sample());
        var w = Open(doc, PageKind.Cast);
        var page = Assert.IsType<CastPage>(w.FindPage(PageKind.Cast));
        var c = doc.Project.Characters[0];
        var others = doc.Project.Characters.Where(o => o.Id != c.Id).Select(o => o.ColorHex).ToList();
        var chooser = page.ColorChooserFor(c.Id);
        var host = new Window { Content = chooser };
        host.Show();
        Pump();

        chooser.SuggestDistinct();
        Pump();
        var now = doc.Project.Character(c.Id)!;
        Assert.Equal(ColorMath.SuggestDistinct(others), now.ColorHex);
        Assert.False(now.ColorIsAutomatic);
        Assert.False(CharacterPalette.IsTooRed(now.ColorHex));
        Assert.Equal("Change Color", doc.UndoName);
        // It stands out from every other character's color.
        Assert.All(others, o => Assert.True(ColorMath.DeltaE(now.ColorHex, o) >= ColorMath.TooClose));
        Assert.Null(chooser.Status);

        // Red is refused, with the reason; the color stays.
        chooser.Choose("#E11D2A", commit: true);
        Pump();
        Assert.Equal(now.ColorHex, doc.Project.Character(c.Id)!.ColorHex);
        Assert.Equal(ColorChooser.RedWarning, chooser.Status);

        // Another character's color: the chooser says whose it looks like.
        var other = doc.Project.Characters[1];
        chooser.Choose(other.ColorHex, commit: true);
        Pump();
        Assert.Equal(other.ColorHex, doc.Project.Character(c.Id)!.ColorHex);
        Assert.StartsWith("Looks like ", chooser.Status);

        // Every tab draws.
        foreach (var tab in ColorChooser.Tabs)
        {
            chooser.ShowTab(tab);
            Pump();
            Assert.Equal(tab, chooser.Tab);
        }
        chooser.ShowTab("Palette");
        host.Close();
        w.Close();
    }

    [AvaloniaFact]
    public void FindUnfamiliarWordsInDictionaryModeMarksAndUnderlinesThem()
    {
        var doc = ProjectDocument.Unsaved(TestApp.Sample());
        doc.UpdateSettings("Change Unfamiliar Words", s => s.UnfamiliarWords = UnfamiliarWordsMode.Dictionary);
        // A lowercase word used once whose capitalized form never appears: unfamiliar to the
        // made-up dictionary below, which knows every other word.
        var text = string.Join("\n", doc.Project.Chapters.SelectMany(ch => ch.Paragraphs).Where(p => p.Style != ParagraphStyle.Heading).Select(p => p.Text));
        var known = doc.Project.Pronunciations.Select(p => p.Term.ToLowerInvariant()).ToHashSet();
        var target = Regex.Matches(text, @"\b[a-z]{6,}\b").Select(m => m.Value)
            .First(word => !text.Contains(char.ToUpperInvariant(word[0]) + word[1..]) && !known.Contains(word));
        var paragraph = doc.Project.Chapters.SelectMany(ch => ch.Paragraphs).First(p => Regex.IsMatch(p.Text, $@"\b{target}\b"));
        SpellCheck.Override = (word, language) => !string.Equals(word, target, StringComparison.OrdinalIgnoreCase);
        try
        {
            var w = Open(doc, PageKind.Pronunciations);
            var page = Assert.IsType<PronunciationsPage>(w.FindPage(PageKind.Pronunciations));
            int before = doc.Project.Pronunciations.Count;
            page.FindUnfamiliar().Wait();
            Pump();
            var entry = Assert.Single(doc.Project.Pronunciations, p => p.Term == target);
            Assert.Equal(before + 1, doc.Project.Pronunciations.Count);
            Assert.Contains(UnfamiliarWords.Marked(doc.Project), p => p.Id == entry.Id);
            Assert.Equal("Find Unfamiliar Words", doc.UndoName);
            Assert.Equal("Found 1 unfamiliar word.", w.Runner.Finished);

            // The Unfamiliar filter lists it.
            page.Show(PronunciationFilter.Unfamiliar);
            Pump();
            Assert.Contains(page.Rows, r => r.Term == target);

            // The manuscript underlines it until it has a Say It As.
            w.Workspace.Go(PageKind.Manuscript);
            Pump();
            var manuscript = Assert.IsType<ManuscriptPage>(w.FindPage(PageKind.Manuscript));
            var ranges = manuscript.Canvas.UnfamiliarRanges(paragraph.Id);
            Assert.Contains(ranges, r => paragraph.Text.Substring(r.Location, r.Length) == target);
            doc.Change("Edit Pronunciation", p => p.Pronunciations.First(x => x.Id == entry.Id).SayItAs = "SAY-it");
            Pump();
            Assert.Empty(manuscript.Canvas.UnfamiliarRanges(paragraph.Id));

            // Undo takes the found word away again.
            doc.Undo();
            doc.Undo();
            Assert.DoesNotContain(doc.Project.Pronunciations, p => p.Term == target);
            w.Close();
        }
        finally { SpellCheck.Override = null; }
    }

    [AvaloniaFact]
    public void LockedDeleteDoesNothingAndEditParagraphSavesUndoesAndReverts()
    {
        var doc = ProjectDocument.Unsaved(TestApp.Sample());
        var w = Open(doc, PageKind.Manuscript);
        var page = Assert.IsType<ManuscriptPage>(w.FindPage(PageKind.Manuscript));
        Assert.False(w.Workspace.EditingAllowed);
        var para = doc.Project.Chapters.SelectMany(c => c.Paragraphs).First(p => p.Style == ParagraphStyle.Body && p.Text.Length > 40 && !p.Text.Contains("“") && !p.Text.Contains("\""));
        var original = para.Text;
        var lines = doc.Project.Lines.Count(l => l.ParagraphID == para.Id);

        // Locked: Delete changes nothing and says how to unlock; the menu offers Allow Editing.
        page.Canvas.SelectRange(para.Id, new TextSpan(0, 10));
        page.DeleteSelection().Wait();
        Pump();
        Assert.Equal(original, doc.Project.Paragraph(para.Id, doc.Index)!.Text);
        Assert.True(page.ShowsLockedNotice);
        var menu = page.ContextMenuFor(null, para, new Avalonia.Point(10, 10))!;
        var headers = menu.Items.OfType<MenuItem>().Select(m => m.Header as string).ToList();
        Assert.Contains("Allow Editing", headers);
        Assert.DoesNotContain("Delete Text…", headers);
        Assert.DoesNotContain("Edit Paragraph…", headers);

        // Unlocked (per window): Edit Paragraph… opens the editor; Save replaces the text.
        w.Workspace.EditingAllowed = true;
        Pump();
        Assert.False(page.ShowsLockedNotice);
        headers = page.ContextMenuFor(null, para, new Avalonia.Point(10, 10))!.Items.OfType<MenuItem>().Select(m => m.Header as string).ToList();
        Assert.Contains("Edit Paragraph…", headers);
        Assert.DoesNotContain("Allow Editing", headers);
        _ = page.EditParagraph(para.Id);
        Pump();
        var editor = Assert.IsType<Window>(page.ParagraphEditor);
        var box = editor.GetVisualDescendants().OfType<TextBox>().Single();
        Assert.Equal(original, box.Text);
        var changed = original.Replace(original[..5], "Xyzzy");
        box.Text = changed;
        Click(editor.GetVisualDescendants().OfType<Button>().Single(b => b.Content as string == "Save"));
        Pump();
        Assert.Null(page.ParagraphEditor);
        Assert.Equal(changed, doc.Project.Paragraph(para.Id, doc.Index)!.Text);
        Assert.Equal(lines, doc.Project.Lines.Count(l => l.ParagraphID == para.Id));
        var edit = Assert.Single(doc.Project.TextEdits!);
        Assert.Equal(original, edit.Before);
        Assert.Equal(changed, edit.After);
        Assert.Equal("Edit Text", doc.UndoName);

        // Undo puts it back, Redo again.
        doc.Undo();
        Assert.Equal(original, doc.Project.Paragraph(para.Id, doc.Index)!.Text);
        Assert.Empty(doc.Project.TextEdits ?? []);
        doc.Redo();
        Assert.Equal(changed, doc.Project.Paragraph(para.Id, doc.Index)!.Text);

        // Text Edits lists it; Revert puts the paragraph back (one undo step).
        var list = TextEditsWindow.Show(w, doc, w.Workspace)!;
        Pump();
        Assert.Single(list.Listed);
        Click(list.GetVisualDescendants().OfType<Button>().First(b => b.Content as string == "Revert"));
        Pump();
        Assert.Equal(original, doc.Project.Paragraph(para.Id, doc.Index)!.Text);
        Assert.Empty(doc.Project.TextEdits ?? []);
        Assert.Equal("Revert Edit", doc.UndoName);
        list.Close();

        // Locking again: Delete does nothing.
        w.Workspace.EditingAllowed = false;
        page.Canvas.SelectRange(para.Id, new TextSpan(0, 10));
        page.DeleteSelection().Wait();
        Assert.Equal(original, doc.Project.Paragraph(para.Id, doc.Index)!.Text);
        w.Close();
    }
}
