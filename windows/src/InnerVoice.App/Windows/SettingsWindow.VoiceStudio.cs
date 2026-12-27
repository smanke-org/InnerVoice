using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.Speech;
using InnerVoice.App.UI;
using InnerVoice.Core;
using InnerVoice.Core.Speech;

namespace InnerVoice.App.Windows;

/// VoiceStudio in Settings › Voices: one switch for the whole feature (off by default), and
/// while it's on, its speeds and Set Up…. The Mac's VoiceStudioRow, SpeedBadge, FastestTag and
/// VoiceStudioSetupSheet (Views/VoiceStudioSettings.swift).
public sealed partial class SettingsWindow
{
    Control VoiceStudioRow()
    {
        var studio = VoiceStudioVoices.Shared;
        var title = Ui.Row(Look.Sm, Ui.Text("VoiceStudio", 14, FontWeight.SemiBold), BetaBadge());
        if (studio.IsEnabled) title.Children.Add(VoiceStudioSpeedBadges());
        var toggle = new ToggleSwitch { IsChecked = studio.IsEnabled, OnContent = "On", OffContent = "Off" };
        ToolTip.SetTip(toggle, studio.IsEnabled ? "Turn off every VoiceStudio feature in InnerVoice" : "Turn on voices from the VoiceStudio app");
        toggle.IsCheckedChanged += (_, _) =>
        {
            bool on = toggle.IsChecked == true;
            if (on == studio.IsEnabled) return;
            studio.SetEnabled(on);
            if (on && !studio.IsSetUp) _ = VoiceStudioSetupDialog().ShowDialog(this);
        };
        var header = new DockPanel();
        DockPanel.SetDock(toggle, Dock.Right);
        header.Children.Add(toggle);
        header.Children.Add(title);
        var col = Ui.Column(Look.Xs, header,
            Ui.Text(studio.IsEnabled
                ? "Voices from VoiceStudio, a free app you install separately. It runs on this PC: the text it speaks never leaves the PC. InnerVoice uses only its voices you’re allowed to sell audiobooks with."
                : "Off. Turn on to use voices from VoiceStudio, a separate free app that runs speech models on this PC.", 12, wrap: TextWrapping.Wrap));
        if (studio.NeedsSetUp)
            col.Children.Add(Ui.Text("Not set up yet, so it has no voices to choose. Click Set Up…", 12, wrap: TextWrapping.Wrap));
        if (studio.IsEnabled)
            col.Children.Add(Ui.Row(Look.Sm, Ui.Button("Set Up…", () => _ = VoiceStudioSetupDialog().ShowDialog(this),
                tip: "Connect to VoiceStudio and choose which of its voices to use")));
        return Ui.Card(col, Look.Md);
    }

    public static Border BetaBadge()
    {
        var pill = Ui.Pill("Beta", BetaColor);
        ToolTip.SetTip(pill, "New: works, but may change");
        return pill;
    }

    static readonly Color BetaColor = Color.Parse("#9333EA");

    /// "⚡ 16× faster than real time": how fast a model speaks on this PC. Fast ones are
    /// highlighted, because speed is the point of them.
    public static Border SpeedBadge(double speed, bool measured)
    {
        bool fast = VoiceStudioTTS.IsFast(speed);
        var pill = Ui.Pill((fast ? "⚡ " : "") + VoiceStudioTTS.SpeedLabel(speed), fast ? Look.Recorded : Look.Gray);
        ToolTip.SetTip(pill, (measured ? "Measured on this PC. " : "Typical speed; measured on this PC once it has spoken a few lines. ")
            + $"An hour of audio takes {VoiceStudioTTS.DurationText(3600 / Math.Max(speed, 0.05))} to make.");
        return pill;
    }

    /// "Fastest": white on green, beside the fast models.
    public static Border FastestTag() => new()
    {
        CornerRadius = new CornerRadius(9),
        Padding = new Thickness(8, 2),
        Background = Look.Brush(Look.Recorded),
        Child = new TextBlock { Text = "Fastest", FontSize = 11, FontWeight = FontWeight.Bold, Foreground = Brushes.White },
    };

    /// The badges of the models VoiceStudio has ready (or every one it offers here before setup).
    public static Control VoiceStudioSpeedBadges()
    {
        var studio = VoiceStudioVoices.Shared;
        var ready = VoiceStudioTTS.Allowed.Where(m => studio.ReadyModels.Contains(m.Repo)).ToList();
        var row = Ui.Row(Look.Xs);
        foreach (var m in ready.Count == 0 ? VoiceStudioTTS.AllowedHere : ready)
            row.Children.Add(Ui.Row(2, Ui.Caption(m.Name), SpeedBadge(studio.Speed(m), studio.IsMeasured(m))));
        return row;
    }

