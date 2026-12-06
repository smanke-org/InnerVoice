using Avalonia.Controls;
using Avalonia.Headless.XUnit;
using Xunit;
using InnerVoice.App.Pages;
using InnerVoice.App.Speech;
using InnerVoice.Core;
using InnerVoice.Core.Speech;

namespace InnerVoice.App.Tests;

/// Audition Notes: the narrator's own notes on any voice (the Mac's self-test checks, plus the
/// Voices page's pencil, note line and search).
[Collection("Voice engines")]
public class AuditionNotesTests
{
    [Fact]
    public void ANoteIsKeptPerVoiceAndEngine()
    {
        var notes = AuditionNotes.Shared;
        notes.ResetForTests();
        try
        {
            notes.Set("Too breathy for a villain", VoiceEngine.Pocket, "stock:leo");
            Assert.Equal("Too breathy for a villain", notes.Note(VoiceEngine.Pocket, "stock:leo"));
            Assert.Equal("pocket|stock:leo", AuditionNotes.Id(VoiceEngine.Pocket, "stock:leo"));
            // The same voice ID on another engine is another voice.
            Assert.Equal("", notes.Note(VoiceEngine.Chatterbox, "stock:leo"));
            Assert.Equal("", notes.Note(VoiceEngine.Pocket, "stock:tara"));
        }
        finally { notes.ResetForTests(); }
    }

    [Fact]
    public void AnEmptyNoteRemovesTheEntry()
    {
        var notes = AuditionNotes.Shared;
        notes.ResetForTests();
        try
        {
            notes.Set("Warm", VoiceEngine.Pocket, "stock:leo");
            notes.Set("  \n", VoiceEngine.Pocket, "stock:leo");
            Assert.False(notes.Notes.ContainsKey("pocket|stock:leo"));
            Assert.Empty(notes.Notes);
        }
        finally { notes.ResetForTests(); }
    }

    [Fact]
    public void ATestRunNeverSavesAndTheNotesAreThePCsNotTheBooks()
    {
        Assert.True(AppPaths.IsTestRun);
        var notes = AuditionNotes.Shared;
        notes.ResetForTests();
        try
        {
            var before = AppSettings.Current.AuditionNotes is { } d ? new Dictionary<string, string>(d) : null;
            notes.Set("Great for older men", VoiceEngine.Pocket, "stock:leo");
            var after = AppSettings.Current.AuditionNotes;
            Assert.False(after?.ContainsKey("pocket|stock:leo") ?? false);
            Assert.Equal(before?.Count ?? 0, after?.Count ?? 0);
            // Kept in this PC's settings (the Mac's synced voices.auditionNotes), never in the book.
            Assert.Equal(typeof(Dictionary<string, string>), Nullable.GetUnderlyingType(typeof(AppSettings).GetProperty("AuditionNotes")!.PropertyType) ?? typeof(AppSettings).GetProperty("AuditionNotes")!.PropertyType);
            Assert.Null(typeof(Project).GetProperty("AuditionNotes"));
            Assert.Null(typeof(ProjectSettings).GetProperty("AuditionNotes"));
        }
        finally { notes.ResetForTests(); }
    }

    [Fact]
    public void SearchMatchesNoteText()
    {
        var notes = AuditionNotes.Shared;
        notes.ResetForTests();
        try
        {
            var leo = new VoiceInfo(VoiceEngine.Pocket, "stock:leo", "Leo", Gender.Male);
            notes.Set("Gravelly, good for the captain", VoiceEngine.Pocket, "stock:leo");
            Assert.True(notes.Matches(leo, "CAPTAIN"));
            Assert.False(notes.Matches(leo, "villain"));
            Assert.False(notes.Matches(leo, "   "));
        }
        finally { notes.ResetForTests(); }
    }

    [AvaloniaFact]
    public void ThePencilEditsTheNoteAsTheNarratorTypes()
    {
        var notes = AuditionNotes.Shared;
        notes.ResetForTests();
        var libby = new VoiceInfo(VoiceEngine.Apple, "f2", "Libby", Gender.Female, Accent: "British", Quality: 2);
        try
        {
            // The pencil before Use, and its editor, which saves as the narrator types.
            var (line, button) = VoicesPage.AuditionNoteParts(libby);
            Assert.False(line.IsVisible);
            Assert.Equal("✎", button.Content);
            Assert.Equal("Add Audition Notes about Libby", ToolTip.GetTip(button));
            var flyout = Assert.IsType<Flyout>(button.Flyout);
            var panel = Assert.IsType<StackPanel>(flyout.Content);
            Assert.Contains("Audition Notes: Libby", panel.Children.OfType<TextBlock>().Select(t => t.Text));
            var box = panel.Children.OfType<TextBox>().Single();
            Assert.Equal(320, box.Width);
            Assert.Equal(120, box.Height);
            box.Text = "Crisp, a good headmistress";
            Avalonia.Threading.Dispatcher.UIThread.RunJobs();
            Assert.Equal("Crisp, a good headmistress", notes.Note(VoiceEngine.Apple, "f2"));
            Assert.True(line.IsVisible);
            Assert.Equal(3, line.MaxLines);
            Assert.Contains("Crisp, a good headmistress", line.Text);
            Assert.Equal("Edit your Audition Notes about Libby", ToolTip.GetTip(button));
            Assert.NotEqual("✎", button.Content);
            box.Text = "";
            Avalonia.Threading.Dispatcher.UIThread.RunJobs();
            Assert.False(line.IsVisible);
            Assert.Empty(notes.Notes);

        }
        finally { notes.ResetForTests(); }
    }
}
