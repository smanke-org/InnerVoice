import AppKit
import Foundation
import PDFKit
import Vision

/// What checking a PDF's text against its page images found (`PDFSourceCheck`).
public struct SourceCheck: Codable, Hashable, Sendable {
    /// Pages whose text looked damaged and were read from the page image (1-based).
    public var repairedPages: [Int]
    /// Pages whose text still looks damaged after reading the image (1-based). Often only a
    /// page with many names or foreign words.
    public var unclearPages: [Int]
    public var pageCount: Int
    /// The narrator closed the Manuscript's notice about it.
    public var dismissed: Bool?

    public init(repairedPages: [Int] = [], unclearPages: [Int] = [], pageCount: Int = 0) {
        self.repairedPages = repairedPages
        self.unclearPages = unclearPages
        self.pageCount = pageCount
    }

    public var needsNotice: Bool { dismissed != true && !(repairedPages.isEmpty && unclearPages.isEmpty) }
}

/// Some PDFs carry the wrong letters for what's printed: a font's character table maps
/// glyphs to other letters ("The" reads as "xhe", "What" as "khat"), so every text reader
/// gets the same garble although the pages look right. This finds pages whose text the
/// dictionary mostly doesn't know, reads those pages' images with on-device text
/// recognition (Vision; nothing leaves the Mac) and swaps in the recognized text, line by
/// line, only where it has fewer unknown words. Lines that read fine keep their own text
/// (curly quotes, italics).
public enum PDFSourceCheck {
    /// A page is suspect when more than this share of its words are unknown (and at least
    /// `minUnknown` of them). Clean novels sit around 2–6% (names, invented words).
    static let suspectRate = 0.05
    static let minUnknown = 3

    /// Whether a word (letters only) is in the dictionary. The app's default is the system
    /// spell checker (English); tests pass their own.
    public typealias WordCheck = @Sendable ([String]) -> [Bool]

    /// The system spell checker, used on the main thread.
    public static let systemDictionary: WordCheck = { words in
        func check() -> [Bool] {
            let checker = NSSpellChecker.shared
            return words.map { w in
                checker.checkSpelling(of: w, startingAt: 0, language: "en", wrap: false, inSpellDocumentWithTag: 0, wordCount: nil).location == NSNotFound
            }
        }
        return Thread.isMainThread ? check() : DispatchQueue.main.sync(execute: check)
    }

