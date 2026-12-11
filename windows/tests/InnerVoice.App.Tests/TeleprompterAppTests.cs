using Avalonia.Controls;
using Avalonia.Headless;
using Avalonia.Headless.XUnit;
using Avalonia.Input;
using Avalonia.LogicalTree;
using Avalonia.Styling;
using Avalonia.Threading;
using InnerVoice.App.Document;
using InnerVoice.App.Pages;
using InnerVoice.App.Speech;
using InnerVoice.App.Windows;
using InnerVoice.Core;
using Xunit;

namespace InnerVoice.App.Tests;

/// The Teleprompter's keys (the narrator's choice, caught before a focused button or anything
/// else) and Follow My Voice fed with a made-up transcript (no microphone in test runs): the
/// Mac's SelfTestTeleprompter. Snapshots with INNERVOICE_SNAP_DIR.
public class TeleprompterAppTests
{
    static void Pump()
    {
        for (int i = 0; i < 5; i++) Dispatcher.UIThread.RunJobs();
    }

    static void WaitFor(Func<bool> done)
    {
        var until = DateTime.Now.AddSeconds(10);
        while (!done() && DateTime.Now < until) { Dispatcher.UIThread.RunJobs(); Thread.Sleep(20); }
    }

    static void ResetKeys() => AppSettings.Update(s =>
    {
        s.RecordNextKey = NextKey.Space;
        s.TeleprompterBackKey = BackKey.LeftOrUp;
        s.TeleprompterRecordedNext = null;
        s.TeleprompterRecordedBack = null;
        s.TeleprompterFollowVoice = false;
    });

    [AvaloniaFact]
    public void ChosenKeysMoveAndNeverReachAFocusedButton()
    {
        ResetKeys();
        var doc = ProjectDocument.Unsaved(TestApp.Sample());
        var w = new ProjectWindow(doc) { Width = 1280, Height = 820 };
        try
        {
            w.Show();
            w.Workspace.Go(PageKind.Teleprompter);
            Pump();
            var page = (TeleprompterPage)w.FindPage(PageKind.Teleprompter)!;
            var all = doc.Project.Chapters.SelectMany(c => c.Paragraphs).Where(p => p.Style is ParagraphStyle.Body or ParagraphStyle.BlockQuote).ToList();
            int Index() => all.FindIndex(p => p.Id == w.Workspace.TeleprompterParagraph);
            int start = Math.Max(0, Index());

            // Space with the Previous button focused: moves on once, and the button never clicks.
            var previous = page.GetLogicalDescendants().OfType<Button>().First(b => b.Content as string == "‹ Previous");
            previous.Focus();
            w.KeyPressQwerty(PhysicalKey.Space, RawInputModifiers.None);
            w.KeyReleaseQwerty(PhysicalKey.Space, RawInputModifiers.None);
            Pump();
            Assert.Equal(start + 1, Index());
            w.KeyPressQwerty(PhysicalKey.ArrowLeft, RawInputModifiers.None);
            w.KeyReleaseQwerty(PhysicalKey.ArrowLeft, RawInputModifiers.None);
            Pump();
            Assert.Equal(start, Index());

            // Enter chosen: Space does nothing, Enter moves on; no Previous key: ← does nothing.
            AppSettings.Update(s => { s.RecordNextKey = NextKey.Return; s.TeleprompterBackKey = BackKey.None; });
            Pump();
            page.Focus();
            w.KeyPressQwerty(PhysicalKey.Space, RawInputModifiers.None);
            w.KeyReleaseQwerty(PhysicalKey.Space, RawInputModifiers.None);
            w.KeyPressQwerty(PhysicalKey.ArrowLeft, RawInputModifiers.None);
            w.KeyReleaseQwerty(PhysicalKey.ArrowLeft, RawInputModifiers.None);
            Pump();
            Assert.Equal(start, Index());
            w.KeyPressQwerty(PhysicalKey.Enter, RawInputModifiers.None);
            w.KeyReleaseQwerty(PhysicalKey.Enter, RawInputModifiers.None);
            Pump();
            Assert.Equal(start + 1, Index());

            // A recorded pedal key (F13), and a held key moves only once.
            var (f13, why) = KeyRecorderWindow.Try(next: true, Key.F13, KeyModifiers.None);
            Assert.Null(why);
            Assert.Equal("F13", f13!.Name);
            Assert.NotNull(KeyRecorderWindow.Try(next: true, Key.B, KeyModifiers.Control).Refusal);
            AppSettings.Update(s => { s.TeleprompterRecordedNext = f13; s.RecordNextKey = NextKey.Custom; });
            Pump();
            page.Focus();
            w.KeyPressQwerty(PhysicalKey.F13, RawInputModifiers.None);
            w.KeyPressQwerty(PhysicalKey.F13, RawInputModifiers.None);
            w.KeyReleaseQwerty(PhysicalKey.F13, RawInputModifiers.None);
            Pump();
            Assert.Equal(start + 2, Index());
            Assert.Equal(TeleprompterKeys.Action.Next, TeleprompterPage.ActionFor(Key.F13, KeyModifiers.None));
            Assert.Null(TeleprompterPage.ActionFor(Key.Enter, KeyModifiers.None));
        }
        finally { ResetKeys(); w.Close(); }
    }

