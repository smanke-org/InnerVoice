using InnerVoice.Core;
using Xunit;

namespace InnerVoice.Core.Tests;

/// The Mac's TeleprompterFollowTests: the aligner fed with made-up recognizer output (partial
/// results grow word by word), and the Teleprompter's key rules.
public class VoiceFollowerTests
{
    static readonly string[] Script =
    [
        "The rain had not stopped for three days when Mara reached the harbor.",
        "“You’re late,” said Tom Hale, without looking up from the nets.",
        "She dropped her bag on the stones. In 1984 her father had stood on this same quay, and Mr. Pell had told him the boats would never come back.",
        "Nobody believed him then. Twenty years on, nobody remembered he had said it.",
    ];

    /// Feeds a transcript one word at a time, like partial results.
    static void Read(VoiceFollower f, string text)
    {
        var said = new List<string>();
        foreach (var word in text.Split(' '))
        {
            said.Add(word);
            f.Hear(string.Join(' ', said));
        }
    }

    static string At(VoiceFollower f, int offset = 0) => f.Words[f.Cursor + offset].Text;

    [Fact]
    public void FollowsAPlainReading()
    {
        var f = new VoiceFollower(Script);
        Read(f, "the rain had not stopped for three days");
        Assert.Equal(0, f.Paragraph);
        Assert.Equal("when", At(f));
        Read(f, "the rain had not stopped for three days when mara reached the harbor");
        Assert.Equal(1, f.Paragraph);
        Assert.Equal(VoiceFollower.FollowState.Following, f.State);
    }

    [Fact]
    public void NeedsTwoWordsInARowToMove()
    {
        var f = new VoiceFollower(Script);
        f.Hear("rain");
        Assert.Equal(0, f.Cursor);
        f.Hear("rain had");
        Assert.Equal(3, f.Cursor);
    }

    [Fact]
    public void SkippedWordsAndAdLibsKeepThePlace()
    {
        var f = new VoiceFollower(Script);
        Read(f, "the rain um sorry for three days when mara reached");
        Assert.Equal("the", At(f));
        Assert.Equal("harbor", At(f, 1));
        Assert.Equal(VoiceFollower.FollowState.Following, f.State);
    }

    [Fact]
    public void MisrecognitionsStillMatch()
    {
        var f = new VoiceFollower(Script, startParagraph: 1);
        Read(f, "your late said tom hail without lookin");
        Assert.Equal("up", At(f));
        Read(f, "your late said tom hail without lookin up from the nets");
        Assert.Equal(2, f.Paragraph);
    }

    [Fact]
    public void NumbersAndTitlesMatchTheirSpokenForm()
    {
        var f = new VoiceFollower(Script, startParagraph: 2);
        Read(f, "she dropped her bag on the stones in nineteen eighty four her father had stood");
        Assert.Equal("on", At(f));
        Read(f, "on this same quay and mister pell had told him");
        Assert.Equal("the", At(f));
        var g = new VoiceFollower(Script, startParagraph: 3);
        Read(g, "nobody believed him then 20 years on");
        Assert.Equal("nobody", At(g));
    }

    [Fact]
    public void ARetakeMovesBackWithinTheParagraph()
    {
        var f = new VoiceFollower(Script, startParagraph: 2);
        Read(f, "she dropped her bag on the stones in 1984 her father");
        int reached = f.Cursor;
        f.NewTask();
        Read(f, "she dropped her bag");
        Assert.True(f.Cursor < reached);
        Assert.Equal("on", At(f));
    }

    [Fact]
    public void RepeatedWordsDontJumpAhead()
    {
        var f = new VoiceFollower(Script, startParagraph: 3);
        Read(f, "nobody believed");
        Assert.Equal("him", At(f));
    }

