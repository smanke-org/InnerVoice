using System.Net;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using InnerVoice.Core.AI;
using Xunit;

namespace InnerVoice.Core.Tests;

/// The Mac's CloudTextTests.swift, plus the requests themselves against a fake server.
public class CloudTextTests
{
    static readonly ChatMessage[] Turn = [new(ChatRole.System, "Rules"), new(ChatRole.User, "Text")];
    static byte[] Bytes(string s) => Encoding.UTF8.GetBytes(s);

    [Fact]
    public void EachCompanyHasItsOwnPermission()
    {
        var s = new ProjectSettings { GoogleVoicesAllowed = AppleDate.Now };
        s.SetTextAllowed(CloudTextService.Openai, AppleDate.Now);
        Assert.True(s.AllowsText("openai:gpt-6.2-sol"));
        Assert.False(s.AllowsText("claude:claude-opus-5-6"));
        Assert.False(s.AllowsText("gemini:gemini-4-neon")); // voices only
        foreach (var local in new[] { "", "file:/m.gguf", "catalog:phi-4" }) Assert.True(s.AllowsText(local));
        // Saved under the Mac's names, and copied with the settings.
        var json = JsonSerializer.Serialize(s, ProjectJson.Options);
        Assert.Contains("\"openAITextAllowed\"", json);
        s.SetTextAllowed(CloudTextService.Gemini, AppleDate.Now);
        Assert.Contains("\"googleTextAllowed\"", JsonSerializer.Serialize(s, ProjectJson.Options));
    }

    [Fact]
    public void ModelListsKeepOnlyTextModelsNewestFirst()
    {
        string[] gpt = ["gpt-6-luna", "gpt-6.2-sol", "gpt-4.1", "gpt-6.2-sol-2026-10-01", "gpt-5.3-codex", "gpt-6-pro", "gpt-image-2", "gpt-realtime-3", "o3", "gpt-oss-20b", "gpt-10-sol"];
        var data = Bytes("{\"data\":[" + string.Join(",", gpt.Select(i => $"{{\"id\":\"{i}\"}}")) + "]}");
        Assert.Equal(["gpt-10-sol", "gpt-6.2-sol", "gpt-6-luna"], OpenAIText.Models(data));
        Assert.Null(OpenAIText.Models(Bytes("{}")));
        Assert.Equal("GPT-6.3 Astra", OpenAIText.Name("gpt-6.3-astra"));
        string[] gem = ["gemini-3.8-flash", "gemini-3.8-flash-tts", "gemini-4-neon", "gemini-embedding-2", "gemini-3-pro-image", "gemma-4-31b-it", "gemini-2.5-flash-001"];
        data = Bytes("{\"models\":[" + string.Join(",", gem.Select(i => $"{{\"name\":\"models/{i}\"}}")) + "]}");
        Assert.Equal(["gemini-4-neon", "gemini-3.8-flash"], GeminiText.Models(data));
        Assert.Equal("Gemini 3.5 Flash Lite", GeminiText.Name("gemini-3.5-flash-lite"));
    }

    [Fact]
    public void PricesForEveryCompany()
    {
        Assert.Equal(20, TextPricing.Price("claude-opus-5-6")!.Value.Output);
        Assert.Equal(0.75, TextPricing.Price("gemini-3.8-flash", new DateTime(2026, 12, 26, 0, 0, 0, DateTimeKind.Utc))!.Value.Input);
        Assert.Equal(1.5, TextPricing.Price("gemini-3.8-flash", new DateTime(2027, 1, 2, 0, 0, 0, DateTimeKind.Utc))!.Value.Input);
        Assert.Equal("gpt-6.2-sol", TextPricing.Assumed("gpt-7-sol")?.ModelID);
        Assert.Equal("gemini-4-neon", TextPricing.Assumed("gemini-5-neon")?.ModelID);
        Assert.Null(TextPricing.Assumed("gpt-7-brandnew"));
        var e = new CostEstimate(1_000_000, 100_000);
        Assert.Equal("about $3.00", e.Phrase("gpt-6.2-sol"));
        Assert.Contains("OpenAI", e.Sentence("gpt-7-brandnew"));
        foreach (var id in OpenAIText.BuiltIn.Concat(GeminiText.BuiltIn)) Assert.NotNull(TextPricing.Price(id));
        Assert.Equal("gpt-8-sol", ServiceCatalog.Suggestion("gpt-6.2-sol", ["gpt-8-luna", "gpt-8-sol"]));
        var r = new CloudUsageRecord("", "", CloudService.Openai, "gpt-6.2-sol") { InputTokens = 1_000_000, CacheReadTokens = 1_000_000, OutputTokens = 100_000 };
        Assert.Equal(3.10, r.Cost!.Value, 4);
        Assert.Contains("\"geminiText\"", JsonSerializer.Serialize(r with { Service = CloudService.GeminiText }, ProjectJson.Options));
    }

