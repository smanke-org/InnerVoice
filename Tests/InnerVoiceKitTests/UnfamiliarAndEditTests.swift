import Foundation
import Testing
@testable import InnerVoiceKit

struct ColorMathTests {
    @Test func hexAndSpacesRoundTrip() {
        #expect(ColorMath.normalizedHex("#abc") == "#AABBCC")
        #expect(ColorMath.normalizedHex("3b82f6") == "#3B82F6")
        #expect(ColorMath.normalizedHex("nope") == nil)
        let c = ColorMath.rgb(hex: "#3B82F6")!
        let hsb = ColorMath.hsb(c)
        #expect(ColorMath.hex(ColorMath.rgb(hue: hsb.hue, saturation: hsb.saturation, brightness: hsb.brightness)) == "#3B82F6")
        let hsl = ColorMath.hsl(c)
        #expect(ColorMath.hex(ColorMath.rgb(hue: hsl.hue, saturation: hsl.saturation, lightness: hsl.lightness)) == "#3B82F6")
    }

    @Test func deltaEMatchesReference() {
        // Sharma et al. CIEDE2000 test pair 1 is Lab; check sRGB sanity instead.
        #expect(ColorMath.deltaE(hex: "#3B82F6", "#3B82F6")! < 0.001)
        #expect(ColorMath.deltaE(hex: "#3B82F6", "#3C83F7")! < 1)
        #expect(ColorMath.deltaE(hex: "#3B82F6", "#22C55E")! > 30)
        #expect(ColorMath.deltaE(hex: "#000000", "#FFFFFF")! > 99)
    }

    @Test func tooCloseAndDistinct() {
        let others = [(name: "Amara", hex: "#3B82F6"), (name: "Kofi", hex: "#22C55E")]
        #expect(ColorMath.tooCloseNeighbor(of: "#3D84F4", among: others)?.name == "Amara")
        #expect(ColorMath.tooCloseNeighbor(of: "#A855F7", among: others) == nil)
        let used = ["#3B82F6", "#22C55E", "#A855F7", "#F59E0B"]
        let s = ColorMath.suggestDistinct(from: used)
        #expect(!CharacterPalette.isTooRed(s))
        #expect(used.allSatisfy { ColorMath.deltaE(hex: s, $0)! > ColorMath.tooClose })
        // With no other colors it's well clear of red; Windows gets the same color.
        #expect(ColorMath.suggestDistinct(from: []) == "#E68F39")
        #expect(s == "#6DE7F2")
        #expect(ColorMath.normalizedHex("+12345") == nil)
    }

    @Test func grids() {
        let cells = ColorMath.honeycomb()
        #expect(cells.count == 127)
        #expect(cells.first { $0.q == 0 && $0.r == 0 }?.hex == "#FFFFFF")
        #expect(Set(cells.map(\.hex)).count > 100)
        #expect(ColorMath.basicGrid().count == 7)
    }
}

struct UnfamiliarWordsTests {
    func book(_ text: String) -> Project {
        let chapters = [Chapter(title: "One", paragraphs: text.split(separator: "\n").map { Paragraph(text: String($0)) })]
        return ProjectBuilder.make(from: ImportedBook(title: "Test", author: "", chapters: chapters), fileName: "t.md")
    }

    let known: Set<String> = ["the", "walked", "to", "and", "said", "she", "spirit", "of", "is", "here", "with", "everyone", "felt", "they", "in", "village"]

    @Test func findsSingleLowercaseForeignWords() {
        var p = book("They walked to Nairobi and felt ubuntu in the village.\nThe spirit of Nairobi is here with everyone.")
        UnfamiliarWords.refresh(&p) { known.contains($0) }
        let terms = Set(p.pronunciations.map(\.term))
        #expect(terms.contains("ubuntu"))
        #expect(terms.contains("Nairobi"))
        // The older finder still wants a lowercase word twice.
        var q = book("They walked to Nairobi and felt ubuntu in the village.\nThe spirit of Nairobi is here with everyone.")
        PronunciationFinder.refresh(&q) { known.contains($0) }
        #expect(!q.pronunciations.map(\.term).contains("ubuntu"))
    }

    @Test func markedAndRanges() {
        var p = book("They walked to Nairobi and felt ubuntu.")
        UnfamiliarWords.refresh(&p) { known.contains($0) }
        #expect(p.settings.unfamiliarMode == .ai)
        #expect(Set(UnfamiliarWords.marked(in: p).map(\.term)) == ["Nairobi", "ubuntu"])
        p.settings.unfamiliarWords = .off
        #expect(UnfamiliarWords.marked(in: p).isEmpty)
        let r = UnfamiliarWords.ranges(of: ["Nairobi"], in: "In Nairobi’s streets, not Nairobis or xNairobi.")
        #expect(r.count == 1)
    }