    [AvaloniaFact]
    public void FollowMyVoiceMovesOnAsTheNarratorReads()
    {
        ResetKeys();
        foreach (var (variant, name) in new[] { (ThemeVariant.Light, "light"), (ThemeVariant.Dark, "dark") })
        {
            Avalonia.Application.Current!.RequestedThemeVariant = variant;
            var doc = ProjectDocument.Unsaved(TestApp.Sample());
            var w = new ProjectWindow(doc) { Width = 1280, Height = 820 };
            void Shot(string file)
            {
                Pump();
                if (Environment.GetEnvironmentVariable("INNERVOICE_SNAP_DIR") is { } dir)
                {
                    Directory.CreateDirectory(dir);
                    w.CaptureRenderedFrame()?.Save(Path.Combine(dir, $"{file}-{name}.png"), (int?)null);
                }
            }
            try
            {
                w.Show();
                w.Workspace.Go(PageKind.Teleprompter);
                Pump();
                var page = (TeleprompterPage)w.FindPage(PageKind.Teleprompter)!;
                var all = doc.Project.Chapters.SelectMany(c => c.Paragraphs).Where(p => p.Style is ParagraphStyle.Body or ParagraphStyle.BlockQuote).ToList();
                int Index() => all.FindIndex(p => p.Id == w.Workspace.TeleprompterParagraph);
                Shot("Teleprompter-Keys");

                var toggle = page.GetLogicalDescendants().OfType<Avalonia.Controls.Primitives.ToggleButton>().First(b => b.Content as string == "Follow My Voice");
                toggle.IsChecked = true;
                WaitFor(() => page.Follow.Follower is not null && page.Follow.Status == VoiceFollow.FollowStatus.Listening);
                Assert.Equal(VoiceFollow.FollowStatus.Listening, page.Follow.Status);
                Assert.True(AppSettings.Current.TeleprompterFollowVoice);
                int start = Math.Max(0, Index());

                // Read the paragraph aloud a word at a time, one word skipped: it moves to the next.
                var words = all[start].Text.Split(' ').ToList();
                if (words.Count > 8) words.RemoveAt(3);
                var said = new List<string>();
                foreach (var word in words.Take(words.Count / 2)) { said.Add(word); page.Follow.Hear(string.Join(' ', said)); }
                Pump();
                Assert.Equal(start, Index());
                Shot("Teleprompter-Follow");
                foreach (var word in words.Skip(words.Count / 2)) { said.Add(word); page.Follow.Hear(string.Join(' ', said)); }
                Pump();
                Assert.Equal(start + 1, Index());

                // Talking off the page: Lost My Place; the Next key still nudges it on.
                page.Follow.NewTask();
                said.Clear();
                foreach (var word in "so anyway where was I let me just get a glass of water before we go again".Split(' ')) { said.Add(word); page.Follow.Hear(string.Join(' ', said)); }
                Assert.Equal(VoiceFollow.FollowStatus.Lost, page.Follow.Status);
                Shot("Teleprompter-Lost");
                page.Focus();
                w.KeyPressQwerty(PhysicalKey.Space, RawInputModifiers.None);
                w.KeyReleaseQwerty(PhysicalKey.Space, RawInputModifiers.None);
                Pump();
                Assert.Equal(start + 2, Index());
                Assert.Equal(start + 2, page.Follow.Follower!.Paragraph);
                Assert.Equal(VoiceFollow.FollowStatus.Listening, page.Follow.Status);

                toggle = page.GetLogicalDescendants().OfType<Avalonia.Controls.Primitives.ToggleButton>().First(b => b.Content as string == "Follow My Voice");
                toggle.IsChecked = false;
                Pump();
                Assert.Equal(VoiceFollow.FollowStatus.Off, page.Follow.Status);
            }
            finally { ResetKeys(); w.Close(); }
        }
        Avalonia.Application.Current!.RequestedThemeVariant = ThemeVariant.Light;
    }

    [AvaloniaFact]
    public void SettingsOffersTheKeysAndFollowMyVoice()
    {
        ResetKeys();
        var s = SettingsWindow.Show(null, "Teleprompter");
        try
        {
            Pump();
            var texts = s.GetLogicalDescendants().OfType<TextBlock>().Select(t => t.Text).ToList();
            var boxes = s.GetLogicalDescendants().OfType<ComboBox>().ToList();
            Assert.Contains(boxes, b => b.ItemsSource is IEnumerable<string> items && items.Contains("Record Key…") && items.Contains("Right Arrow"));
            Assert.Contains(boxes, b => b.ItemsSource is IEnumerable<string> items && items.Contains("Left or Up Arrow") && items.Contains("None"));
            Assert.Contains(s.GetLogicalDescendants().OfType<CheckBox>(), c => c.Content as string == "Follow my voice as I read");
        }
        finally { s.Close(); }
    }
}
