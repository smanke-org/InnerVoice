import AppKit
import Foundation
import PDFKit

enum Simple {
    static func firstAttribute(in data: Data, element: String, attribute: String) -> String? {
        final class D: NSObject, XMLParserDelegate {
            let element: String, attribute: String
            var value: String?
            init(_ e: String, _ a: String) { element = e; attribute = a }
            func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                        attributes: [String: String] = [:]) {
                if value == nil, name.hasSuffix(element) { value = attributes[attribute] }
            }
        }
        let d = D(element, attribute)
        let p = XMLParser(data: data)
        p.delegate = d
        p.parse()
        return d.value
    }
}

// MARK: - PDF

/// Rebuilds paragraphs from a PDF's lines: drops running headers, footers and page
/// numbers, joins lines and pages, and undoes end-of-line hyphenation.
enum PDFReader {
    struct PDFLine {
        var text: String
        var rect: CGRect
        var page: Int
        var fontSize: CGFloat
        var italic: [TextSpan]
        var bold: Bool
        /// Read from the page image (`PDFSourceCheck`).
        var repaired = false
    }

    /// Keeps the PDF's lines (where they sit, so paragraphs come out right) and takes each
    /// line's words from the page image.
    static func wordsFromImages(_ lines: inout [PDFLine], document: PDFDocument) {
        let ocr = recognizePages(document)
        let curly = lines.contains { $0.text.contains("“") || $0.text.contains("’") }
        func hits(_ found: [PDFSourceCheck.OCRLine], on r: CGRect) -> [PDFSourceCheck.OCRLine] {
            found.filter { o in
                min(o.rect.maxY, r.maxY) - max(o.rect.minY, r.minY) > min(o.rect.height, r.height) * 0.5
                    && o.rect.maxX > r.minX - 4 && o.rect.minX < r.maxX + 4
            }
        }
        var image: [Int: String] = [:]
        for i in lines.indices {
            let r = lines[i].rect
            var found = hits(ocr[lines[i].page] ?? [], on: r)
            // A line Vision skipped on the full page: read again from a strip around it.
            if found.isEmpty, let page = document.page(at: lines[i].page) {
                found = hits(PDFSourceCheck.recognizeStrip(page, around: r), on: r)
                if found.isEmpty, let image = PDFSourceCheck.render(page) {
                    found = hits(PDFSourceCheck.recognize(image, bounds: page.bounds(for: .cropBox), languageCorrection: false), on: r)
                }
            }
            guard !found.isEmpty else { continue }
            let h = found.map(\.rect.height).min() ?? 1
            let words = found.sorted { abs($0.rect.midY - $1.rect.midY) > h * 0.5 ? $0.rect.midY > $1.rect.midY : $0.rect.minX < $1.rect.minX }
                .flatMap { quotesFromAccents($0.text).split(separator: " ").map(String.init) }
                .map { w -> String in
                    // Vision reads this kind of opening quote as an asterisk.
                    if w.count > 1, w.first == "*", w.dropFirst().first?.isLetter == true { return "\"" + w.dropFirst() }
                    return w
                }
            if !words.isEmpty { image[i] = words.joined(separator: " ") }
        }
        // How often the book spells each word, and which of the PDF's letters the images agree
        // with almost always: those stay where the image differs (Vision reads some fonts' "h"
        // as "b"), as in the quality check (PDFSourceCheck.repair).
        var vocabulary: [String: Int] = [:]
        var agree: [Character: (same: Int, other: Int)] = [:]
        for (i, t) in image {
            for w in t.split(whereSeparator: { !$0.isLetter && $0 != "’" && $0 != "'" }) { vocabulary[String(w), default: 0] += 1 }
            let a = lines[i].text.split(separator: " "), b = t.split(separator: " ")
            guard a.count == b.count else { continue }
            for (x, y) in zip(a, b) where x.count == y.count {
                for (c, d) in zip(x, y) where !c.isWhitespace {
                    if c == d { agree[c, default: (0, 0)].same += 1 } else { agree[c, default: (0, 0)].other += 1 }
                }
            }
        }
        let trusted = Set(agree.filter { $0.value.same >= 50 && Double($0.value.other) < Double($0.value.same) * 0.06 }.keys)
        for (i, t) in image {
            let merged = PDFSourceCheck.merge(lines[i].text, italic: lines[i].italic, with: t, curly: curly,
                                              vocabulary: vocabulary, trusted: trusted)
            lines[i].text = merged.text
            lines[i].italic = merged.italic
            lines[i].repaired = true
        }
    }

