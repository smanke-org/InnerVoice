import AppKit
import InnerVoiceKit
import SwiftUI

// InnerVoice
//   InnerVoice                        the app
//   APP_SNAPSHOT=<dir> InnerVoice      open the sample book, save a PNG of every page, panel and Settings tab, quit
//   InnerVoice --selftest              run the self-test on the sample book and quit with 0 or 1 (tools/selftest.sh)
//   APP_MODELS=<dir>                   keep downloaded models somewhere else (tests)
//   APP_ACCENT=<id>                    run with another accent from Theme.all (UI/Theme.swift)
//   innervoice <command>               the agent CLI (Agent/AgentCLI.swift); Main.swift starts it or the app

struct InnerVoiceApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        DocumentGroup(newDocument: { InnerVoiceDocument() }) { file in
            ProjectWindow(document: file.document, fileURL: file.fileURL)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .background(WindowOpener())
        }
        .defaultSize(width: 1280, height: 820)
        .windowToolbarStyle(.unified)
        .commands {
            SystemAppCommands()
            SystemHelpCommands()
            SidebarCommands()
            ToolbarCommands()
            InspectorCommands()
            FileCommands()
            BookCommands()
            ViewCommands()
        }

        Window("Welcome to InnerVoice", id: "start") {
            StartWindow()
                .themed()
                .background(WindowOpener())
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)

    }
}

/// Keeps SwiftUI's openWindow so AppKit code (Dock reopen) can show the Welcome window.
struct WindowOpener: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.newDocument) private var newDocument
    var body: some View {
        Color.clear.frame(width: 0, height: 0).onAppear {
            AppState.openWindow = openWindow
            AppState.newDocument = newDocument
            Snapshot.newDocument = newDocument
            SystemHooks.settingsOpener = { SettingsWindow.shared.show() }
        }
    }
}

/// Recent projects, read only after launch (see FileCommands).
@Observable
final class RecentProjects {
    static let shared = RecentProjects()
    private(set) var urls: [URL] = []
    func refresh() {
        // Snapshots and test runs share the person's recent documents: show made-up ones,
        // so no real book's name ever lands in a screenshot.
        if SystemHooks.isTestRun {
            let folder = URL(fileURLWithPath: NSHomeDirectory()).appending(path: "Documents/Audiobooks")
            urls = ["The Keeper of Penhallow Light", "Saltwater Hymns"].map { folder.appending(path: $0 + ".innervoice") }
            return
        }
        urls = NSDocumentController.shared.recentDocumentURLs
    }
}

enum AppState {
    static var openWindow: OpenWindowAction?
    static var newDocument: NewDocumentAction?
    static var launched = false

    static func showStart() {
        if let openWindow {
            openWindow(id: "start")
            return
        }
        // Launched by an innervoice:// link, SwiftUI shows no window, so there is no openWindow
        // yet; the Window menu still lists the Welcome window.
        let item = NSApp.mainMenu?.items.lazy.compactMap { $0.submenu?.items.first { $0.title == "Welcome to InnerVoice" } }.first
        if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
    }

