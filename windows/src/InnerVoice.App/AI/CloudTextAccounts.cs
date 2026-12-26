using Avalonia.Threading;
using InnerVoice.App.Speech;
using InnerVoice.Core;
using InnerVoice.Core.AI;

namespace InnerVoice.App.AI;

/// One company's text models: its key, the narrator's yes, and the model list. The Mac's
/// CloudTextAccount.
public interface ICloudTextAccount
{
    CloudTextService Service { get; }
    IReadOnlyList<ClaudeModelInfo> Models { get; }
    string PreferredModelID { get; }
    bool IsSetUp { get; }
    /// A key the narrator already gave this company for something else (Gemini TTS).
    bool HasOtherKey { get; }
    string Warning { get; }
    string KeysPage { get; }
    string PrivacyHelp { get; }
    string KeyHint { get; }
    event Action? Changed;
    string NameOf(string id);
    void Save(string newKey, bool consent);
    void Disconnect();
    Task RefreshModels(CancellationToken ct = default);
    /// Throws unless the service is set up and the book allows its company.
    ITextModel TextModel(string modelID, bool bookAllowed, string book);
}

public static class CloudText
{
    public static ICloudTextAccount Account(CloudTextService s) => s switch
    {
        CloudTextService.Claude => ClaudeAccount.Shared,
        CloudTextService.Openai => KeyedTextAccount.OpenAI,
        _ => KeyedTextAccount.Gemini,
    };

    public static string NameOf(string modelID) => Account(CloudTextServices.Owner(modelID) ?? CloudTextService.Claude).NameOf(modelID);

    public static bool AnySetUp => CloudTextServices.All.Any(s => Account(s).IsSetUp);

    /// The model Clean Up Text, recaps, hints and spellings use: the chosen one when it's in
    /// the cloud, otherwise the first service that's set up. null when none is.
    public static (CloudTextService Service, string ModelID)? FeatureModel
    {
        get
        {
            if (ModelManager.Shared.CloudSelection is { } chosen) return Account(chosen.Service).IsSetUp ? chosen : null;
            foreach (var s in CloudTextServices.All)
                if (Account(s).IsSetUp) return (s, Account(s).PreferredModelID);
            return null;
        }
    }
}

/// ChatGPT (OpenAI) and Gemini's text models (Google). Gemini shares its key with Gemini TTS
/// (one Google key does both), but has its own yes: allowing the voices never allows the text
/// models, or the other way. Keys live in Windows Credential Manager; test runs keep them in memory.
public sealed class KeyedTextAccount : ICloudTextAccount
{
    public static KeyedTextAccount OpenAI { get; } = new(CloudTextService.Openai);
    public static KeyedTextAccount Gemini { get; } = new(CloudTextService.Gemini);

    const string CredentialTarget = "InnerVoice/openai";
    string? key;
    bool keyRead;

    KeyedTextAccount(CloudTextService service) => Service = service;

    public CloudTextService Service { get; }
    public event Action? Changed;

    /// Test runs only: the HTTP client underneath. A test run without one never goes online.
    public static HttpClient? TestHttp { get; set; }
    static HttpClient? Http => !AppPaths.IsTestRun ? null : TestHttp ?? throw new CloudTextException("Test runs don't go online.");

    bool IsOpenAI => Service == CloudTextService.Openai;
    string Title(string id) => id.StartsWith("gpt-", StringComparison.Ordinal) ? OpenAIText.Name(id) : GeminiText.Name(id);

    public IReadOnlyList<ClaudeModelInfo> Models =>
        (IsOpenAI ? AppSettings.Current.OpenAITextModels : AppSettings.Current.GeminiTextModels) is { Count: > 0 } saved ? saved
            : (IsOpenAI ? OpenAIText.BuiltIn : GeminiText.BuiltIn).Select(id => new ClaudeModelInfo(id, Title(id))).ToList();

    /// The default model, or the newest of its family once the company no longer lists it.
    public string PreferredModelID
    {
        get
        {
            var wanted = IsOpenAI ? OpenAIText.DefaultModelID : GeminiText.DefaultModelID;
            var ids = Models.Select(m => m.Id).ToList();
            return ids.Contains(wanted) ? wanted : ServiceCatalog.Suggestion(wanted, ids) ?? wanted;
        }
    }

