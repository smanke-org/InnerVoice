import AppKit
import InnerVoiceKit
import PDFKit
import SwiftUI

/// The PDF's text checked against its page images (`PDFSourceCheck` in the Kit): the
/// Manuscript's notice after an import that repaired pages, the original page beside the
/// text, and Book › Check Text Against PDF… for books imported before the check existed.
enum PDFCheck {
    /// The project's original file, when it's a PDF.
    static func originalPDF(_ document: InnerVoiceDocument) -> (name: String, data: Data)? {
        guard let o = document.original, o.name.lowercased().hasSuffix(".pdf") else { return nil }
        return o
    }

    /// Paragraphs read from page images, in book order.
    static func repairedParagraphs(_ project: Project) -> [Paragraph] {
        project.chapters.flatMap(\.paragraphs).filter { $0.repairedFromPage != nil }
    }

    /// Shows the next repaired paragraph after the one last shown, and its page.
    @MainActor static func showNext(document: InnerVoiceDocument, workspace: Workspace) {
        let list = repairedParagraphs(document.project)
        guard !list.isEmpty else { return }
        let state = SourceCheckState.for(document)
        let at = state.lastShown.flatMap { id in list.firstIndex { $0.id == id } }.map { ($0 + 1) % list.count } ?? 0
        state.lastShown = list[at].id
        workspace.show(paragraph: list[at].id)
        if let page = list[at].repairedFromPage { PDFPageWindow.show(document: document, page: page) }
    }

    /// Book › Check Text Against PDF…: reads the original again with the page-image check
    /// and offers the differences as fixes to keep or leave.
    @MainActor static func run(document: InnerVoiceDocument, undoManager: UndoManager?) {
        guard let original = originalPDF(document) else { return }
        let progress = ProgressSheet.show("Checking the text against the PDF’s pages…")
        Task {
            let result: Result<ImportedBook, Error> = await Task.detached(priority: .userInitiated) {
                let dir = FileManager.default.temporaryDirectory.appending(path: "InnerVoice-check-\(UUID().uuidString)")
                defer { try? FileManager.default.removeItem(at: dir) }
                do {
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let url = dir.appending(path: original.name)
                    try original.data.write(to: url)
                    return .success(try await ImportStatus.shared.read(url))
                } catch { return .failure(error) }
            }.value
            progress.close()
            switch result {
            case .failure(let error):
                alert("Couldn’t Check the Text", error.localizedDescription)
            case .success(let book):
                let fresh = book.chapters.flatMap(\.paragraphs)
                let proposals = SourceCompare.fixes(for: document.project, fresh: fresh,
                                                    isHeaderRemnant: SourceCompare.headerRemnant(check: PDFSourceCheck.systemDictionary))
                if proposals.isEmpty {
                    alert("The Text Matches the PDF",
                          book.sourceCheck?.repairedPages.isEmpty == false
                              ? "Some of the PDF’s pages have damaged text, but the manuscript already reads like the page images."
                              : "Every paragraph reads the same as the PDF’s pages.")
                } else {
                    SourceFixesSheet.show(document: document, proposals: proposals, check: book.sourceCheck, undoManager: undoManager)
                }
            }
        }
    }

    @MainActor static func alert(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        if let w = NSApp.keyWindow { a.beginSheetModal(for: w) } else { a.runModal() }
    }
}

/// Which repaired paragraph the notice showed last, per open book.
@MainActor final class SourceCheckState {
    private static var all: [ObjectIdentifier: SourceCheckState] = [:]
    static func `for`(_ document: InnerVoiceDocument) -> SourceCheckState {
        let key = ObjectIdentifier(document)
        if let s = all[key] { return s }
        let s = SourceCheckState()
        all[key] = s
        return s
    }
    var lastShown: UUID?
}

/// The Manuscript's notice after an import whose PDF had damaged text.
struct SourceCheckBanner: View {
    @ObservedObject var document: InnerVoiceDocument
    @Bindable var workspace: Workspace
    @Environment(\.undoManager) private var undoManager

