import Foundation

/// A range of UTF-16 code units inside one paragraph's text, so it maps straight onto
/// `NSString` and `NSTextView` ranges.
public struct TextSpan: Codable, Hashable, Sendable {
    public var location: Int
    public var length: Int
    public init(location: Int, length: Int) {
        self.location = location
        self.length = length
    }
    public init(_ range: NSRange) { self.init(location: range.location, length: range.length) }
    public var ns: NSRange { NSRange(location: location, length: length) }
    public var end: Int { location + length }
}

/// One block of text in a chapter.
public struct Paragraph: Codable, Identifiable, Hashable, Sendable {
    public enum Style: String, Codable, Sendable { case body, heading, sceneBreak, blockQuote }
    public var id: UUID
    public var text: String
    public var style: Style
    /// Italic runs, used to find thoughts.
    public var italic: [TextSpan]
    /// The PDF page this paragraph was partly read from by text recognition, because the
    /// PDF's own text was damaged (`PDFSourceCheck`, 1-based). nil: read as stored.
    public var repairedFromPage: Int?

    public init(id: UUID = UUID(), text: String, style: Style = .body, italic: [TextSpan] = []) {
        self.id = id
        self.text = text
        self.style = style
        self.italic = italic
    }

    public func substring(_ range: TextSpan) -> String {
        let ns = text as NSString
        let safe = NSIntersectionRange(range.ns, NSRange(location: 0, length: ns.length))
        return ns.substring(with: safe)
    }

    public var wordCount: Int { Words.count(text) }
}

/// A section of the manuscript that starts at a heading.
public struct Chapter: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var title: String
    public var paragraphs: [Paragraph]
    /// "Previously…": a short recap of the story so far, heard at the chapter's start
    /// (Chapter Recaps). Optional, like `recapEdited`, so older projects open unchanged.
    public var recap: String?
    /// The narrator changed the recap: Write Chapter Recaps leaves it alone.
    public var recapEdited: Bool?

    public init(id: UUID = UUID(), title: String, paragraphs: [Paragraph]) {
        self.id = id
        self.title = title
        self.paragraphs = paragraphs
    }

    public var wordCount: Int { paragraphs.reduce(0) { $0 + $1.wordCount } }
}

public enum LineKind: String, Codable, CaseIterable, Sendable {
    case spoken, thought, written

    public var title: String {
        switch self {
        case .spoken: "Spoken"
        case .thought: "Thought"
        case .written: "Written"
        }
    }
}

/// Who decided a line's speaker. Lines the narrator assigned are never changed by the AI.
public enum AssignmentSource: String, Codable, Sendable {
    case none, rule, exchange, ai, user

    public var title: String {
        switch self {
        case .none: "Not assigned"
        case .rule: "Found from “said …”"
        case .exchange: "Back-and-forth"
        case .ai: "Assigned by the AI"
        case .user: "Assigned by you"
        }
    }
}

/// One piece of text spoken, thought or written by a character.
public struct Line: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var paragraphID: UUID
    public var range: TextSpan
    public var kind: LineKind
    public var speakerID: UUID?
    /// 0…1. Lines below the project's threshold show as Unsure.
    public var confidence: Double
    public var source: AssignmentSource
    /// A quote that carries on from the previous paragraph (no closing mark there).
    public var continuesPrevious: Bool
    /// How the line is said (for character voices). nil until the rules or the AI read it.
    /// Optional, like the two below, so projects saved before tones open unchanged.
    public var tone: Tone?
    /// 0…1, like `confidence`. Below the project's threshold the tone is Unsure.
    public var toneConfidence: Double?
    public var toneSource: ToneSource?
    /// The AI model that tagged the line (for its accuracy in Activity). Optional and set
    /// only on AI lines.
    public var aiModel: String?
    /// How to perform the line beyond its tone ("barely audible", "through gritted teeth"),
    /// sent to ElevenLabs only, as an audio tag. Optional: older projects open unchanged.
    public var delivery: String?
    /// Who wrote the delivery hint. The narrator's (.user) is never replaced.
    public var deliverySource: ToneSource?

    public init(id: UUID = UUID(), paragraphID: UUID, range: TextSpan, kind: LineKind = .spoken,
                speakerID: UUID? = nil, confidence: Double = 0, source: AssignmentSource = .none,
                continuesPrevious: Bool = false, tone: Tone? = nil, toneConfidence: Double? = nil,
                toneSource: ToneSource? = nil) {
        self.id = id
        self.paragraphID = paragraphID
        self.range = range
        self.kind = kind
        self.speakerID = speakerID
        self.confidence = confidence
        self.source = source
        self.continuesPrevious = continuesPrevious
        self.tone = tone
        self.toneConfidence = toneConfidence
        self.toneSource = toneSource
    }

    public var isConfirmed: Bool { source == .user }
}

