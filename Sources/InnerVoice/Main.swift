import AppKit

/// Starts the CLI when there is a command after the app's name, else the app.
///   innervoice <command>      run it against the running app and exit (Agent/AgentCLI.swift)
///   InnerVoice.app           the app (App.swift)
@main
enum Main {
    static func main() {
        // The App Store copy has no innervoice command (Distribution).
        if !Distribution.appStore, let code = AgentCLI.runIfRequested() { exit(code) }
        VoicePack.pinHubCache()
        // Every test run (agent test copies, snapshots, --selftest), not only the agent's:
        // a snapshot run once reopened the person's real book through window restoration
        // and photographed it instead of the sample.
        if AgentSocket.isTestRun || SystemHooks.isTestRun { AgentDemo.isolateTestRun() }
        // A copy updated from 0.1.2 arrives as "Inner Voice.app" and renames itself.
        // Never the App Store copy: the store installs it, under its own name.
        if !Distribution.appStore,
           !SystemHooks.isTestRun || ProcessInfo.processInfo.environment["INNERVOICE_RENAME_TEST"] != nil,
           MainActor.assumeIsolated({ AppRename.renameIfNeeded() }) {
            RunLoop.main.run()
        }
        InnerVoiceApp.main()
    }
}

/// Debug test copies for the agent CLI (APP_STORE=/tmp/<name>): they never reopen or keep
/// real projects, and can open the sample book to have something to drive.
enum AgentDemo {
    /// No window restoration (it would reopen the person's real projects in the test copy),
    /// and a plain `pkill` (SIGTERM) closes the sample book without saving or autosaving it.
    /// Set in the argument domain, which lives in memory only, never in the real preferences.
    static func isolateTestRun() {
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["ApplePersistenceIgnoreState"] = true
        arguments["NSQuitAlwaysKeepsWindows"] = false
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated {
                for doc in NSDocumentController.shared.documents {
                    doc.updateChangeCount(.changeCleared)
                    doc.close()
                }
                // _exit, not exit: exit runs llama.cpp's static destructors, and with a model
                // still loaded ggml_metal_rsets_free asserts and aborts ("quit unexpectedly").
                // A normal quit unloads the model in applicationWillTerminate first; this path
                // has nothing else to flush (test runs save no projects or preferences).
                _exit(0)
            }
        }
        source.resume()
        termination = source
    }

    private static var termination: DispatchSourceSignal?

    /// INNERVOICE_DEMO=1 on a Debug test copy opens the sample book at launch.
    static func openIfRequested() {
        guard AgentSocket.isTestRun, ProcessInfo.processInfo.environment["INNERVOICE_DEMO"] == "1" else { return }
        pending = Task {
            for _ in 0..<40 where AppState.newDocument == nil { try? await Task.sleep(for: .seconds(0.25)) }
            _ = try? await openSample()
        }
    }

    /// The sample book still opening at launch: commands wait for it, so the first one finds it.
    static var pending: Task<Void, Never>?

    /// Opens SeedData's sample book in a new window and waits for the window to register.
    static func openSample() async throws -> OpenProjects.Entry {
        guard let newDocument = AppState.newDocument else {
            throw AgentError.unavailable("InnerVoice has no window open yet to start a project from. Try again in a second")
        }
        let before = Set(OpenProjects.all.map(\.id))
        let sample = SeedData.project()
        newDocument { InnerVoiceDocument(project: sample) }
        return try await AgentWait.newProject(after: before)
    }
}

/// Waiting for SwiftUI to open a project window and register it.
enum AgentWait {
    static func newProject(after before: Set<UUID>, seconds: Double = 10) async throws -> OpenProjects.Entry {
        let steps = Int(seconds / 0.1)
        for _ in 0..<steps {
            if let entry = OpenProjects.all.last(where: { !before.contains($0.id) }) { return entry }
            try? await Task.sleep(for: .seconds(0.1))
        }
        throw AgentError.invalid("the project window didn't open within \(Int(seconds)) seconds. Run `innervoice projects list` to see if it did later")
    }
}