    /// Words worth checking: letters with apostrophes and hyphens inside ("loo-ed" is one
    /// word, so a garbled "looked" isn't read as "loo" and "ed"), plus a hyphen stuck to
    /// either end mid-line ("bac-" for "back"); two or more letters, "’s" dropped. A hyphen
    /// at the very end of the text is line-end hyphenation and is left off.
    static func words(_ text: String) -> [String] {
        var out: [String] = []
        let re = try! NSRegularExpression(pattern: "-?[\\p{L}](?:[\\p{L}’'\\-]*[\\p{L}])?-?")
        let ns = text as NSString
        // Where the text's last non-space character is: a hyphen there is line-end hyphenation.
        var end = ns.length
        while end > 0, let u = UnicodeScalar(ns.character(at: end - 1)), CharacterSet.whitespacesAndNewlines.contains(u) { end -= 1 }
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            var w = ns.substring(with: m.range)
            if NSMaxRange(m.range) == end, w.hasSuffix("-") { w.removeLast() }
            if w.hasSuffix("’s") || w.hasSuffix("'s") { w = String(w.dropLast(2)) }
            w = w.trimmingCharacters(in: CharacterSet(charactersIn: "’'"))
            if w.filter(\.isLetter).count >= 2 { out.append(w) }
        }
        return out
    }

    /// Shapes the dictionary can't judge that damaged text leaves behind: a hyphen stuck to a
    /// word ("-new", "bac-"), a lone ending after a hyphen ("loo-ed", "ta-e"), and a capital
    /// after three lowercase letters ("korD", "furTcovered"; "McBride" and "MacDonald" pass).
    static func looksDamaged(_ w: String) -> Bool {
        if w.hasPrefix("-") || w.hasSuffix("-") { return true }
        let parts = w.split(separator: "-", omittingEmptySubsequences: false)
        if parts.count > 1, parts.dropFirst().contains(where: { ["e", "ed", "es", "s", "ing", "er", "y", "ly", "en"].contains($0.lowercased()) }) { return true }
        var lowerRun = 0
        for c in w {
            if c.isLowercase { lowerRun += 1 }
            else if c.isUppercase { if lowerRun >= 3 { return true }; lowerRun = 0 }
            else { lowerRun = 0 }
        }
        return false
    }

    /// For each text, how many of its words are unknown and how many words it has. A word
    /// counts as known in any capitalization ("Hello", "hello"), unless it looks damaged.
    static func unknownCounts(_ texts: [String], check: WordCheck) -> [(unknown: Int, words: Int)] {
        let all = texts.map(words)
        let unique = Array(Set(all.flatMap { $0 }))
        var known: [String: Bool] = [:]
        let checkable = unique.filter { !looksDamaged($0) }
        for w in unique where looksDamaged(w) { known[w] = false }
        if !checkable.isEmpty {
            let lower = checkable.map { $0.lowercased() }
            let a = check(checkable), b = check(lower)
            for (i, w) in checkable.enumerated() { known[w] = a[i] || b[i] }
        }
        return all.map { ws in (ws.filter { known[$0] == false }.count, ws.count) }
    }

    /// Letters and digits only, lowercased: "“It’s…”" and "\"It's...\"" are the same.
    static func letters(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    static func isSuspect(_ c: (unknown: Int, words: Int)) -> Bool {
        c.words > 0 && c.unknown >= minUnknown && Double(c.unknown) / Double(c.words) > suspectRate
    }

    // MARK: Text recognition

    struct OCRLine {
        var text: String
        var rect: CGRect   // page space, like PDFKit's line bounds
    }

    /// The page's printed lines, read from its image.
    static func renderAndRecognize(_ page: PDFPage) -> [OCRLine] {
        guard let image = render(page) else { return [] }
        return recognize(image, bounds: page.bounds(for: .cropBox))
    }

    /// PDFKit drawing isn't safe from several threads at once: pages are drawn one at a time.
    private static let renderLock = NSLock()

    static func render(_ page: PDFPage) -> CGImage? {
        renderLock.lock()
        defer { renderLock.unlock() }
        let bounds = page.bounds(for: .cropBox)
        let scale = max(2, 1400 / max(bounds.width, 1))
        let width = Int(bounds.width * scale), height = Int(bounds.height * scale)
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(.white)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: ctx)
        return ctx.makeImage()
    }

    /// One line's strip of the page (a little taller than the line), drawn larger and read.
    static func recognizeStrip(_ page: PDFPage, around rect: CGRect) -> [OCRLine] {
        guard stripsEnabled, let full = render(page) else { return [] }
        let bounds = page.bounds(for: .cropBox)
        let sx = CGFloat(full.width) / bounds.width, sy = CGFloat(full.height) / bounds.height
        let strip = CGRect(x: bounds.minX, y: rect.minY - rect.height * 0.4, width: bounds.width, height: rect.height * 1.8)
            .intersection(bounds)
        // CGImage rows run top-down.
        let px = CGRect(x: (strip.minX - bounds.minX) * sx, y: (bounds.maxY - strip.maxY) * sy, width: strip.width * sx, height: strip.height * sy).integral
        guard let crop = full.cropping(to: px) else { return [] }
        return recognize(crop, bounds: strip)
    }

    /// Off in tests that recognize with a fake.
    nonisolated(unsafe) static var stripsEnabled = true

    static func recognize(_ image: CGImage, bounds: CGRect) -> [OCRLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        try? VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { o in
            guard let text = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            return OCRLine(text: text, rect: CGRect(x: bounds.minX + b.minX * bounds.width, y: bounds.minY + b.minY * bounds.height,
                                                    width: b.width * bounds.width, height: b.height * bounds.height))
        }
    }

    /// The recognized text sitting on a PDF line: observations on its baseline, left to right.
    static func text(on rect: CGRect, from ocr: [OCRLine]) -> String? {
        let hits = ocr.filter { o in
            let v = min(o.rect.maxY, rect.maxY) - max(o.rect.minY, rect.minY)
            let h = min(o.rect.maxX, rect.maxX) - max(o.rect.minX, rect.minX)
            return v > min(o.rect.height, rect.height) * 0.5 && h > 0
        }
        guard !hits.isEmpty else { return nil }
        return hits.sorted { $0.rect.minX < $1.rect.minX }.map(\.text).joined(separator: " ")
    }

    /// The image's line with the PDF's own words kept wherever their letters agree: those
    /// keep the PDF's curly quotes, dashes and italics; the words between are the image's.
    /// Words are matched in order (longest common sequence of their letters).
    static func merge(_ old: String, italic: [TextSpan], with image: String, curly: Bool = true, vocabulary: [String: Int] = [:]) -> (text: String, italic: [TextSpan]) {
        let re = try! NSRegularExpression(pattern: "\\S+")
        let on = old as NSString, nn = image as NSString
        let o = re.matches(in: old, range: NSRange(location: 0, length: on.length)).map(\.range)
        let n = re.matches(in: image, range: NSRange(location: 0, length: nn.length)).map(\.range)
        let ok = o.map { letters(on.substring(with: $0)) }, nk = n.map { letters(nn.substring(with: $0)) }
        // LCS table over words.
        var t = Array(repeating: Array(repeating: 0, count: n.count + 1), count: o.count + 1)
        for i in stride(from: o.count - 1, through: 0, by: -1) {
            for j in stride(from: n.count - 1, through: 0, by: -1) {
                t[i][j] = !ok[i].isEmpty && ok[i] == nk[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1])
            }
        }
        func isItalic(_ r: NSRange) -> Bool { italic.contains { $0.location < NSMaxRange(r) && $0.end > r.location } }
        var words: [(String, Bool)] = []
        var gapOld: [NSRange] = [], gapNew: [NSRange] = []
        func flushGap() {
            // The image's words; italic word for word when the gap has as many old words.
            for (k, r) in gapNew.enumerated() {
                words.append((tidy(nn.substring(with: r), curly: curly, vocabulary: vocabulary), gapOld.count == gapNew.count ? isItalic(gapOld[k]) : false))
            }
            gapOld = []; gapNew = []
        }
        var i = 0, j = 0
        while i < o.count || j < n.count {
            if i < o.count, j < n.count, !ok[i].isEmpty, ok[i] == nk[j] {
                flushGap()
                words.append((on.substring(with: o[i]), isItalic(o[i])))
                i += 1; j += 1
            } else if j < n.count, i == o.count || t[i][j + 1] >= t[i + 1][j] {
                gapNew.append(n[j]); j += 1
            } else {
                gapOld.append(o[i]); i += 1
            }
        }
        flushGap()
        var text = ""
        var spans: [TextSpan] = []
        for (w, it) in words {
            if !text.isEmpty { text += " " }
            let start = (text as NSString).length
            text += w
            if it {
                let len = (w as NSString).length
                if let last = spans.last, start - last.end <= 1 { spans[spans.count - 1] = TextSpan(location: last.location, length: start + len - last.location) }
                else { spans.append(TextSpan(location: start, length: len)) }
            }
        }
        return (text, spans)
    }

    /// Fixes text recognition's usual slips in a word it read: straight quotes curled to
    /// match the book, a lone hyphen (or one before a name, "-Luke") read for a dash, "lan"
    /// for "Ian" when the book uses the other spelling more, and letters outside Latin text.
    static func tidy(_ word: String, curly: Bool, vocabulary: [String: Int]) -> String {
        var w = String(word.unicodeScalars.filter { $0.value < 0x1E00 || ($0.value >= 0x2000 && $0.value < 0x2070) || $0.value == 0x2026 }
            .map(Character.init))
        if w.isEmpty { return word }
        if w == "-" || w == "--" { return "—" }
        if w.hasPrefix("-"), w.dropFirst().first?.isUppercase == true { w = "—" + w.dropFirst() }
        if curly {
            var out = ""
            let chars = Array(w)
            for (i, c) in chars.enumerated() {
                let before = i > 0 ? chars[i - 1] : nil
                let opens = before == nil || before == "—" || before == "(" || before == "“"
                switch c {
                case "\"": out.append(opens ? "“" : "”")
                case "'": out.append(opens && chars.count > i + 1 && chars[i + 1].isLetter && !(i == 0 && vocabulary["’" + String(chars.dropFirst().prefix(while: \.isLetter))] != nil) ? "‘" : "’")
                default: out.append(c)
                }
            }
            w = out
        }
        // I/l: the core letters, swapped, against how often the book spells each.
        let core = w.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        if core.count >= 2, core.first == "l" || core.first == "I" {
            let swapped = (core.first == "l" ? "I" : "l") + core.dropFirst()
            if (vocabulary[swapped] ?? 0) >= 2, (vocabulary[swapped] ?? 0) > (vocabulary[core] ?? 0) * 3 {
                w = w.replacingOccurrences(of: core, with: swapped)
            }
        }
        return w
    }

    /// Checks every page's lines and repairs suspect pages from their images. `recognize`
    /// is swappable for tests.
    static func repair(_ lines: inout [PDFReader.PDFLine], document: PDFDocument, check: WordCheck,
                       recognize: (PDFPage) -> [OCRLine] = { renderAndRecognize($0) }) -> SourceCheck {
        var result = SourceCheck(pageCount: document.pageCount)
        let all = lines.map(\.text).joined(separator: " ")
        let curly = all.filter { "“”".contains($0) }.count >= all.filter { $0 == "\"" }.count
        let byPage = Dictionary(grouping: lines.indices, by: { lines[$0].page })
        let pages = byPage.keys.sorted()
        let lineCounts = unknownCounts(lines.map(\.text), check: check)
        func total(_ idx: [Int], _ counts: [(unknown: Int, words: Int)]) -> (unknown: Int, words: Int) {
            idx.reduce((0, 0)) { ($0.0 + counts[$1].unknown, $0.1 + counts[$1].words) }
        }
        let pageCounts = pages.map { total(byPage[$0]!, lineCounts) }
        var suspect = pages.indices.filter { isSuspect(pageCounts[$0]) }.map { pages[$0] }
        // A broken font is broken on every page it's used on, and a page with little of it
        // (a short page, a page of dialogue) may not look suspect: once several pages show the
        // damage, every page is read from its image.
        if suspect.count >= 3 || (suspect.count >= 1 && suspect.count * 5 >= pages.count) { suspect = pages }
        // Draw pages one at a time (PDFKit), recognize them in parallel (Vision). Vision
        // sometimes skips a line of a full page; a damaged line it skipped is read again from
        // a strip of the page around it.
        var recognized = [Int: [OCRLine]]()
        let lock = NSLock()
        let rects = Dictionary(uniqueKeysWithValues: suspect.map { p in
            (p, byPage[p]!.filter { lineCounts[$0].unknown > 0 }.map { lines[$0].rect })
        })
        DispatchQueue.concurrentPerform(iterations: suspect.count) { n in
            let p = suspect[n]
            lock.lock()
            let page = document.page(at: p)
            lock.unlock()
            guard let page else { return }
            var ocr = recognize(page)
            for r in rects[p] ?? [] where text(on: r, from: ocr) == nil {
                ocr += recognizeStrip(page, around: r)
            }
            lock.lock()
            recognized[p] = ocr
            lock.unlock()
        }
        // How often the book spells each word, from the text that reads well and the images.
        var vocabulary: [String: Int] = [:]
        let wordRE = try! NSRegularExpression(pattern: "[\\p{L}’']+")
        func count(_ t: String) {
            for m in wordRE.matches(in: t, range: NSRange(location: 0, length: (t as NSString).length)) {
                vocabulary[(t as NSString).substring(with: m.range), default: 0] += 1
            }
        }
        for (i, l) in lines.enumerated() where lineCounts[i].unknown == 0 { count(l.text) }
        for ocr in recognized.values { for o in ocr { count(o.text) } }
        for p in suspect {
            guard let ocr = recognized[p] else { continue }
            let idx = byPage[p]!
            let candidates = idx.map { text(on: lines[$0].rect, from: ocr) }
            let before = unknownCounts(idx.map { lines[$0].text }, check: check)
            let after = unknownCounts(candidates.map { $0 ?? "" }, check: check)
            var changed = 0
            for (j, i) in idx.enumerated() {
                // The page's text is damaged, so a line whose letters differ from the image's
                // is taken from the image, unless that reads worse or isn't the same line.
                // Lines whose letters match keep their own text (curly quotes, italics).
                // Lines are paired by where they sit on the page, so only a length check guards
                // against a stray match.
                guard let image = candidates[j], letters(image) != letters(lines[i].text),
                      after[j].unknown <= before[j].unknown,
                      image.count * 2 >= lines[i].text.count, image.count <= lines[i].text.count * 2 else { continue }
                let merged = merge(lines[i].text, italic: lines[i].italic, with: image, curly: curly, vocabulary: vocabulary)
                lines[i].text = merged.text
                lines[i].italic = merged.italic
                lines[i].repaired = true
                changed += 1
            }
            let nowLines = unknownCounts(idx.map { lines[$0].text }, check: check)
            let now = nowLines.reduce((unknown: 0, words: 0)) { ($0.unknown + $1.unknown, $0.words + $1.words) }
            if changed > 0 { result.repairedPages.append(p + 1) }
            if isSuspect(now) { result.unclearPages.append(p + 1) }
        }
        return result
    }
}