public enum FactKind: String, Codable, CaseIterable, Sendable {
    case age, gender, accent, voice, appearance, personality, history, relationships, other

    public var title: String {
        switch self {
        case .age: "Age"
        case .gender: "Gender"
        case .accent: "Accent & Origin"
        case .voice: "Voice"
        case .appearance: "Appearance"
        case .personality: "Personality"
        case .history: "History"
        case .relationships: "Relationships"
        case .other: "Other"
        }
    }

    /// The facts a narrator needs before the first line come first.
    public static var narratorOrder: [FactKind] { [.age, .gender, .accent, .voice, .personality, .appearance, .history, .relationships, .other] }
}

/// One item in a character's summary, with the paragraph it came from.
public struct Fact: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var kind: FactKind
    public var text: String
    public var sourceParagraphID: UUID?
    /// The words in the manuscript that support the fact.
    public var quote: String
    public var fromAI: Bool
    /// The narrator changed or wrote it; the AI never replaces it.
    public var edited: Bool

    public init(id: UUID = UUID(), kind: FactKind, text: String, sourceParagraphID: UUID? = nil,
                quote: String = "", fromAI: Bool = false, edited: Bool = false) {
        self.id = id
        self.kind = kind
        self.text = text
        self.sourceParagraphID = sourceParagraphID
        self.quote = quote
        self.fromAI = fromAI
        self.edited = edited
    }
}

