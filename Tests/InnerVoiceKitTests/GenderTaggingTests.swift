import Testing
@testable import InnerVoiceKit

@Test func narratorPlusTwoVoicesAsksMainlyForGender() {
    var p = ProjectBuilder.make(from: genderBook(["“Hi,” said Tom.", "“Who's there?”", "“Me.”"]), fileName: "t")
    if let i = p.characters.firstIndex(where: { $0.name == "Tom" }) { p.characters[i].gender = .male }
    let full = AttributionPrompt.chunks(project: p, index: BookIndex(p), chapterIndex: 0)[0].messages.last!.content
    #expect(!full.contains("one voice for every man"))
    #expect(!full.contains("Tom (a man)"))

    p.settings.castingStyle = .shared
    #expect(p.settings.tagsForGender && !p.settings.tagsForCharacters)
    let gender = AttributionPrompt.chunks(project: p, index: BookIndex(p), chapterIndex: 0)[0].messages.last!.content
    #expect(gender.contains("one voice for every man and one for every woman"))
    #expect(gender.contains("Tom (a man)"))
}

@Test func stylesThatGiveCharactersTheirOwnVoicesTagForCharacters() {
    var s = ProjectSettings()
    #expect(s.tagsForCharacters)
    for style in [CastingStyle.fullCast, .firstPerson] { s.castingStyle = style; #expect(s.tagsForCharacters && !s.tagsForGender) }
    s.castingStyle = .oneVoice
    #expect(!s.tagsForCharacters && !s.tagsForGender)
}

private func genderBook(_ paragraphs: [String]) -> ImportedBook {
    ImportedBook(title: "Test", chapters: [Chapter(title: "Chapter 1", paragraphs: paragraphs.map { Paragraph(text: $0, style: .body, italic: []) })])
}
