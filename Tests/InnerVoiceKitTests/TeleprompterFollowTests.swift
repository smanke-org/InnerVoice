import Testing
@testable import InnerVoiceKit

/// Follow My Voice: the aligner fed with made-up recognizer output (partial results grow word
/// by word, as the recognizer's do), and the Teleprompter's key rules.
@Suite struct VoiceFollowerTests {
    static let script = [
        "The rain had not stopped for three days when Mara reached the harbor.",
        "\u{201C}You\u{2019}re late,\u{201D} said Tom Hale, without looking up from the nets.",
        "She dropped her bag on the stones. In 1984 her father had stood on this same quay, and Mr. Pell had told him the boats would never come back.",
        "Nobody believed him then. Twenty years on, nobody remembered he had said it.",
    ]

    /// Feeds a transcript one word at a time, like partial results.
    static func read(_ f: inout VoiceFollower, _ text: String) {
        var said: [Substring] = []
        for word in text.split(separator: " ") {
            said.append(word)
            f.hear(said.joined(separator: " "))
        }
    }

    @Test func followsAPlainReading() {
        var f = VoiceFollower(paragraphs: Self.script)
        Self.read(&f, "the rain had not stopped for three days")
        #expect(f.paragraph == 0)
        #expect(f.words[f.cursor].text == "when")
        Self.read(&f, "the rain had not stopped for three days when mara reached the harbor")
        #expect(f.paragraph == 1, "the last word of a paragraph moves on to the next")
        #expect(f.state == .following)
    }

    @Test func needsTwoWordsInARowToMove() {
        var f = VoiceFollower(paragraphs: Self.script)
        f.hear("rain")
        #expect(f.cursor == 0, "one word is not enough")
        f.hear("rain had")
        #expect(f.cursor == 3)
    }

    @Test func skippedWordsAndAdLibsKeepThePlace() {
        var f = VoiceFollower(paragraphs: Self.script)
        f.newTask()
        // Skips "had not stopped", adds "um, sorry", then carries on.
        Self.read(&f, "the rain um sorry for three days when mara reached")
        #expect(f.words[f.cursor].text == "the")
        #expect(f.words[f.cursor + 1].text == "harbor")
        #expect(f.state == .following)
    }

    @Test func misrecognitionsStillMatch() {
        var f = VoiceFollower(paragraphs: Self.script, startParagraph: 1)
        // "you're" heard as "your", "Hale" as "hail", "looking" as "lookin".
        Self.read(&f, "your late said tom hail without lookin")
        #expect(f.words[f.cursor].text == "up", "a wrong word inside a run still counts")
        Self.read(&f, "your late said tom hail without lookin up from the nets")
        #expect(f.paragraph == 2)
    }

    @Test func numbersAndTitlesMatchTheirSpokenForm() {
        var f = VoiceFollower(paragraphs: Self.script, startParagraph: 2)
        Self.read(&f, "she dropped her bag on the stones in nineteen eighty four her father had stood")
        #expect(f.words[f.cursor].text == "on")
        Self.read(&f, "on this same quay and mister pell had told him")
        #expect(f.words[f.cursor].text == "the")
        var g = VoiceFollower(paragraphs: Self.script, startParagraph: 3)
        Self.read(&g, "nobody believed him then 20 years on")
        #expect(g.words[g.cursor].text == "nobody")
    }

    @Test func aRetakeMovesBackWithinTheParagraph() {
        var f = VoiceFollower(paragraphs: Self.script, startParagraph: 2)
        Self.read(&f, "she dropped her bag on the stones in 1984 her father")
        let reached = f.cursor
        f.newTask()
        Self.read(&f, "she dropped her bag")
        #expect(f.cursor < reached, "reading it again moves the place back")
        #expect(f.words[f.cursor].text == "on")
    }

    @Test func repeatedWordsDontJumpAhead() {
        // "nobody" appears twice in the paragraph; reading the start must not leap to the second.
        var f = VoiceFollower(paragraphs: Self.script, startParagraph: 3)
        Self.read(&f, "nobody believed")
        #expect(f.words[f.cursor].text == "him")
    }

    @Test func getsLostThenFindsThePlaceAgain() {
        var f = VoiceFollower(paragraphs: Self.script)
        Self.read(&f, "the rain had not")
        Self.read(&f, "let me get some water and then we can go again from the top okay")
        #expect(f.state == .lost)
        let lostAt = f.cursor
        f.newTask()
        // Picks up two paragraphs on, beyond the normal window.
        Self.read(&f, "nobody believed him then")
        #expect(f.state == .following)
        #expect(f.paragraph == 3)
        #expect(f.cursor > lostAt)
    }

    @Test func aManualNudgeIgnoresWhatWasHeardBefore() {
        var f = VoiceFollower(paragraphs: Self.script)
        Self.read(&f, "the rain had not stopped for three days")
        f.jump(toParagraph: 1)
        // The same transcript grows by one word; its old words must not pull the place back.
        f.hear("the rain had not stopped for three days when")
        #expect(f.paragraph == 1)
        Self.read(&f, "the rain had not stopped for three days when you're late said")
        #expect(f.words[f.cursor].text == "tom")
    }

    @Test func readOffsetsForTheHighlight() {
        var f = VoiceFollower(paragraphs: Self.script)
        #expect(f.readOffset(inParagraph: 0, length: 70) == 0)
        Self.read(&f, "the rain had")
        #expect(f.readOffset(inParagraph: 0, length: 70) == 13, "up to “not”")
        #expect(f.readOffset(inParagraph: 1, length: 50) == nil)
        f.jump(toParagraph: 2)
        #expect(f.readOffset(inParagraph: 1, length: 50) == 50)
        #expect(f.fractionThroughParagraph == 0)
    }