/// Someone in the book who has lines.
public struct BookCharacter: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var aliases: [String]
    /// "#RRGGBB" from `CharacterPalette`.
    public var colorHex: String
    /// true: the narrator picked the color. false: Automatic, picked by the narrator.
    /// nil (every character before 0.2.5): Automatic while it's a palette color.
    public var colorChosen: Bool?
    public var facts: [Fact]
    public var notes: String
    /// How the narrator plans to voice the character.
    public var voiceNotes: String
    public var narratorID: UUID?
    /// nil follows the automatic rule (main characters start hidden in the index).
    public var showInIndex: Bool?
    /// Pinned to the top of every speaker list (Assign To, the right-click menu).
    /// Optional so projects saved before pins open unchanged.
    public var pinned: Bool?
    /// The voice for each speech engine, keyed by `VoiceEngine.rawValue`, so switching
    /// engines keeps the casting done for each.
    public var voices: [String: CastVoice]?
    /// The "From the book:" block Build Summary last wrote into `voiceNotes`, so a later run
    /// can replace it, but only while the narrator hasn't edited it.
    public var voiceNotesFromBook: String?
    /// The "Voice brief:" block the AI last wrote into `voiceNotes` (same rule: replaced only
    /// while the narrator hasn't edited it).
    public var voiceBriefGenerated: String?
    /// What they look like (`PhysicalProfile`), for the author's character profiles; not
    /// used for narration. nil: none yet.
    public var physical: PhysicalProfile?
    /// The profile Build Summaries last wrote, so a later run replaces it only while the
    /// narrator hasn't edited it.
    public var physicalGenerated: PhysicalProfile?
    /// The narrator's choice of gender (Male, Female or Other). nil: what the book says
    /// (`VoiceCasting.profile`). Casting Style sorts by it; colors and casting follow it too.
    public var gender: CharacterGender?
    /// Marked a main character by the narrator (true) or not main (false); nil: not marked.
    /// In Full Cast, main characters always get a voice of their own.
    public var isMain: Bool?
    /// Who reads this character, chosen by the narrator; nil: from the Casting Style.
    public var role: VoiceRole?
    /// How the narrator's voice changes for this character, set by the narrator; nil:
    /// automatic (`CastingStyleRules.shade`).
    public var shade: Shade?

    public var isPinned: Bool { pinned ?? false }

    /// InnerVoice keeps the color matched to the character (`CharacterPalette.recolorAutomatic`).
    public var colorIsAutomatic: Bool {
        colorChosen == false || (colorChosen == nil && CharacterPalette.family(of: colorHex) != nil)
    }

    public func voice(for engine: VoiceEngine) -> CastVoice? { voices?[engine.rawValue] }

    public mutating func setVoice(_ voice: CastVoice?, for engine: VoiceEngine) {
        var all = voices ?? [:]
        all[engine.rawValue] = voice
        voices = all.isEmpty ? nil : all
    }

    public init(id: UUID = UUID(), name: String, aliases: [String] = [], colorHex: String,
                facts: [Fact] = [], notes: String = "", voiceNotes: String = "",
                narratorID: UUID? = nil, showInIndex: Bool? = nil, pinned: Bool? = nil) {
        self.id = id
        self.name = name
        self.aliases = aliases
        self.colorHex = colorHex
        self.facts = facts
        self.notes = notes
        self.voiceNotes = voiceNotes
        self.narratorID = narratorID
        self.showInIndex = showInIndex
        self.pinned = pinned
    }

    /// True when a search typed in a speaker list finds this character: any of its names
    /// contains the text (ignoring case and accents), or the text starts its initials.
    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        if ([name] + aliases).contains(where: { $0.range(of: q, options: options) != nil }) { return true }
        return q.count <= 3 && initials.range(of: q, options: [.caseInsensitive, .anchored]) != nil
    }

    /// The Cast and Voices search: a name (as `matches`), the character's notes or Voice
    /// Notes, or a voice it's cast with (`voiceNames`: the app's display names, since the
    /// stored IDs mean little to a narrator).
    public func searchMatches(_ query: String, voiceNames: [String] = []) -> Bool {
        if matches(query) { return true }
        let q = query.trimmingCharacters(in: .whitespaces)
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
        let ids = (voices ?? [:]).values.map(\.choice.voiceID)
        return ([notes, voiceNotes] + voiceNames + ids).contains { $0.range(of: q, options: options) != nil }
    }

    /// Every name the character goes by, longest first, for matching in text.
    public var allNames: [String] {
        var names = [name] + aliases
        let parts = name.split(separator: " ").map(String.init).filter { $0.count > 1 && !Names.titles.contains($0) }
        if parts.count > 1 { names += parts }
        return Array(Set(names.filter { !$0.isEmpty })).sorted { $0.count > $1.count }
    }

    public var initials: String {
        let parts = name.split(separator: " ").filter { !Names.titles.contains(String($0)) }
        let letters = parts.prefix(2).compactMap(\.first).map(String.init)
        return letters.isEmpty ? String(name.prefix(2)) : letters.joined().uppercased()
    }

    /// The first name, skipping titles: "Dr. Edda Voss" is Edda. A title on its own
    /// ("Captain") or with only a surname ("Mr. Hale") keeps the whole name.
    public var firstName: String {
        let parts = name.split(separator: " ").map(String.init)
        guard let first = parts.first else { return name }
        if Names.titles.contains(first) { return parts.count > 2 ? parts[1] : name }
        return first
    }
}

