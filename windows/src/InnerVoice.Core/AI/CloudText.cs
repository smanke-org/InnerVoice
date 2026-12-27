// Ported from Sources/InnerVoiceKit/AI/CloudText.swift and Sources/InnerVoice/AI/CloudText.swift.
// oMLX isn't here: it runs only on Macs with Apple silicon.

using System.Net;
using System.Net.Http.Headers;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

namespace InnerVoice.Core.AI;

/// The companies whose cloud models can run the AI features. Each has its own key, its own
/// yes in Settings and its own permission in every book: a yes to one never covers another.
public enum CloudTextService { Claude, Openai, Gemini }

public static class CloudTextServices
{
    public static readonly IReadOnlyList<CloudTextService> All = [CloudTextService.Claude, CloudTextService.Openai, CloudTextService.Gemini];

    /// What the narrator sees: "Claude", "ChatGPT", "Gemini".
    public static string Title(this CloudTextService s) => s switch
    {
        CloudTextService.Claude => "Claude", CloudTextService.Openai => "ChatGPT", _ => "Gemini",
    };
    /// Who gets the text.
    public static string Company(this CloudTextService s) => s switch
    {
        CloudTextService.Claude => "Anthropic", CloudTextService.Openai => "OpenAI", _ => "Google",
    };
    /// Where to look up a price InnerVoice doesn't know.
    public static string PricePlace(this CloudTextService s) => s switch
    {
        CloudTextService.Claude => "in the Claude Console",
        CloudTextService.Openai => "on OpenAI’s pricing page",
        _ => "on Google’s Gemini pricing page",
    };
    public static CatalogService Catalog(this CloudTextService s) => s switch
    {
        CloudTextService.Claude => CatalogService.Claude, CloudTextService.Openai => CatalogService.Openai, _ => CatalogService.GeminiText,
    };
    public static CloudService Usage(this CloudTextService s) => s switch
    {
        CloudTextService.Claude => CloudService.Claude, CloudTextService.Openai => CloudService.Openai, _ => CloudService.GeminiText,
    };

    static string Prefix(CloudTextService s) => s switch
    {
        CloudTextService.Claude => Claude.SelectionPrefix, CloudTextService.Openai => "openai:", _ => "gemini:",
    };

    /// The saved model choice: "openai:gpt-6.2-sol".
    public static string Selection(this CloudTextService s, string modelID) => Prefix(s) + modelID;

    /// The service and model in a saved choice; null for a model on this computer.
    public static (CloudTextService Service, string ModelID)? Parse(string selection)
    {
        foreach (var s in All)
            if (selection.StartsWith(Prefix(s), StringComparison.Ordinal)) return (s, selection[Prefix(s).Length..]);
        return null;
    }

    /// Whose model an ID is, from how each company names them.
    public static CloudTextService? Owner(string modelID) =>
        modelID.StartsWith("claude-", StringComparison.Ordinal) ? CloudTextService.Claude :
        modelID.StartsWith("gpt-", StringComparison.Ordinal) ? CloudTextService.Openai :
        modelID.StartsWith("gemini-", StringComparison.Ordinal) ? CloudTextService.Gemini : null;

    /// When the narrator allowed this book's text to go to the company behind a cloud model.
    public static AppleDate? TextAllowed(this ProjectSettings p, CloudTextService s) => s switch
    {
        CloudTextService.Claude => p.CloudTextAllowed, CloudTextService.Openai => p.OpenAITextAllowed, _ => p.GoogleTextAllowed,
    };

    public static void SetTextAllowed(this ProjectSettings p, CloudTextService s, AppleDate? allowed)
    {
        switch (s)
        {
            case CloudTextService.Claude: p.CloudTextAllowed = allowed; break;
            case CloudTextService.Openai: p.OpenAITextAllowed = allowed; break;
            default: p.GoogleTextAllowed = allowed; break;
        }
    }

    /// Whether the chosen model may read this book: always for one on this computer.
    public static bool AllowsText(this ProjectSettings p, string selection) =>
        Parse(selection) is not { } cloud || p.TextAllowed(cloud.Service) is not null;
}

