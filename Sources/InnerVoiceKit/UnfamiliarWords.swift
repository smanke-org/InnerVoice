import Foundation

/// How Unfamiliar Words finds words a narrator may not know how to say.
public enum UnfamiliarWordsMode: String, Codable, CaseIterable, Sendable {
    /// Not tagged in the manuscript; Find Terms still works as before.
    case off
    /// Words the book language's dictionary doesn't know.
    case dictionary
    /// The dictionary's words, then the AI keeps the ones a listener wouldn't know, says
    /// where each comes from and suggests a Say It As.
    case ai

    public var title: String {
        switch self {
        case .off: "Off"
        case .dictionary: "Dictionary"
        case .ai: "AI Guess"
        }
    }

    public var detail: String {
        switch self {
        case .off: "Unfamiliar words aren’t marked in the manuscript."
        case .dictionary: "Marks words the dictionary for the book’s language doesn’t know. Fast, and nothing leaves this Mac."
        case .ai: "Starts from the dictionary, then the AI model keeps the words a listener wouldn’t know, says which language each comes from and suggests how to say it."
        }
    }
}

/// Book languages offered in the picker: locale ID and name.
public enum BookLanguages {
    public static let all: [(id: String, name: String)] = [
        ("en_US", "English (United States)"), ("en_GB", "English (United Kingdom)"),
        ("en_AU", "English (Australia)"), ("en_CA", "English (Canada)"), ("en_IN", "English (India)"),
        ("en_ZA", "English (South Africa)"), ("en_NG", "English (Nigeria)"), ("en_KE", "English (Kenya)"),
        ("fr_FR", "French (France)"), ("fr_CA", "French (Canada)"), ("de_DE", "German"),
        ("es_ES", "Spanish (Spain)"), ("es_MX", "Spanish (Mexico)"), ("it_IT", "Italian"),
        ("pt_BR", "Portuguese (Brazil)"), ("pt_PT", "Portuguese (Portugal)"), ("nl_NL", "Dutch"),
    ]

    public static func name(_ id: String) -> String { all.first { $0.id == id }?.name ?? id }

    /// The spell checker's language for a locale ID: "en_US" → "en_US", falling back to "en".
    public static func spellLanguage(_ id: String) -> String { id }
    public static func baseLanguage(_ id: String) -> String { String(id.prefix(2)) }
}

/// Finds unfamiliar words (through `PronunciationFinder`, so they land in the pronunciation
/// guide), asks the AI about them and says which entries to mark in the manuscript.
public enum UnfamiliarWords {
    /// Adds every word the dictionary doesn't know (lowercase ones even when they appear only
    /// once: a foreign word often does) to the pronunciation guide.
    public static func refresh(_ project: inout Project, isKnownWord: (String) -> Bool) {
        PronunciationFinder.refresh(&project, isKnownWord: isKnownWord, minLowercaseCount: 1)
    }

