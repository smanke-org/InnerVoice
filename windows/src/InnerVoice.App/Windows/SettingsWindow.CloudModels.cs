using Avalonia;
using Avalonia.Controls;
using Avalonia.Layout;
using Avalonia.Media;
using InnerVoice.App.AI;
using InnerVoice.App.UI;
using InnerVoice.Core.AI;

namespace InnerVoice.App.Windows;

/// Claude, ChatGPT and Gemini in Settings › AI: marked Cloud, with Set Up… until each has a key
/// and the narrator's yes, then a model menu. The Mac's CloudModelRow and CloudModelSetupSheet.
public sealed partial class SettingsWindow
{
    readonly HashSet<CloudTextService> refreshedModels = [];

    /// The orange Cloud mark used wherever a cloud model appears.
    public static Border CloudBadge(string company = "Anthropic")
    {
        var pill = Ui.Pill("Cloud", Look.Retake);
        ToolTip.SetTip(pill, $"Runs on {company}'s computers, not this PC");
        return pill;
    }

    static string About(CloudTextService s) => s switch
    {
        CloudTextService.Claude => "Anthropic's models, run in the cloud. The most accurate choice and nothing to download, but each passage of the book is sent to Anthropic, it needs an API key, and Anthropic charges for what you use. Each book asks before anything is sent.",
        CloudTextService.Openai => "OpenAI's GPT models, run in the cloud. Nothing to download, but each passage of the book is sent to OpenAI. It needs an API key, billed apart from a ChatGPT subscription. Each book asks before anything is sent.",
        _ => "Google's models, run in the cloud. Nothing to download, but each passage of the book is sent to Google. It needs an API key; the one for Gemini voices works too. Each book asks before anything is sent.",
    };

    Control CloudModelRow(CloudTextService service)
    {
        var mm = ModelManager.Shared;
        var account = CloudText.Account(service);
        bool chosen = mm.CloudSelection?.Service == service;
        var title = Ui.Row(Look.Sm, Ui.Text(service.Title(), 14, FontWeight.SemiBold), CloudBadge(service.Company()), Ui.Caption(service.Company()));
        if (chosen) title.Children.Add(Ui.Pill("In use", Look.Gray));
        var col = Ui.Column(Look.Xs, title,
            Ui.Text(About(service),
                    12, wrap: TextWrapping.Wrap));
        var actions = Ui.Row(Look.Sm);
        if (account.IsSetUp)
        {
            string current = chosen ? mm.CloudSelection!.Value.ModelID : account.PreferredModelID;
            // A chosen model the service stopped listing still shows.
            var models = account.Models.Any(m => m.Id == current) ? account.Models : account.Models.Append(new ClaudeModelInfo(current, account.NameOf(current))).ToList();
            var fresh = Speech.ServiceCatalogs.Shared.State(service.Catalog()).NewModels;
            var picker = new ComboBox
            {
                ItemsSource = models.Select(m => fresh.Contains(m.Id) ? m.Name + " (New)" : m.Name).ToList(),
                SelectedIndex = Math.Max(0, models.ToList().FindIndex(m => m.Id == current)),
                MinWidth = 200,
            };
            ToolTip.SetTip(picker, $"Which {service.Title()} model reads the book");
            picker.SelectionChanged += (_, _) =>
            {
                if (picker.SelectedIndex < 0 || picker.SelectedIndex >= models.Count) return;
                var id = models[picker.SelectedIndex].Id;
                if (mm.CloudSelection is { } now && now.Service == service && now.ModelID != id) mm.Selection = service.Selection(id);
            };
            actions.Children.Add(picker);
            if (!chosen)
                actions.Children.Add(Ui.Button($"Use {service.Title()}", () =>
                {
                    int i = picker.SelectedIndex;
                    mm.Selection = service.Selection(i >= 0 && i < models.Count ? models[i].Id : account.PreferredModelID);
                }, primary: true));
            actions.Children.Add(Ui.Button("Disconnect", account.Disconnect, tip: "Nothing more is sent, and the key is forgotten"));
            if (refreshedModels.Add(service)) _ = Speech.ServiceCatalogs.Shared.Refresh(service.Catalog());
        }
        else actions.Children.Add(Ui.Button("Set Up…", () => _ = CloudSetupDialog(service).ShowDialog(this)));
        col.Children.Add(actions);
        if (account.IsSetUp) AddCatalogRow(col, service.Catalog(), "Models");
        return Ui.Card(col, Look.Md);
    }