/// List prices for every cloud text model, in dollars per million tokens. Standard paid
/// rates, checked 2026-12-26: OpenAI's for prompts up to 272,000 tokens and Google's for
/// prompts up to 200,000 (InnerVoice sends a passage at a time, far below both).
public static class TextPricing
{
    readonly record struct Entry(double Input, double Output, double Cached);

    static readonly Dictionary<string, Entry> Listed = new()
    {
        ["gpt-6.3-astra"] = new(8, 40, 0.40),
        ["gpt-6.2-astra"] = new(8, 40, 0.40),
        ["gpt-6-astra"] = new(10, 50, 1),
        ["gpt-6.2-sol"] = new(2, 10, 0.10),
        ["gpt-6.1-sol"] = new(2, 10, 0.10),
        ["gpt-6-sol"] = new(2, 10, 0.20),
        ["gpt-6.1-terra"] = new(1, 5, 0.05),
        ["gpt-6-luna"] = new(0.10, 0.50, 0.01),
        ["gpt-5.6-sol"] = new(5, 30, 0.50),
        ["gpt-5.6-terra"] = new(2, 12, 0.20),
        ["gpt-5.6-luna"] = new(0.20, 1.20, 0.02),
        ["gpt-5.5"] = new(5, 30, 0.50),
        ["gpt-5.4"] = new(2.50, 15, 0.25),
        ["gpt-5.4-mini"] = new(0.75, 4.50, 0.075),
        ["gpt-5.4-nano"] = new(0.20, 1.25, 0.02),
        ["gpt-5.2"] = new(1.75, 14, 0.175),
        ["gpt-5.1"] = new(1.25, 10, 0.125),
        ["gemini-4-carbon"] = new(4, 20, 0.20),
        ["gemini-4-neon"] = new(3, 15, 0.15),
        ["gemini-4-hydrogen"] = new(1.50, 7.50, 0.075),
        ["gemini-helium"] = new(1.50, 7.50, 0.075),
        ["gemini-3.8-flash"] = new(1.50, 7.50, 0.15),
        ["gemini-3.6-flash"] = new(1.50, 7.50, 0.15),
        ["gemini-3.5-flash-lite"] = new(0.30, 2.50, 0.03),
        ["gemini-3.1-pro-preview"] = new(2, 12, 0.20),
        ["gemini-3.1-flash-lite"] = new(0.25, 1.50, 0.025),
        ["gemini-3-flash-preview"] = new(0.50, 3, 0.05),
        ["gemini-2.5-flash-lite"] = new(0.10, 0.40, 0.01),
    };
    /// Half price until the end of 2026.
    static readonly HashSet<string> HalfPriceIn2026 = ["gemini-3.8-flash", "gemini-3.6-flash"];
    static readonly DateTime Year2027 = new(2027, 1, 1, 0, 0, 0, DateTimeKind.Utc);

    static bool IsClaude(string id) => id.StartsWith("claude-", StringComparison.Ordinal);

    static Entry? Find(string modelID, DateTime? on)
    {
        if (!Listed.TryGetValue(modelID, out var e)) return null;
        return HalfPriceIn2026.Contains(modelID) && (on ?? DateTime.UtcNow) < Year2027 ? new(e.Input / 2, e.Output / 2, e.Cached / 2) : e;
    }

    public static ClaudePrice? Price(string modelID, DateTime? on = null) =>
        IsClaude(modelID) ? ClaudePricing.Price(modelID) : Find(modelID, on) is { } e ? new ClaudePrice(e.Input, e.Output) : null;

    /// What a cached input token costs, per million.
    public static double? CachedPrice(string modelID, DateTime? on = null) =>
        IsClaude(modelID) ? (ClaudePricing.Price(modelID) is { } p ? p.Input * 0.1 : null) : Find(modelID, on)?.Cached;

    /// For a model newer than any listed: the newest listed one of its family, whose price
    /// estimates use until this list has the real one.
    public static (string ModelID, ClaudePrice Price)? Assumed(string modelID, DateTime? on = null)
    {
        if (IsClaude(modelID)) return ClaudePricing.Assumed(modelID);
        if (Price(modelID, on) is not null || Family(modelID) is not { } family) return null;
        var newest = Listed.Keys.Where(k => Family(k) == family).OrderByDescending(Version, ByVersion).FirstOrDefault();
        return newest is not null && ByVersion.Compare(Version(newest), Version(modelID)) < 0 && Price(newest, on) is { } p ? (newest, p) : null;
    }