    /// Entries to mark in the manuscript: found automatically, not dismissed, and no Say It As yet.
    public static func marked(in project: Project) -> [Pronunciation] {
        guard project.settings.unfamiliarMode != .off else { return [] }
        return project.pronunciations.filter { !$0.dismissed && !$0.addedByUser && $0.sayItAs.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// Ranges of marked words in a paragraph's text (whole words, any case, with "’s").
    public static func ranges(of terms: [String], in text: String) -> [NSRange] {
        guard !terms.isEmpty else { return [] }
        let alternatives = terms.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        guard let re = try? NSRegularExpression(pattern: "(?<![\\p{L}])(?:\(alternatives))(?![\\p{L}])", options: [.caseInsensitive]) else { return [] }
        return re.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }
}

/// The AI's pass over unfamiliar words: which a listener in the book's language wouldn't
/// know, where each comes from, and a Say It As.
public enum UnfamiliarPrompt {
    public static func system(language: String) -> String {
        """
        You help an audiobook narrator prepare a book written in \(BookLanguages.name(language)). \
        For each word, decide whether an ordinary listener of that language would know how to \
        say it. Names, places and words from other languages (for example Swahili, Zulu, \
        Yoruba, Afrikaans, Amharic, Arabic) are usually unfamiliar; everyday words, common \
        names and plain spelling variants are familiar. For unfamiliar words give the language \
        or origin in a few words and a respelling with hyphens between syllables and the \
        stressed syllable in capitals, like "oo-BOON-too". Answer with JSON only.
        """
    }

    public struct Chunk: Sendable {
        public var labels: [String: UUID]
        public var messages: [ChatMessage]
    }

    struct Reply: Codable {
        var id: String
        var unfamiliar: Bool
        var origin: String?
        var sayItAs: String?
    }

    /// Entries the AI hasn't looked at yet: found automatically, not dismissed, no origin and
    /// no Say It As.
    public static func wanted(_ p: Pronunciation) -> Bool {
        !p.dismissed && !p.addedByUser && !p.confirmed && p.origin == nil
            && p.sayItAs.trimmingCharacters(in: .whitespaces).isEmpty
    }

    public static func chunks(project: Project, index: BookIndex, perRequest: Int = 40) -> [Chunk] {
        let terms = project.pronunciations.filter(wanted)
        var out: [Chunk] = []
        var start = 0
        while start < terms.count {
            let batch = terms[start..<min(terms.count, start + perRequest)]
            var labels: [String: UUID] = [:]
            var list = ""
            for (k, t) in batch.enumerated() {
                labels["W\(k + 1)"] = t.id
                let ctx = SpellingPrompt.context(for: t, project: project, index: index)
                list += "[W\(k + 1)] \(t.term)" + (ctx.isEmpty ? "" : " — “\(ctx)”") + "\n"
            }
            let user = """
            Book: \(project.title)

            Words, each with the sentence it first appears in:
            \(list)
            Reply as {"words":[{"id":"W1","unfamiliar":true,"origin":"Swahili","sayItAs":"oo-BOON-too"}]}
            """
            out.append(Chunk(labels: labels, messages: [ChatMessage(.system, system(language: project.settings.language)), ChatMessage(.user, user)]))
            start += perRequest
        }
        return out
    }

    /// Grammar for llama.cpp: the reply's JSON shape.
    public static let grammar = #"""
    root ::= "{\"words\":[" item ("," item)* "]}"
    item ::= "{\"id\":\"W" [0-9]+ "\",\"unfamiliar\":" ("true" | "false") ",\"origin\":" str ",\"sayItAs\":" str "}"
    str ::= "\"" [^"\\\n]{0,40} "\""
    """#

    public struct Answer: Hashable, Sendable {
        public var pronunciationID: UUID
        public var unfamiliar: Bool
        public var origin: String
        public var sayItAs: String
    }

    public static func parse(_ text: String, chunk: Chunk) -> [Answer]? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let data = String(text[start...end]).data(using: .utf8) else { return nil }
        struct Wrapper: Codable { var words: [Reply] }
        guard let w = try? JSONDecoder().decode(Wrapper.self, from: data) else { return nil }
        return w.words.compactMap { r in
            chunk.labels[r.id].map {
                Answer(pronunciationID: $0, unfamiliar: r.unfamiliar,
                       origin: (r.origin ?? "").trimmingCharacters(in: .whitespaces),
                       sayItAs: (r.sayItAs ?? "").trimmingCharacters(in: .whitespaces))
            }
        }
    }

    /// Familiar words are dismissed (Show Dismissed brings them back); unfamiliar ones get
    /// their origin and, when the narrator hasn't typed one, the suggested Say It As (left
    /// unconfirmed). Returns how many stayed unfamiliar.
    @discardableResult
    public static func apply(_ answers: [Answer], to p: inout Project) -> Int {
        var kept = 0
        for a in answers {
            guard let i = p.pronunciations.firstIndex(where: { $0.id == a.pronunciationID }) else { continue }
            if a.unfamiliar {
                p.pronunciations[i].origin = a.origin.isEmpty ? "Unknown" : a.origin
                if p.pronunciations[i].sayItAs.trimmingCharacters(in: .whitespaces).isEmpty, !a.sayItAs.isEmpty, a.sayItAs.lowercased() != p.pronunciations[i].term.lowercased() {
                    p.pronunciations[i].sayItAs = a.sayItAs
                }
                kept += 1
            } else {
                p.pronunciations[i].dismissed = true
            }
        }
        return kept
    }
}

/// One paragraph the narrator corrected with Allow Editing.
public struct TextEdit: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var paragraphID: UUID
    public var before: String
    public var after: String
    public var date: Date
    public init(id: UUID = UUID(), paragraphID: UUID, before: String, after: String, date: Date = .now) {
        self.id = id
        self.paragraphID = paragraphID
        self.before = before
        self.after = after
        self.date = date
    }
}

/// Edits to the manuscript's text, one paragraph at a time. Lines in the paragraph are found
/// again (speakers, tones and delivery kept where the words match, through `TextCleanup`).
public enum TextEdits {
    public enum Refusal: Error, Equatable {
        /// Headings and scene breaks are changed with Rename Chapter and Delete Text, not here.
        case notFound, notEditable, unchanged, empty, wouldLoseYourLine
    }

    /// Replaces a paragraph's text and records the edit. Refuses when it would drop a line
    /// the narrator assigned (the text stays as it was).
    public static func edit(paragraph id: UUID, to newText: String, in p: inout Project, date: Date = .now) -> Result<TextEdit, Refusal> {
        guard let para = p.chapters.lazy.flatMap(\.paragraphs).first(where: { $0.id == id }) else { return .failure(.notFound) }
        guard para.style != .heading, para.style != .sceneBreak else { return .failure(.notEditable) }
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .failure(.empty) }
        guard trimmed != para.text else { return .failure(.unchanged) }
        let (original, replacement) = narrowest(para.text, trimmed)
        let fix = CleanupFix(paragraphID: id, original: original, replacement: replacement, issue: .other, note: "Edited")
        guard !TextCleanup.apply([fix], to: &p).isEmpty else { return .failure(.wouldLoseYourLine) }
        let edit = TextEdit(paragraphID: id, before: para.text, after: trimmed, date: date)
        p.textEdits = (p.textEdits ?? []) + [edit]
        return .success(edit)
    }

    /// Puts a paragraph back as it was before `edit` (and drops that edit and any later ones
    /// to the same paragraph).
    public static func revert(_ edit: TextEdit, in p: inout Project) -> Result<Void, Refusal> {
        guard (p.textEdits ?? []).contains(where: { $0.id == edit.id }) else { return .failure(.notFound) }
        guard let para = p.chapters.lazy.flatMap(\.paragraphs).first(where: { $0.id == edit.paragraphID }) else { return .failure(.notFound) }
        if para.text != edit.before {
            let (original, replacement) = narrowest(para.text, edit.before)
            let fix = CleanupFix(paragraphID: edit.paragraphID, original: original, replacement: replacement, issue: .other, note: "Reverted")
            guard !TextCleanup.apply([fix], to: &p).isEmpty else { return .failure(.wouldLoseYourLine) }
        }
        let all = p.textEdits ?? []
        guard let at = all.firstIndex(where: { $0.id == edit.id }) else { return .success(()) }
        p.textEdits = all.enumerated().filter { $0.offset < at || $0.element.paragraphID != edit.paragraphID }.map(\.element)
        if p.textEdits?.isEmpty == true { p.textEdits = nil }
        return .success(())
    }

    /// The smallest change from `old` to `new`, as text to find (its first match is where the
    /// change is) and its replacement, so italics outside the change stay where they are.
    public static func narrowest(_ old: String, _ new: String) -> (String, String) {
        let a = Array(old.utf16), b = Array(new.utf16)
        var pre = 0
        while pre < a.count, pre < b.count, a[pre] == b[pre] { pre += 1 }
        var suf = 0
        while suf < a.count - pre, suf < b.count - pre, a[a.count - 1 - suf] == b[b.count - 1 - suf] { suf += 1 }
        let ns = old as NSString, nn = new as NSString
        var start = pre, end = a.count - suf
        // Grow until the text to find first occurs right here and isn't empty.
        while true {
            let found = ns.substring(with: NSRange(location: start, length: end - start))
            if !found.isEmpty, ns.range(of: found).location == start { break }
            if start == 0, end == a.count { break }
            if start > 0 { start -= 1 }
            if end < a.count { end += 1 }
        }
        // Keep whole UTF-16 pairs (emoji, accents) together.
        let r = ns.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: end - start))
        let delta = b.count - a.count
        let replacement = nn.substring(with: NSRange(location: r.location, length: NSMaxRange(r) + delta - r.location))
        return (ns.substring(with: r), replacement)
    }
}