    /// The cloud warning, the key, and the narrator's yes. Checking the key lists models only;
    /// no book text is sent.
    public static Window CloudSetupDialog(CloudTextService service = CloudTextService.Claude)
    {
        var account = CloudText.Account(service);
        bool claude = service == CloudTextService.Claude;
        var dialog = new Window
        {
            Title = $"Set Up {service.Title()}", Width = 500, SizeToContent = SizeToContent.Height, CanResize = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ShowInTaskbar = false,
            FontFamily = Look.UIFamily, Background = Look.Brush(Look.Paper),
        };
        var howToCheck = new Button { Content = claude ? "How to check" : $"How {service.Company()} uses API data", Classes = { "link" }, Padding = new Thickness(0), Background = Brushes.Transparent };
        howToCheck.Click += (_, _) => _ = dialog.Launcher.LaunchUriAsync(new Uri(account.PrivacyHelp));
        var warning = new Border
        {
            Background = Look.Brush(Look.Retake.WithAlpha(Look.IsDark ? 0.18 : 0.08)),
            CornerRadius = new CornerRadius(8),
            Padding = new Thickness(Look.Md),
            Child = Ui.Column(Look.Xs, Ui.Text(account.Warning, 13, wrap: TextWrapping.Wrap), howToCheck),
        };
        var key = new TextBox { PasswordChar = '•', PlaceholderText = account.KeyHint };
        var getKey = new Button { Content = claude ? "Get a key in the Claude Console" : $"Get a key from {service.Company()}", Classes = { "link" }, Padding = new Thickness(0), Background = Brushes.Transparent };
        getKey.Click += (_, _) => _ = dialog.Launcher.LaunchUriAsync(new Uri(account.KeysPage));
        var agree = new CheckBox { Content = $"I understand that book text I send to {service.Title()} goes to {service.Company()}." };
        var problem = Ui.Text("", 12, brush: Look.Brush(Look.Attention), wrap: TextWrapping.Wrap);
        problem.IsVisible = false;
        var connect = new Button { Content = "Connect", IsDefault = true, IsEnabled = false };
        connect.Classes.Add("accent");
        var cancel = new Button { Content = "Cancel", IsCancel = true };
        cancel.Click += (_, _) => dialog.Close();
        void Update() => connect.IsEnabled = (account.HasOtherKey || !string.IsNullOrWhiteSpace(key.Text)) && agree.IsChecked == true;
        key.TextChanged += (_, _) => Update();
        agree.IsCheckedChanged += (_, _) => Update();
        connect.Click += async (_, _) =>
        {
            connect.IsEnabled = false;
            connect.Content = "Checking…";
            problem.IsVisible = false;
            // A mistyped key must not replace the one Gemini's voices use.
            var voicesKey = service == CloudTextService.Gemini ? Speech.GeminiVoices.Shared.ApiKey : null;
            try
            {
                account.Save(key.Text ?? "", consent: true);
                await account.RefreshModels();
                if (ModelManager.Shared.CloudSelection?.Service != service) ModelManager.Shared.Selection = service.Selection(account.PreferredModelID);
                _ = Speech.ServiceCatalogs.Shared.Refresh(service.Catalog());
                dialog.Close();
            }
            catch (Exception e)
            {
                account.Save("", consent: false);
                if (voicesKey is not null) Speech.GeminiVoices.Shared.SaveKey(voicesKey);
                problem.Text = e.Message;
                problem.IsVisible = true;
                connect.Content = "Connect";
                Update();
            }
        };
        var buttons = Ui.Row(Look.Sm, cancel, connect);
        buttons.HorizontalAlignment = HorizontalAlignment.Right;
        dialog.Content = new StackPanel
        {
            Margin = new Thickness(Look.Xl), Spacing = Look.Md,
            Children =
            {
                Ui.Row(Look.Sm, Ui.Title($"Set Up {service.Title()}"), CloudBadge(service.Company())),
                warning,
                Ui.Column(Look.Xs, Ui.Headline("API key"), key, getKey),
                agree, problem, buttons,
            },
        };
        return dialog;
    }
}