/// Check Against Source for a book already imported: reads its original PDF again (with the
/// page-image check) and proposes fixes for paragraphs whose text differs, plus removing
/// leftover running headers. Fixes go through `TextCleanup.apply`, so speakers are kept and
/// a fix that would lose a line the narrator assigned isn't made. Paragraphs a page break
/// split in two stay two paragraphs (their words are fixed); importing again joins them.
public enum SourceCompare {
    public struct Proposal: Identifiable, Hashable, Sendable {
        public var fix: CleanupFix
        /// The PDF page the new text was read from by text recognition, when it was.
        public var page: Int?
        public var id: UUID { fix.id }
    }

    /// `fresh`: the PDF's paragraphs read again (`ManuscriptImporter.read`).
    public static func fixes(for project: Project, fresh: [Paragraph], window: Int = 12,
                             isHeaderRemnant: (String) -> Bool = { _ in false }) -> [Proposal] {
        let new = fresh.map(\.text)
        let newWords = new.map { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
        var out: [Proposal] = []
        var cursor = 0
        for chapter in project.chapters {
            for p in chapter.paragraphs where p.style != .sceneBreak {
                let oldCount = p.text.split(whereSeparator: \.isWhitespace).count
                var best: (score: Double, index: Int, text: String)?
                for k in cursor..<min(new.count, cursor + window) {
                    // The whole block, or its start or end (a paragraph a page break split).
                    var options = [new[k]]
                    if newWords[k].count > oldCount + 2, oldCount > 0 {
                        options.append(newWords[k].prefix(oldCount).joined(separator: " "))
                        options.append(newWords[k].suffix(oldCount).joined(separator: " "))
                    }
                    for o in options {
                        let s = TextMatch.similarity(p.text, o)
                        if s > (best?.score ?? 0.4) { best = (s, k, o) }
                    }
                }
                if let best {
                    cursor = best.index
                    // Stay on a block that was split across old paragraphs; move past a whole one.
                    if best.text == new[best.index] { cursor += 1 }
                    guard PDFSourceCheck.letters(best.text) != PDFSourceCheck.letters(p.text) else { continue }
                    let (original, replacement) = TextEdits.narrowest(p.text, best.text)
                    out.append(Proposal(fix: CleanupFix(paragraphID: p.id, original: original, replacement: replacement, issue: .ocr,
                                                        note: fresh[best.index].repairedFromPage.map { "Page \($0), read from the page image" } ?? "From the PDF"),
                                        page: fresh[best.index].repairedFromPage))
                } else if p.style != .heading, isHeaderRemnant(p.text) {
                    out.append(Proposal(fix: CleanupFix(paragraphID: p.id, original: p.text, replacement: "", issue: .header,
                                                        note: "A running header left in the text"), page: nil))
                }
            }
        }
        return out
    }

    /// A short paragraph that's mostly damaged words: a running header the first import kept.
    public static func headerRemnant(check: @escaping PDFSourceCheck.WordCheck) -> (String) -> Bool {
        { text in
            guard text.count <= 60 else { return false }
            let c = PDFSourceCheck.unknownCounts([text], check: check)[0]
            return c.words > 0 && c.unknown * 2 >= c.words
        }
    }

    /// Applies the kept proposals in one go and marks the paragraphs read from page images.
    /// Returns the ids of those applied.
    @discardableResult
    public static func apply(_ kept: [Proposal], to p: inout Project) -> [UUID] {
        let applied = Set(TextCleanup.apply(kept.map(\.fix), to: &p))
        let pages = Dictionary(kept.filter { applied.contains($0.id) }.compactMap { k in k.page.map { (k.fix.paragraphID, $0) } }, uniquingKeysWith: { a, _ in a })
        for c in p.chapters.indices {
            for i in p.chapters[c].paragraphs.indices {
                if let page = pages[p.chapters[c].paragraphs[i].id] { p.chapters[c].paragraphs[i].repairedFromPage = page }
            }
        }
        return Array(applied)
    }
}