    var body: some View {
        if let check = document.project.sourceCheck, check.needsNotice {
            VStack(spacing: 0) {
                HStack(alignment: .center, spacing: Space.md) {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.title3)
                        .foregroundStyle(.orange)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline(check)).fontWeight(.medium)
                        Text(detail(check))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: Space.md)
                    HStack(spacing: Space.sm) {
                        if !PDFCheck.repairedParagraphs(document.project).isEmpty {
                            Button("Next Repaired Paragraph") { PDFCheck.showNext(document: document, workspace: workspace) }
                                .help("Show the next paragraph read from a page image, with its page beside it")
                        }
                        if PDFCheck.originalPDF(document) != nil {
                            Button("Show PDF Page") {
                                PDFPageWindow.show(document: document, page: check.unclearPages.first ?? check.repairedPages.first ?? 1)
                            }
                        }
                        Button("Dismiss") {
                            document.change("Dismiss PDF Check", undoManager: undoManager) { $0.sourceCheck?.dismissed = true }
                        }
                    }
                }
                .padding(.horizontal, Space.xl)
                .padding(.vertical, Space.md)
                .background(.bar)
                Divider()
            }
        }
    }

    private func headline(_ c: SourceCheck) -> String {
        c.repairedPages.isEmpty
            ? "Some of the PDF’s pages may have damaged text"
            : "The PDF had damaged text on \(c.repairedPages.count) of its \(c.pageCount) pages"
    }

    private func detail(_ c: SourceCheck) -> String {
        var s = c.repairedPages.isEmpty ? ""
            : "Its fonts give the wrong letters (“xhe” for “The”), so InnerVoice read those pages from their images instead. Check a few repaired paragraphs against the page; dashes can come out as hyphens."
        if !c.unclearPages.isEmpty {
            s += (s.isEmpty ? "" : " ") + "Still unclear: " + Self.pageList(c.unclearPages) + "."
        }
        return s
    }

    static func pageList(_ pages: [Int]) -> String {
        let shown = pages.prefix(8).map(String.init).joined(separator: ", ")
        return (pages.count == 1 ? "page " : "pages ") + shown + (pages.count > 8 ? " and \(pages.count - 8) more" : "")
    }
}

/// The original PDF in a window of its own, at a page, beside the manuscript.
@MainActor enum PDFPageWindow {
    private static var windows: [ObjectIdentifier: (NSWindow, PDFView)] = [:]

    static func show(document: InnerVoiceDocument, page: Int) {
        let key = ObjectIdentifier(document)
        if let (w, view) = windows[key], w.isVisible || true {
            go(view, page)
            w.title = title(document)
            w.orderFront(nil)
            return
        }
        guard let original = PDFCheck.originalPDF(document), let pdf = PDFDocument(data: original.data) else { return }
        let view = PDFView()
        view.document = pdf
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.setAccessibilityLabel("Original PDF")
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 720), styleMask: [.titled, .closable, .resizable, .miniaturizable],
                         backing: .buffered, defer: false)
        w.contentView = view
        w.title = title(document)
        w.isReleasedWhenClosed = false
        w.setFrameAutosaveName("InnerVoice.OriginalPDF")
        if !w.setFrameUsingName("InnerVoice.OriginalPDF") { w.center() }
        windows[key] = (w, view)
        w.makeKeyAndOrderFront(nil)
        go(view, page)
    }

    private static func title(_ document: InnerVoiceDocument) -> String {
        "Original PDF — " + (PDFCheck.originalPDF(document)?.name ?? "")
    }

    private static func go(_ view: PDFView, _ page: Int) {
        guard let p = view.document?.page(at: max(0, page - 1)) else { return }
        view.go(to: p)
    }
}

/// A small sheet with a spinner while the check runs.
@MainActor final class ProgressSheet {
    private let window: NSWindow
    private weak var parent: NSWindow?

    static func show(_ text: String) -> ProgressSheet { ProgressSheet(text) }

    private init(_ text: String) {
        let host = NSHostingController(rootView: VStack(spacing: Space.md) {
            Text(text).font(.headline)
            ImportStatusView()
        }.padding(Space.xl).frame(width: 440))
        window = NSWindow(contentViewController: host)
        parent = NSApp.keyWindow
        if let parent { parent.beginSheet(window) } else { window.center(); window.makeKeyAndOrderFront(nil) }
    }

