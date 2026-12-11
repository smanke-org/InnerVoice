using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Windows;

/// "Press the key": the next key down becomes the Teleprompter's Next or Previous key (the
/// Mac's KeyRecorder). Esc cancels.
public sealed class KeyRecorderWindow : Window
{
    readonly bool next;
    readonly TextBlock problem;
    TeleprompterKey? result;

    KeyRecorderWindow(bool next)
    {
        this.next = next;
        Title = "Record Key";
        Width = 380;
        SizeToContent = SizeToContent.Height;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        FontFamily = Look.UIFamily;
        Background = Look.Brush(Look.Paper);
        problem = Ui.Text("", 13, brush: Look.Brush(Look.Attention), wrap: TextWrapping.Wrap);
        problem.IsVisible = false;
        var cancel = new Button { Content = "Cancel", Focusable = false, HorizontalAlignment = HorizontalAlignment.Center };
        cancel.Click += (_, _) => Close();
        Content = new StackPanel
        {
            Spacing = Look.Lg,
            Margin = new Thickness(Look.Section),
            Children =
            {
                Ui.Text(next ? "Press the Key for Next Paragraph" : "Press the Key for Previous Paragraph", 15, FontWeight.SemiBold),
                Ui.Text("Press a key, or your foot pedal or clicker. Esc cancels.", 13, brush: Look.Brush(Look.SecondaryInk), wrap: TextWrapping.Wrap),
                problem,
                cancel,
            },
        };
        AddHandler(KeyDownEvent, Pressed, RoutingStrategies.Tunnel);
    }

    void Pressed(object? sender, KeyEventArgs e)
    {
        e.Handled = true;
        if (e.Key == Key.Escape) { Close(); return; }
        // A modifier on its own isn't a key yet.
        if (e.Key is Key.LeftShift or Key.RightShift or Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin) return;
        var s = AppSettings.Current;
        string other = next ? s.TeleprompterBackKey.ToString() : s.RecordNextKey.ToString();
        var otherCustom = next ? s.TeleprompterRecordedBack : s.TeleprompterRecordedNext;
        string key = e.Key.ToString();
        if (TeleprompterKeys.Refusal(key, (int)e.KeyModifiers, other, otherCustom, next) is { } why)
        {
            problem.Text = why;
            problem.IsVisible = true;
            return;
        }
        int mods = (int)e.KeyModifiers & TeleprompterKeys.ModifierMask;
        result = new TeleprompterKey(TeleprompterKeys.Canonical(key), mods, TeleprompterKeys.KeyName(key, mods));
        Close();
    }

    /// The recorded key, or null when cancelled.
    public static async Task<TeleprompterKey?> Record(Window owner, bool next)
    {
        var w = new KeyRecorderWindow(next);
        await w.ShowDialog(owner);
        return w.result;
    }

    /// Tests: what a key press would record (or why not).
    public static (TeleprompterKey? Key, string? Refusal) Try(bool next, Key key, KeyModifiers mods)
    {
        var s = AppSettings.Current;
        string other = next ? s.TeleprompterBackKey.ToString() : s.RecordNextKey.ToString();
        var otherCustom = next ? s.TeleprompterRecordedBack : s.TeleprompterRecordedNext;
        if (TeleprompterKeys.Refusal(key.ToString(), (int)mods, other, otherCustom, next) is { } why) return (null, why);
        int m = (int)mods & TeleprompterKeys.ModifierMask;
        return (new TeleprompterKey(TeleprompterKeys.Canonical(key.ToString()), m, TeleprompterKeys.KeyName(key.ToString(), m)), null);
    }
}