    /// Setting up VoiceStudio: getting it, checking it's running, installing the chosen models,
    /// and what its licenses mean.
    public static Window VoiceStudioSetupDialog()
    {
        var studio = VoiceStudioVoices.Shared;
        var dialog = new Window
        {
            Title = "Set Up VoiceStudio", Width = 600, SizeToContent = SizeToContent.Height, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false,
            FontFamily = Look.UIFamily, Background = Look.Brush(Look.Paper),
        };
        static Button Link(string text, Window owner, string url)
        {
            var b = new Button { Content = text, Classes = { "link" }, Padding = new Thickness(0), Background = Brushes.Transparent };
            b.Click += (_, _) => _ = owner.Launcher.LaunchUriAsync(new Uri(url));
            return b;
        }
        var wanted = VoiceStudioTTS.AllowedHere.Take(1).Select(m => m.Repo).ToHashSet();
        bool working = false;
        string? progress = null, error = null;
        var stepOne = Ui.Column(Look.Sm);
        var stepTwo = Ui.Column(Look.Sm);
        bool IsRunning() => studio.Status is VoiceStudioVoices.StudioStatus.Running;
        List<VoiceStudioTTS.Model> ToInstall() =>
            VoiceStudioTTS.AllowedHere.Where(m => wanted.Contains(m.Repo) && !studio.ReadyModels.Contains(m.Repo)).ToList();

        void FillStepOne()
        {
            stepOne.Children.Clear();
            stepOne.Children.Add(Ui.Headline("1. Install and open VoiceStudio"));
            var line = studio.Status switch
            {
                VoiceStudioVoices.StudioStatus.Running r => Ui.Text($"✓ VoiceStudio {r.Version} is running", 13, brush: Look.Brush(Look.Recorded)),
                VoiceStudioVoices.StudioStatus.NotRunningStatus => Ui.Text(studio.IsInstalledOnPC ? "⚠ VoiceStudio isn’t open." : "⚠ VoiceStudio isn’t installed.", 13, brush: Look.Brush(Look.Retake)),
                _ => Ui.Text("Looking for VoiceStudio…", 13, brush: Look.Brush(Look.SecondaryInk)),
            };
            stepOne.Children.Add(line);
            if (studio.Status is not VoiceStudioVoices.StudioStatus.NotRunningStatus) return;
            var buttons = Ui.Row(Look.Sm);
            if (studio.IsInstalledOnPC)
                buttons.Children.Add(Ui.Button("Open VoiceStudio", () =>
                {
                    studio.OpenApp();
                    _ = Task.Run(async () => { await Task.Delay(TimeSpan.FromSeconds(8)); await studio.Refresh(); });
                }));
            else
                buttons.Children.Add(Ui.Button("Download VoiceStudio", () => _ = dialog.Launcher.LaunchUriAsync(new Uri(VoiceStudioTTS.DownloadPage)),
                    tip: "Opens VoiceStudio’s download page. Choose the Windows installer (“win-x64.exe”), then run it."));
            buttons.Children.Add(Ui.Button("Check Again", () => _ = studio.Refresh()));
            stepOne.Children.Add(buttons);
            stepOne.Children.Add(Ui.Caption(studio.IsInstalledOnPC
                ? "VoiceStudio takes a few seconds to start. Keep it open while InnerVoice speaks with its voices."
                : "On the download page, choose the installer that ends in “win-x64.exe” (“win-arm64.exe” on an ARM PC) and run it. Then open VoiceStudio and click Check Again.", TextWrapping.Wrap));
        }

        Control ModelRow(VoiceStudioTTS.Model m)
        {
            bool ready = studio.ReadyModels.Contains(m.Repo);
            bool here = VoiceStudioTTS.AllowedHere.Contains(m);
            int count = m == VoiceStudioTTS.Kokoro ? VoiceStudioTTS.KokoroVoices.Count : VoiceStudioTTS.VoxcpmVoices.Count;
            var what = m == VoiceStudioTTS.Kokoro
                ? $"{count} American and British voices. Can’t act out tones."
                : $"{count} voices designed from descriptions, acted in each tone. Slow: a long book takes hours.";
            Control mark;
            if (ready) mark = Ui.Text("✓", 14, FontWeight.Bold, Look.Brush(Look.Recorded));
            else
            {
                var box = new CheckBox { IsChecked = here && wanted.Contains(m.Repo), IsEnabled = here && !working };
                ToolTip.SetTip(box, here ? $"Download {m.Name} into VoiceStudio" : "Not in VoiceStudio for Windows yet");
                box.IsCheckedChanged += (_, _) => { if (box.IsChecked == true) wanted.Add(m.Repo); else wanted.Remove(m.Repo); FillStepTwo(); };
                mark = box;
            }
            var name = Ui.Row(Look.Xs, Ui.Text(m.Name, 13, FontWeight.SemiBold), SpeedBadge(studio.Speed(m), studio.IsMeasured(m)));
            if (VoiceStudioTTS.IsFast(studio.Speed(m))) name.Children.Add(FastestTag());
            if (m.ChineseOrigin)
            {
                var origin = Ui.Pill(LocalOriginTag, Look.Recorded);
                ToolTip.SetTip(origin, $"{m.Name} comes from {m.Developer}. It runs inside VoiceStudio on this PC from open model files ({m.License}): your book’s text and the audio never leave the PC. The only network use is the one-time model download from Hugging Face.");
                name.Children.Add(origin);
            }
            var detail = what + " " + (ready ? "Ready." : here ? $"{VoiceStudioTTS.SizeText(m.DownloadGB)} download." : "Not in VoiceStudio for Windows yet: it runs only on Macs with Apple silicon.")
                + $" License: {m.License}.";
            if (m == VoiceStudioTTS.VoxCPM2 && VoiceStudioTTS.WindowsBuild && !ready)
                detail += " On Windows, VoiceStudio runs it with CUDA, so it works best with an NVIDIA graphics card; its speech engine is a separate large download.";
            var row = new DockPanel();
            mark.VerticalAlignment = VerticalAlignment.Top;
            mark.Margin = new Thickness(0, 0, Look.Sm, 0);
            DockPanel.SetDock(mark, Dock.Left);
            row.Children.Add(mark);
            row.Children.Add(Ui.Column(2, name, Ui.Caption(detail, TextWrapping.Wrap)));
            return row;
        }

        void FillStepTwo()
        {
            stepTwo.Children.Clear();
            stepTwo.Children.Add(Ui.Headline("2. Choose voices"));
            foreach (var m in VoiceStudioTTS.Allowed) stepTwo.Children.Add(ModelRow(m));
            var install = Ui.Button("Download and Set Up", SetUp, primary: true);
            install.IsEnabled = IsRunning() && !working && ToInstall().Count > 0;
            var row = Ui.Row(Look.Sm, install);
            if (working) row.Children.Add(new ProgressBar { IsIndeterminate = true, Width = 80, VerticalAlignment = VerticalAlignment.Center });
            if (progress is not null) row.Children.Add(Ui.Text(progress, 12, brush: Look.Brush(Look.SecondaryInk)));
            stepTwo.Children.Add(row);
            if (error is not null) stepTwo.Children.Add(Ui.Text("⚠ " + error, 12, brush: Look.Brush(Look.Retake), wrap: TextWrapping.Wrap));
        }

        void Fill() { FillStepOne(); FillStepTwo(); }

        async void SetUp()
        {
            working = true;
            error = null;
            var models = ToInstall();
            FillStepTwo();
            try
            {
                foreach (var m in models)
                    await studio.Install(m, p => Avalonia.Threading.Dispatcher.UIThread.Post(() => { progress = p; FillStepTwo(); }));
                progress = "Done.";
                if (EngineSwitches.Shared.DefaultEngine == VoiceEngine.Apple) EngineSwitches.Shared.SetDefault(VoiceEngine.VoiceStudio);
            }
            catch (Exception e) when (e is SpeechException or OperationCanceledException or HttpRequestException)
            {
                progress = null;
                error = e.Message;
            }
            working = false;
            Fill();
        }

        var licenseNote = new Border
        {
            Background = Look.Brush(Look.Recorded.WithAlpha(Look.IsDark ? 0.18 : 0.08)),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(Look.Md),
            Child = Ui.Column(Look.Xs,
                Ui.Text("Audio you can sell", 13, FontWeight.SemiBold),
                Ui.Text("InnerVoice uses only VoiceStudio models whose licenses allow selling the audio you make with them. VoiceStudio’s own default voice model is for non-commercial use only, so InnerVoice never uses it: it chooses the model in VoiceStudio before speaking and stops if VoiceStudio is set to anything else. VoiceStudio also adds an inaudible watermark that marks the audio as AI-made.", 12, wrap: TextWrapping.Wrap),
                Link("VoiceStudio’s License", dialog, VoiceStudioTTS.LicensePage)),
        };

        var help = Ui.Button("?", () => Help.HelpWindow.Show(Help.HelpTopic.Voices), tip: "Help: Voices & Listening");
        var turnOff = Ui.Button("Turn Off VoiceStudio", () => { studio.SetEnabled(false); dialog.Close(); },
            tip: "Turn off every VoiceStudio feature in InnerVoice. VoiceStudio itself stays installed.");
        var done = new Button { Content = "Done", IsDefault = true };
        done.Classes.Add("accent");
        done.Click += (_, _) => { if (!working) dialog.Close(); };
        var left = Ui.Row(Look.Sm, help, turnOff);
        var footer = new DockPanel();
        DockPanel.SetDock(done, Dock.Right);
        footer.Children.Add(done);
        footer.Children.Add(left);

        void OnChanged() { if (!working) Fill(); else FillStepOne(); }
        studio.Changed += OnChanged;
        dialog.Closed += (_, _) => studio.Changed -= OnChanged;
        dialog.Opened += (_, _) => _ = studio.Refresh();
        Fill();
        dialog.Content = new StackPanel
        {
            Margin = new Thickness(Look.Xl), Spacing = Look.Md,
            Children =
            {
                Ui.Row(Look.Sm, Ui.Title("Set Up VoiceStudio"), BetaBadge()),
                Ui.Text("VoiceStudio is a free app, separate from InnerVoice, that runs speech models on this PC. InnerVoice asks it to speak each line; the text goes only to VoiceStudio on this PC, never to the internet.", 13, wrap: TextWrapping.Wrap),
                stepOne, stepTwo, licenseNote, footer,
            },
        };
        return dialog;
    }
}
