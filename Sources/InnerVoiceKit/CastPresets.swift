import Foundation

/// A saved cast: the voiced characters of a book (names, aliases, voices, Voice Notes), its
/// narrator voice, its shared role voices and its engine, kept apart from any project so the
/// next book in a series, or the next draft of this one, can use them without the old file.
/// Applying one goes through `SeriesVoices`, the same matching as Use Voices from Another Project.
public struct CastPreset: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    /// The book it was last saved from.
    public var bookTitle: String
    public var saved: Date
    /// Only characters, settings voices and the title; no manuscript.
    public var cast: Project
    /// Lines each character spoke in that book, so main characters match first.
    public var lines: [UUID: Int]

    public init(id: UUID = UUID(), name: String, from project: Project, index: BookIndex, saved: Date = .now) {
        self.id = id
        self.name = name
        self.bookTitle = project.title
        self.saved = saved
        var p = Project(title: project.title, author: project.author, importedAt: project.importedAt)
        p.characters = SeriesVoices.voiced(project, index: index).map { c in
            var k = BookCharacter(name: c.name, aliases: c.aliases, colorHex: c.colorHex, voiceNotes: c.voiceNotes)
            k.id = c.id
            k.voices = c.voices
            k.gender = c.gender
            k.isMain = c.isMain
            return k
        }
        p.settings.voiceEngine = project.settings.voiceEngine
        p.settings.narratorVoices = project.settings.narratorVoices
        p.settings.roleVoices = project.settings.roleVoices
        self.cast = p
        self.lines = Dictionary(uniqueKeysWithValues: p.characters.map { ($0.id, index.stats[$0.id]?.lines ?? 0) })
    }

    /// Something worth saving: at least one voiced character, a narrator voice or a role voice.
    public static func canSave(_ p: Project) -> Bool {
        p.characters.contains { !($0.voices ?? [:]).isEmpty }
            || !(p.settings.narratorVoices ?? [:]).isEmpty || !(p.settings.roleVoices ?? [:]).isEmpty
    }

    /// "4 characters · narrator · 2 role voices".
    public var summary: String {
        let n = cast.characters.count
        var parts = ["\(n) character" + (n == 1 ? "" : "s")]
        if !(cast.settings.narratorVoices ?? [:]).isEmpty { parts.append("narrator") }
        let r = (cast.settings.roleVoices ?? [:]).count
        if r > 0 { parts.append("\(r) role voice" + (r == 1 ? "" : "s")) }
        return parts.joined(separator: " · ")
    }
}

/// The saved casts in one folder (one JSON file each), newest first.
public struct CastPresetStore: Sendable {
    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    private func file(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).json") }

    public func all() -> [CastPreset] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? dec.decode(CastPreset.self, from: Data(contentsOf: $0)) }
            .sorted { $0.saved > $1.saved }
    }

    public func save(_ preset: CastPreset) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(preset).write(to: file(preset.id), options: .atomic)
    }

    public func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: file(id))
    }
}