    public string NameOf(string id) => Models.FirstOrDefault(m => m.Id == id)?.Name ?? Title(id);

    public bool Consented => (IsOpenAI ? AppSettings.Current.OpenAIConsent : AppSettings.Current.GeminiTextConsent) is not null;

    /// Read once and kept in memory: views ask through every redraw.
    public string? ApiKey
    {
        get
        {
            if (!IsOpenAI) return GeminiVoices.Shared.ApiKey;
            if (!keyRead)
            {
                keyRead = true;
                if (Stores) key = CredentialStore.Read(CredentialTarget);
            }
            return key;
        }
    }

    static bool Stores => OperatingSystem.IsWindows() && !AppPaths.IsTestRun;

    public bool IsSetUp => !string.IsNullOrWhiteSpace(ApiKey) && Consented;
    public bool HasOtherKey => !IsOpenAI && !string.IsNullOrWhiteSpace(GeminiVoices.Shared.ApiKey);

    /// For Gemini an empty key keeps the one its voices use.
    public void Save(string newKey, bool consent)
    {
        newKey = newKey.Trim();
        DateTime? date = consent ? DateTime.UtcNow : null;
        AppSettings.Update(s => { if (IsOpenAI) s.OpenAIConsent = date; else s.GeminiTextConsent = date; });
        if (!IsOpenAI)
        {
            if (newKey.Length > 0 || (!consent && GeminiVoices.Shared.Consented is null)) GeminiVoices.Shared.SaveKey(newKey);
        }
        else
        {
            key = newKey.Length == 0 ? null : newKey;
            keyRead = true;
            if (Stores)
            {
                if (key is null) CredentialStore.Delete(CredentialTarget);
                else CredentialStore.Write(CredentialTarget, key);
            }
        }
        Notify();
    }

    /// Forgets the yes, and the key unless Gemini's voices still use it. Books keep their
    /// permission, but nothing is sent until it's set up again.
    public void Disconnect()
    {
        Save("", consent: false);
        if (ModelManager.Shared.CloudSelection?.Service == Service) ModelManager.Shared.Selection = "";
    }

    public string Warning => IsOpenAI
        ? "ChatGPT runs in the cloud: the book text you send goes to OpenAI. OpenAI doesn't train on API data unless your organization has opted in, and may keep it for up to 30 days to check for abuse. The API is billed apart from a ChatGPT subscription."
        : "Gemini runs in the cloud: the book text you send goes to Google. With a paid API key Google doesn't use it to improve its products; with a free key it does, and people may read it. Use a key from a project with billing on for a book you don't own outright.";
    public string KeysPage => IsOpenAI ? "https://platform.openai.com/api-keys" : "https://aistudio.google.com/apikey";
    public string PrivacyHelp => IsOpenAI ? "https://developers.openai.com/api/docs/guides/your-data" : "https://ai.google.dev/gemini-api/terms";
    public string KeyHint => IsOpenAI ? "sk-…" : HasOtherKey ? "Leave empty to use the key your Gemini voices use" : "AIza…";

    /// Asks which models the key can use (no book text is sent).
    public async Task RefreshModels(CancellationToken ct = default)
    {
        if (ApiKey is not { Length: > 0 } k) throw CloudTextException.NotSetUp(Service);
        var ids = await KeyedText.ListModels(Service, k, Http, ct);
        if (ids.Count == 0) return;
        var found = ids.Select(id => new ClaudeModelInfo(id, Title(id))).ToList();
        await Dispatcher.UIThread.InvokeAsync(() => AppSettings.Update(s => { if (IsOpenAI) s.OpenAITextModels = found; else s.GeminiTextModels = found; }));
        Notify();
    }

    public ITextModel TextModel(string modelID, bool bookAllowed, string book) =>
        new KeyedTextModel(Service, ApiKey, Consented, bookAllowed, modelID, NameOf(modelID), Http, book,
            record => Dispatcher.UIThread.Post(() => CloudUsageStore.Shared.Add(record)));

    void Notify() => Dispatcher.UIThread.Post(() => Changed?.Invoke());
}