    [Fact]
    public void Qwen4ClosesItsThinkingWithoutLineBreaks()
    {
        Assert.Equal("<think></think>", ChatTemplates.EmptyThinking("{{- '<think>' -}}{{- '</think>' -}}"));
        Assert.Equal("<think>\n\n</think>\n\n", ChatTemplates.EmptyThinking("'<think>\\n\\n</think>\\n\\n'"));
        Assert.EndsWith("assistant\n<think></think>", ChatTemplate.ChatML.Render(Turn, "", true, "<think></think>"));
    }

    sealed class Server(HttpStatusCode status, string reply) : HttpMessageHandler
    {
        public List<(Uri Uri, JsonNode Body, string Auth)> Sent { get; } = [];
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage r, CancellationToken ct)
        {
            Sent.Add((r.RequestUri!, JsonNode.Parse(await r.Content!.ReadAsStringAsync(ct))!,
                r.Headers.Authorization?.ToString() ?? r.Headers.GetValues("x-goog-api-key").Single()));
            return new HttpResponseMessage(status) { Content = new StringContent(reply) };
        }
    }

    const string OpenAIReply = """{"status":"completed","output":[{"type":"reasoning","summary":[]},{"type":"message","content":[{"type":"output_text","text":"Hi"}]}],"usage":{"input_tokens":1000,"input_tokens_details":{"cached_tokens":400},"output_tokens":90}}""";
    const string GeminiReply = """{"status":"completed","steps":[{"type":"thought"},{"type":"model_output","content":[{"type":"text","text":"Hi"}]}],"usage":{"total_input_tokens":1000,"total_cached_tokens":400,"total_output_tokens":60,"total_thought_tokens":30,"total_tokens":1090}}""";

    [Theory]
    [InlineData(CloudTextService.Openai, "https://api.openai.com/v1/responses", OpenAIReply, "Bearer k", "instructions")]
    [InlineData(CloudTextService.Gemini, "https://generativelanguage.googleapis.com/v1beta/interactions", GeminiReply, "k", "system_instruction")]
    public async Task AsksForNothingToBeStoredAndCountsTokens(CloudTextService s, string url, string reply, string auth, string system)
    {
        var server = new Server(HttpStatusCode.OK, reply);
        CloudUsageRecord? used = null;
        var model = new KeyedTextModel(s, "k", true, true, "m", "M", new HttpClient(server), "book", r => used = r);
        Assert.Equal("Hi", await model.Complete(Turn, null, 100));
        var sent = Assert.Single(server.Sent);
        Assert.Equal(url, sent.Uri.ToString());
        Assert.Equal(auth, sent.Auth);
        Assert.False(sent.Body["store"]!.GetValue<bool>());
        Assert.Equal("Rules", sent.Body[system]!.GetValue<string>());
        Assert.Equal((600, 400, 90), (used!.InputTokens, used.CacheReadTokens, used.OutputTokens));
    }

    [Fact]
    public async Task ErrorsAndRefusalsSayWhatToDo()
    {
        async Task<Exception> Fail(CloudTextService s, HttpStatusCode code, string body) =>
            (await Record.ExceptionAsync(() => new KeyedTextModel(s, "k", true, true, "m", "M", new HttpClient(new Server(code, body))).Complete(Turn, null, 10)))!;
        Assert.Contains("no credit", (await Fail(CloudTextService.Openai, (HttpStatusCode)429, """{"error":{"code":"insufficient_quota"}}""")).Message);
        Assert.Contains("slow down", (await Fail(CloudTextService.Openai, (HttpStatusCode)429, """{"error":{"code":"rate_limit_exceeded"}}""")).Message);
        Assert.Contains("API key", (await Fail(CloudTextService.Gemini, HttpStatusCode.BadRequest, """{"error":{"message":"API key not valid."}}""")).Message);
        Assert.True(CloudTextException.IsRefusal(await Fail(CloudTextService.Openai, HttpStatusCode.OK, """{"output":[{"type":"message","content":[{"type":"refusal","refusal":"No"}]}]}""")));
        Assert.True(CloudTextException.IsRefusal(await Fail(CloudTextService.Gemini, HttpStatusCode.OK, """{"status":"failed","steps":[]}""")));
    }

    [Fact]
    public void NothingWithoutAKeyAYesAndTheBook()
    {
        Assert.Throws<CloudTextException>(() => new KeyedTextModel(CloudTextService.Openai, null, true, true, "m", "M"));
        Assert.Throws<CloudTextException>(() => new KeyedTextModel(CloudTextService.Openai, "k", false, true, "m", "M"));
        Assert.Throws<CloudTextException>(() => new KeyedTextModel(CloudTextService.Openai, "k", true, false, "m", "M"));
    }
}