    func close() {
        if let parent { parent.endSheet(window) } else { window.close() }
    }
}

/// The differences between the manuscript and the PDF read again: keep or leave each.
struct SourceFixesSheet: View {
    @ObservedObject var document: InnerVoiceDocument
    let proposals: [SourceCompare.Proposal]
    let check: InnerVoiceKit.SourceCheck?
    var undoManager: UndoManager?
    var close: () -> Void
    @State private var left: Set<UUID> = []

    @MainActor static func show(document: InnerVoiceDocument, proposals: [SourceCompare.Proposal], check: InnerVoiceKit.SourceCheck?, undoManager: UndoManager?) {
        let parent = NSApp.keyWindow
        var window: NSWindow?
        let view = SourceFixesSheet(document: document, proposals: proposals, check: check, undoManager: undoManager) {
            if let window { if let parent { parent.endSheet(window) } else { window.close() } }
        }
        let w = NSWindow(contentViewController: NSHostingController(rootView: view))
        w.setContentSize(NSSize(width: 640, height: 560))
        w.styleMask.insert(.resizable)
        window = w
        if let parent { parent.beginSheet(w) } else { w.center(); w.makeKeyAndOrderFront(nil) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Check Text Against PDF").font(.title2.weight(.semibold))
            Text(summary)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(proposals) { p in row(p) }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            HStack {
                Button(left.isEmpty ? "Leave All" : "Keep All") { left = left.isEmpty ? Set(proposals.map(\.id)) : [] }
                Spacer()
                Button("Cancel") { close() }
                    .keyboardShortcut(.cancelAction)
                Button("Use \(proposals.count - left.count) Fixes") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(left.count == proposals.count)
            }
        }
        .padding(Space.xl)
        .frame(minWidth: 560, minHeight: 420)
    }

    private var summary: String {
        let pages = check?.repairedPages ?? []
        let why = pages.isEmpty ? "" : "The PDF’s fonts give the wrong letters on \(pages.count) pages, so InnerVoice read them from the page images. "
        return why + "\(proposals.count) paragraphs read differently from the manuscript. Speakers and tones are kept; a fix that would lose a line you assigned isn’t made. A paragraph a page break split stays split."
    }

    private func row(_ p: SourceCompare.Proposal) -> some View {
        let para = document.project.chapters.lazy.flatMap(\.paragraphs).first { $0.id == p.fix.paragraphID }
        let preview = para.map { TextCleanup.preview(p.fix, in: $0.text) } ?? (before: p.fix.original, after: p.fix.replacement)
        return HStack(alignment: .top, spacing: Space.md) {
            Toggle("", isOn: Binding(get: { !left.contains(p.id) }, set: { keep in if keep { left.remove(p.id) } else { left.insert(p.id) } }))
                .labelsHidden()
                .accessibilityLabel("Use this fix")
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(p.fix.issue == .header ? "Remove: \(p.fix.original)" : preview.before)
                    .strikethrough(p.fix.issue == .header)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                if p.fix.issue != .header {
                    Text(preview.after).lineLimit(3)
                }
                HStack(spacing: Space.sm) {
                    Text(p.fix.note).font(.caption).foregroundStyle(.tertiary)
                    if let page = p.page {
                        Button("Show Page \(page)") { PDFPageWindow.show(document: document, page: page) }
                            .buttonStyle(.link)
                            .font(.caption)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func apply() {
        let kept = proposals.filter { !left.contains($0.id) }
        var applied = 0
        document.change("Check Text Against PDF", undoManager: undoManager, textChanged: true) { project in
            applied = SourceCompare.apply(kept, to: &project).count
            if var c = check { c.dismissed = true; project.sourceCheck = c }
        }
        close()
        if applied < kept.count {
            PDFCheck.alert("\(applied) of \(kept.count) Fixes Used",
                              "The others would have lost a line you assigned to a character, so those paragraphs keep their text. You can fix them with Allow Editing.")
        }
    }
}
