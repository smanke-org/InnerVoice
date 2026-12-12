import AppKit
import Foundation
import PDFKit
import Testing
@testable import InnerVoiceKit

/// Checking a PDF's text against its page images (`PDFSourceCheck`): fonts whose character
/// table gives the wrong letters ("xhe" for "The"), repaired from text recognition.
@Suite(.serialized) struct PDFSourceCheckTests {
    static let dictionary: Set<String> = [
        "the", "cat", "sat", "on", "mat", "and", "looked", "back", "at", "dog", "what", "he", "did", "see", "was",
        "so", "ran", "with", "it", "all", "a", "long", "way", "home", "she", "said", "to", "him", "quietly", "then",
        "they", "walked", "together", "into", "night", "dark", "continent", "matt", "james", "ian", "smiled",
    ]
    static let check: PDFSourceCheck.WordCheck = { words in words.map { dictionary.contains($0) } }

    @Test func damagedWordShapes() {
        #expect(PDFSourceCheck.words("He loo-ed bac- at the -new dog.") == ["He", "loo-ed", "bac-", "at", "the", "-new", "dog"])
        #expect(PDFSourceCheck.words("a long line that ends in hyphen-") .last == "hyphen")
        #expect(PDFSourceCheck.looksDamaged("loo-ed") && PDFSourceCheck.looksDamaged("ta-e") && PDFSourceCheck.looksDamaged("bac-"))
        #expect(PDFSourceCheck.looksDamaged("korD") && PDFSourceCheck.looksDamaged("furTcovered"))
        #expect(!PDFSourceCheck.looksDamaged("McBride") && !PDFSourceCheck.looksDamaged("MacDonald"))
        #expect(!PDFSourceCheck.looksDamaged("go-to") && !PDFSourceCheck.looksDamaged("heart-stopping"))
    }

    @Test func mergeKeepsTheBooksOwnPunctuationAndItalics() {
        // "khat" and "loo-ed" are damaged; the rest keeps its curly quotes, dash and italics.
        let old = "“khat?” he loo-ed back—at the dog."
        let italicDog = (old as NSString).range(of: "dog.")
        let m = PDFSourceCheck.merge(old, italic: [TextSpan(location: italicDog.location, length: italicDog.length)],
                                     with: "\"What?\" he looked back-at the dog.")
        #expect(m.text == "“What?” he looked back—at the dog.")
        let r = (m.text as NSString).range(of: "dog.")
        #expect(m.italic == [TextSpan(location: r.location, length: r.length)])
    }