    [Fact]
    public void GetsLostThenFindsThePlaceAgain()
    {
        var f = new VoiceFollower(Script);
        Read(f, "the rain had not");
        Read(f, "let me get some water and then we can go again from the top okay");
        Assert.Equal(VoiceFollower.FollowState.Lost, f.State);
        int lostAt = f.Cursor;
        f.NewTask();
        Read(f, "nobody believed him then");
        Assert.Equal(VoiceFollower.FollowState.Following, f.State);
        Assert.Equal(3, f.Paragraph);
        Assert.True(f.Cursor > lostAt);
    }

    [Fact]
    public void AManualNudgeIgnoresWhatWasHeardBefore()
    {
        var f = new VoiceFollower(Script);
        Read(f, "the rain had not stopped for three days");
        f.JumpToParagraph(1);
        f.Hear("the rain had not stopped for three days when");
        Assert.Equal(1, f.Paragraph);
        Read(f, "the rain had not stopped for three days when you're late said");
        Assert.Equal("tom", At(f));
    }

    [Fact]
    public void ReadOffsetsForTheHighlight()
    {
        var f = new VoiceFollower(Script);
        Assert.Equal(0, f.ReadOffset(0, 70));
        Read(f, "the rain had");
        Assert.Equal(13, f.ReadOffset(0, 70));
        Assert.Null(f.ReadOffset(1, 50));
        f.JumpToParagraph(2);
        Assert.Equal(50, f.ReadOffset(1, 50));
        Assert.Equal(0, f.FractionThroughParagraph);
    }

    [Fact]
    public void Normalizing()
    {
        Assert.Equal(["dont", "cafe", "one", "thousand", "three", "point", "five", "first", "twenty", "first"],
            VoiceFollower.Tokens("Don’t—café, 1,000 3.5 1st 21st").SelectMany(t => t.Words));
        Assert.Equal(["nineteen", "oh", "five"], VoiceFollower.Spell(1905));
        Assert.Equal(["two", "thousand", "five"], VoiceFollower.Spell(2005));
        Assert.Equal(["nineteen", "hundred"], VoiceFollower.Spell(1900));
        Assert.True(VoiceFollower.Matches("harbour", "harbor"));
        Assert.False(VoiceFollower.Matches("cat", "hat"));
        Assert.Equal([(1, 3), (6, 9)], VoiceFollower.Tokens("“Hi,” Tom").Select(t => (t.Start, t.End)));
    }

    [Fact]
    public void EmptyScriptsAndParagraphs()
    {
        var f = new VoiceFollower([]);
        Assert.False(f.Hear("anything at all here"));
        var g = new VoiceFollower(["", "* * *", "Hello there friend"], startParagraph: 1);
        Assert.Equal(2, g.Paragraph);
        Read(g, "hello there friend");
        Assert.Equal(g.Words.Count, g.Cursor);
        Assert.Equal(2, g.Paragraph);
    }
}

public class TeleprompterKeysTests
{
    static TeleprompterKeys.Action? Act(string key, int mods = 0, string next = "space", string back = "leftorup", TeleprompterKey? cn = null, TeleprompterKey? cb = null) =>
        TeleprompterKeys.ActionFor(key, mods, next, back, cn, cb);

    [Fact]
    public void DefaultsMatchTheOldKeys()
    {
        Assert.Equal(TeleprompterKeys.Action.Next, Act("Space"));
        Assert.Equal(TeleprompterKeys.Action.Next, Act("Right"));
        Assert.Equal(TeleprompterKeys.Action.Back, Act("Left"));
        Assert.Equal(TeleprompterKeys.Action.Back, Act("Up"));
        Assert.Equal(TeleprompterKeys.Action.Back, Act("Prior"));
        Assert.Null(Act("Enter"));
        Assert.Null(Act("Space", TeleprompterKeys.Control));
    }

    [Fact]
    public void Choices()
    {
        Assert.Equal(TeleprompterKeys.Action.Next, Act("Return", next: "return", back: "none"));
        Assert.Null(Act("Left", back: "none"));
        Assert.Null(Act("Space", next: "return"));
        Assert.Equal(TeleprompterKeys.Action.Next, Act("Next", next: "pagedown"));
    }