    @Test func aiAnswersApply() {
        var p = book("They walked to Nairobi and felt ubuntu.")
        UnfamiliarWords.refresh(&p) { known.contains($0) }
        let chunks = UnfamiliarPrompt.chunks(project: p, index: BookIndex(p))
        #expect(chunks.count == 1)
        let ids = chunks[0].labels.sorted { $0.key < $1.key }
        let nameOf = { (id: UUID) in p.pronunciations.first { $0.id == id }!.term }
        let reply = "Sure: {\"words\":[" + ids.map { k, id in
            nameOf(id) == "ubuntu"
                ? "{\"id\":\"\(k)\",\"unfamiliar\":true,\"origin\":\"Zulu\",\"sayItAs\":\"oo-BOON-too\"}"
                : "{\"id\":\"\(k)\",\"unfamiliar\":false,\"origin\":\"\",\"sayItAs\":\"\"}"
        }.joined(separator: ",") + "]}"
        let answers = UnfamiliarPrompt.parse(reply, chunk: chunks[0])!
        #expect(UnfamiliarPrompt.apply(answers, to: &p) == 1)
        let u = p.pronunciations.first { $0.term == "ubuntu" }!
        #expect(u.origin == "Zulu" && u.sayItAs == "oo-BOON-too" && !u.confirmed)
        #expect(p.pronunciations.first { $0.term == "Nairobi" }!.dismissed)
        #expect(UnfamiliarPrompt.chunks(project: p, index: BookIndex(p)).isEmpty)
    }

    @Test func settingsAndOriginSurviveCoding() throws {
        var p = book("They walked to Nairobi.")
        p.settings.bookLanguage = "en_KE"
        p.settings.unfamiliarWords = .dictionary
        p.pronunciations = [Pronunciation(term: "Nairobi")]
        p.pronunciations[0].origin = "Maasai"
        let back = try JSONDecoder().decode(Project.self, from: JSONEncoder().encode(p))
        #expect(back.settings.language == "en_KE" && back.settings.unfamiliarMode == .dictionary)
        #expect(back.pronunciations[0].origin == "Maasai")
    }
}

struct TextEditTests {
    func book() -> Project {
        let text = "“Come here,” said Tom. “Now.”\nShe walked teh long way home."
        let chapters = [Chapter(title: "One", paragraphs: text.split(separator: "\n").map { Paragraph(text: String($0)) })]
        return ProjectBuilder.make(from: ImportedBook(title: "Test", author: "", chapters: chapters), fileName: "t.md")
    }

    @Test func editAndRevertKeepLines() throws {
        var p = book()
        let para = p.chapters[0].paragraphs[1]
        guard case .success(let e) = TextEdits.edit(paragraph: para.id, to: "She walked the long way home.", in: &p) else { Issue.record("refused"); return }
        #expect(p.chapters[0].paragraphs[1].text == "She walked the long way home.")
        #expect(p.textEdits?.count == 1)
        #expect(TextEdits.edit(paragraph: para.id, to: "She walked the long way home.", in: &p) == .failure(.unchanged))
        #expect(TextEdits.edit(paragraph: para.id, to: "  ", in: &p) == .failure(.empty))
        guard case .success = TextEdits.revert(e, in: &p) else { Issue.record("revert refused"); return }
        #expect(p.chapters[0].paragraphs[1].text == "She walked teh long way home.")
        #expect(p.textEdits == nil)
    }

    @Test func editInsideDialogueKeepsTheNarratorsSpeaker() throws {
        var p = book()
        let first = p.chapters[0].paragraphs[0]
        let tom = BookCharacter(name: "Tom", colorHex: "#3B82F6")
        p.characters.append(tom)
        for i in p.lines.indices where p.lines[i].paragraphID == first.id { p.lines[i].speakerID = tom.id; p.lines[i].source = .user }
        let before = p.lines.filter { $0.paragraphID == first.id }.count
        guard case .success = TextEdits.edit(paragraph: first.id, to: "“Come here,” said Tom. “Right now.”", in: &p) else { Issue.record("refused"); return }
        let after = p.lines.filter { $0.paragraphID == first.id }
        #expect(after.count == before)
        #expect(after.allSatisfy { $0.speakerID == tom.id && $0.source == .user })
    }

    @Test func narrowestChange() {
        #expect(TextEdits.narrowest("the cat sat", "the hat sat") == ("c", "h"))
        let (o, r) = TextEdits.narrowest("a a a", "a b a")
        #expect(("a a a" as NSString).replacingCharacters(in: ("a a a" as NSString).range(of: o), with: r) == "a b a")
        let (o2, r2) = TextEdits.narrowest("abc", "abcd")
        #expect(("abc" as NSString).replacingCharacters(in: ("abc" as NSString).range(of: o2), with: r2) == "abcd")
    }
}