/// A person reading the audiobook.
public struct Narrator: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var notes: String
    /// Three Narrators: the part this person reads (Narrator, Men, Women or Other).
    /// nil: characters are cast to them one by one, as before.
    public var role: VoiceRole?
    public init(id: UUID = UUID(), name: String, notes: String = "", role: VoiceRole? = nil) {
        self.id = id
        self.name = name
        self.notes = notes
        self.role = role
    }
}

/// A term and how to say it.
public struct Pronunciation: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var term: String
    public var sayItAs: String
    public var notes: String
    /// Checked with the author or rights holder.
    public var confirmed: Bool
    /// File name inside the project's Audio folder.
    public var audioFile: String?
    public var occurrences: Int
    public var firstParagraphID: UUID?
    /// Found automatically; hidden once the narrator says it needs no entry.
    public var dismissed: Bool
    public var addedByUser: Bool
    /// Where the word comes from ("Swahili", "Zulu place name"), from the AI guess or typed in.
    /// nil: not known.
    public var origin: String?
    /// Only swap the term when its capitals match ("Will" the name, not "will"). Stored as nil
    /// when off, so older files (and Windows) read it unchanged.
    var matchCaseStored: Bool?
    public var matchCase: Bool {
        get { matchCaseStored ?? false }
        set { matchCaseStored = newValue ? true : nil }
    }

    enum CodingKeys: String, CodingKey {
        case id, term, sayItAs, notes, confirmed, audioFile, occurrences, firstParagraphID, dismissed, addedByUser, origin
        case matchCaseStored = "matchCase"
    }

    public init(id: UUID = UUID(), term: String, sayItAs: String = "", notes: String = "", confirmed: Bool = false,
                audioFile: String? = nil, occurrences: Int = 0, firstParagraphID: UUID? = nil,
                dismissed: Bool = false, addedByUser: Bool = false, matchCase: Bool = false) {
        self.matchCaseStored = matchCase ? true : nil
        self.id = id
        self.term = term
        self.sayItAs = sayItAs
        self.notes = notes
        self.confirmed = confirmed
        self.audioFile = audioFile
        self.occurrences = occurrences
        self.firstParagraphID = firstParagraphID
        self.dismissed = dismissed
        self.addedByUser = addedByUser
    }
}

/// A paragraph marked to read again.
public struct Retake: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var paragraphID: UUID
    public var note: String
    public var created: Date
    public var done: Bool
    public init(id: UUID = UUID(), paragraphID: UUID, note: String = "", created: Date = .now, done: Bool = false) {
        self.id = id
        self.paragraphID = paragraphID
        self.note = note
        self.created = created
        self.done = done
    }
}

public enum ColorStyle: String, Codable, CaseIterable, Sendable {
    case highlight, outline, underline
    public var title: String {
        switch self {
        case .highlight: "Highlight"
        case .outline: "Outline"
        case .underline: "Underline"
        }
    }
}

/// What a project is for. Each shows its own pages and commands; switching hides the other
/// type's features without deleting anything.
public enum ProjectPurpose: String, Codable, CaseIterable, Identifiable, Sendable {
    /// A narrator preparing to read the book: who's speaking, cues, a teleprompter, scripts.
    case narration
    /// A writer producing an audiobook with AI voices instead of a human narrator.
    case aiVoices

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .narration: "Narration Tools"
        case .aiVoices: "Produce with AI Voices"
        }
    }

    public var detail: String {
        switch self {
        case .narration: "You’ll narrate the book yourself. See who’s speaking on every line, with character summaries, an index of each part, a teleprompter for the booth and narrator scripts."
        case .aiVoices: "You’ll make the audiobook with AI voices. Give every character a voice and a tone, hear a table read, and export the audio, with no human narrator."
        }
    }

    public var symbol: String {
        switch self {
        case .narration: "mic"
        case .aiVoices: "person.wave.2"
        }
    }
}

