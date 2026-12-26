import AppKit
import InnerVoiceKit
import Observation

/// Runs the AI over one document: Tag Speakers and Build Summaries. Results show up
/// chapter by chapter while the narrator keeps reading; Stop keeps what is done.
@Observable
final class TaggingController {
    enum Job: Equatable { case tagging, summaries, unfamiliar }

    struct Status: Equatable {
        var job: Job
        var progress: Double
        var message: String
        /// Build Summaries: the character being read now, how far through them, and where
        /// they fall in the run ("2 of 12").
        var character: String? = nil
        var characterProgress: Double = 0
        var characterNumber = 0
        var characterCount = 0
        /// "Analyzing the cast" or "Writing voice briefs".
        var phase = ""
    }

    /// This project's most recent job, so a page shows only the result of its own kind.
    private(set) var lastRun: Job?

    private(set) var status: Status? {
        didSet {
            if oldValue == nil, status != nil { Self.running += 1 }
            if oldValue != nil, status == nil { Self.running -= 1 }
            if let s = status { Self.lastJob = s.job; lastRun = s.job }
        }
    }
    private static var running = 0
    private static var lastJob: Job = .tagging
    /// For the quit question and the updater: what any project is busy with.
    static var busyReason: String? {
        guard running > 0 else { return nil }
        switch lastJob {
        case .tagging: return "tagging speakers"
        case .summaries: return "building summaries"
        case .unfamiliar: return "looking up unfamiliar words"
        }
    }
    /// The last run's result, shown in a banner until dismissed.
    var finished: String?
    /// Claude's changes from the last Tag Speakers run, waiting for the narrator to keep or
    /// undo them (Project Settings › Review Claude's changes). nil: nothing to review.
    var review: PendingReview?

    struct PendingReview {
        var items: [AIReviewItem]
        var before: [UUID: Line]
        var addedCharacters: Set<UUID>
        var model: String
    }
    var failure: String?

    @ObservationIgnored private weak var document: InnerVoiceDocument?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var model: TextModel?

    init(document: InnerVoiceDocument) { self.document = document }

    var isRunning: Bool { status != nil }

    func stop() {
        model?.cancel()
        task?.cancel()
    }

    /// With a cloud model chosen: a book that hasn't said yes asks once (the narrator just clicked,
    /// so a question is expected), and every whole-book run shows its estimated cost first
    /// (`ClaudeAsk`). A model on this Mac: always true.
    private static func cloudAllowed(_ document: InnerVoiceDocument, undoManager: UndoManager?, action: String, estimate: () -> CostEstimate) -> Bool {
        guard let cloud = CloudTextService.parse(ModelManager.shared.selection) else { return true }
        return ClaudeAsk.confirm(document, undoManager: undoManager, action: action, service: cloud.service, modelID: cloud.modelID, estimate: estimate())
    }

    // MARK: Tag Speakers

