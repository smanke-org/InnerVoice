import Foundation
import InnerVoiceKit

/// Saved casts on this Mac: Application Support/Inner Voice/Saved Casts (test runs: a temp folder).
enum CastPresetLibrary {
    static let store = CastPresetStore(folder: SystemHooks.isTestRun
        ? FileManager.default.temporaryDirectory.appending(path: "InnerVoice-test-casts-\(ProcessInfo.processInfo.processIdentifier)")
        : URL.applicationSupportDirectory.appending(path: "Inner Voice/Saved Casts"))
}