    static var hasDocumentWindows: Bool { !NSDocumentController.shared.documents.isEmpty }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    override init() {
        // The Welcome window replaces the open panel macOS shows at launch for document apps.
        UserDefaults.standard.register(defaults: ["NSShowAppCentricOpenPanelInsteadOfUntitledFile": false])
        super.init()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        // innervoice:// links, including the one that launched the app (Agent/AgentLinks.swift).
        if AgentSocket.shouldListen { AgentLinks.install() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The narrator's pause settings, before any script is made.
        _ = PauseStore.shared
        AppState.launched = true
        RevertRetry.install()
        AutoSave.start()
        ServiceCatalogs.shared.start()
        RecentProjects.shared.refresh()
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { RecentProjects.shared.refresh() }
        }
        SystemHooks.busyReason = { TaggingController.busyReason }
        ExportSpeed.registerSync()
        ComputerPronunciations.registerSync()
        AuditionNotes.registerSync()
        _ = ComputerPronunciations.shared
        SystemHooks.didFinishLaunching()
        if AgentSocket.shouldListen {
            AgentSocket.listen { await AgentRouter.handle($0) }
            AgentDemo.openIfRequested()
            AgentLinks.launched()
        }
        NotificationCenter.default.addObserver(forName: SystemHooks.newFromManuscript, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                if let new = AppState.newDocument { Importer.newFromManuscript(newDocument: new) }
            }
        }
        if Snapshot.requested || SelfTest.requested {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
            Snapshot.runIfRequested()
            SelfTest.runIfRequested()
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        SystemHooks.shouldTerminate(sender)
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { SystemHooks.dockMenu() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { AppState.showStart() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemHooks.willTerminate()
        ModelManager.shared.unloadNow()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}

// MARK: - Menus

struct FileCommands: Commands {
    @Environment(\.newDocument) private var newDocument
    @FocusedValue(\.project) private var focus

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New from Manuscript…") { Importer.newFromManuscript(newDocument: newDocument) }
                .keyboardShortcut("n")
            Button("Open…") { NSDocumentController.shared.openDocument(nil) }
                .keyboardShortcut("o")
            Menu("Open Recent") {
                // Never touch NSDocumentController.shared while menus are first built: SwiftUI
                // must create the shared controller itself, or it crashes at launch.
                ForEach(RecentProjects.shared.urls, id: \.self) { url in
                    Button(url.deletingPathExtension().lastPathComponent) {
                        NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
                    }
                }
                Divider()
                Button("Clear Menu") {
                    NSDocumentController.shared.clearRecentDocuments(nil)
                    RecentProjects.shared.refresh()
                }
            }
        }
        CommandGroup(after: .textEditing) {
            Button(focus.map { [.cast, .voices].contains($0.workspace.page) } == true ? "Find a Character" : "Find in Manuscript…") {
                guard let f = focus else { return }
                // Cast and Voices search their own lists; anywhere else, the manuscript.
                if [.cast, .voices].contains(f.workspace.page) {
                    f.workspace.listFindRequest = UUID()
                } else {
                    f.workspace.page = .manuscript
                    f.workspace.findRequest = UUID()
                }
            }
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(focus == nil)
        }
        CommandGroup(after: .saveItem) {
            Divider()
            Button("Import Revised Manuscript…") {
                if let focus { RevisionImport.run(focus) }
            }
            .keyboardShortcut("i", modifiers: [.command, .shift])
            .disabled(focus == nil)
            Button("Export…") { focus?.workspace.showExport = true }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(focus == nil)
            if focus?.document.project.showsVoices ?? true {
                Button("Export Audio…") { focus?.workspace.showAudioExport = true }
                    .keyboardShortcut("e", modifiers: [.command, .option, .shift])
                    .disabled(focus == nil)
                Button("Export EPUB with Audio…") { focus?.workspace.showEpubExport = true }
                    .disabled(focus == nil)
            }
        }
    }
}

struct BookCommands: Commands {
    @FocusedValue(\.project) private var focus