    /// The name without its version: "gpt-sol" for "gpt-6.2-sol". null without a version.
    public static string? Family(string modelID)
    {
        if (IsClaude(modelID)) return ClaudePricing.Family(modelID);
        if (CloudTextServices.Owner(modelID) is null) return null;
        var parts = modelID.Split('-');
        var words = parts.Where(p => !StartsWithDigit(p)).ToList();
        return words.Count == parts.Length ? null : string.Join("-", words);
    }

    static bool StartsWithDigit(string p) => p.Length > 0 && char.IsAsciiDigit(p[0]);

    internal static int[] Version(string modelID) =>
        (modelID.Split('-').FirstOrDefault(StartsWithDigit) ?? "").Split('.').Where(p => int.TryParse(p, out _)).Select(int.Parse).ToArray();

    static readonly Comparer<int[]> ByVersion = Comparer<int[]>.Create((a, b) => a.AsSpan().SequenceCompareTo(b));

    /// Newest version first; the services' lists come in no useful order.
    internal static List<string> NewestFirst(IEnumerable<string> ids) => ids.OrderByDescending(Version, ByVersion).ToList();
}

/// One reply from a cloud model: its text and what it used. `InputTokens` are those billed
/// at the full price; cached ones are counted apart.
public sealed record TextReply(string Text, bool Refused, long InputTokens, long CachedTokens, long OutputTokens);

static class JsonRead
{
    public static JsonObject? Object(byte[] data)
    {
        try { return JsonNode.Parse(data) as JsonObject; } catch (JsonException) { return null; }
    }
    public static string? Str(JsonNode? o, string key) => o is JsonObject j && j[key] is JsonValue v && v.TryGetValue<string>(out var s) ? s : null;
    public static long Num(JsonNode? o, string key) => o is JsonObject j && j[key] is JsonValue v && v.TryGetValue<long>(out var n) ? n : 0;
    public static IEnumerable<JsonObject> List(JsonNode? o, string key) => o is JsonObject j && j[key] is JsonArray a ? a.OfType<JsonObject>() : [];
}

/// OpenAI's Responses API (`POST v1/responses`), docs read 2026-12-26.
public static class OpenAIText
{
    public const string Host = "https://api.openai.com/v1/";
    public const string DefaultModelID = "gpt-6.2-sol";
    public static readonly IReadOnlyList<string> BuiltIn = ["gpt-6.3-astra", "gpt-6.2-sol", "gpt-6.1-terra", "gpt-6-luna"];

    /// Not text models, or ones that don't take the low reasoning effort InnerVoice asks for.
    static readonly HashSet<string> Other = ["audio", "image", "realtime", "transcribe", "tts", "search", "codex", "chat",
                                             "live", "instruct", "pro", "translate", "whisper", "embedding", "moderation"];

    /// The text models in `GET v1/models`, newest first. The list has IDs only: no names,
    /// kinds or prices, so the kind comes from the ID. Dated copies are left out.
    public static List<string>? Models(byte[] data) =>
        JsonRead.Object(data) is { } root && root["data"] is JsonArray
            ? TextPricing.NewestFirst(JsonRead.List(root, "data").Select(m => JsonRead.Str(m, "id")).OfType<string>().Where(IsTextModel)) : null;

    static bool IsTextModel(string id) =>
        Regex.IsMatch(id, @"^gpt-\d") && TextPricing.Version(id) is [>= 5, ..] && !Regex.IsMatch(id, @"-\d{4}-\d{2}-\d{2}$")
        && !id.Split('-').Any(Other.Contains);

    /// "GPT-6.3 Astra" for "gpt-6.3-astra".
    public static string Name(string id)
    {
        var parts = id.Split('-');
        return parts.Length < 2 || parts[0] != "gpt" ? id : string.Join(" ", parts.Skip(2).Select(Capital).Prepend("GPT-" + parts[1]));
    }

    internal static string Capital(string s) => s.Length == 0 ? s : char.ToUpperInvariant(s[0]) + s[1..];