    @Test func mergeTrustsTheLettersThePDFGetsRight() {
        let trusted = Set("adehilnorst")
        // Vision reads this font's "h" as "b"; the PDF's "h" is right.
        #expect(PDFSourceCheck.merge("why Ian hated the water", italic: [], with: "why Ian bated the water", trusted: trusted).text
                == "why Ian hated the water")
        // Same letters, but marks and capitals the font maps wrong.
        #expect(PDFSourceCheck.merge("!What is it?… Cody asked.", italic: [], with: "\"What is it?\" Cody asked.", trusted: trusted).text
                == "“What is it?” Cody asked.")
        #expect(PDFSourceCheck.merge("Correct, thouGh I", italic: [], with: "Correct, though I", trusted: trusted).text
                == "Correct, though I")
    }

    @Test func tidyFixesRecognitionSlips() {
        let vocab = ["Ian": 9, "lan": 1]
        #expect(PDFSourceCheck.tidy("lan", curly: true, vocabulary: vocab) == "Ian")
        #expect(PDFSourceCheck.tidy("\"Hello,\"", curly: true, vocabulary: [:]) == "“Hello,”")
        #expect(PDFSourceCheck.tidy("don't", curly: true, vocabulary: [:]) == "don’t")
        #expect(PDFSourceCheck.tidy("-", curly: true, vocabulary: [:]) == "—")
        #expect(PDFSourceCheck.tidy("-Luke", curly: true, vocabulary: [:]) == "—Luke")
        #expect(PDFSourceCheck.tidy("Why-ẠỊồ", curly: true, vocabulary: [:]) == "Why-")
        #expect(PDFSourceCheck.tidy("\"Hi\"", curly: false, vocabulary: [:]) == "\"Hi\"")
    }

    /// Pages of damaged lines and a fake recognizer that reads them right.
    @Test func repairsDamagedPagesFromTheImage() throws {
        PDFSourceCheck.stripsEnabled = false
        defer { PDFSourceCheck.stripsEnabled = true }
        let doc = PDFDocument()
        for i in 0..<4 { doc.insert(PDFPage(), at: i) }
        let good = ["The cat sat on the mat and looked back at the dog.", "What he did see was the dog.", "So he ran with it all the long way home."]
        let bad = ["xhe cat sat on the mat and loo-ed bac- at the dog.", "khat he did see was the dog.", "Wo he ran kith it all the long way home."]
        var lines: [PDFReader.PDFLine] = []
        for page in 0..<4 {
            for (k, t) in bad.enumerated() {
                lines.append(.init(text: t, rect: CGRect(x: 72, y: 600 - CGFloat(k) * 20, width: 400, height: 14), page: page,
                                   fontSize: 12, italic: [], bold: false))
            }
        }
        // The last page reads fine and must be left alone.
        for k in 0..<3 { lines[9 + k].text = good[k] }
        let recognize: (PDFPage) -> [PDFSourceCheck.OCRLine] = { _ in
            good.enumerated().map { k, t in .init(text: t, rect: CGRect(x: 71, y: 601 - CGFloat(k) * 20, width: 401, height: 12)) }
        }
        final class Steps: @unchecked Sendable { var all: [ImportProgress.Step] = []; let lock = NSLock() }
        let steps = Steps()
        let result = ImportProgress.$report.withValue({ s in steps.lock.lock(); steps.all.append(s); steps.lock.unlock() }) {
            PDFSourceCheck.repair(&lines, document: doc, check: Self.check, recognize: recognize)
        }
        // The page-image reading says how far it got, so a long book doesn't look stuck.
        #expect(steps.all.contains { $0.message.contains("page 4 of 4") && $0.fraction == 1 })
        #expect(steps.all.compactMap(\.fraction).count == 5)
        #expect(result.repairedPages == [1, 2, 3])
        #expect(result.unclearPages.isEmpty)
        #expect(lines.map(\.text) == Array(repeating: good, count: 4).flatMap { $0 })
        #expect(lines.prefix(9).allSatisfy(\.repaired) && !lines.suffix(3).contains(where: \.repaired))
    }

    @Test func cleanPagesAreNotRead() throws {
        let doc = PDFDocument()
        doc.insert(PDFPage(), at: 0)
        var lines: [PDFReader.PDFLine] = [.init(text: "The cat sat on the mat.", rect: CGRect(x: 72, y: 600, width: 300, height: 14),
                                                page: 0, fontSize: 12, italic: [], bold: false)]
        var called = false
        let result = PDFSourceCheck.repair(&lines, document: doc, check: Self.check) { _ in called = true; return [] }
        #expect(!called && result.repairedPages.isEmpty)
    }

    /// A running header damaged differently on different pages is still dropped by position.
    @Test func dropsHeadersByPosition() {
        var lines: [PDFReader.PDFLine] = []
        let garbles = ["JAxx EAJ2W", "A-RR J-AGM", "MATT JAMES", "qRR Wx"]
        for page in 0..<16 {
            if page % 2 == 1 {
                lines.append(.init(text: "\(page + 1) " + garbles[page / 2 % 4], rect: CGRect(x: 63, y: 610, width: 100, height: 16),
                                   page: page, fontSize: 9, italic: [], bold: false))
            }
            for k in 0..<10 {
                let words = ["alpha", "bravo", "charlie", "delta", "echo", "foxtrot", "golf", "hotel", "india", "juliet", "kilo", "lima", "mike", "november", "oscar", "papa"]
                lines.append(.init(text: "Body text \(words[(page + k) % 16]) \(words[(page * 3 + k) % 16]) runs the full width of the page", rect: CGRect(x: 72, y: 580 - CGFloat(k) * 19.5, width: 290, height: 16),
                                   page: page, fontSize: 12, italic: [], bold: false))
            }
        }
        let kept = PDFReader.dropRunningLines(lines, pageCount: 16, pageHeights: Array(repeating: 666, count: 16))
        #expect(!kept.contains { $0.fontSize == 9 })
        #expect(kept.count == 160)
    }

    @Test func aCleanRealPDFComesThroughUnchanged() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "clean.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
        let font = NSFont(name: "Times-Roman", size: 12)!
        for n in 1...3 {
            ctx.beginPDFPage(nil)
            let text = "    “It was a long way home,” she said quietly on page \(["one", "two", "three"][n - 1]). Then they walked together into the night, and nobody said another word for a mile."
            let framesetter = CTFramesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
            CTFrameDraw(CTFramesetterCreateFrame(framesetter, CFRange(location: 0, length: 0), CGPath(rect: CGRect(x: 72, y: 600, width: 468, height: 100), transform: nil), nil), ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        var check: SourceCheck?
        let blocks = try PDFReader.read(url, check: &check)
        #expect(check?.repairedPages == [] && check?.unclearPages == [])
        #expect(blocks.allSatisfy { $0.repairedPage == nil })
        #expect(blocks.contains { $0.text.contains("“It was a long way home,”") }, "\(blocks.map(\.text))")
    }
}