    [Fact]
    public void RecordedKeys()
    {
        var f13 = new TeleprompterKey("F13", 0, TeleprompterKeys.KeyName("F13", 0));
        Assert.Equal("F13", f13.Name);
        var altB = new TeleprompterKey("B", TeleprompterKeys.Alt, TeleprompterKeys.KeyName("B", TeleprompterKeys.Alt));
        Assert.Equal("Alt+B", altB.Name);
        Assert.Equal(TeleprompterKeys.Action.Next, Act("F13", next: "custom", back: "custom", cn: f13, cb: altB));
        Assert.Equal(TeleprompterKeys.Action.Back, Act("B", TeleprompterKeys.Alt, "custom", "custom", f13, altB));
        Assert.Null(Act("B", 0, "custom", "custom", f13, altB));
        Assert.Null(Act("Space", 0, "custom", "custom", f13, altB));
        Assert.Equal("F13", TeleprompterKeys.NextName("custom", f13));
        Assert.Null(TeleprompterKeys.BackName("none", null));
        Assert.Equal("Left or Up Arrow", TeleprompterKeys.BackName("leftorup", null));
    }

    [Fact]
    public void Refusals()
    {
        Assert.NotNull(TeleprompterKeys.Refusal("B", TeleprompterKeys.Control, "leftorup", null, recordingNext: true));
        Assert.NotNull(TeleprompterKeys.Refusal("Left", 0, "leftorup", null, recordingNext: true));
        Assert.Null(TeleprompterKeys.Refusal("F13", 0, "leftorup", null, recordingNext: true));
        Assert.NotNull(TeleprompterKeys.Refusal("Space", 0, "space", null, recordingNext: false));
        Assert.Null(TeleprompterKeys.Refusal("Right", 0, "space", null, recordingNext: false));
        var rightBack = new TeleprompterKey("Right", 0, "Right Arrow");
        Assert.Equal(TeleprompterKeys.Action.Back, Act("Right", back: "custom", cb: rightBack));
    }
}

/// Windows only: the phrases Follow My Voice steers the recognizer with.
public class ScriptPhrasesTests
{
    static readonly string[] Script =
    [
        "“You’re late,” said Tom Hale.",
        "In 1984 her father had stood on this same quay.",
    ];

    [Fact]
    public void PhrasesAreTheTextAsSaidFromThePlace()
    {
        var f = new VoiceFollower(Script);
        var phrases = ScriptPhrases.Build(f, Script);
        Assert.Equal("You’re late said", phrases[0]);
        Assert.Contains("Hale In nineteen", phrases);
        Assert.Contains("nineteen eighty four", phrases);
        Assert.Contains("eighty four her", phrases);
        Assert.DoesNotContain(phrases, p => p.Any(char.IsAsciiDigit) || p.Contains('“') || p.Contains(','));
        Assert.Equal(phrases.Count, phrases.Distinct().Count());
    }

    [Fact]
    public void TheWindowFollowsThePlace()
    {
        var long_ = Enumerable.Range(0, 30).Select(i => string.Join(' ', Enumerable.Range(0, 20).Select(j => $"w{i}x{j}"))).ToArray();
        var f = new VoiceFollower(long_, startParagraph: 20);
        var phrases = ScriptPhrases.Build(f, long_);
        Assert.StartsWith("w19x0 ", phrases[0]);   // 20 words behind the place
        Assert.True(phrases.Count <= ScriptPhrases.Behind + ScriptPhrases.Ahead);
        Assert.DoesNotContain(phrases, p => p.StartsWith("w0x"));
        Assert.False(ScriptPhrases.NeedsRebuild(400, 420));
        Assert.True(ScriptPhrases.NeedsRebuild(400, 460));
    }
}
