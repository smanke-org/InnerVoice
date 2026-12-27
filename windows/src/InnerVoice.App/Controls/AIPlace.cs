using Avalonia.Controls;
using Avalonia.Media;
using InnerVoice.App.Speech;
using InnerVoice.App.UI;
using InnerVoice.Core;
using InnerVoice.Core.Speech;

namespace InnerVoice.App.Controls;

/// Where an AI runs, on this PC or in the cloud (the Mac's AIPlace): Settings › AI,
/// Settings › Voices and the engine menus are grouped by it, so it's always plain which
/// choices keep the book on the PC.
public static class AIPlace
{
    public const string Local = "On This PC", Cloud = "Cloud";

    /// Green for a safe choice, orange for Cloud.
    public static Color Tint(bool cloud) => cloud ? Look.Retake : Look.Recorded;

    /// The heading of a local or cloud section, with what it means for the book.
    public static Control Header(bool cloud, string title, string detail) => Ui.Column(Look.Xs,
        Ui.Row(Look.Sm, Ui.Text(title, 17, FontWeight.SemiBold), Ui.Pill(cloud ? "Text leaves this PC" : "Runs on this PC", Tint(cloud))),
        Ui.Text(detail, 12, brush: Look.Brush(Look.SecondaryInk), wrap: TextWrapping.Wrap));

    /// An engine menu's items under "On This PC" and "Cloud" headings (which can't be picked).
    public static List<ComboBoxItem> MenuItems(IReadOnlyList<VoiceEngine> choices, Func<VoiceEngine, ComboBoxItem> item)
    {
        var items = new List<ComboBoxItem>();
        foreach (var cloud in new[] { false, true })
        {
            var group = choices.Where(e => e.IsCloud() == cloud).ToList();
            if (group.Count == 0) continue;
            items.Add(new ComboBoxItem { Content = cloud ? Cloud : Local, IsEnabled = false, FontWeight = FontWeight.SemiBold, FontSize = 12 });
            items.AddRange(group.Select(item));
        }
        return items;
    }

    public static int IndexOf(List<ComboBoxItem> items, VoiceEngine engine) => items.FindIndex(i => i.Tag is VoiceEngine e && e == engine);
}