    /// Vision reads some quote marks as accented letters ("ỗSo", "overnightạDamon"): an
    /// English book has none, so they become quotes (with a space between two words).
    static func quotesFromAccents(_ text: String) -> String {
        let chars = Array(text)
        var out = ""
        for (i, c) in chars.enumerated() {
            guard let v = c.unicodeScalars.first?.value, (0x1E00..<0x1F00).contains(v) else { out.append(c); continue }
            let before = i > 0 && chars[i - 1].isLetter, after = i + 1 < chars.count && chars[i + 1].isLetter
            out += before && after ? "\" " : "\""
        }
        return out
    }

    /// Every page read from its image, a few pages at a time (Vision deadlocks with many).
    static func recognizePages(_ document: PDFDocument) -> [Int: [PDFSourceCheck.OCRLine]] {
        let count = document.pageCount
        var result = [Int: [PDFSourceCheck.OCRLine]]()
        let lock = NSLock()
        var done = 0
        let workers = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 3))
        let report = ImportProgress.report
        DispatchQueue.concurrentPerform(iterations: workers) { w in
            for i in stride(from: w, to: count, by: workers) {
                lock.lock()
                let page = document.page(at: i)
                lock.unlock()
                guard let page else { continue }
                let found = PDFSourceCheck.renderAndRecognize(page)
                lock.lock()
                result[i] = found
                done += 1
                let n = done
                lock.unlock()
                report?(.init("Reading the page images: page \(n) of \(count). This can take a few minutes for a long book.",
                              fraction: Double(n) / Double(count)))
            }
        }
        return result
    }

    static func readImages(_ document: PDFDocument, name: String) throws -> [RawBlock] {
        let count = document.pageCount
        let ocr = recognizePages(document)
        let pages = Dictionary(uniqueKeysWithValues: ocr.map { i, found in
            (i, found.sorted { $0.rect.midY != $1.rect.midY ? $0.rect.midY > $1.rect.midY : $0.rect.minX < $1.rect.minX }
                .map { PDFLine(text: $0.text.trimmingCharacters(in: .whitespaces), rect: $0.rect, page: i,
                               fontSize: ($0.rect.height * 0.9).rounded(), italic: [], bold: false) }
                .filter { !$0.text.isEmpty })
        })
        let heights = Dictionary(uniqueKeysWithValues: (0..<count).map { ($0, document.page(at: $0)?.bounds(for: .cropBox).height ?? 0) })
        var lines = (0..<count).flatMap { pages[$0] ?? [] }
        if lines.reduce(0, { $0 + $1.text.count }) < 200 { throw ImportError.noText(name) }
        lines = joinSplitLines(lines)
        lines = dropRunningLines(lines, pageCount: count, pageHeights: (0..<count).map { heights[$0] ?? 0 })
        return paragraphs(from: lines)
    }

    static func read(_ url: URL) throws -> [RawBlock] {
        var check: SourceCheck?
        return try read(url, check: &check)
    }

    /// Reads the PDF and, unless `check` is turned off (`wordCheck` nil), checks its text
    /// against the page images and repairs damaged pages (`PDFSourceCheck`).
    static func read(_ url: URL, check: inout SourceCheck?, wordCheck: PDFSourceCheck.WordCheck? = PDFSourceCheck.systemDictionary) throws -> [RawBlock] {
        guard let document = PDFDocument(url: url) else {
            throw ImportError.unreadable(url.lastPathComponent, "The PDF is damaged or locked.")
        }
        if document.isLocked { throw ImportError.unreadable(url.lastPathComponent, "The PDF is locked with a password.") }
        var lines: [PDFLine] = []
        var pageHeights: [CGFloat] = []
        for i in 0..<document.pageCount {
            if i % 10 == 0 { ImportProgress.post("Reading page \(i + 1) of \(document.pageCount)…", done: i, of: document.pageCount) }
            guard let page = document.page(at: i) else { continue }
            let bounds = page.bounds(for: .cropBox)
            pageHeights.append(bounds.height)
            guard let selection = page.selection(for: bounds) else { continue }
            for lineSel in selection.selectionsByLine() {
                guard let raw = lineSel.string else { continue }
                let text = raw.replacingOccurrences(of: "\u{00AD}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                var size: CGFloat = 0
                var italic: [TextSpan] = []
                var bold = true
                if let attr = lineSel.attributedString {
                    let leading = (attr.string.prefix(while: { $0.isWhitespace }) as Substring).utf16.count
                    attr.enumerateAttribute(.font, in: NSRange(location: 0, length: attr.length)) { value, range, _ in
                        guard let font = value as? NSFont else { return }
                        size = max(size, font.pointSize)
                        let name = font.fontName.lowercased()
                        let traits = font.fontDescriptor.symbolicTraits
                        if !(traits.contains(.bold) || name.contains("bold") || name.contains("black") || name.contains("heavy")) { bold = false }
                        if traits.contains(.italic) || name.contains("italic") || name.contains("oblique") {
                            italic.append(TextSpan(location: max(0, range.location - leading), length: range.length))
                        }
                    }
                }
                lines.append(PDFLine(text: text, rect: lineSel.bounds(for: page), page: i, fontSize: size,
                                     italic: AttributedReader.mergeRanges(italic, limit: (text as NSString).length), bold: bold))
            }
        }
        let totalChars = lines.reduce(0) { $0 + $1.text.count }
        if PDFImportMode.fromImages {
            // A scan with no text: the lines come from the images too.
            if totalChars < 200 { return try readImages(document, name: url.lastPathComponent) }
            lines = joinSplitLines(lines)
            wordsFromImages(&lines, document: document)
            lines = dropRunningLines(lines, pageCount: document.pageCount, pageHeights: pageHeights)
            return paragraphs(from: lines)
        }
        if totalChars < 200 {
            if document.pageCount > 0 { throw ImportError.scannedPDF(url.lastPathComponent) }
            throw ImportError.noText(url.lastPathComponent)
        }
        lines = joinSplitLines(lines)
        if let wordCheck { check = PDFSourceCheck.repair(&lines, document: document, check: wordCheck) }
        lines = dropRunningLines(lines, pageCount: document.pageCount, pageHeights: pageHeights)
        return paragraphs(from: lines)
    }

    /// A justified line squeezed out with wide letter spacing comes out of PDFKit as several
    /// pieces on one baseline, each with spaces between its letters ("c o n c e r n e d .").
    /// Each piece started a paragraph of its own (it sits mid-line, like an indent). Puts the
    /// letters back together, then joins pieces on the same baseline into one line.
    static func joinSplitLines(_ lines: [PDFLine]) -> [PDFLine] {
        var out: [PDFLine] = []
        for var line in lines {
            let closed = closeLetterSpacing(line.text)
            if closed != line.text {
                line.text = closed
                line.italic = [] // offsets no longer match; a spaced-out line is rarely italic
            }
            if var prev = out.last, prev.page == line.page {
                let overlap = min(prev.rect.maxY, line.rect.maxY) - max(prev.rect.minY, line.rect.minY)
                let sameBaseline = overlap > min(prev.rect.height, line.rect.height) * 0.6
                if sameBaseline, line.rect.minX >= prev.rect.maxX - 2 {
                    let offset = (prev.text as NSString).length + 1
                    prev.text += " " + line.text
                    prev.italic += line.italic.map { TextSpan(location: $0.location + offset, length: $0.length) }
                    prev.rect = prev.rect.union(line.rect)
                    prev.fontSize = max(prev.fontSize, line.fontSize)
                    prev.bold = prev.bold && line.bold
                    out[out.count - 1] = prev
                    continue
                }
            }
            out.append(line)
        }
        return out
    }

    /// "or c o n c e r n e d ." → "or concerned.": three or more single characters in a row,
    /// each followed by one space, are one spaced-out word.
    static func closeLetterSpacing(_ text: String) -> String {
        let tokens = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard tokens.count >= 3 else { return text }
        var result: [String] = []
        var run: [String] = []
        func flush() {
            if run.count >= 3 { result.append(run.joined()) } else { result += run }
            run = []
        }
        for t in tokens {
            if t.count == 1 { run.append(t) } else { flush(); result.append(t) }
        }
        flush()
        return result.joined(separator: " ")
    }

    /// Removes page numbers and lines that repeat near the top or bottom of many pages.
    static func dropRunningLines(_ lines: [PDFLine], pageCount: Int, pageHeights: [CGFloat]) -> [PDFLine] {
        func key(_ s: String) -> String {
            s.lowercased().filter { !$0.isNumber && !$0.isWhitespace }
        }
        // Running headers and footers sit in the outer 9% of the page, or (in a book with deep
        // margins) are a page's top or bottom line set apart from the text by a bigger gap
        // than lines have.
        var gaps: [CGFloat] = []
        for i in 1..<max(1, lines.count) where lines[i].page == lines[i - 1].page {
            let g = lines[i - 1].rect.minY - lines[i].rect.minY
            if g > 0 { gaps.append(g) }
        }
        let lineGap = gaps.isEmpty ? 0 : gaps.sorted()[gaps.count / 2]
        var setApart = Set<Int>()
        for (_, idx) in Dictionary(grouping: lines.indices, by: { lines[$0].page }) where idx.count >= 3 {
            let sorted = idx.sorted { lines[$0].rect.minY > lines[$1].rect.minY }
            for (edge, next) in [(sorted[0], sorted[1]), (sorted[sorted.count - 1], sorted[sorted.count - 2])]
            where lineGap > 0 && abs(lines[edge].rect.midY - lines[next].rect.midY) > lineGap * 1.3 {
                setApart.insert(edge)
            }
        }
        func nearEdge(_ i: Int) -> Bool {
            let l = lines[i]
            let h = l.page < pageHeights.count ? pageHeights[l.page] : 792
            return l.rect.minY < h * 0.09 || l.rect.maxY > h * 0.91 || setApart.contains(i)
        }
        let threshold = max(3, pageCount / 8)   // books alternate headers and skip chapter openers
        var counts: [String: Int] = [:]
        for i in lines.indices where nearEdge(i) { counts[key(lines[i].text), default: 0] += 1 }
        // A header damaged differently from page to page is still found by where it sits: a
        // set-apart line at the same height on that side of many pages.
        func slot(_ i: Int) -> String { "\(lines[i].page % 2):\(Int((lines[i].rect.midY / 3).rounded()))" }
        var slots: [String: Int] = [:]
        for i in setApart { slots[slot(i), default: 0] += 1 }
        return lines.indices.filter { i in
            guard nearEdge(i) else { return true }
            if setApart.contains(i), (slots[slot(i)] ?? 0) >= threshold { return false }
            let t = lines[i].text.trimmingCharacters(in: .whitespaces)
            if t.range(of: "^(page\\s*)?[0-9ivxlcdm]+(\\s*(of|/)\\s*[0-9]+)?$", options: [.regularExpression, .caseInsensitive]) != nil { return false }
            let k = key(t)
            return k.isEmpty ? false : (counts[k] ?? 0) < threshold
        }.map { lines[$0] }
    }

    static func median(_ values: [CGFloat]) -> CGFloat {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        return s[s.count / 2]
    }

    /// The left edge of each page's text block. A printed book mirrors its margins (the text
    /// sits further right on one side of the spread), so one margin for the whole book reads
    /// every indent on the other side as a plain line and runs those paragraphs together.
    /// Indents and centered lines only sit to the right of the edge, so a low percentile of
    /// the page's line starts finds it; a page with few lines uses its side of the spread.
    static func pageLefts(_ lines: [PDFLine]) -> [Int: CGFloat] {
        func edge(_ xs: [CGFloat]) -> CGFloat { let s = xs.sorted(); return s[s.count / 10] }
        var byPage: [Int: [CGFloat]] = [:]
        var bySide: [Int: [CGFloat]] = [:]
        for l in lines {
            byPage[l.page, default: []].append(l.rect.minX)
            bySide[l.page % 2, default: []].append(l.rect.minX)
        }
        let side = bySide.mapValues(edge)
        return byPage.reduce(into: [:]) { result, entry in
            result[entry.key] = entry.value.count >= 4 ? edge(entry.value) : side[entry.key % 2] ?? edge(entry.value)
        }
    }

    static func paragraphs(from pdfLines: [PDFLine]) -> [RawBlock] {
        guard !pdfLines.isEmpty else { return [] }
        // Measure every line from its own page's left edge, so all pages share one text block.
        let lefts = pageLefts(pdfLines)
        let lines = pdfLines.map { l in
            var l = l
            l.rect.origin.x -= lefts[l.page] ?? 0
            return l
        }
        let bodySize = median(lines.map(\.fontSize).filter { $0 > 0 })
        let left = median(lines.map(\.rect.minX))
        let right = median(lines.map(\.rect.maxX))
        let width = max(1, right - left)
        var gaps: [CGFloat] = []
        for i in 1..<lines.count where lines[i].page == lines[i - 1].page {
            let g = lines[i - 1].rect.minY - lines[i].rect.minY
            if g > 0 { gaps.append(g) }
        }
        let lineGap = max(1, median(gaps))

        var blocks: [RawBlock] = []
        var text = ""
        var italic: [TextSpan] = []
        var level: Int?
        var centered = false
        var repairedPage: Int?
        func flush() {
            let t = text.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty {
                var block = RawBlock(text: t, italic: AttributedReader.mergeRanges(italic, limit: (t as NSString).length),
                                     headingLevel: level, isCentered: centered)
                block.repairedPage = repairedPage
                blocks.append(block)
            }
            text = ""
            italic = []
            repairedPage = nil
            level = nil
            centered = false
        }
        for (i, line) in lines.enumerated() {
            let isHeadingSize = bodySize > 0 && line.fontSize >= bodySize * 1.25
            let lineCenter = line.rect.midX
            let isCentered = abs(lineCenter - (left + right) / 2) < width * 0.06 && line.rect.width < width * 0.7
            var startsNew = i == 0
            if i > 0 {
                let prev = lines[i - 1]
                let samePage = prev.page == line.page
                let gap = samePage ? prev.rect.minY - line.rect.minY : lineGap
                let indented = line.rect.minX > left + max(8, width * 0.025)
                let prevShort = prev.rect.maxX < right - width * 0.12
                let prevHeading = bodySize > 0 && prev.fontSize >= bodySize * 1.25
                startsNew = gap > lineGap * 1.45 || indented || (prevShort && samePage) || prevHeading != isHeadingSize
                    || (isCentered && !samePage)
                // A page that ends mid-sentence carries on.
                if !samePage, !indented, !prevShort, !isHeadingSize { startsNew = false }
                if !samePage, prevShort, let last = prev.text.last, !".!?”\"’:".contains(last) { startsNew = false }
            }
            if startsNew {
                flush()
                if isHeadingSize { level = line.fontSize >= bodySize * 1.6 ? 1 : 2 }
                else if line.bold && line.text.count < 60 { level = 2 }
                centered = isCentered
            }
            var piece = line.text
            if !text.isEmpty {
                if text.hasSuffix("-"), let first = piece.first, first.isLowercase {
                    text.removeLast() // hyphenated across lines
                } else if !text.hasSuffix("—") {
                    text += " "
                }
            }
            let offset = (text as NSString).length
            text += piece
            italic += line.italic.map { TextSpan(location: $0.location + offset, length: $0.length) }
            if line.repaired, repairedPage == nil { repairedPage = line.page + 1 }
            piece = ""
        }
        flush()
        return blocks
    }
}