    /// Tags every line the narrator and the rules haven't settled. With `chapters`, only those.
    func tagSpeakers(undoManager: UndoManager?, chapters: [Int]? = nil) {
        guard let document, !isRunning, !document.claude.isRunning else { return }
        guard Self.cloudAllowed(document, undoManager: undoManager, action: "Tag Speakers",
                                 estimate: { CostEstimator.tagSpeakers(project: document.project, chapters: chapters) }) else { return }
        failure = nil
        finished = nil
        status = Status(job: .tagging, progress: 0, message: "Loading the model…")
        task = Task { [weak self] in
            guard let self else { return }
            var changed: [UUID: Line] = [:] // line id → before
            var newCharacters: [UUID] = []
            let charactersBefore = Set(document.project.characters.map(\.id))
            defer {
                self.status = nil
                self.model = nil
                self.registerUndo(changed: changed, document: document, undoManager: undoManager, charactersBefore: charactersBefore)
            }
            do {
                let model = try await ModelManager.shared.model(bookAllowed: document.project.settings.allowsText(selection: ModelManager.shared.selection), book: document.project.usageKey)
                self.model = model
                // Chapters by ID, not position: the narrator keeps working during a run, and
                // Delete Text or a revised manuscript can remove or merge chapters, so a saved
                // position can point past the end (crashed 0.2.5). Gone chapters are skipped.
                let all = document.project.chapters
                let targets = (chapters ?? Array(all.indices)).filter { all.indices.contains($0) }.map { all[$0].id }
                // Lines the AI gave up on ("?") get another try: the rules first (they now
                // guess from the sentence before "he said"), then the AI, which is asked
                // for its best guess. Part of this run's one undo step.
                document.applyQuietly { p in
                    let wanted = Set(targets)
                    let ids = Set(p.chapters.filter { wanted.contains($0.id) }.flatMap { $0.paragraphs.map(\.id) })
                    let before = Dictionary(p.lines.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                    for i in p.lines.indices where ids.contains(p.lines[i].paragraphID) && p.lines[i].source == .ai && p.lines[i].speakerID == nil {
                        p.lines[i].source = .none
                        p.lines[i].confidence = 0
                    }
                    RuleAttribution.apply(to: &p)
                    ToneRules.apply(to: &p)
                    for l in p.lines where before[l.id] != l && changed[l.id] == nil { changed[l.id] = before[l.id] }
                    // Narrator + Two Voices: the prompt asks mainly for each line's gender.
                    if p.settings.tagsForGender { p.settings.taggedForGender = true }
                }
                let hints = self.hintsFromRules(document)
                let total = max(1, targets.count)
                for (n, chapterID) in targets.enumerated() {
                    try Task.checkCancellation()
                    guard let c = document.project.chapters.firstIndex(where: { $0.id == chapterID }) else { continue }
                    let title = document.project.chapters[c].title
                    self.status = Status(job: .tagging, progress: Double(n) / Double(total),
                                         message: "Tagging \(title) (\(n + 1) of \(total))…")
                    let chunks = AttributionPrompt.chunks(project: document.project, index: document.index, chapterIndex: c,
                                                          hints: hints, maxWords: model.passageWords)
                    for (k, chunk) in chunks.enumerated() {
                        try Task.checkCancellation()
                        let maxTokens = 40 + chunk.labels.count * 34
                        var replies: [AttributionReply]? = nil
                        for attempt in 0..<2 where replies == nil {
                            let text = try await model.complete(chunk.messages, grammar: chunk.grammar, maxTokens: maxTokens)
                            try Task.checkCancellation()
                            replies = AttributionPrompt.parse(text)
                            if replies == nil, attempt == 0 {
                                Self.log("unparseable reply (\(text.count) characters, \(maxTokens) tokens allowed): \(text.replacingOccurrences(of: "\n", with: "⏎").prefix(400))")
                            }
                        }
                        if let replies {
                            let modelName = model.displayName
                            document.applyQuietly { p in
                                let before = AttributionPrompt.apply(replies, chunk: chunk, to: &p)
                                for l in before where changed[l.id] == nil { changed[l.id] = l }
                                // Which model tagged each line, for its accuracy in Activity.
                                let ids = Set(before.map(\.id))
                                for i in p.lines.indices where ids.contains(p.lines[i].id) && p.lines[i].source == .ai { p.lines[i].aiModel = modelName }
                            }
                        }
                        self.status?.progress = (Double(n) + Double(k + 1) / Double(max(1, chunks.count)) * 0.7) / Double(total)
                    }
                    // Then how each line is said, now that the speakers are known.
                    // The AI calls above wait, so look the chapter up again.
                    guard let c = document.project.chapters.firstIndex(where: { $0.id == chapterID }) else { continue }
                    let toneChunks = TonePrompt.chunks(project: document.project, index: document.index, chapterIndex: c,
                                                       maxWords: model.passageWords)
                    for (k, chunk) in toneChunks.enumerated() {
                        try Task.checkCancellation()
                        let text = try await model.complete(chunk.messages, grammar: chunk.grammar,
                                                            maxTokens: 40 + chunk.labels.count * 22)
                        try Task.checkCancellation()
                        if let replies = TonePrompt.parse(text) {
                            document.applyQuietly { p in
                                let before = TonePrompt.apply(replies, chunk: chunk, to: &p)
                                for l in before where changed[l.id] == nil { changed[l.id] = l }
                                if before.isEmpty {
                                    Self.log("tone reply matched no line: \(text.replacingOccurrences(of: "\n", with: "⏎").prefix(300))")
                                }
                            }
                        } else {
                            Self.log("unparseable tone reply (\(text.count) characters): \(text.replacingOccurrences(of: "\n", with: "⏎").prefix(300))")
                        }
                        self.status?.progress = (Double(n) + 0.7 + 0.3 * Double(k + 1) / Double(max(1, toneChunks.count))) / Double(total)
                    }
                }
                document.applyQuietly { $0.tonesTagged = .now }
                // Activity: lines the run gave a speaker or a tone (numbers only).
                for line in document.project.lines {
                    guard let old = changed[line.id] else { continue }
                    if old.speakerID == nil, line.speakerID != nil {
                        if line.source == .ai { ActivityStore.shared.record(ActivityKey.linesAI) }
                        if line.source == .rule || line.source == .exchange { ActivityStore.shared.record(ActivityKey.linesRules) }
                    }
                    if line.toneSource == .ai, old.toneSource != .ai { ActivityStore.shared.record(ActivityKey.tonesAI) }
                }
                newCharacters = document.project.characters.map(\.id).filter { !charactersBefore.contains($0) }
                document.applyQuietly { $0.lastTagged = .now }
                let needs = document.project.linesNeedingYou
                // "she said" after a new character's lines picks their color family.
                document.recolorAutomatic()
                VoiceCastingRun.castIfNeeded(document: document, recastUnsure: true)
                if model is any CloudTextModel, document.project.settings.reviewsCloudAI {
                    let items = AIReview.items(before: changed, project: document.project)
                    if !items.isEmpty {
                        self.review = PendingReview(items: items, before: changed, addedCharacters: Set(newCharacters), model: model.displayName)
                    }
                }
                self.finished = "Tagged \(changed.count.formatted()) lines" + (newCharacters.isEmpty ? "" : " and found \(newCharacters.count) new characters")
                    + (needs > 0 ? ". \(needs.formatted()) need you." : ".")
            } catch is CancellationError {
                self.finished = "Stopped. Tag Speakers continues from there."
            } catch {
                if Task.isCancelled {
                    self.finished = "Stopped. Tag Speakers continues from there."
                } else {
                    self.failure = error.localizedDescription
                }
            }
        }
    }

    /// Pronoun hints for the prompt ("she said"), from the rules.
    private func hintsFromRules(_ document: InnerVoiceDocument) -> [UUID: RuleAttribution.Hint] {
        var copy = document.project
        // Rules on a copy: only to read hints; assignments were made at import.
        return RuleAttribution.apply(to: &copy)
    }

    private func registerUndo(changed: [UUID: Line], document: InnerVoiceDocument, undoManager: UndoManager?, charactersBefore: Set<UUID>) {
        guard !changed.isEmpty else { return }
        let afterLines = Dictionary(document.project.lines.filter { changed[$0.id] != nil }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let added = document.project.characters.filter { !charactersBefore.contains($0.id) }
        document.registerRunUndo("Tag Speakers", undoManager: undoManager, restore: { p in
            // Put back only what the AI still owns; the narrator's later fixes stay. Speaker
            // and tone are separate: a line can have the narrator's speaker and the AI's tone.
            for i in p.lines.indices {
                guard let old = changed[p.lines[i].id] else { continue }
                if p.lines[i].source == .ai || p.lines[i].source == .rule {
                    p.lines[i].speakerID = old.speakerID
                    p.lines[i].confidence = old.confidence
                    p.lines[i].source = old.source
                    p.lines[i].kind = old.kind
                }
                if p.lines[i].toneSource != .user {
                    p.lines[i].tone = old.tone
                    p.lines[i].toneConfidence = old.toneConfidence
                    p.lines[i].toneSource = old.toneSource
                }
            }
            let used = Set(p.lines.compactMap(\.speakerID))
            let addedIDs = Set(added.map(\.id))
            p.characters.removeAll { addedIDs.contains($0.id) && !used.contains($0.id) }
        }, redo: { p in
            let existing = Set(p.characters.map(\.id))
            p.characters += added.filter { !existing.contains($0.id) }
            for i in p.lines.indices {
                guard let new = afterLines[p.lines[i].id] else { continue }
                if p.lines[i].source != .user {
                    p.lines[i].speakerID = new.speakerID
                    p.lines[i].confidence = new.confidence
                    p.lines[i].source = new.source
                    p.lines[i].kind = new.kind
                }
                if p.lines[i].toneSource != .user {
                    p.lines[i].tone = new.tone
                    p.lines[i].toneConfidence = new.toneConfidence
                    p.lines[i].toneSource = new.toneSource
                }
            }
        })
    }

    /// Lets the AI decide the AI's own lines again in these chapters (after a revision or a bad run).
    func retag(chapters: [Int], undoManager: UndoManager?) {
        guard let document else { return }
        document.change("Reset AI Tags", undoManager: undoManager) { p in
            let ids = Set(chapters.filter { p.chapters.indices.contains($0) }.flatMap { p.chapters[$0].paragraphs.map(\.id) })
            for i in p.lines.indices where ids.contains(p.lines[i].paragraphID) && p.lines[i].source == .ai {
                p.lines[i].source = .none
                p.lines[i].speakerID = nil
                p.lines[i].confidence = 0
            }
            RuleAttribution.apply(to: &p)
            // The whole book again, for who speaks each line: gender-only tags are gone.
            if !p.settings.tagsForGender, Set(chapters) == Set(p.chapters.indices) { p.settings.taggedForGender = nil }
        }
        tagSpeakers(undoManager: undoManager, chapters: chapters)
    }

    // MARK: Build Summaries

    /// A character's facts and voice notes, for Build Summaries' one Undo step.
    struct SavedSummary: Sendable {
        var facts: [Fact]
        var notes: String
        var fromBook: String?
        var brief: String?
    }

    nonisolated static func snapshot(_ p: Project) -> [UUID: SavedSummary] {
        Dictionary(p.characters.map { ($0.id, SavedSummary(facts: $0.facts, notes: $0.voiceNotes, fromBook: $0.voiceNotesFromBook, brief: $0.voiceBriefGenerated)) },
                   uniquingKeysWith: { a, _ in a })
    }

    nonisolated static func put(_ saved: [UUID: SavedSummary], _ p: inout Project) {
        for i in p.characters.indices {
            guard let s = saved[p.characters[i].id] else { continue }
            p.characters[i].facts = s.facts
            p.characters[i].voiceNotes = s.notes
            p.characters[i].voiceNotesFromBook = s.fromBook
            p.characters[i].voiceBriefGenerated = s.brief
        }
    }

    func buildSummaries(undoManager: UndoManager?, only: [UUID]? = nil) {
        guard let document, !isRunning, !document.claude.isRunning else { return }
        guard Self.cloudAllowed(document, undoManager: undoManager, action: "Build Summaries",
                                 estimate: { CostEstimator.buildSummaries(project: document.project, characters: only?.count ?? document.project.characters.count) }) else { return }
        failure = nil
        finished = nil
        status = Status(job: .summaries, progress: 0, message: "Loading the model…")
        // Facts and voice notes before the run: one Undo puts both back.
        let before = Self.snapshot(document.project)
        task = Task { [weak self] in
            guard let self else { return }
            var added = 0
            var notesWritten = 0
            var briefsWritten = 0
            var profilesWritten = 0
            defer {
                self.status = nil
                self.model = nil
                if added > 0 || notesWritten > 0 || briefsWritten > 0 {
                    let after = Self.snapshot(document.project)
                    document.registerRunUndo("Build Summaries", undoManager: undoManager,
                                             restore: { Self.put(before, &$0) }, redo: { Self.put(after, &$0) })
                }
            }
            do {
                let model = try await ModelManager.shared.model(bookAllowed: document.project.settings.allowsText(selection: ModelManager.shared.selection), book: document.project.usageKey)
                self.model = model
                // Most-heard characters first; tiny walk-ons are skipped unless asked for.
                let index = document.index
                var cast = document.project.characters.sorted { (index.stats[$0.id]?.lines ?? 0) > (index.stats[$1.id]?.lines ?? 0) }
                if let only { cast = cast.filter { only.contains($0.id) } }
                // Two parts: reading the book for facts (most of the time), then a voice brief for
                // each character, written after everyone's facts so each can be set apart from
                // the characters they share scenes with.
                let readShare = 0.75
                let total = Double(max(1, cast.count))
                for (n, character) in cast.enumerated() {
                    try Task.checkCancellation()
                    self.status = Status(job: .summaries, progress: readShare * Double(n) / total,
                                         message: "Reading about \(character.name) (\(n + 1) of \(cast.count))…",
                                         character: character.name, characterProgress: 0, characterNumber: n + 1, characterCount: cast.count,
                                         phase: "Analyzing the cast")
                    let chunks = Array(SummaryPrompt.chunks(for: character, project: document.project, index: document.index,
                                                            maxWords: model.passageWords + 200).prefix(4))
                    let count = Double(max(1, chunks.count))
                    for (k, chunk) in chunks.enumerated() {
                        try Task.checkCancellation()
                        // The character's bar moves while the model reads and writes, not only
                        // between passages (a minor character often has just one).
                        let text = try await model.complete(chunk.messages, grammar: SummaryPrompt.grammar, maxTokens: 700) { [weak self] f in
                            Task { @MainActor in
                                guard let self, self.status?.job == .summaries, self.status?.characterNumber == n + 1,
                                      self.status?.phase == "Analyzing the cast" else { return }
                                let part = (Double(k) + f) / count
                                self.status?.characterProgress = max(self.status?.characterProgress ?? 0, part)
                                self.status?.progress = max(self.status?.progress ?? 0, readShare * (Double(n) + part) / total)
                            }
                        }
                        let part = Double(k + 1) / count
                        self.status?.characterProgress = part
                        self.status?.progress = readShare * (Double(n) + part) / total
                        guard let replies = SummaryPrompt.parse(text) else { continue }
                        document.applyQuietly { p in
                            added += SummaryPrompt.merge(replies, chunk: chunk, characterID: character.id, into: &p, index: document.index)
                        }
                    }
                    // What the book says about how they sound, into their Voice Notes.
                    document.applyQuietly { p in
                        if let i = p.characterIndex(character.id), VoiceNotesFromBook.merge(into: &p.characters[i]) { notesWritten += 1 }
                    }
                }
                // Voice briefs: pitch, pace, texture, attitude, and the contrast with scene partners.
                let speaking = cast.filter { (document.index.stats[$0.id]?.lines ?? 0) > 0 }
                let briefTotal = Double(max(1, speaking.count))
                for (m, character) in speaking.enumerated() {
                    try Task.checkCancellation()
                    self.status = Status(job: .summaries, progress: readShare + (1 - readShare) * Double(m) / briefTotal,
                                         message: "Writing a voice brief for \(character.name) (\(m + 1) of \(speaking.count))…",
                                         character: character.name, characterProgress: 0, characterNumber: m + 1, characterCount: speaking.count,
                                         phase: "Writing voice briefs")
                    guard let current = document.project.character(character.id) else { continue }
                    let messages = VoiceBriefPrompt.messages(for: current, project: document.project, index: document.index)
                    let text = try await model.complete(messages, grammar: VoiceBriefPrompt.grammar, maxTokens: 260) { [weak self] f in
                        Task { @MainActor in
                            guard let self, self.status?.phase == "Writing voice briefs", self.status?.characterNumber == m + 1 else { return }
                            self.status?.characterProgress = max(self.status?.characterProgress ?? 0, f)
                            self.status?.progress = max(self.status?.progress ?? 0, readShare + (1 - readShare) * (Double(m) + f) / briefTotal)
                        }
                    }
                    self.status?.characterProgress = 1
                    if let brief = VoiceBriefPrompt.parse(text) {
                        document.applyQuietly { p in
                            if let i = p.characterIndex(character.id), brief.merge(into: &p.characters[i]) { briefsWritten += 1 }
                        }
                    } else {
                        Self.log("unparseable voice brief (\(text.count) characters): \(text.replacingOccurrences(of: "\n", with: "⏎").prefix(300))")
                    }
                }
                // Physical descriptions: for the author's character profiles (not narration).
                let described = cast.filter { c in document.project.character(c.id).map(PhysicalProfilePrompt.wanted) ?? false }
                for (m, character) in described.enumerated() {
                    try Task.checkCancellation()
                    self.status = Status(job: .summaries, progress: 0.99,
                                         message: "Describing how \(character.name) looks (\(m + 1) of \(described.count))…",
                                         character: character.name, characterProgress: 0, characterNumber: m + 1, characterCount: described.count,
                                         phase: "Writing physical descriptions")
                    guard let current = document.project.character(character.id), !PhysicalProfile.isEdited(current) else { continue }
                    let messages = PhysicalProfilePrompt.messages(for: current, project: document.project, index: document.index)
                    let text = try await model.complete(messages, grammar: PhysicalProfilePrompt.grammar, maxTokens: 900) { [weak self] f in
                        Task { @MainActor in
                            guard let self, self.status?.phase == "Writing physical descriptions", self.status?.characterNumber == m + 1 else { return }
                            self.status?.characterProgress = max(self.status?.characterProgress ?? 0, f)
                        }
                    }
                    self.status?.characterProgress = 1
                    if let profile = PhysicalProfilePrompt.parse(text, chapters: document.project.chapters.count) {
                        document.applyQuietly { p in
                            if let i = p.characterIndex(character.id), PhysicalProfile.put(profile, into: &p.characters[i]) { profilesWritten += 1 }
                        }
                    } else {
                        Self.log("unparseable physical profile (\(text.count) characters): \(text.replacingOccurrences(of: "\n", with: "⏎").prefix(300))")
                    }
                }
                // Only a run over the whole cast counts as "analyzed the cast".
                if only == nil { document.applyQuietly { $0.summariesBuilt = .now } }
                ActivityStore.shared.record(ActivityKey.facts, count: added)
                // Summaries say who sounds like what: recolor and cast the ones that were unsure.
                document.recolorAutomatic()
                VoiceCastingRun.castIfNeeded(document: document, recastUnsure: true)
                let touched = max(notesWritten, briefsWritten)
                let notes = touched == 0 ? "" : (cast.count == 1 ? " Voice notes updated" + (briefsWritten > 0 ? ", with a voice brief." : ".") : " Voice notes updated for \(touched) characters" + (briefsWritten > 0 ? ", with voice briefs." : "."))
                    + (touched == 0 ? "" : " Voices casting picked may change; edit a character’s voice notes to fine-tune how they sound.")
                    + (profilesWritten == 0 ? "" : (profilesWritten == 1 ? " One physical description written." : " \(profilesWritten) physical descriptions written."))
                self.finished = (added == 0 ? "No new facts found." : (cast.count == 1 ? "Added \(added) facts to \(cast[0].firstName)’s summary." : "Added \(added) facts to the cast’s summaries.")) + notes
            } catch {
                if Task.isCancelled || error is CancellationError {
                    self.finished = "Stopped. Facts found so far are kept."
                } else {
                    self.failure = error.localizedDescription
                }
            }
        }
    }

    // MARK: Unfamiliar Words

    /// Finds words the book language's dictionary doesn't know and, in AI Guess, asks the model
    /// which a listener wouldn't know, where each comes from and how to say it. One undo step.
    func findUnfamiliarWords(undoManager: UndoManager?) {
        guard let document, !isRunning, !document.claude.isRunning else { return }
        let language = document.project.settings.language
        let before = document.project.pronunciations
        document.applyQuietly { UnfamiliarWords.refresh(&$0) { SpellCheck.isKnown($0, language: language) } }
        let found = document.project.pronunciations.count - before.count
        guard document.project.settings.unfamiliarMode == .ai else {
            let after = document.project.pronunciations
            document.registerRunUndo("Find Unfamiliar Words", undoManager: undoManager,
                                     restore: { $0.pronunciations = before }, redo: { $0.pronunciations = after })
            finished = found == 0 ? "No new unfamiliar words." : (found == 1 ? "Found 1 unfamiliar word." : "Found \(found) unfamiliar words.")
            return
        }
        let chunks = UnfamiliarPrompt.chunks(project: document.project, index: document.index)
        guard Self.cloudAllowed(document, undoManager: undoManager, action: "Find Unfamiliar Words",
                                 estimate: { CostEstimator.requests(chunks.map(\.messages), outputEach: 1200) }) else {
            document.applyQuietly { $0.pronunciations = before }
            return
        }
        failure = nil
        finished = nil
        status = Status(job: .unfamiliar, progress: 0, message: "Loading the model…")
        task = Task { [weak self] in
            guard let self else { return }
            var kept = 0, looked = 0
            defer {
                self.status = nil
                self.model = nil
                let after = document.project.pronunciations
                if after != before {
                    document.registerRunUndo("Find Unfamiliar Words", undoManager: undoManager,
                                             restore: { $0.pronunciations = before }, redo: { $0.pronunciations = after })
                }
            }
            do {
                guard !chunks.isEmpty else {
                    self.finished = "No new words to look up."
                    return
                }
                let model = try await ModelManager.shared.model(bookAllowed: document.project.settings.allowsText(selection: ModelManager.shared.selection), book: document.project.usageKey)
                self.model = model
                let total = Double(chunks.count)
                for (n, chunk) in chunks.enumerated() {
                    try Task.checkCancellation()
                    self.status = Status(job: .unfamiliar, progress: Double(n) / total,
                                         message: "Looking up unfamiliar words (\(n + 1) of \(chunks.count))…")
                    let text = try await model.complete(chunk.messages, grammar: UnfamiliarPrompt.grammar, maxTokens: 1600) { [weak self] f in
                        Task { @MainActor in
                            guard let self, self.status?.job == .unfamiliar else { return }
                            self.status?.progress = max(self.status?.progress ?? 0, (Double(n) + f) / total)
                        }
                    }
                    guard let answers = UnfamiliarPrompt.parse(text, chunk: chunk) else {
                        Self.log("unparseable unfamiliar words reply: \(text.prefix(300))")
                        continue
                    }
                    looked += answers.count
                    document.applyQuietly { kept += UnfamiliarPrompt.apply(answers, to: &$0) }
                }
                self.finished = kept == 0 ? "Looked up \(looked) words: none look unfamiliar." :
                    "Found \(kept) unfamiliar \(kept == 1 ? "word" : "words"), each with where it comes from and a suggested Say It As to check."
            } catch {
                if Task.isCancelled || error is CancellationError {
                    self.finished = "Stopped. Words looked up so far are kept."
                } else {
                    self.failure = error.localizedDescription
                }
            }
        }
    }

    /// Unfamiliar Words' progress without running it (snapshot mode).
    func debugUnfamiliar(_ progress: Double?) {
        status = progress.map { Status(job: .unfamiliar, progress: $0, message: "Looking up unfamiliar words (1 of 2)…") }
    }

    /// Shows a status without running anything (snapshot mode).
    func debugStatus(_ message: String?, _ progress: Double) {
        status = message.map { Status(job: .tagging, progress: progress, message: $0) }
    }

    func debugPhase(_ phase: String) { status?.phase = phase }

    /// Build Summaries' progress without running it (snapshot mode).
    func debugSummaries(_ name: String?, number: Int = 1, count: Int = 1, character: Double = 0, overall: Double = 0) {
        status = name.map { Status(job: .summaries, progress: overall, message: "", character: $0, characterProgress: character,
                                   characterNumber: number, characterCount: count, phase: "Analyzing the cast") }
    }

    static func log(_ s: String) {
        NSLog("InnerVoice tagging: %@", s)
    }
}
