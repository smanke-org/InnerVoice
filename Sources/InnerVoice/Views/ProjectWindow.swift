import AppKit
import InnerVoiceKit
import SwiftUI
import UniformTypeIdentifiers

/// One book's window: sidebar, page, inspector.
struct ProjectWindow: View {
    private func askProjectTypeIfNeeded() {
        // The project type, then the Casting Style (books made before it are asked once).
        guard !SystemHooks.isTestRun || ProjectTypeSheet.askInTestRun, !workspace.projectTypeLater, !document.project.isEmpty,
              document.project.settings.purpose == nil || document.project.settings.castingStyle == nil else { return }
        workspace.showProjectType = true
    }

    /// A book saved with Mix Engines (gone 2026-11-15) asks once which one engine to use.
    @State private var askMixedEngine = false
    private func askMixedEngineIfNeeded() {
        guard !SystemHooks.isTestRun, document.project.showsVoices, document.project.settings.voiceEngine == .mixed else { return }
        askMixedEngine = true
    }

    @ObservedObject var document: InnerVoiceDocument
    let fileURL: URL?
    @State private var workspace = Workspace()
    @Environment(\.undoManager) private var undoManager
    @AppStorage(GuidedStepsBar.hiddenKey) private var stepsHidden = false

    var body: some View {
        Group {
            if document.project.isEmpty {
                EmptyProjectView(document: document)
            } else {
                split
                    .overlay(alignment: .bottom) { SpeechStatusBar() }
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .remembersWindowFrame(book: document.project.isEmpty ? "" : document.project.usageKey)
        .focusedSceneValue(\.project, ProjectFocus(document: document, workspace: workspace, undoManager: undoManager))
        .sheet(isPresented: $workspace.showModelSheet) {
            ModelSheet(job: workspace.modelSheetJob) { ready in
                workspace.showModelSheet = false
                // After the sheet is gone, so a second question (Analyze Again?) can show.
                DispatchQueue.main.async {
                    TagCommand.modelChosen(ready, document: document, workspace: workspace, undoManager: undoManager)
                }
            }
        }
        .sheet(isPresented: $workspace.showTextEdits) {
            TextEditsSheet(document: document, workspace: workspace)
        }
        .sheet(isPresented: $workspace.showExport) {
            ExportSheet(document: document, isPresented: $workspace.showExport, preset: workspace.exportPreset)
                .onDisappear { workspace.exportPreset = nil }
        }
        .sheet(isPresented: $workspace.showAudioExport) {
            AudioExportSheet(document: document, workspace: workspace, isPresented: $workspace.showAudioExport)
        }
        .sheet(isPresented: $workspace.showEpubExport) {
            EpubExportSheet(document: document, workspace: workspace, isPresented: $workspace.showEpubExport)
        }
        .sheet(isPresented: $workspace.showProjectType) {
            ProjectTypeSheet(document: document, workspace: workspace, step: document.project.settings.purpose == nil ? 0 : 1)
        }
        .sheet(isPresented: $workspace.showProjectSettings) {
            ProjectSettingsSheet(document: document, isPresented: $workspace.showProjectSettings)
        }
        .alert("Tag Speakers Again?", isPresented: $workspace.askTagAgainForCharacters) {
            Button("Tag Speakers Again") { TagCommand.runAgain(document: document, workspace: workspace, undoManager: undoManager) }
            Button("Not Now", role: .cancel) {}
        } message: {
            Text(TagAgainText.message(style: document.project.settings.castingStyle, purpose: document.project.settings.purpose, lines: aiTaggedLines))
        }
        .alert("Analyze the Whole Cast Again?", isPresented: $workspace.askAnalyzeCastAgain) {
            Button("Analyze Again") {
                TagCommand.summaries(document: document, workspace: workspace, undoManager: undoManager, confirmed: true, modelChosen: true)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("InnerVoice has already read the book for every character. Running it again adds what it finds to their summaries and updates the “From the book” part of each character’s voice notes.\n\nVoices that casting picked may change to fit the new notes; voices you chose stay as they are. To fine-tune how a character sounds, edit their voice notes on their page: casting and the AI voices read them.")
        }
        .sheet(isPresented: $workspace.showSaveCast) {
            SaveCastSheet(document: document, isPresented: $workspace.showSaveCast)
        }
        .sheet(isPresented: $workspace.showSeriesVoices, onDismiss: { workspace.seriesSource = nil }) {
            SeriesVoicesSheet(document: document, isPresented: $workspace.showSeriesVoices, preset: workspace.seriesSource)
        }
        .sheet(isPresented: $workspace.showCloneVoice) {
            CloneVoiceSheet(document: document, isPresented: $workspace.showCloneVoice, initialTarget: workspace.cloneFor)
        }
        .sheet(isPresented: Binding(get: { document.tagging.review != nil }, set: { if !$0 { document.tagging.review = nil } })) {
            if let review = document.tagging.review { AIReviewSheet(document: document, review: review) }
        }
        .sheet(isPresented: Binding(get: { document.claude.pending != nil }, set: { if !$0 { document.claude.pending = nil } })) {
            if let pending = document.claude.pending { ClaudeProposalsSheet(document: document, pending: pending) }
        }
        .sheet(isPresented: $workspace.showBookStats) {
            BookStatsSheet(document: document, isPresented: $workspace.showBookStats)
        }
        // Asked once per project, new or made before the question existed. Test runs don't
        // ask (snapshots show the sheet on purpose).
        .onAppear { askProjectTypeIfNeeded(); askMixedEngineIfNeeded() }
        // Safety net: if the question was lost (its flag set but no sheet on the window),
        // ask again when the window becomes key. Other sheets are left alone.
        .background(KeyWindowProbe { window in
            guard window.attachedSheet == nil, window.isVisible else { return }
            if workspace.showProjectType {
                workspace.showProjectType = false
                DispatchQueue.main.async { askProjectTypeIfNeeded() }
            } else {
                askProjectTypeIfNeeded()
            }
        })
        .confirmationDialog("Choose One Voice Engine for This Book", isPresented: $askMixedEngine, titleVisibility: .visible) {
            ForEach(EngineSwitches.shared.choices) { e in
                Button(e.isCloud ? "\(e.title) (Cloud)" : e.title) {
                    document.setVoiceEngine(e, undoManager: undoManager)
                    if e.isCloud { _ = CloudGate.allows(document) }
                }
            }
            Button("Later", role: .cancel) {}
        } message: {
            Text("“\(document.project.title)” mixed voices from several engines. InnerVoice now speaks each book with one engine, so previews, table reads and exports all sound alike. The voices you picked on the engine you choose come with it; the others stay in the book. Until you choose, it uses \(EngineSwitches.shared.inUse(document.project).title).")
        }
        .onChange(of: document.project.isEmpty) { askProjectTypeIfNeeded() }
        .onChange(of: document.project.settings.castingStyle) { old, _ in
            // Leaving Narrator + Two Voices for a style where who speaks decides the voice.
            let s = document.project.settings
            if old == .shared, s.tagsForCharacters, s.taggedForGender == true, aiTaggedLines > 0, !SystemHooks.isTestRun {
                workspace.askTagAgainForCharacters = true
            }
        }
        .onChange(of: document.project.settings.purpose) {
            if !workspace.page.isShown(in: document.project) { workspace.page = .manuscript }
        }
        .onChange(of: document.tagging.isRunning) { _, running in
            guard !running, let next = workspace.afterTagging else { return }
            workspace.afterTagging = nil
            if document.tagging.failure == nil { workspace.page = next }
        }
        .onReceive(NotificationCenter.default.publisher(for: SystemHooks.tagSpeakers)) { _ in
            if isFrontProject { TagCommand.run(document: document, workspace: workspace, undoManager: undoManager) }
        }
        .onReceive(NotificationCenter.default.publisher(for: SystemHooks.teleprompter)) { _ in
            if isFrontProject, Workspace.Page.teleprompter.isShown(in: document.project) { workspace.page = .teleprompter }
        }
        .task { Snapshot.attach(document: document, workspace: workspace) }
        // Automatic colors follow what the book says about each character (and bring
        // projects from before color families up to date).
        .task { document.recolorAutomatic() }
        // The agent CLI finds open projects through OpenProjects (Agent/AgentCommands.swift).
        .task(id: fileURL) {
            OpenProjects.register(document, workspace: workspace, undoManager: undoManager, fileURL: fileURL)
        }
        .onChange(of: undoManager) { OpenProjects.register(document, workspace: workspace, undoManager: undoManager, fileURL: fileURL) }
        // A reload from disk (the file changed under the window) brings a new document.
        .onChange(of: ObjectIdentifier(document)) { OpenProjects.register(document, workspace: workspace, undoManager: undoManager, fileURL: fileURL) }
        .onDisappear { OpenProjects.unregister(workspace) }
        .noInitialFocus()
    }

    /// The project whose window is in front, for actions from ToolHUD's menu.
    /// Lines the AI tagged (not the narrator's, not a clear "said Tom").
    private var aiTaggedLines: Int { document.project.lines.lazy.filter { $0.source == .ai }.count }

    private var isFrontProject: Bool {
        guard let doc = NSDocumentController.shared.currentDocument ?? NSDocumentController.shared.documents.first else { return false }
        return doc.fileURL == fileURL || NSDocumentController.shared.documents.count == 1
    }

    private var settingsButton: some View {
        Button("Settings", systemImage: "gearshape") { SystemHooks.openSettings() }
            .help("InnerVoice Settings (⌘,)")
    }

    private var split: some View {
        NavigationSplitView {
            ProjectSidebar(document: document, workspace: workspace)
                .navigationSplitViewColumnWidth(min: 200, ideal: 236, max: 320)
        } detail: {
            detail
                // The version under the book's name on pages that don't set their own line.
                .pageSubtitle()
                // The AI working in the background, on every page.
                // (The Cast page shows it inside its navigation stack.)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        // Where the book stands and the next step (View › Hide Steps).
                        if !stepsHidden { GuidedStepsBar(document: document, workspace: workspace, undoManager: undoManager) }
                        if workspace.page != .cast { BackgroundAIBar(document: document, page: workspace.page) }
                    }
                }
                .toolbar { toolbar }
        }
        .inspector(isPresented: Binding(get: { workspace.showInspector && workspace.page == .manuscript },
                                        set: { workspace.showInspector = $0 })) {
            ProjectInspector(document: document, workspace: workspace)
                .inspectorColumnWidth(min: 260, ideal: 300, max: 400)
                .toolbar {
                    ToolbarSpacer(.flexible)
                    ToolbarItem {
                        Button("Inspector", systemImage: "sidebar.trailing") { workspace.showInspector.toggle() }
                            .help("Show or hide the inspector (⌃⌘I)")
                    }
                }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch workspace.page {
        case .manuscript: ManuscriptPage(document: document, workspace: workspace)
        case .cast: CastPage(document: document, workspace: workspace)
        case .voices: VoicesPage(document: document, workspace: workspace)
        case .index: IndexPage(document: document, workspace: workspace)
        case .pronunciations: PronunciationsPage(document: document, workspace: workspace)
        case .teleprompter: TeleprompterPage(document: document, workspace: workspace)
        case .review: ReviewPage(document: document, workspace: workspace)
        case .revisions: RevisionsPage(document: document, workspace: workspace)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            BookCountsButton(document: document, workspace: workspace)
        }
        ToolbarSpacer(.flexible)
        if workspace.page == .manuscript {
            ToolbarItem {
                Picker("Color Style", selection: Binding(
                    get: { document.project.settings.style },
                    set: { s in document.updateSettings("Change Color Style", undoManager: undoManager) { $0.style = s } })) {
                    Label("Highlight", systemImage: "highlighter").tag(ColorStyle.highlight)
                    Label("Outline", systemImage: "rectangle.dashed").tag(ColorStyle.outline)
                    Label("Underline", systemImage: "underline").tag(ColorStyle.underline)
                }
                .pickerStyle(.segmented)
                .help("Highlight lines with their color, outline them or underline them (⌥⌘H, ⌥⌘O, ⌥⌘U)")
            }
            ToolbarItem {
                TextSizeControl()
            }
            ToolbarItem {
                Button("Find", systemImage: "magnifyingglass") { workspace.findRequest = UUID() }
                    .help("Find words in the manuscript (⇧⌘F)")
            }
            ToolbarItem {
                TextLockButtons(document: document, workspace: workspace)
            }
            ToolbarSpacer(.fixed)
            ToolbarItemGroup {
                let needs = document.project.linesNeedingYou
                Button("Previous Line That Needs You", systemImage: "chevron.up") {
                    NextLine.go(document: document, workspace: workspace, forward: false)
                }
                .help("Go to the previous red line (⌘↑)")
                .disabled(needs == 0)
                Button("Next Line That Needs You", systemImage: "chevron.down") {
                    NextLine.go(document: document, workspace: workspace, forward: true)
                }
                .help("Go to the next red line (⌘↓). \(needs) lines need you.")
                .disabled(needs == 0)
            }
            if document.project.showsVoices {
                ToolbarSpacer(.fixed)
                ToolbarItem {
                    PlayStopButton(document: document, workspace: workspace)
                }
            }
        }
        if CloudInUse.any(document.project) {
            ToolbarItem {
                CloudUsageButton(document: document)
            }
        }
        // The gear stays in the toolbar of a narrow window instead of moving into the » menu.
        if #available(macOS 26.1, *) {
            ToolbarItem { settingsButton }.visibilityPriority(.high)
        } else {
            ToolbarItem { settingsButton }
        }
        ToolbarItem {
            HelpButton(topic: workspace.page.helpTopic)
                .help("InnerVoice Help for \(workspace.page.title)")
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem {
            if document.tagging.isRunning {
                Button("Stop", systemImage: "stop.circle") { document.tagging.stop() }
                    .help("Stop the AI; what it has done so far is kept (⌘.)")
            } else {
                Button {
                    TagCommand.run(document: document, workspace: workspace, undoManager: undoManager)
                } label: {
                    Label("Tag Speakers", systemImage: "sparkles")
                        .labelStyle(.titleAndIcon)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentColor)
                .help("Use the on-device AI to find who speaks each line (⇧⌘T)")
            }
        }
    }
}

/// What menu commands act on: the frontmost book window.
struct ProjectFocus {
    var document: InnerVoiceDocument
    var workspace: Workspace
    var undoManager: UndoManager?
}

extension FocusedValues {
    @Entry var project: ProjectFocus?
}

extension Notification.Name {
    /// Actions from the menu bar item and ToolHUD: object is "tag", "teleprompter", "newFromManuscript".
    static let innerVoiceAction = Notification.Name("InnerVoice.action")
}

/// A document with no manuscript yet (File › New on its own).
struct EmptyProjectView: View {
    @ObservedObject var document: InnerVoiceDocument
    @Environment(\.undoManager) private var undoManager
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: Space.xl) {
            DropArea(busy: busy, error: error) { url in Task { await load(url) } }
                .frame(maxWidth: 520, maxHeight: 300)
        }
        .padding(Space.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func load(_ url: URL) async {
        guard let fromImages = Importer.pdfChoice(url) else { return }
        busy = true
        defer { busy = false }
        do {
            let (project, original) = try await Importer.project(from: url, fromImages: fromImages)
            document.change("Open Manuscript", undoManager: undoManager, textChanged: true) { $0 = project }
            document.original = original
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// What the import in progress is doing, for the drop area and the Check Text sheet.
@MainActor @Observable final class ImportStatus {
    static let shared = ImportStatus()
    var step: ImportProgress.Step?

    /// `ManuscriptImporter.read` off the main thread, reporting its steps here.
    nonisolated func read(_ url: URL, fromImages: Bool = false) async throws -> ImportedBook {
        await MainActor.run { step = .init("Reading the manuscript…") }
        let report: ImportProgress.Report = { s in Task { @MainActor in ImportStatus.shared.step = s } }
        defer { Task { @MainActor in ImportStatus.shared.step = nil } }
        return try await Task.detached(priority: .userInitiated) {
            try ImportProgress.$report.withValue(report) {
                try PDFImportMode.$fromImages.withValue(fromImages) { try ManuscriptImporter.read(url) }
            }
        }.value
    }
}

/// The current import step, with a bar when its share is known.
struct ImportStatusView: View {
    @State private var status = ImportStatus.shared

    var body: some View {
        VStack(spacing: Space.md) {
            if let f = status.step?.fraction {
                ProgressView(value: f).frame(maxWidth: 280)
            } else {
                ProgressView().controlSize(.large)
            }
            Text(status.step?.message ?? "Reading the manuscript…")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
                .contentTransition(.numericText())
        }
        .accessibilityElement(children: .combine)
    }
}

/// Reads a manuscript off the main thread.
enum Importer {
    static func project(from url: URL, fromImages: Bool = false) async throws -> (Project, (name: String, data: Data)?) {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let book = try await ImportStatus.shared.read(url, fromImages: fromImages)
        await MainActor.run { ImportStatus.shared.step = .init("Finding lines and speakers…") }
        var project = ProjectBuilder.make(from: book, fileName: url.lastPathComponent)
        PronunciationFinder.refresh(&project, isKnownWord: SpellCheck.isKnown)
        // Activity: lines the rules tagged on import.
        let byRules = project.lines.filter { $0.speakerID != nil && ($0.source == .rule || $0.source == .exchange) }.count
        await MainActor.run { ActivityStore.shared.record(ActivityKey.linesRules, count: byRules) }
        var original: (String, Data)?
        if let data = try? Data(contentsOf: url), data.count < 200_000_000 { original = (url.lastPathComponent, data) }
        return (project, original)
    }

    /// For a PDF, asks whether to use its text or read its pages from their images.
    /// False for other files; nil when the person cancels.
    @MainActor static func pdfChoice(_ url: URL) -> Bool? {
        guard url.pathExtension.lowercased() == "pdf" else { return false }
        let alert = NSAlert()
        alert.messageText = "How should InnerVoice read this PDF?"
        alert.informativeText = "Use the PDF’s Text is fastest and right for most PDFs. If an import came out with wrong letters or garbled words, choose Read Page Images: every page is read from its picture instead, which can take a few minutes for a long book."
        alert.addButton(withTitle: "Use the PDF’s Text")
        alert.addButton(withTitle: "Read Page Images")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return false
        case .alertSecondButtonReturn: return true
        default: return nil
        }
    }

    static var contentTypes: [UTType] {
        ManuscriptImporter.fileExtensions.compactMap { UTType(filenameExtension: $0) }
    }

    /// File › New from Manuscript…: pick a file, read it, open a new project window.
    static func newFromManuscript(newDocument: NewDocumentAction, url: URL? = nil) {
        let chosen: URL?
        if let url {
            chosen = url
        } else {
            let panel = NSOpenPanel()
            panel.title = "Open Manuscript"
            panel.message = "Choose a Word, PDF, RTF, text, Markdown, OpenDocument, Pages, EPUB or HTML file."
            panel.prompt = "Open"
            panel.allowedContentTypes = contentTypes
            panel.allowsMultipleSelection = false
            chosen = panel.runModal() == .OK ? panel.url : nil
        }
        guard let chosen, let fromImages = pdfChoice(chosen) else { return }
        Task {
            do {
                let (project, original) = try await project(from: chosen, fromImages: fromImages)
                newDocument { InnerVoiceDocument(project: project, original: original) }
                StartWindowState.shared.lastError = nil
            } catch {
                StartWindowState.shared.lastError = error.localizedDescription
                let alert = NSAlert()
                alert.messageText = "Unable to Open Manuscript"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}

enum SpellCheck {
    /// The system dictionary, for finding unusual words.
    static func isKnown(_ word: String) -> Bool { isKnown(word, language: "en") }

    /// In a book language ("en_GB", "fr_FR"), falling back to its base language ("fr") when
    /// the Mac has no dictionary for the region.
    static func isKnown(_ word: String, language: String) -> Bool {
        let checker = NSSpellChecker.shared
        let available = Set(checker.availableLanguages)
        let lang = available.contains(language) ? language
            : available.contains(BookLanguages.baseLanguage(language)) ? BookLanguages.baseLanguage(language) : "en"
        let range = checker.checkSpelling(of: word, startingAt: 0, language: lang, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        return range.location == NSNotFound
    }
}

/// Smaller and bigger text, one point a step, beside the color style in the toolbar.
/// The same as View › Bigger Text and Smaller Text, and the size in Settings › Manuscript.
struct TextSizeControl: View {
    @AppStorage("reading.fontSize", store: ReadingStyle.store) private var size = ReadingStyle.standardSize
    @AppStorage("reading.lineSpacing", store: ReadingStyle.store) private var spacing = LineSpacing.single.rawValue

    private var isDouble: Bool { spacing == LineSpacing.double.rawValue }

    var body: some View {
        ControlGroup {
            Button("Smaller Text", systemImage: "textformat.size.smaller") { ReadingStyle.setFontSize(size - 1) }
                .help("Make the manuscript text smaller (⌘−). Now \(Int(size)) pt.")
                .disabled(size <= ReadingStyle.sizes.lowerBound)
            Button("Bigger Text", systemImage: "textformat.size.larger") { ReadingStyle.setFontSize(size + 1) }
                .help("Make the manuscript text bigger (⌘+). Now \(Int(size)) pt.")
                .disabled(size >= ReadingStyle.sizes.upperBound)
        } label: {
            Label("Text Size", systemImage: "textformat.size")
        }
        Toggle(isOn: Binding(get: { isDouble }, set: { ReadingStyle.setSpacing($0 ? .double : .single) })) {
            Label("Double Spacing", systemImage: "arrow.up.and.down.text.horizontal")
        }
        .help(isDouble ? "Switch to single line spacing (⌥⌘L). Now double spaced."
                       : "Switch to double line spacing (⌥⌘L). Now single spaced.")
    }
}

/// While speech is being made for the first time, and when it can't play: a small bar at
/// the bottom of the window. Without it a model loading for several seconds, or an error,
/// looked like nothing happening.
struct SpeechStatusBar: View {
    private var player: SpeechPlayer { .shared }

    var body: some View {
        Group {
            if let failure = player.failure {
                bar {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(failure).lineLimit(2)
                    Button("Dismiss") { player.failure = nil }.controlSize(.small)
                }
            } else if player.isPlaying, player.preparing {
                bar {
                    ProgressView().controlSize(.small)
                    Text(message)
                    Button("Stop") { player.stop() }.controlSize(.small)
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: player.preparing)
        .animation(.easeOut(duration: 0.2), value: player.failure)
    }

    private var message: String {
        switch player.preparingEngine {
        case .pocket?, .qwen?, .chatterbox?, .orpheus?: "Getting \(player.preparingEngine!.title) ready… The first line takes a few seconds."
        case .elevenlabs?: "Sending the line to ElevenLabs…"
        case .gemini?: "Sending the line to Google…"
        case .speechify?: "Sending the line to Speechify…"
        case .voicestudio?: "Sending the line to VoiceStudio on this Mac… The first line loads its model."
        default: "Making the audio…"
        }
    }

    private func bar<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        HStack(spacing: Space.sm) { content() }
            .font(.callout)
            .padding(.horizontal, Space.md)
            .padding(.vertical, Space.sm)
            .glassEffect(.regular, in: Capsule())
            .padding(.bottom, Space.lg)
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