public struct ProjectSettings: Codable, Hashable, Sendable {
    public var style: ColorStyle = .highlight
    /// Lines the AI is less sure of than this show as Unsure.
    public var unsureBelow: Double = 0.6
    public var showInitials = true
    /// The point-of-view character in a first-person book ("I said").
    public var povCharacterID: UUID?
    /// Color narration too (for a first-person narrator voice).
    public var colorNarration = false
    /// The speech engine the project's voices use. nil is Apple's voices.
    public var voiceEngine: VoiceEngine?
    /// The voice that reads narration, per engine (like `BookCharacter.voices`).
    public var narratorVoices: [String: CastVoice]?
    /// What the project is for: narration tools or producing with AI voices. nil until asked
    /// (projects made before the question existed are asked once when opened).
    public var purpose: ProjectPurpose?
    /// When the narrator allowed this book's text to be sent to a cloud voice engine
    /// (ElevenLabs). nil: never sent.
    public var cloudVoicesAllowed: Date?
    /// When the narrator allowed this book's text to be sent to Google for Gemini TTS
    /// voices. nil: never sent. Separate from ElevenLabs: each company gets its own yes.
    public var googleVoicesAllowed: Date?
    /// When the narrator allowed this book's text to be sent to Speechify. nil: never sent.
    public var speechifyVoicesAllowed: Date?
    /// When the narrator allowed this book's text to be sent to Claude (Anthropic's cloud
    /// model) for the AI features. nil: never sent.
    public var cloudTextAllowed: Date?
    /// The same for ChatGPT (OpenAI) and for Gemini's text models (Google; apart from
    /// `googleVoicesAllowed`, which covers Gemini TTS only). nil: never sent.
    public var openAITextAllowed: Date?
    public var googleTextAllowed: Date?
    /// Off when the narrator turned off "Use This Mac's Pronunciations" for this book; nil
    /// (older files, and the usual case) is on (`PronunciationLists`).
    public var computerPronunciationsOff: Bool?
    public var usesComputerPronunciations: Bool {
        get { computerPronunciationsOff != true }
        set { computerPronunciationsOff = newValue ? nil : true }
    }
    /// Show Claude's changes in a list to keep or undo after each Tag Speakers run.
    /// nil: on (the default); false: keep them straight away like a local model's.
    public var reviewCloudAI: Bool?
    /// Steps (`GuidedStep` raw values) the narrator marked done or skipped.
    public var stepsDone: [String]?
    /// How voices are shared (docs/CASTING-STYLE.md). nil: not chosen yet; the book plays as
    /// it always has (every character in their own voice) until the narrator picks.
    public var castingStyle: CastingStyle?
    /// Tag Speakers ran while only each line's gender mattered (Narrator + Two Voices): the AI
    /// was told so, and its confidence is in the speaker's gender, not who exactly. Switching to
    /// a style that gives characters their own voices offers to tag again. nil: no.
    public var taggedForGender: Bool?
    /// Narrator + Two Voices reads every man in one voice and every woman in another, so Tag
    /// Speakers only needs each line's gender right (`taggedForGender`).
    public var tagsForGender: Bool { castingStyle == .shared }
    /// Styles where who exactly speaks a line decides its voice.
    public var tagsForCharacters: Bool { castingStyle == nil || castingStyle == .fullCast || castingStyle == .firstPerson }
    /// Narrator + Two Voices: whose voice reads the narration. nil: the narrator's own.
    /// Men or Women makes a two-person book.
    public var narrationRole: VoiceRole?
    /// Full Cast: who reads characters not marked main. nil: the narrator.
    public var minorVoices: MinorVoices?
    /// One Voice: how far characters move from the narrator's voice. nil: Clear.
    public var shadeStrength: ShadeStrength?
    /// The language and region the book is written for, as a locale ID ("en_US", "en_GB",
    /// "fr_FR"). Unfamiliar Words checks spelling in it and tells the AI who the listener is.
    /// nil: US English.
    public var bookLanguage: String?
    public var language: String { bookLanguage ?? "en_US" }
    /// How Unfamiliar Words finds words to look up (`UnfamiliarWords`). nil: AI Guess.
    public var unfamiliarWords: UnfamiliarWordsMode?
    public var unfamiliarMode: UnfamiliarWordsMode { unfamiliarWords ?? .ai }
    /// Narration Tools, Just Me: the narrator's own voice, so characters of the same gender
    /// aren't shaded. nil: not said (men go lower, women higher).
    public var narratorGender: CharacterGender?
    /// The voice for each shared role (men, women, other), per engine:
    /// role → engine → voice, like `narratorVoices`.
    public var roleVoices: [String: [String: CastVoice]]?
    /// First-Person Narrator: how the "I" character sounds. nil: the defaults.
    public var firstPerson: FirstPersonSettings?
    public init() {}