    public static JsonObject Body(string model, IReadOnlyList<ChatMessage> messages, int maxTokens)
    {
        var body = new JsonObject
        {
            ["model"] = model,
            ["input"] = new JsonArray(messages.Where(m => m.Role != ChatRole.System).Select(m => (JsonNode)new JsonObject
            {
                ["role"] = m.Role == ChatRole.User ? "user" : "assistant", ["content"] = m.Content,
            }).ToArray()),
            ["max_output_tokens"] = Math.Max(4096, maxTokens * 4),
            ["reasoning"] = new JsonObject { ["effort"] = "low" },
            // Nothing is kept for later requests.
            ["store"] = false,
        };
        var system = string.Join("\n\n", messages.Where(m => m.Role == ChatRole.System).Select(m => m.Content));
        if (system.Length > 0) body["instructions"] = system;
        return body;
    }

    public static TextReply? Reply(byte[] data)
    {
        if (JsonRead.Object(data) is not { } json || json["output"] is not JsonArray) return null;
        var parts = JsonRead.List(json, "output").Where(o => JsonRead.Str(o, "type") == "message").SelectMany(o => JsonRead.List(o, "content")).ToList();
        bool refused = parts.Any(p => JsonRead.Str(p, "type") == "refusal") || JsonRead.Str(json["incomplete_details"], "reason") == "content_filter";
        var usage = json["usage"];
        long cached = JsonRead.Num((usage as JsonObject)?["input_tokens_details"], "cached_tokens");
        return new(string.Concat(parts.Select(p => JsonRead.Str(p, "text"))), refused,
                   Math.Max(0, JsonRead.Num(usage, "input_tokens") - cached), cached, JsonRead.Num(usage, "output_tokens"));
    }
}

/// Google's Interactions API with a text model (`POST v1beta/interactions`), docs read
/// 2026-12-26. Gemini TTS uses the same endpoint (`GeminiTTS`).
public static class GeminiText
{
    public const string DefaultModelID = "gemini-4-hydrogen";
    public static readonly IReadOnlyList<string> BuiltIn = ["gemini-4-carbon", "gemini-4-neon", "gemini-4-hydrogen", "gemini-3.8-flash", "gemini-3.5-flash-lite"];

    static readonly HashSet<string> Other = ["tts", "image", "live", "embedding", "audio", "robotics", "computer", "omni", "veo",
                                             "transcribe", "translate", "customtools", "native", "video", "exp", "latest"];

    /// The text models in `GET v1beta/models`, newest first.
    public static List<string>? Models(byte[] data)
    {
        if (JsonRead.Object(data) is not { } root) return null;
        var ids = JsonRead.List(root, "models").Select(m => JsonRead.Str(m, "name")).OfType<string>()
            .Select(n => n.StartsWith("models/", StringComparison.Ordinal) ? n[7..] : n);
        return TextPricing.NewestFirst(ids.Where(id => id.StartsWith("gemini-", StringComparison.Ordinal)
            && !id.Split('-').Any(Other.Contains) && !Regex.IsMatch(id, @"-\d{3}$|-\d{2}-\d{2,4}$")));
    }

    /// "Gemini 3.8 Flash" for "gemini-3.8-flash".
    public static string Name(string id) => string.Join(" ", id.Split('-').Select(OpenAIText.Capital));

    public static JsonObject Body(string model, IReadOnlyList<ChatMessage> messages, int maxTokens)
    {
        var body = new JsonObject
        {
            ["model"] = model,
            ["input"] = new JsonArray(messages.Where(m => m.Role != ChatRole.System).Select(m => (JsonNode)new JsonObject
            {
                ["type"] = m.Role == ChatRole.User ? "user_input" : "model_output",
                ["content"] = new JsonArray(new JsonObject { ["type"] = "text", ["text"] = m.Content }),
            }).ToArray()),
            ["generation_config"] = new JsonObject { ["thinking_level"] = "low", ["max_output_tokens"] = Math.Max(4096, maxTokens * 4) },
            ["store"] = false,
        };
        var system = string.Join("\n\n", messages.Where(m => m.Role == ChatRole.System).Select(m => m.Content));
        if (system.Length > 0) body["system_instruction"] = system;
        return body;
    }

