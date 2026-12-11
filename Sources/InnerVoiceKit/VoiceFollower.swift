import Foundation

/// Follow My Voice: keeps the narrator's place in the Teleprompter's text from what speech
/// recognition hears. No AI model: the script is cut into normalized words, a cursor points at
/// the next word to read, and the latest recognized words are matched against a small window
/// around it.
///
/// - Normalized: case, accents, punctuation and apostrophes go; digits become words ("20" and
///   "twenty" match); Mr/Mrs/Dr match Mister/Missus/Doctor.
/// - Fuzzy: one wrong letter in a word of 4+ letters, two in 8+, still matches.
/// - Forward only on a run: two words in a row near the cursor, three further on. A run behind
///   the cursor (a retake) needs three and moves it back.
/// - Skips and ad-libs: the window reaches `ahead` words on, and unmatched words are ignored.
/// - Lost: after `lostAfter` heard words with no run, `state` is `.lost`; the window widens
///   until speech matches again.
///
/// The recognizer's partial result is the whole transcript of its current task, revised as it
/// goes, so `hear` takes that whole text each time; call `newTask()` when a task restarts.
/// Windows has the same type (`VoiceFollower.cs`) with the same tests.
public struct VoiceFollower: Sendable {
    public struct Word: Equatable, Sendable {
        public let text: String
        /// Index of the paragraph in the list given to `init`.
        public let paragraph: Int
        /// UTF-16 range in that paragraph's text.
        public let range: Range<Int>
    }

    public enum State: Equatable, Sendable { case following, lost }

    public static let ahead = 40
    public static let behind = 12
    public static let lostAhead = 400
    public static let lostBehind = 60
    /// Heard words with no run before the place counts as lost.
    public static let lostAfter = 12
    /// Within this many words of the cursor, two words in a row are enough.
    public static let near = 6
    static let tailLength = 8

    public private(set) var words: [Word] = []
    /// The next word to read (`words.count` at the end).
    public private(set) var cursor = 0
    public private(set) var state: State = .following
    private var firstWord: [Int] = []
    private var heardCount = 0
    private var heardFloor = 0
    private var sinceMatch = 0

    public init(paragraphs: [String], startParagraph: Int = 0) {
        for (p, text) in paragraphs.enumerated() {
            firstWord.append(words.count)
            for token in Self.tokens(text) {
                for w in token.words { words.append(Word(text: w, paragraph: p, range: token.range)) }
            }
        }
        jump(toParagraph: startParagraph)
    }

    /// The paragraph the cursor is in (the last one at the end).
    public var paragraph: Int {
        if cursor < words.count { return words[cursor].paragraph }
        return max(0, firstWord.count - 1)
    }

    /// Where the words still to read start in paragraph `p` (UTF-16): 0 when none are read,
    /// the text's length when all are; nil when the cursor is before it.
    public func readOffset(inParagraph p: Int, length: Int) -> Int? {
        if cursor < words.count, words[cursor].paragraph < p { return nil }
        if cursor < words.count, words[cursor].paragraph == p { return words[cursor].range.lowerBound }
        return length
    }

    /// How far through the cursor's paragraph, 0...1.
    public var fractionThroughParagraph: Double {
        let p = paragraph
        guard firstWord.indices.contains(p) else { return 0 }
        let start = firstWord[p]
        let end = p + 1 < firstWord.count ? firstWord[p + 1] : words.count
        guard end > start else { return 0 }
        return Double(min(max(cursor - start, 0), end - start)) / Double(end - start)
    }

    /// A manual move (the advance key, a click): start of paragraph `p`, words heard so far
    /// no longer count.
    public mutating func jump(toParagraph p: Int) {
        let p = max(0, min(p, firstWord.count - 1))
        cursor = firstWord.indices.contains(p) ? firstWord[p] : 0
        state = .following
        sinceMatch = 0
        heardFloor = heardCount
    }

    /// The recognizer started a new task: its transcript starts empty again.
    public mutating func newTask() {
        heardCount = 0
        heardFloor = 0
    }

    /// The current task's whole transcript so far. Returns true when the cursor or state changed.
    @discardableResult
    public mutating func hear(_ transcript: String) -> Bool {
        let heard = Self.tokens(transcript).flatMap(\.words)
        if heard.count < heardFloor { heardFloor = 0 }
        let added = max(0, heard.count - heardCount)
        heardCount = heard.count
        let from = max(heardFloor, heard.count - Self.tailLength)
        guard from < heard.count, !words.isEmpty else { return false }
        let tail = Array(heard[from...])
        let before = (cursor, state)

        let lost = state == .lost
        let lo = max(0, cursor - (lost ? Self.lostBehind : Self.behind))
        let hi = min(words.count, cursor + (lost ? Self.lostAhead : Self.ahead))
        if let target = bestRun(tail, lo: lo, hi: hi, lost: lost) {
            cursor = target
            state = .following
            sinceMatch = 0
        } else {
            sinceMatch += added
            if sinceMatch >= Self.lostAfter { state = .lost }
        }
        return before != (cursor, state)
    }

