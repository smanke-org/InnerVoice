import Foundation
import Testing
@testable import InnerVoiceKit

@Suite struct VoiceStudioTests {
    @Test func onlyModelsWhoseOutputCanBeSold() {
        #expect(VoiceStudioTTS.allowed.allSatisfy { ["Apache-2.0", "MIT"].contains($0.license) })
        #expect(!VoiceStudioTTS.allowed.contains { $0.repo.contains("OmniVoice") || $0.repo.contains("OuteTTS") })
        #expect(VoiceEngine.engines.contains(.voicestudio))
        #expect(!VoiceEngine.voicestudio.isCloud)
    }

    @Test func requestNamesTheEngineAndAsksForPCM() throws {
        let data = try #require(VoiceStudioTTS.requestBody(text: "Hello.", voiceID: "kokoro:af_heart", design: nil, tone: .angry, kind: .spoken))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["model"] as? String == "mlx-audio")
        #expect(json["voice"] as? String == "af_heart")
        #expect(json["response_format"] as? String == "pcm")
        #expect(json["instruct"] == nil)
        #expect(json["seed"] as? Int == VoiceStudioTTS.seed(for: "kokoro:af_heart"))
        // Never "tts-1", which means whatever VoiceStudio has active.
        #expect(!String(decoding: data, as: UTF8.self).contains("tts-1"))
    }

    @Test func designedVoiceSendsItsDescriptionAndTone() throws {
        let voice = try #require(VoiceStudioTTS.voxcpmVoices.first)
        let data = try #require(VoiceStudioTTS.requestBody(text: "Hello.", voiceID: voice.voiceID, design: voice.design, tone: .whispered, kind: .spoken))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["model"] as? String == "voxcpm2")
        #expect(json["description"] as? String == voice.design)
        #expect(json["instruct"] as? String == "Whisper.")
        #expect(VoiceStudioTTS.requestBody(text: "x", voiceID: "omnivoice:any", design: nil, tone: .neutral, kind: nil) == nil)
    }

    @Test func seedsAreStableAndDiffer() {
        #expect(VoiceStudioTTS.seed(for: "voxcpm:narrator-f") == VoiceStudioTTS.seed(for: "voxcpm:narrator-f"))
        #expect(VoiceStudioTTS.seed(for: "voxcpm:narrator-f") != VoiceStudioTTS.seed(for: "voxcpm:narrator-m"))
    }

    @Test func voicesFollowWhatIsInstalled() {
        #expect(VoiceStudioTTS.voices(installed: []).isEmpty)
        let kokoro = VoiceStudioTTS.voices(installed: [VoiceStudioTTS.kokoro.repo])
        #expect(kokoro.count == VoiceStudioTTS.kokoroVoices.count)
        #expect(kokoro.contains { $0.voiceID == "kokoro:af_heart" && $0.gender == .female && $0.accent == "American" })
        #expect(kokoro.contains { $0.voiceID == "kokoro:bm_george" && $0.gender == .male && $0.accent == "British" })
        #expect(Set(VoiceStudioTTS.voxcpmVoices.map(\.voiceID)).count == VoiceStudioTTS.voxcpmVoices.count)
    }

    @Test func catalogReadsLicensesAndSkipsOtherModels() throws {
        let json = """
        {"models":[
          {"repo_id":"k2-fsa/OmniVoice","installed":true,"incomplete":false,"license_info":{"license":"CC-BY-NC","license_category":"noncommercial","commercial_inference":"restricted"}},
          {"repo_id":"mlx-community/Kokoro-82M-bf16","installed":true,"incomplete":false,"license_info":{"license":"apache-2.0","license_category":"permissive","commercial_inference":"unknown"}},
          {"repo_id":"openbmb/VoxCPM2","installed":true,"incomplete":true,"license_info":{"license":"apache-2.0"}}
        ]}
        """
        let c = VoiceStudioTTS.catalog(fromModels: Data(json.utf8))
        #expect(c["k2-fsa/OmniVoice"] == nil)
        #expect(c["mlx-community/Kokoro-82M-bf16"]?.installed == true)
        #expect(c["mlx-community/Kokoro-82M-bf16"]?.nonCommercial == false)
        #expect(c["openbmb/VoxCPM2"]?.incomplete == true)
        let nc = VoiceStudioTTS.catalog(fromModels: Data(#"{"models":[{"repo_id":"openbmb/VoxCPM2","installed":true,"license_info":{"license_category":"noncommercial"}}]}"#.utf8))
        #expect(nc["openbmb/VoxCPM2"]?.nonCommercial == true)
    }

    @Test func activeModelCheck() {
        let kokoro = Data(#"{"active":"mlx-audio","active_model":"mlx-community/Kokoro-82M-bf16"}"#.utf8)
        let oute = Data(#"{"active":"mlx-audio","active_model":"mlx-community/Llama-OuteTTS-1.0-1B-4bit"}"#.utf8)
        let omni = Data(#"{"active":"omnivoice","active_model":"k2-fsa/OmniVoice"}"#.utf8)
        let vox = Data(#"{"active":"voxcpm2","active_model":null}"#.utf8)
        #expect(VoiceStudioTTS.modelFolder(fromModels: Data(#"{"hf_cache_dir":"/a/hub","models":[]}"#.utf8)) == "/a/hub")
        #expect(VoiceStudioTTS.isActive(VoiceStudioTTS.kokoro, enginesResponse: kokoro))
        #expect(!VoiceStudioTTS.isActive(VoiceStudioTTS.kokoro, enginesResponse: oute))
        #expect(!VoiceStudioTTS.isActive(VoiceStudioTTS.kokoro, enginesResponse: omni))
        #expect(VoiceStudioTTS.isActive(VoiceStudioTTS.voxcpm2, enginesResponse: vox))
        #expect(!VoiceStudioTTS.isActive(VoiceStudioTTS.voxcpm2, enginesResponse: omni))
    }

    @Test func speedWords() {
        #expect(VoiceStudioTTS.speedLabel(16.2) == "16× faster than real time")
        #expect(VoiceStudioTTS.speedLabel(1.0) == "About real time")
        #expect(VoiceStudioTTS.speedLabel(0.5) == "Slower than real time")
        #expect(VoiceStudioTTS.isFast(16) && !VoiceStudioTTS.isFast(1))
        // A 90,000-word book: about 540,000 characters, about 10 hours of audio.
        let chars = 540_000
        #expect(VoiceStudioTTS.durationText(VoiceStudioTTS.audioSeconds(characters: chars)) == "about 10 hours")
        #expect(VoiceStudioTTS.durationText(VoiceStudioTTS.makingSeconds(characters: chars, speed: 16)) == "about 38 minutes")
        #expect(VoiceStudioTTS.durationText(30) == "under a minute")
        #expect(VoiceStudioTTS.durationText(2.5 * 3600) == "about 2.5 hours")
        #expect(VoiceStudioTTS.blend(nil, 10) == 10)
        #expect(VoiceStudioTTS.blend(16, 8) == 14)
    }
}