    public func roleVoice(_ role: VoiceRole, for engine: VoiceEngine) -> CastVoice? {
        roleVoices?[role.rawValue]?[engine.rawValue]
    }

    public mutating func setRoleVoice(_ voice: CastVoice?, _ role: VoiceRole, for engine: VoiceEngine) {
        var all = roleVoices ?? [:]
        var one = all[role.rawValue] ?? [:]
        one[engine.rawValue] = voice
        all[role.rawValue] = one.isEmpty ? nil : one
        roleVoices = all.isEmpty ? nil : all
    }

    public var engine: VoiceEngine { voiceEngine ?? .apple }

    /// Whether this book's text may go to the company behind a cloud engine. Each company
    /// has its own yes; engines on the Mac are always allowed.
    public func allowsCloud(_ engine: VoiceEngine) -> Bool {
        switch engine {
        case .elevenlabs: cloudVoicesAllowed != nil
        case .gemini: googleVoicesAllowed != nil
        case .speechify: speechifyVoicesAllowed != nil
        default: true
        }
    }

    /// Whether any cloud voice engine may get this book's text.
    public var allowsAnyCloudVoices: Bool { cloudVoicesAllowed != nil || googleVoicesAllowed != nil || speechifyVoicesAllowed != nil }

    public func narratorVoice(for engine: VoiceEngine) -> CastVoice? { narratorVoices?[engine.rawValue] }

    public mutating func setNarratorVoice(_ voice: CastVoice?, for engine: VoiceEngine) {
        var all = narratorVoices ?? [:]
        all[engine.rawValue] = voice
        narratorVoices = all.isEmpty ? nil : all
    }
}

/// What happened in the last revision import, for the review list.
public struct RevisionRecord: Codable, Hashable, Sendable, Identifiable {
    public struct Removed: Codable, Hashable, Sendable {
        public var text: String
        public var chapterTitle: String
        public init(text: String, chapterTitle: String) {
            self.text = text
            self.chapterTitle = chapterTitle
        }
    }
    public var id: UUID
    public var date: Date
    public var fileName: String
    public var added: [UUID]
    public var changed: [UUID]
    public var removed: [Removed]
    public var unchanged: Int
    /// Paragraphs the narrator has looked at in the review list.
    public var reviewed: Set<UUID>

    public init(id: UUID = UUID(), date: Date = .now, fileName: String, added: [UUID], changed: [UUID],
                removed: [Removed], unchanged: Int, reviewed: Set<UUID> = []) {
        self.id = id
        self.date = date
        self.fileName = fileName
        self.added = added
        self.changed = changed
        self.removed = removed
        self.unchanged = unchanged
        self.reviewed = reviewed
    }
}