    @Test func normalizing() {
        #expect(VoiceFollower.tokens("Don\u{2019}t—café, 1,000 3.5 1st 21st").flatMap(\.words)
            == ["dont", "cafe", "one", "thousand", "three", "point", "five", "first", "twenty", "first"])
        #expect(VoiceFollower.spell(1905) == ["nineteen", "oh", "five"])
        #expect(VoiceFollower.spell(2005) == ["two", "thousand", "five"])
        #expect(VoiceFollower.spell(1900) == ["nineteen", "hundred"])
        #expect(VoiceFollower.matches("harbour", "harbor"))
        #expect(!VoiceFollower.matches("cat", "hat"), "short words must be exact")
        let ranges = VoiceFollower.tokens("“Hi,” Tom").map(\.range)
        #expect(ranges == [1..<3, 6..<9])
    }

    @Test func emptyScriptsAndParagraphs() {
        var f = VoiceFollower(paragraphs: [])
        let moved = f.hear("anything at all here")
        #expect(!moved)
        var g = VoiceFollower(paragraphs: ["", "* * *", "Hello there friend"], startParagraph: 1)
        #expect(g.paragraph == 2)
        Self.read(&g, "hello there friend")
        #expect(g.cursor == g.words.count)
        #expect(g.paragraph == 2)
    }
}

@Suite struct TeleprompterKeysTests {
    @Test func defaultsMatchTheOldKeys() {
        func act(_ code: UInt16, _ mods: UInt = 0) -> TeleprompterKeys.Action? {
            TeleprompterKeys.action(keyCode: code, modifiers: mods, next: "space", back: "leftup", customNext: nil, customBack: nil)
        }
        #expect(act(TeleprompterKeys.space) == .next)
        #expect(act(TeleprompterKeys.right) == .next)
        #expect(act(TeleprompterKeys.left) == .back)
        #expect(act(TeleprompterKeys.up) == .back)
        #expect(act(TeleprompterKeys.pageUp) == .back)
        #expect(act(TeleprompterKeys.returnKey) == nil)
        #expect(act(TeleprompterKeys.space, TeleprompterKeys.command) == nil, "⌘Space is someone else's")
        // Arrow keys carry the numeric-pad and function flags.
        #expect(act(TeleprompterKeys.left, 1 << 21 | 1 << 23) == .back)
    }

    @Test func choices() {
        let ret = TeleprompterKeys.action(keyCode: TeleprompterKeys.enter, modifiers: 0, next: "return", back: "none", customNext: nil, customBack: nil)
        #expect(ret == .next, "keypad Enter counts as Return")
        let noBack = TeleprompterKeys.action(keyCode: TeleprompterKeys.left, modifiers: 0, next: "space", back: "none", customNext: nil, customBack: nil)
        #expect(noBack == nil)
        let spaceWhenReturn = TeleprompterKeys.action(keyCode: TeleprompterKeys.space, modifiers: 0, next: "return", back: "leftup", customNext: nil, customBack: nil)
        #expect(spaceWhenReturn == nil, "Space types nothing and does nothing once Return is the key")
    }

    @Test func recordedKeys() {
        let f13 = TeleprompterKey(keyCode: 105, name: TeleprompterKeys.keyName(keyCode: 105, modifiers: 0, characters: nil))
        #expect(f13.name == "F13")
        let optB = TeleprompterKey(keyCode: 11, modifiers: TeleprompterKeys.option | 1 << 8, name: TeleprompterKeys.keyName(keyCode: 11, modifiers: TeleprompterKeys.option, characters: "b"))
        #expect(optB.name == "⌥B")
        #expect(TeleprompterKey(stored: optB.stored) == optB)
        func act(_ code: UInt16, _ mods: UInt = 0) -> TeleprompterKeys.Action? {
            TeleprompterKeys.action(keyCode: code, modifiers: mods, next: "custom", back: "custom", customNext: f13, customBack: optB)
        }
        #expect(act(105) == .next)
        #expect(act(11, TeleprompterKeys.option) == .back)
        #expect(act(11) == nil, "B alone isn't the back key")
        #expect(act(TeleprompterKeys.space) == nil)
        #expect(TeleprompterKeys.name(next: "custom", custom: f13) == "F13")
        #expect(TeleprompterKeys.name(back: "none", custom: nil) == nil)
    }

    @Test func refusals() {
        #expect(TeleprompterKeys.refusal(keyCode: 11, modifiers: TeleprompterKeys.command, otherChoice: "leftup", otherCustom: nil, recordingNext: true) != nil)
        #expect(TeleprompterKeys.refusal(keyCode: TeleprompterKeys.left, modifiers: 0, otherChoice: "leftup", otherCustom: nil, recordingNext: true) != nil)
        #expect(TeleprompterKeys.refusal(keyCode: 105, modifiers: 0, otherChoice: "leftup", otherCustom: nil, recordingNext: true) == nil)
        #expect(TeleprompterKeys.refusal(keyCode: TeleprompterKeys.space, modifiers: 0, otherChoice: "space", otherCustom: nil, recordingNext: false) != nil)
        // Right Arrow can become the back key when it isn't the chosen next key.
        #expect(TeleprompterKeys.refusal(keyCode: TeleprompterKeys.right, modifiers: 0, otherChoice: "space", otherCustom: nil, recordingNext: false) == nil)
        let rightBack = TeleprompterKey(keyCode: TeleprompterKeys.right, name: "Right Arrow")
        #expect(TeleprompterKeys.action(keyCode: TeleprompterKeys.right, modifiers: 0, next: "space", back: "custom", customNext: nil, customBack: rightBack) == .back)
    }
}