    public static TextReply? Reply(byte[] data)
    {
        if (JsonRead.Object(data) is not { } json || (json["status"] is null && json["steps"] is null)) return null;
        var text = string.Concat(JsonRead.List(json, "steps").Where(s => JsonRead.Str(s, "type") == "model_output")
            .SelectMany(s => JsonRead.List(s, "content")).Where(c => (JsonRead.Str(c, "type") ?? "text") == "text").Select(c => JsonRead.Str(c, "text")));
        // Google stops a passage it won't answer without any text.
        bool refused = text.Length == 0 && JsonRead.Str(json, "status") is ("failed" or "incomplete");
        var u = json["usage"];
        long input = JsonRead.Num(u, "total_input_tokens"), cached = JsonRead.Num(u, "total_cached_tokens");
        long output = JsonRead.Num(u, "total_output_tokens"), total = JsonRead.Num(u, "total_tokens");
        // Thinking is billed as output. The total settles whether the output count has it.
        output = total == 0 ? output + JsonRead.Num(u, "total_thought_tokens") : Math.Max(output, total - input - JsonRead.Num(u, "total_tool_use_tokens"));
        return new(text, refused, Math.Max(0, input - cached), cached, output);
    }
}

public sealed class CloudTextException(string message, bool refused = false, Exception? inner = null) : Exception(message, inner)
{
    public bool Refused { get; } = refused;

    public static CloudTextException NotSetUp(CloudTextService s) => new($"Set up {s.Title()} in Settings › AI first.");
    public static CloudTextException BookNotAllowed(CloudTextService s) => new($"This book hasn't been allowed to use {s.Title()}. Nothing was sent.");
    public static CloudTextException BadReply(CloudTextService s) => new($"{s.Title()}'s reply couldn't be read.");
    public static CloudTextException Offline(CloudTextService s, Exception e) => new($"Couldn't reach {s.Company()}. Check the connection, then try again.", inner: e);
    public static CloudTextException Declined(CloudTextService s) => new($"{s.Title()} declined this passage.", refused: true);

    /// A passage the service declined, from any of them.
    public static bool IsRefusal(Exception e) => e is CloudTextException { Refused: true } || e is ClaudeException { Message: ClaudeException.Refused };

    /// What a failed request means, in the narrator's words.
    public static CloudTextException From(CloudTextService s, HttpStatusCode status, byte[] data)
    {
        var error = JsonRead.Object(data)?["error"];
        var message = (s == CloudTextService.Gemini ? GeminiTTS.ErrorMessage(data)?.Message : null) ?? JsonRead.Str(error, "message") ?? "";
        int code = (int)status;
        if (code == 401 || (code == 400 && message.Contains("API key", StringComparison.OrdinalIgnoreCase)))
            return new($"{s.Company()} didn't accept the API key. Check it in Settings › AI.");
        if (code == 429)
        {
            bool empty = s == CloudTextService.Openai
                ? (JsonRead.Str(error, "code") ?? JsonRead.Str(error, "type")) == "insufficient_quota" : GeminiTTS.IsOutOfQuota(data);
            return new(empty
                ? $"Your {s.Company()} API account has no credit or quota left. Check its billing page. A ChatGPT or Gemini subscription doesn't cover the API."
                : $"{s.Company()} asked InnerVoice to slow down. Try again in a minute.");
        }
        if (code >= 500) return new($"{s.Title()} is busy right now. Try again in a few minutes.");
        return new(message.Length == 0 ? $"{s.Company()} answered {code}." : $"{s.Company()} answered {code}: {message}");
    }
}

/// ChatGPT's and Gemini's requests: the model list, and prompts.
public static class KeyedText
{
    static readonly HttpClient Shared = new() { Timeout = TimeSpan.FromMinutes(10) };

    static string Host(CloudTextService s) => s == CloudTextService.Openai ? OpenAIText.Host : GeminiTTS.Host;

    /// Asks which models the key can use (no book text is sent).
    public static async Task<List<string>> ListModels(CloudTextService s, string key, HttpClient? http = null, CancellationToken ct = default)
    {
        var data = await Send(s, HttpMethod.Get, s == CloudTextService.Openai ? "models" : "models?pageSize=1000", null, key, http, ct);
        return (s == CloudTextService.Openai ? OpenAIText.Models(data) : GeminiText.Models(data)) ?? throw CloudTextException.BadReply(s);
    }