/// One book: the manuscript, its lines and cast, and the narrator's notes.
public struct Project: Codable, Hashable, Sendable {
    public var format = 1
    public var title: String
    public var author: String
    public var sourceFileName: String
    public var importedAt: Date
    public var chapters: [Chapter]
    /// Every line, in book order.
    public var lines: [Line]
    public var characters: [BookCharacter]
    public var narrators: [Narrator]
    public var pronunciations: [Pronunciation]
    /// The book's copy of the computer's pronunciations it used when last saved, so it sounds
    /// the same on another computer (`PronunciationLists`). Not edited directly.
    public var computerPronunciations: [ListedPronunciation]?
    /// Paragraphs read in Record.
    public var recorded: Set<UUID>
    public var retakes: [Retake]
    public var settings: ProjectSettings
    public var summariesBuilt: Date?
    public var lastTagged: Date?
    public var revisions: [RevisionRecord]
    /// When Tag Speakers last read the lines' tones, and when voices were last cast.
    public var tonesTagged: Date?
    public var voicesCast: Date?
    /// Paragraphs the narrator corrected with Allow Editing, oldest first (`TextEdits`).
    /// nil: none (older files, and Windows before 1.2.7, read it unchanged).
    public var textEdits: [TextEdit]?
    /// The PDF's text checked against its page images when it was imported (`SourceCheck`).
    public var sourceCheck: SourceCheck?

    public init(title: String, author: String = "", sourceFileName: String = "", importedAt: Date = .now,
                chapters: [Chapter] = [], lines: [Line] = [], characters: [BookCharacter] = [],
                narrators: [Narrator] = [], pronunciations: [Pronunciation] = [], recorded: Set<UUID> = [],
                retakes: [Retake] = [], settings: ProjectSettings = ProjectSettings(),
                summariesBuilt: Date? = nil, lastTagged: Date? = nil, revisions: [RevisionRecord] = []) {
        self.title = title
        self.author = author
        self.sourceFileName = sourceFileName
        self.importedAt = importedAt
        self.chapters = chapters
        self.lines = lines
        self.characters = characters
        self.narrators = narrators
        self.pronunciations = pronunciations
        self.recorded = recorded
        self.retakes = retakes
        self.settings = settings
        self.summariesBuilt = summariesBuilt
        self.lastTagged = lastTagged
        self.revisions = revisions
    }

    public static let empty = Project(title: "Untitled")

    public var isEmpty: Bool { chapters.isEmpty }

    public func character(_ id: UUID?) -> BookCharacter? {
        guard let id else { return nil }
        return characters.first { $0.id == id }
    }

    public func characterIndex(_ id: UUID) -> Int? { characters.firstIndex { $0.id == id } }

    public var wordCount: Int { chapters.reduce(0) { $0 + $1.wordCount } }

    /// A line needs the narrator when nobody is assigned or the AI was unsure.
    public func needsYou(_ line: Line) -> Bool {
        line.speakerID == nil || (line.source != .user && line.confidence < settings.unsureBelow)
    }

    public var linesNeedingYou: Int { lines.reduce(0) { $0 + (needsYou($1) ? 1 : 0) } }

    /// A line's tone needs the narrator when the rules or the AI guessed it unsure.
    public func toneNeedsYou(_ line: Line) -> Bool {
        guard line.tone != nil, line.toneSource != .user else { return false }
        return (line.toneConfidence ?? 0) < settings.unsureBelow
    }

    /// A character's voice needs the narrator when casting was unsure of it, or found none.
    public func voiceNeedsYou(_ character: BookCharacter, engine: VoiceEngine? = nil) -> Bool {
        guard voicesCast != nil else { return false }
        // One Voice and Narrator + Two Voices read most characters in the narrator's or a
        // shared voice: only their gender matters (Gender to Review), not a voice of their own.
        if settings.castingStyle != nil,
           CastingStyleRules.role(for: character, settings: settings, gender: nil,
                                  anyMainMarked: CastingStyleRules.anyMainMarked(self)) != .own {
            return false
        }
        guard let v = character.voice(for: engine ?? settings.engine) else { return true }
        return v.source != .user && v.confidence < settings.unsureBelow
    }

