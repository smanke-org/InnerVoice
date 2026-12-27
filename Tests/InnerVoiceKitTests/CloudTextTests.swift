import Foundation
import Testing
@testable import InnerVoiceKit

private let turn = [ChatMessage(.system, "Rules"), ChatMessage(.user, "Text")]

@Test func eachCompanyHasItsOwnPermission() {
    var s = ProjectSettings()
    s.googleVoicesAllowed = .now
    s.setCloudText(.openai, allowed: .now)
    #expect(s.allowsText(selection: "openai:gpt-6.2-sol"))
    #expect(!s.allowsText(selection: "claude:claude-opus-5-6"))
    #expect(!s.allowsText(selection: "gemini:gemini-4-neon")) // voices only
    for local in ["", "apple", "file:/m.gguf", "catalog:phi-4", "omlx:gemini-like"] { #expect(s.allowsText(selection: local)) }
    #expect(CloudTextService.parse("gemini:gemini-4-neon")?.modelID == "gemini-4-neon")
}

@Test func onlyAModelOnThisMacPromisesTheBookStaysHere() {
    for local in ["apple", "file:/m.gguf", "catalog:phi-4", "omlx:gemini-like"] {
        #expect(TextPrivacy.tagNote(selection: local)?.contains("never leaves this Mac") == true)
    }
    for s in CloudTextService.allCases {
        #expect(TextPrivacy.tagNote(selection: s.selection("m")) == nil)
        #expect(TextPrivacy.cloudTitle(s).contains(s.company))
    }
    #expect(TextPrivacy.tagNote(selection: "")?.contains("never leaves") == false)
}

@Test func permissionsSurviveSaving() throws {
    var s = ProjectSettings()
    s.setCloudText(.gemini, allowed: Date(timeIntervalSince1970: 1000))
    let back = try JSONDecoder().decode(ProjectSettings.self, from: JSONEncoder().encode(s))
    #expect(back.googleTextAllowed != nil && back.openAITextAllowed == nil && back.cloudTextAllowed == nil)
}

@Test func openAIModelsAndNames() {
    let ids = ["gpt-6-luna", "gpt-6.2-sol", "gpt-4.1", "gpt-6.2-sol-2026-10-01", "gpt-5.3-codex", "gpt-6-pro", "gpt-image-2", "gpt-realtime-3", "o3", "gpt-oss-20b", "gpt-10-sol"]
    let json = try! JSONSerialization.data(withJSONObject: ["data": ids.map { ["id": $0] }])
    #expect(OpenAIText.models(json) == ["gpt-10-sol", "gpt-6.2-sol", "gpt-6-luna"])
    #expect(OpenAIText.name(of: "gpt-6.3-astra") == "GPT-6.3 Astra")
    #expect(OpenAIText.models(Data("{}".utf8)) == nil)
}

@Test func geminiModelsAndNames() {
    let ids = ["gemini-3.8-flash", "gemini-3.8-flash-tts", "gemini-4-neon", "gemini-embedding-2", "gemini-3-pro-image", "gemma-4-31b-it", "gemini-2.5-flash-001"]
    let json = try! JSONSerialization.data(withJSONObject: ["models": ids.map { ["name": "models/" + $0] }])
    #expect(GeminiText.models(json) == ["gemini-4-neon", "gemini-3.8-flash"])
    #expect(GeminiText.name(of: "gemini-3.5-flash-lite") == "Gemini 3.5 Flash Lite")
}

@Test func requestsAskForNothingToBeStored() {
    let o = OpenAIText.body(model: "m", messages: turn, maxTokens: 100)
    #expect(o["store"] as? Bool == false && o["instructions"] as? String == "Rules" && (o["input"] as? [Any])?.count == 1)
    let g = GeminiText.body(model: "m", messages: turn, maxTokens: 100)
    #expect(g["store"] as? Bool == false && g["system_instruction"] as? String == "Rules" && (g["input"] as? [Any])?.count == 1)
    #expect(JSONSerialization.isValidJSONObject(o) && JSONSerialization.isValidJSONObject(g))
}

@Test func geminiCountsThinkingOnceEitherWay() {
    func out(_ output: Int) -> Int? {
        GeminiText.reply(Data(#"{"status":"completed","steps":[],"usage":{"total_input_tokens":100,"total_output_tokens":\#(output),"total_thought_tokens":30,"total_tokens":190}}"#.utf8))?.outputTokens
    }
    #expect(out(60) == 90 && out(90) == 90)
}

@Test func pricesForEveryCompany() {
    #expect(TextPricing.price(for: "claude-opus-5-6")?.output == 20)
    #expect(TextPricing.price(for: "gpt-6.2-sol")?.input == 2)
    let y26 = Date(timeIntervalSince1970: 1_798_000_000), y27 = Date(timeIntervalSince1970: 1_799_000_000)
    #expect(TextPricing.price(for: "gemini-3.8-flash", on: y26)?.input == 0.75 && TextPricing.price(for: "gemini-3.8-flash", on: y27)?.input == 1.5)
    #expect(TextPricing.assumed(for: "gpt-7-sol")?.modelID == "gpt-6.2-sol")
    #expect(TextPricing.assumed(for: "gemini-5-neon")?.modelID == "gemini-4-neon")
    #expect(TextPricing.assumed(for: "gpt-7-brandnew") == nil)
    let e = CostEstimate(inputTokens: 1_000_000, outputTokens: 100_000)
    #expect(e.phrase(modelID: "gpt-6.2-sol") == "about $3.00")
    #expect(e.sentence(modelID: "gpt-7-brandnew").contains("OpenAI"))
    for id in OpenAIText.builtIn + GeminiText.builtIn { #expect(TextPricing.price(for: id) != nil, "\(id)") }
    #expect(ServiceCatalog.suggestion(for: "gpt-6.2-sol", in: ["gpt-8-luna", "gpt-8-sol"]) == "gpt-8-sol")
}

@Test func usageCostsCachedInputAtItsOwnPrice() {
    var r = CloudUsageRecord(day: "", book: "", service: .openai, model: "gpt-6.2-sol")
    r.inputTokens = 1_000_000; r.cacheReadTokens = 1_000_000; r.outputTokens = 100_000
    #expect(abs((r.cost ?? 0) - 3.10) < 0.0001)
}

@Test func omlxIsThisMacOnly() {
    #expect(OMLX.server("")?.absoluteString == "http://localhost:8000")
    #expect(OMLX.server("127.0.0.1:9000/v1")?.absoluteString == "http://127.0.0.1:9000")
    for bad in ["http://10.0.0.5:8000", "https://example.com", "http://localhost.example.com", "http://localhost@example.com", "ftp://localhost"] { #expect(OMLX.server(bad) == nil, "\(bad)") }
    #expect(OMLX.reply(Data(#"{"choices":[{"message":{"content":"<think>hm</think>{}"}}]}"#.utf8)) == "{}")
    let long = OMLX.body(model: "m", messages: turn, maxTokens: 10, grammar: #"s ::= "{" [a-z]{0,140} word{0,2}"#)["guided_grammar"] as? String
    #expect(long == #"s ::= "{" [a-z]* word{0,2}"#)
    #expect(OMLX.body(model: "m", messages: turn, maxTokens: 10, grammar: "g")["guided_grammar"] as? String == "g")
}

@Test func qwen4ClosesItsThinkingWithoutLineBreaks() {
    let qwen4 = "<|im_start|>{{- '<think>' -}}{{- '</think>' -}}"
    #expect(ChatTemplate.detect(template: qwen4) == .chatml)
    #expect(ChatTemplate.chatml.render(turn, prefill: "", closeThinking: true, emptyThinking: ChatTemplate.emptyThinking(template: qwen4)).hasSuffix("assistant\n<think></think>"))
    #expect(ChatTemplate.emptyThinking(template: "'<think>\\n\\n</think>\\n\\n'") == "<think>\n\n</think>\n\n")
}