    var body: some Commands {
        CommandMenu("Book") {
            let running = (focus?.document.tagging.isRunning ?? false) || (focus?.document.claude.isRunning ?? false)
            Button("Tag Speakers") {
                if let f = focus { TagCommand.run(document: f.document, workspace: f.workspace, undoManager: f.undoManager) }
            }
            .keyboardShortcut("t", modifiers: [.command, .shift])
            .disabled(focus == nil || running)
            Button("Build Summaries") {
                if let f = focus { TagCommand.summaries(document: f.document, workspace: f.workspace, undoManager: f.undoManager) }
            }
            .keyboardShortcut("b", modifiers: [.command, .shift])
            .disabled(focus == nil || running)
            Button("Stop") { focus?.document.tagging.stop() }
                .keyboardShortcut(".")
                .disabled(!running)
            Divider()
            Toggle("Allow Editing", isOn: Binding(
                get: { focus?.workspace.editingAllowed ?? false },
                set: { v in focus?.workspace.editingAllowed = v }))
                .keyboardShortcut("e", modifiers: [.command, .option])
                .disabled(focus == nil)
            Button("Text Edits…") { focus?.workspace.showTextEdits = true }
                .disabled(focus == nil)
            Button("Check Text Against PDF…") {
                if let f = focus { PDFCheck.run(document: f.document, undoManager: f.undoManager) }
            }
            .disabled(focus.map { PDFCheck.originalPDF($0.document) == nil } ?? true)
            Button("Show Original PDF") {
                if let f = focus { PDFPageWindow.show(document: f.document, page: f.document.project.sourceCheck?.repairedPages.first ?? 1) }
            }
            .disabled(focus.map { PDFCheck.originalPDF($0.document) == nil } ?? true)
            Divider()
            Button("Next Line That Needs You") {
                if let f = focus { NextLine.go(document: f.document, workspace: f.workspace, forward: true) }
            }
            .keyboardShortcut(.downArrow)
            .disabled(focus == nil)
            Button("Previous Line That Needs You") {
                if let f = focus { NextLine.go(document: f.document, workspace: f.workspace, forward: false) }
            }
            .keyboardShortcut(.upArrow)
            .disabled(focus == nil)
            Divider()
            if focus?.document.project.showsPronunciations ?? true {
                Button("Find Pronunciations") {
                    if let f = focus {
                        let language = f.document.project.settings.language
                        f.document.change("Find Terms", undoManager: f.undoManager) { PronunciationFinder.refresh(&$0) { SpellCheck.isKnown($0, language: language) } }
                        f.workspace.page = .pronunciations
                    }
                }
                .disabled(focus == nil)
                Button("Add This Book’s Pronunciations to This Mac…") {
                    if let f = focus { ComputerPronunciations.addBook(f.document) }
                }
                .disabled(focus == nil)
                Toggle("Use This Mac’s Pronunciations", isOn: Binding(
                    get: { focus?.document.project.settings.usesComputerPronunciations ?? true },
                    set: { v in
                        if let f = focus {
                            f.document.updateSettings(v ? "Use This Mac’s Pronunciations" : "Don’t Use This Mac’s Pronunciations",
                                                      undoManager: f.undoManager) { $0.usesComputerPronunciations = v }
                        }
                    }))
                .disabled(focus == nil)
            }
            Button("Choose Model…") { focus?.workspace.modelSheetJob = .choose; focus?.workspace.showModelSheet = true }
                .disabled(focus == nil)
            ClaudeMenu(focus: focus, running: running)
            ForEach(CloudTextService.allCases) { s in
                if focus?.document.project.settings.cloudTextAllowed(s) != nil {
                    Button("Stop Sending This Book to \(s.title)") {
                        if let f = focus { f.document.setCloudTextAllowed(s, false, undoManager: f.undoManager) }
                    }
                    .disabled(running)
                }
            }
            Button("Book Stats…") { focus?.workspace.showBookStats = true }
                .disabled(focus == nil)
            Button("Project Settings…") { focus?.workspace.showProjectSettings = true }
                .keyboardShortcut(",", modifiers: [.command, .option])
                .disabled(focus == nil)
            if focus?.document.project.showsVoices ?? true {
            Divider()
            Button("Use Voices from Another Project…") { focus?.workspace.showSeriesVoices = true }
                .disabled(focus == nil)
            Button("Save Cast…") { focus?.workspace.showSaveCast = true }
                .disabled(!(focus.map { CastPreset.canSave($0.document.project) } ?? false))
            // Every book with voices: on this Mac with Pocket TTS or Qwen3-TTS, or with ElevenLabs.
            Button("Clone a Voice…") {
                guard let w = focus?.workspace else { return }
                w.cloneVoice(for: w.page == .voices ? w.voiceTarget.characterID : nil)
            }
            .disabled(focus == nil)
            Button("Play Line") {
                if let f = focus { PlayCommand.playLine(document: f.document, workspace: f.workspace) }
            }
            .keyboardShortcut(.space, modifiers: .option)
            .disabled(focus == nil || focus?.workspace.selectedLines.isEmpty == true)
            Button("Play from Here") {
                if let f = focus { PlayCommand.playFromHere(document: f.document, workspace: f.workspace) }
            }
            .keyboardShortcut(.space, modifiers: [.option, .shift])
            .disabled(focus == nil)
            Button("Stop Playing") { SpeechPlayer.shared.stop() }
                .keyboardShortcut(.escape, modifiers: .option)
                .disabled(!SpeechPlayer.shared.isPlaying)
            Button("Cast Voices Again") {
                if let f = focus { f.document.castVoicesAgain(undoManager: f.undoManager) }
            }
            .disabled(focus == nil)
            Button("Remove Tones…") {
                if let f = focus { RemoveTones.run(document: f.document, undoManager: f.undoManager) }
            }
            .disabled(focus == nil || running)
            }
        }
    }
}

struct ViewCommands: Commands {
    @FocusedValue(\.project) private var focus
    @AppStorage("reading.fontSize", store: ReadingStyle.store) private var fontSize = ReadingStyle.standardSize
    @AppStorage("reading.marginNames", store: ReadingStyle.store) private var marginNames = MarginNames.initials.rawValue
    @AppStorage("reading.lineSpacing", store: ReadingStyle.store) private var lineSpacing = LineSpacing.single.rawValue
    @AppStorage(GuidedStepsBar.hiddenKey) private var stepsHidden = false

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            ForEach(Workspace.Page.allCases.filter { page in page.shortcut != nil && (focus.map { page.isShown(in: $0.document.project) } ?? true) }) { page in
                Button(page.title) { focus?.workspace.page = page }
                    .keyboardShortcut(page.shortcut!)
                    .disabled(focus == nil)
            }
            Divider()
            Button(stepsHidden ? "Show Steps" : "Hide Steps") { stepsHidden.toggle() }
            Divider()
            Button("Highlight Lines") { setStyle(.highlight) }
                .keyboardShortcut("h", modifiers: [.command, .option])
                .disabled(focus == nil)
            Button("Outline Lines") { setStyle(.outline) }
                .keyboardShortcut("o", modifiers: [.command, .option])
                .disabled(focus == nil)
            Button("Underline Lines") { setStyle(.underline) }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(focus == nil)
            Toggle("Show Speakers in Margin", isOn: Binding(get: { focus?.document.project.settings.showInitials ?? true }, set: { v in
                focus?.document.updateSettings("Show Speakers in Margin", undoManager: focus?.undoManager) { $0.showInitials = v }
            }))
            .disabled(focus == nil)
            Picker("Speakers in Margin", selection: $marginNames) {
                ForEach(MarginNames.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Divider()
            Button("Bigger Text") { ReadingStyle.setFontSize(fontSize + 1) }
                .keyboardShortcut("+", modifiers: .command)
                .disabled(fontSize >= ReadingStyle.sizes.upperBound)
            Button("Smaller Text") { ReadingStyle.setFontSize(fontSize - 1) }
                .keyboardShortcut("-", modifiers: .command)
                .disabled(fontSize <= ReadingStyle.sizes.lowerBound)
            Button("Actual Size") { ReadingStyle.setFontSize(ReadingStyle.standardSize) }
                .keyboardShortcut("0", modifiers: .command)
                .disabled(fontSize == ReadingStyle.standardSize)
            Picker("Line Spacing", selection: $lineSpacing) {
                ForEach(LineSpacing.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Button(lineSpacing == LineSpacing.double.rawValue ? "Single Spacing" : "Double Spacing") {
                ReadingStyle.setSpacing(lineSpacing == LineSpacing.double.rawValue ? .single : .double)
            }
            .keyboardShortcut("l", modifiers: [.command, .option])
            Divider()
        }
    }

    private func setStyle(_ s: ColorStyle) {
        focus?.document.updateSettings("Change Color Style", undoManager: focus?.undoManager) { $0.style = s }
    }
}

/// File › Import Revised Manuscript…
enum RevisionImport {
    static func run(_ focus: ProjectFocus) {
        let panel = NSOpenPanel()
        panel.title = "Import Revised Manuscript"
        panel.message = "Choose the author's new draft. Your tags and notes stay on the paragraphs that didn't change."
        panel.prompt = "Import"
        panel.allowedContentTypes = Importer.contentTypes
        guard panel.runModal() == .OK, let url = panel.url, let fromImages = Importer.pdfChoice(url) else { return }
        Task {
            do {
                let book = try await ImportStatus.shared.read(url, fromImages: fromImages)
                let result = RevisionMerger.merge(focus.document.project, with: book, fileName: url.lastPathComponent)
                // Activity: tags that carried over instead of being done again.
                ActivityStore.shared.record(ActivityKey.linesCarriedOver, count: result.project.lines.filter { $0.speakerID != nil }.count)
                focus.document.change("Import Revised Manuscript", undoManager: focus.undoManager, textChanged: true) { $0 = result.project }
                if let data = try? Data(contentsOf: url) { focus.document.original = (url.lastPathComponent, data) }
                focus.workspace.page = .revisions
            } catch {
                let alert = NSAlert()
                alert.messageText = "Unable to Import Revised Manuscript"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}

/// Book › Cloud AI: the features only a cloud model does (Claude, ChatGPT or Gemini). Each one asks before it sends
/// anything (the book's permission, then the estimated cost).
struct ClaudeMenu: View {
    let focus: ProjectFocus?
    let running: Bool

    var body: some View {
        Menu("Cloud AI") {
            if CloudText.featureModel == nil {
                Button("Set Up a Cloud Model…") { focus?.workspace.modelSheetJob = .choose; focus?.workspace.showModelSheet = true }
                    .disabled(focus == nil)
                Divider()
            }
            ForEach(ClaudeFeatures.Job.allCases) { job in
                if focus.map({ ClaudeFeatures.offered(job, in: $0.document.project) }) ?? true {
                    Button(job.rawValue + "…") {
                        if let f = focus { f.document.claude.run(job, undoManager: f.undoManager) }
                    }
                    .disabled(focus == nil || running || CloudText.featureModel == nil)
                }
            }
        }
    }
}