struct SourceCompareTests {
    @Test func proposesWordFixesAndHeaderRemovalKeepingSpeakers() throws {
        let old = ["“khat?” said Tom.", "xhe cat sat on the mat and loo-ed bac- at the dog, which", "DAR3 C…qx”q2qxO", "was asleep on the porch.", "Nothing else happened."]
        let chapters = [Chapter(title: "One", paragraphs: old.map { Paragraph(text: $0) })]
        var p = ProjectBuilder.make(from: ImportedBook(title: "T", chapters: chapters), fileName: "t.pdf")
        let tom = BookCharacter(name: "Tom", colorHex: "#3B82F6")
        p.characters.append(tom)
        for i in p.lines.indices where p.lines[i].paragraphID == p.chapters[0].paragraphs[0].id { p.lines[i].speakerID = tom.id; p.lines[i].source = .user }
        var fresh = ["“What?” said Tom.", "The cat sat on the mat and looked back at the dog, which was asleep on the porch.", "Nothing else happened."].map { Paragraph(text: $0) }
        fresh[0].repairedFromPage = 7
        let dict: Set<String> = ["what", "said", "tom", "the", "cat", "sat", "on", "mat", "and", "looked", "back", "at", "dog", "which", "was", "asleep", "porch", "nothing", "else", "happened"]
        let fixes = SourceCompare.fixes(for: p, fresh: fresh, isHeaderRemnant: SourceCompare.headerRemnant { $0.map { dict.contains($0) } })
        #expect(fixes.count == 3, "\(fixes)")
        #expect(fixes.filter { $0.fix.issue == .header }.count == 1)
        #expect(SourceCompare.apply(fixes, to: &p).count == 3)
        #expect(p.chapters[0].paragraphs[0].repairedFromPage == 7)
        #expect(p.chapters[0].paragraphs.map(\.text) == ["“What?” said Tom.", "The cat sat on the mat and looked back at the dog, which", "was asleep on the porch.", "Nothing else happened."])
        #expect(p.lines.first { $0.paragraphID == p.chapters[0].paragraphs[0].id }?.speakerID == tom.id)
    }
}
