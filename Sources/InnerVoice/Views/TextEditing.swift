import AppKit
import InnerVoiceKit
import SwiftUI

/// Manuscripts open locked (read-only): Allow Editing unlocks this window's manuscript so the
/// narrator can fix a typo in a paragraph (Edit Paragraph…) or delete text. Each corrected
/// paragraph is listed in Text Edits, where it can be put back. The lock is per window and
/// never saved in the book.
enum TextLock {
    static let openUnlockedKey = "manuscript.openUnlocked"
    /// Settings › Manuscript › Open manuscripts with editing allowed (off by default).
    static var openUnlocked: Bool { ReadingStyle.store.bool(forKey: openUnlockedKey) }

    static func refusalText(_ r: TextEdits.Refusal) -> String {
        switch r {
        case .notFound: "That paragraph isn’t in the book anymore."
        case .notEditable: "Chapter titles and scene breaks can’t be edited here. Rename a chapter in the sidebar, or select it and press Delete."
        case .unchanged: "Nothing changed."
        case .empty: "A paragraph can’t be empty. To remove it, select its text and press Delete."
        case .wouldLoseYourLine: "This change would lose a line you assigned yourself, so the text was kept as it was. Keep the words inside quotation marks, or mark the line as narration first."
        }
    }
}

extension InnerVoiceDocument {
    /// Replaces a paragraph's text (one undo step, "Edit Text"). Returns why it didn't, or nil.
    @MainActor @discardableResult
    func editParagraph(_ id: UUID, to text: String, undoManager: UndoManager?) -> TextEdits.Refusal? {
        var trial = project
        if case .failure(let r) = TextEdits.edit(paragraph: id, to: text, in: &trial) { return r }
        change("Edit Text", undoManager: undoManager, textChanged: true) { _ = TextEdits.edit(paragraph: id, to: text, in: &$0) }
        return nil
    }

    @MainActor @discardableResult
    func revertEdit(_ edit: TextEdit, undoManager: UndoManager?) -> TextEdits.Refusal? {
        var trial = project
        if case .failure(let r) = TextEdits.revert(edit, in: &trial) { return r }
        change("Revert Edit", undoManager: undoManager, textChanged: true) { _ = TextEdits.revert(edit, in: &$0) }
        return nil
    }

    /// Puts back every edited paragraph that can be (newest first). Returns how many couldn't.
    @MainActor @discardableResult
    func revertAllEdits(undoManager: UndoManager?) -> Int {
        var failed = 0
        change("Revert All Edits", undoManager: undoManager, textChanged: true) { p in
            // The first edit of each paragraph holds its text before any edit.
            var seen = Set<UUID>()
            for e in (p.textEdits ?? []) where seen.insert(e.paragraphID).inserted {
                if case .failure = TextEdits.revert(e, in: &p) { failed += 1 }
            }
        }
        return failed
    }
}

/// Edit Paragraph…: the paragraph's text in an editor; Save replaces it (one undo step).
struct ParagraphEditor: View {
    @ObservedObject var document: InnerVoiceDocument
    let paragraphID: UUID
    var undoManager: UndoManager?
    var close: () -> Void
    @State private var text = ""
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("Edit Paragraph").font(.headline)
                Spacer()
                Text(document.index.titledReference(paragraphID, in: document.project))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextEditor(text: $text)
                .font(.body)
                .frame(minHeight: 120, idealHeight: 180, maxHeight: 360)
                .scrollContentBackground(.hidden)
                .padding(Space.xs)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                .accessibilityLabel("Paragraph text")
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Speakers, tones and delivery stay with each line. The change is listed in Text Edits, where you can put it back.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Space.lg)
        .frame(width: 460)
        .onAppear {
            text = document.project.paragraph(paragraphID, index: document.index)?.text ?? ""
        }
    }

    private func save() {
        switch document.editParagraph(paragraphID, to: text, undoManager: undoManager) {
        case nil, .unchanged?: close()
        case let r?: problem = TextLock.refusalText(r)
        }
    }
}

/// Book › Text Edits…: every paragraph corrected with Allow Editing, before and after, each
/// with Revert, and Revert All.
struct TextEditsSheet: View {
    @ObservedObject var document: InnerVoiceDocument
    @Bindable var workspace: Workspace
    @Environment(\.undoManager) private var undoManager
    @State private var problem: String?

    private var edits: [TextEdit] { (document.project.textEdits ?? []).reversed() }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Text Edits").font(.title2.weight(.semibold))
            Text("Paragraphs you corrected in this book, newest first. The imported file is never changed.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if edits.isEmpty {
                ContentUnavailableView("No Edits", systemImage: "pencil.slash",
                                       description: Text("Click Allow Editing in the toolbar, then double-click a paragraph to fix a typo."))
                    .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                List(edits) { e in
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack {
                            Text(document.index.titledReference(e.paragraphID, in: document.project)).font(.caption.weight(.semibold))
                            Text(e.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Show") {
                                workspace.page = .manuscript
                                workspace.show(paragraph: e.paragraphID)
                            }
                            .controlSize(.small)
                            .help("Show the paragraph in the manuscript")
                            Button("Revert") {
                                problem = document.revertEdit(e, undoManager: undoManager).map(TextLock.refusalText)
                            }
                            .controlSize(.small)
                            .help("Put the paragraph back as it was before this edit")
                        }
                        let (before, after) = TextCleanup.preview(
                            CleanupFix(paragraphID: e.paragraphID, original: TextEdits.narrowest(e.before, e.after).0,
                                       replacement: TextEdits.narrowest(e.before, e.after).1, issue: .other, note: ""),
                            in: e.before)
                        Text(before).strikethrough().foregroundStyle(.secondary).lineLimit(3)
                        Text(after).lineLimit(3)
                    }
                    .padding(.vertical, Space.xs)
                }
                .frame(minHeight: 260)
            }
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Button("Revert All") {
                    let failed = document.revertAllEdits(undoManager: undoManager)
                    problem = failed == 0 ? nil : "\(failed) paragraphs were kept: putting them back would lose lines you assigned yourself."
                }
                .disabled(edits.isEmpty)
                .help("Put every edited paragraph back as it was imported")
                Spacer()
                Button("Done") { workspace.showTextEdits = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Space.xl)
        .frame(width: 560)
    }
}

/// The toolbar's lock: Allow Editing / Lock Text, and Text Edits when there are any.
struct TextLockButtons: View {
    @ObservedObject var document: InnerVoiceDocument
    @Bindable var workspace: Workspace

    var body: some View {
        HStack(spacing: 0) {
            Button(workspace.editingAllowed ? "Lock Text" : "Allow Editing",
                   systemImage: workspace.editingAllowed ? "lock.open" : "lock") {
                workspace.editingAllowed.toggle()
            }
            .help(workspace.editingAllowed
                  ? "Editing is allowed: double-click a paragraph to fix it, or select text and press Delete. Click to lock the text again."
                  : "The manuscript is read-only. Click to allow editing, to fix typos (⌥⌘E).")
            .accessibilityValue(workspace.editingAllowed ? "Unlocked" : "Locked")
            if !(document.project.textEdits ?? []).isEmpty {
                Button("Text Edits", systemImage: "pencil.and.list.clipboard") { workspace.showTextEdits = true }
                    .help("Paragraphs you corrected, with Revert (\((document.project.textEdits ?? []).count))")
            }
        }
    }
}