    /// The voices the Casting Style shares that aren't chosen yet on this engine: the narrator's,
    /// and the men's, women's and other voice where the style reads characters by gender.
    public func sharedVoicesMissing(engine: VoiceEngine) -> Int {
        guard voicesCast != nil, settings.castingStyle != nil else { return 0 }
        var missing = settings.narratorVoice(for: engine) == nil ? 1 : 0
        missing += CastingStyleRules.sharedRolesNeeded(settings).filter { settings.roleVoice($0, for: engine) == nil }.count
        return missing
    }

    /// Lines without any assignment yet (what Tag Speakers still has to do).
    public var untaggedCount: Int { lines.reduce(0) { $0 + ($1.source == .none ? 1 : 0) } }
}

/// Counting words the same way everywhere.
public enum Words {
    public static func count(_ text: String) -> Int {
        var n = 0
        var inWord = false
        for scalar in text.unicodeScalars {
            let letter = CharacterSet.alphanumerics.contains(scalar) || scalar == "’" || scalar == "'"
            if letter, !inWord { n += 1 }
            inWord = letter
        }
        return n
    }
}

/// Name helpers shared by rules, prompts and initials.
public enum Names {
    public static let titles: Set<String> = [
        "Mr.", "Mrs.", "Ms.", "Miss", "Mister", "Dr.", "Mr", "Mrs", "Ms", "Dr", "Lady", "Lord", "Sir", "Dame", "Captain", "Capt.",
        "Aunt", "Uncle", "Professor", "Prof.", "Father", "Mother", "Sister", "Brother", "King", "Queen", "Prince",
        "Princess", "Detective", "Inspector", "Sergeant", "Officer", "Agent", "Madam", "Madame", "Señor", "Señora",
        "General", "Colonel", "Major", "Lieutenant", "Admiral", "Doctor", "Granny", "Grandpa", "Grandma", "Saint",
    ]

    /// Capitalized words that start sentences or name things but are never speakers.
    public static let notNames: Set<String> = [
        "I", "He", "She", "They", "We", "You", "It", "The", "A", "An", "Then", "But", "And", "Or", "So", "Yes", "No",
        "Oh", "Well", "This", "That", "There", "Here", "What", "Who", "Why", "When", "Where", "How", "His", "Her",
        "Their", "Our", "My", "Your", "Its", "Someone", "Somebody", "Everyone", "Nobody", "Everybody", "Anyone",
        "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday", "God", "Chapter", "Part",
        "Now", "Still", "Just", "After", "Before", "As", "If", "Once", "Even", "Another", "One", "Each", "Both",
        "Something", "Nothing", "All", "Some", "Most", "Not", "Again", "Finally", "Instead", "Later", "Soon",
    ]
}

extension Project {
    /// A book saved with Mix Engines moving to one engine (2026-11-15): the voices it had
    /// picked on that engine under Mix Engines fill that engine's empty slots (characters,
    /// the narrator, shared roles). Nothing is removed; voices from other engines stay
    /// under Mix Engines in the file, unused.
    public mutating func adoptMixedVoices(for engine: VoiceEngine) {
        guard engine != .mixed else { return }
        for i in characters.indices {
            if characters[i].voice(for: engine) == nil, let v = characters[i].voice(for: .mixed), v.choice.engine == engine {
                characters[i].setVoice(v, for: engine)
            }
        }
        if settings.narratorVoice(for: engine) == nil, let v = settings.narratorVoice(for: .mixed), v.choice.engine == engine {
            settings.setNarratorVoice(v, for: engine)
        }
        for r in VoiceRole.sharedRoles where settings.roleVoice(r, for: engine) == nil {
            if let v = settings.roleVoice(r, for: .mixed), v.choice.engine == engine { settings.setRoleVoice(v, r, for: engine) }
        }
    }
}
