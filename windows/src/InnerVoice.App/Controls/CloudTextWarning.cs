using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.AI;
using InnerVoice.App.UI;
using InnerVoice.App.Windows;
using InnerVoice.Core.AI;

namespace InnerVoice.App.Controls;

/// The orange warning shown before Tag Speakers or Build Summaries while a cloud model is
/// chosen: whose computers the book goes to, and the way to another model (the Mac's too).
public static class CloudTextWarning
{
    /// Null with a model on this PC, or none.
    public static Border? For(Visual owner)
    {
        if (ModelManager.Shared.CloudSelection is not { } cloud) return null;
        var text = Ui.Column(2, Ui.Text(TextPrivacy.CloudTitle(cloud.Service), 14, FontWeight.Bold),
            Ui.Text(TextPrivacy.CloudDetail(cloud.Service, ModelManager.Shared.SelectionName), 13));
        foreach (var t in text.Children.OfType<TextBlock>()) t.TextWrapping = TextWrapping.Wrap;
        var icon = Ui.Text("⚠", 22, FontWeight.Bold, Look.Brush(Look.Retake));
        icon.VerticalAlignment = VerticalAlignment.Center;
        icon.Margin = new Thickness(0, 0, Look.Md, 0);
        var choose = Ui.Button("Choose AI Model…", () => SettingsWindow.Show(TopLevel.GetTopLevel(owner) as Window, "AI"), tip: "Open Settings › AI to pick a model on this PC or another cloud model");
        choose.VerticalAlignment = VerticalAlignment.Center;
        choose.Margin = new Thickness(Look.Md, 0, 0, 0);
        var dock = new DockPanel();
        DockPanel.SetDock(icon, Dock.Left);
        DockPanel.SetDock(choose, Dock.Right);
        dock.Children.Add(icon);
        dock.Children.Add(choose);
        dock.Children.Add(text);
        return new Border
        {
            Child = dock, Padding = new Thickness(Look.Md, Look.Sm), Margin = new Thickness(Look.Md, Look.Sm),
            CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1.5),
            BorderBrush = Look.Brush(Look.Retake), Background = Look.Brush(Look.Retake.WithAlpha(0.18)),
        };
    }
}