    /// The cursor after the best run of heard words in `lo..<hi`, if any is long enough.
    private func bestRun(_ tail: [String], lo: Int, hi: Int, lost: Bool) -> Int? {
        guard hi > lo else { return nil }
        let width = hi - lo
        var previous = [Int](repeating: 0, count: width)
        var best: (i: Int, run: Int, distance: Int, target: Int)?
        for (i, h) in tail.enumerated() {
            var row = [Int](repeating: 0, count: width)
            for k in 0..<width where Self.matches(h, words[lo + k].text) {
                row[k] = (k > 0 ? previous[k - 1] : 0) + 1
                let target = lo + k + 1
                let run = row[k]
                let back = target < cursor
                let needed = lost || back || abs(target - cursor) > Self.near ? 3 : 2
                guard run >= needed else { continue }
                // Forward moves win ties over backward ones of the same distance.
                let distance = abs(target - cursor) * 2 + (back ? 1 : 0)
                if let b = best {
                    // The most recent heard word wins, then the longer run, then the nearer place.
                    if i < b.i { continue }
                    if i == b.i && (run < b.run || (run == b.run && distance >= b.distance)) { continue }
                }
                best = (i, run, distance, target)
            }
            previous = row
        }
        return best?.target
    }

    // MARK: Words

    static func matches(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let shorter = min(a.count, b.count)
        guard shorter >= 4 else { return false }
        let allowed = shorter >= 8 ? 2 : 1
        guard abs(a.count - b.count) <= allowed else { return false }
        return editDistance(Array(a), Array(b), limit: allowed) <= allowed
    }

    static func editDistance(_ a: [Character], _ b: [Character], limit: Int) -> Int {
        var row = Array(0...b.count)
        for i in 1...max(1, a.count) where !a.isEmpty {
            var next = [i] + [Int](repeating: 0, count: b.count)
            var smallest = i
            for j in stride(from: 1, through: b.count, by: 1) {
                next[j] = min(row[j] + 1, next[j - 1] + 1, row[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                smallest = min(smallest, next[j])
            }
            if smallest > limit { return limit + 1 }
            row = next
        }
        return row[b.count]
    }

    struct Token { let words: [String]; let range: Range<Int> }

    /// The words of `text`, normalized, each with its UTF-16 range (a number spelled out into
    /// several words shares its range).
    static func tokens(_ text: String) -> [Token] {
        var out: [Token] = []
        let units = Array(text.utf16)
        var i = 0
        func isWordUnit(_ u: UInt16) -> Bool {
            guard let s = Unicode.Scalar(u) else { return true }  // surrogates: part of a word
            return CharacterSet.alphanumerics.contains(s)
        }
        func isApostrophe(_ u: UInt16) -> Bool { u == 0x27 || u == 0x2019 }
        while i < units.count {
            guard isWordUnit(units[i]) else { i += 1; continue }
            let start = i
            while i < units.count {
                if isWordUnit(units[i]) { i += 1; continue }
                // Inside a word: it's, don't, 1,000 and 3.5 stay one token.
                if i + 1 < units.count, isWordUnit(units[i + 1]),
                   isApostrophe(units[i]) || ((units[i] == 0x2C || units[i] == 0x2E) && isDigit(units[i - 1]) && isDigit(units[i + 1])) {
                    i += 1; continue
                }
                break
            }
            let raw = String(utf16CodeUnits: Array(units[start..<i]), count: i - start)
            let words = normalize(raw)
            if !words.isEmpty { out.append(Token(words: words, range: start..<i)) }
        }
        return out
    }

    private static func isDigit(_ u: UInt16) -> Bool { u >= 0x30 && u <= 0x39 }

    static let sayings: [String: String] = ["mister": "mr", "missus": "mrs", "doctor": "dr", "saint": "st", "okay": "ok"]

    /// One raw token → its normalized words (several for a number).
    static func normalize(_ raw: String) -> [String] {
        var s = raw.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
        s.removeAll { $0 == "'" || $0 == "’" }
        if s.first?.isNumber == true {
            let digits = s.replacingOccurrences(of: ",", with: "")
            // 3.5 → three point five; 1st → first.
            if let dot = digits.firstIndex(of: "."), let whole = Int(digits[..<dot]) {
                return spell(whole) + ["point"] + digits[digits.index(after: dot)...].compactMap { $0.wholeNumberValue }.flatMap { spell($0) }
            }
            let number = digits.prefix { $0.isNumber }
            let suffix = digits.dropFirst(number.count)
            if let n = Int(number) {
                var words = spell(n)
                if ["st", "nd", "rd", "th"].contains(suffix), let last = words.popLast() { words.append(ordinal(last)) }
                return words
            }
        }
        return [sayings[s] ?? s]
    }

    static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
                       "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// A number as it's usually said: 1984 "nineteen eighty four", 2005 "two thousand five".
    static func spell(_ n: Int) -> [String] {
        if n < 20 { return [ones[max(0, n)]] }
        if n < 100 { return [tens[n / 10]] + (n % 10 == 0 ? [] : [ones[n % 10]]) }
        if n < 1000 { return [ones[n / 100], "hundred"] + (n % 100 == 0 ? [] : spell(n % 100)) }
        if n < 10000, n % 1000 != 0, !(2000..<2010).contains(n) {
            // Year style: 1984, 1905 (nineteen oh five), 1900 (nineteen hundred), 2024.
            let low = n % 100
            return spell(n / 100) + (low == 0 ? ["hundred"] : low < 10 ? ["oh", ones[low]] : spell(low))
        }
        if n < 1_000_000 { return spell(n / 1000) + ["thousand"] + (n % 1000 == 0 ? [] : spell(n % 1000)) }
        return String(n).compactMap { $0.wholeNumberValue }.map { ones[$0] }
    }

    static func ordinal(_ word: String) -> String {
        let irregular = ["one": "first", "two": "second", "three": "third", "five": "fifth", "eight": "eighth", "nine": "ninth", "twelve": "twelfth"]
        if let w = irregular[word] { return w }
        if word.hasSuffix("y") { return word.dropLast() + "ieth" }
        return word + "th"
    }
}