    internal static async Task<byte[]> Send(CloudTextService s, HttpMethod method, string path, JsonObject? body, string key, HttpClient? http, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(method, Host(s) + path);
        if (s == CloudTextService.Openai) request.Headers.Authorization = new AuthenticationHeaderValue("Bearer", key);
        else request.Headers.TryAddWithoutValidation("x-goog-api-key", key);
        if (body is not null) request.Content = new StringContent(body.ToJsonString(), Encoding.UTF8, "application/json");
        try
        {
            using var response = await (http ?? Shared).SendAsync(request, ct);
            var data = await response.Content.ReadAsByteArrayAsync(ct);
            return response.IsSuccessStatusCode ? data : throw CloudTextException.From(s, response.StatusCode, data);
        }
        catch (HttpRequestException e) { throw CloudTextException.Offline(s, e); }
        catch (OperationCanceledException e) when (!ct.IsCancellationRequested) { throw CloudTextException.Offline(s, e); }
        catch (FormatException) { throw new CloudTextException($"{s.Company()} didn't accept the API key. Check it in Settings › AI."); }
    }
}

/// One ChatGPT or Gemini model answering the AI features' prompts. Can only be made with a
/// key, the narrator's yes, and the book's yes for that company. Grammars are for models on
/// this PC and ignored here; replies go through the same parsers.
public sealed class KeyedTextModel : ITextModel
{
    readonly CloudTextService service;
    readonly string key, modelID, book;
    readonly HttpClient? http;
    readonly Action<CloudUsageRecord>? onUsage;

    public KeyedTextModel(CloudTextService service, string? apiKey, bool consented, bool bookAllowed, string modelID, string displayName,
                          HttpClient? http = null, string book = "", Action<CloudUsageRecord>? onUsage = null)
    {
        if (string.IsNullOrWhiteSpace(apiKey) || !consented) throw CloudTextException.NotSetUp(service);
        if (!bookAllowed) throw CloudTextException.BookNotAllowed(service);
        this.service = service;
        key = apiKey;
        this.modelID = modelID;
        this.http = http;
        this.book = book;
        this.onUsage = onUsage;
        DisplayName = displayName;
    }

    public string DisplayName { get; }
    public int PassageWords => 2500;
    public bool IsCloud => true;

    public async Task<string> Complete(IEnumerable<ChatMessage> messages, string? grammar, int maxTokens, Action<double>? progress = null,
                                       CancellationToken ct = default)
    {
        var list = messages.ToList();
        bool openAI = service == CloudTextService.Openai;
        var data = await KeyedText.Send(service, HttpMethod.Post, openAI ? "responses" : "interactions",
            openAI ? OpenAIText.Body(modelID, list, maxTokens) : GeminiText.Body(modelID, list, maxTokens), key, http, ct);
        var reply = (openAI ? OpenAIText.Reply(data) : GeminiText.Reply(data)) ?? throw CloudTextException.BadReply(service);
        onUsage?.Invoke(new CloudUsageRecord(CloudUsageRecord.DayOf(), book, service.Usage(), modelID)
        {
            InputTokens = reply.InputTokens, CacheReadTokens = reply.CachedTokens, OutputTokens = reply.OutputTokens, Requests = 1,
        });
        ct.ThrowIfCancellationRequested();
        if (reply.Refused) throw CloudTextException.Declined(service);
        progress?.Invoke(1);
        return reply.Text;
    }
}

/// What the app says about where a book's text goes, from the chosen model. "Never leaves this
/// PC" is said only when a model on this PC is chosen.
public static class TextPrivacy
{
    /// Under "InnerVoice found … lines"; null with a cloud model, which gets the warning instead.
    public static string? TagNote(string selection) =>
        CloudTextServices.Parse(selection) is not null ? null :
        selection.Length == 0 ? "Tag Speakers finds who says each one. It asks which AI model to use first." :
        "Tag Speakers uses the AI on this PC to find who says each one. Your manuscript never leaves this PC.";

    public static string CloudTitle(CloudTextService s) => $"You’re using a cloud AI: this book’s text goes to {s.Company()}";

    public static string CloudDetail(CloudTextService s, string model) =>
        $"{model} doesn’t run on this PC. Tag Speakers and Build Summaries send the manuscript to {s.Company()}, which charges for it. To keep the book on this PC, choose a model that runs here.";
}
