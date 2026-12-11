using System.Text.Json.Nodes;
using InnerVoice.Core.Import;

namespace InnerVoice.Core.Tests;

/// Ports of the Mac's Tests/InnerVoiceKitTests/UnfamiliarAndEditTests.swift (1.2.7).
public class ColorMathTests
{
    [Fact]
    public void HexAndSpacesRoundTrip()
    {
        Assert.Equal("#AABBCC", ColorMath.NormalizedHex("#abc"));
        Assert.Equal("#3B82F6", ColorMath.NormalizedHex("3b82f6"));
        Assert.Null(ColorMath.NormalizedHex("nope"));
        var c = ColorMath.Rgb("#3B82F6")!.Value;
        var hsb = ColorMath.Hsb(c);
        Assert.Equal("#3B82F6", ColorMath.Hex(ColorMath.FromHsb(hsb.Hue, hsb.Saturation, hsb.Brightness)));
        var hsl = ColorMath.Hsl(c);
        Assert.Equal("#3B82F6", ColorMath.Hex(ColorMath.FromHsl(hsl.Hue, hsl.Saturation, hsl.Lightness)));
    }

    [Fact]
    public void DeltaEMatchesReference()
    {
        Assert.True(ColorMath.DeltaE("#3B82F6", "#3B82F6")!.Value < 0.001);
        Assert.True(ColorMath.DeltaE("#3B82F6", "#3C83F7")!.Value < 1);
        Assert.True(ColorMath.DeltaE("#3B82F6", "#22C55E")!.Value > 30);
        Assert.True(ColorMath.DeltaE("#000000", "#FFFFFF")!.Value > 99);
    }

    [Fact]
    public void TooCloseAndDistinct()
    {
        var others = new[] { ("Amara", "#3B82F6"), ("Kofi", "#22C55E") };
        Assert.Equal("Amara", ColorMath.TooCloseNeighbor("#3D84F4", others)?.Name);
        Assert.Null(ColorMath.TooCloseNeighbor("#A855F7", others));
        var used = new[] { "#3B82F6", "#22C55E", "#A855F7", "#F59E0B" };
        var s = ColorMath.SuggestDistinct(used);
        Assert.False(CharacterPalette.IsTooRed(s));
        Assert.All(used, u => Assert.True(ColorMath.DeltaE(s, u)!.Value > ColorMath.TooClose));
    }

    [Fact]
    public void Grids()
    {
        var cells = ColorMath.Honeycomb();
        Assert.Equal(127, cells.Count);
        Assert.Equal("#FFFFFF", cells.First(c => c.Q == 0 && c.R == 0).Hex);
        Assert.True(cells.Select(c => c.Hex).Distinct().Count() > 100);
        Assert.Equal(7, ColorMath.BasicGrid().Count);
        Assert.Equal(9, ColorMath.Grays().Count);
        Assert.Equal("#000000", ColorMath.Grays()[^1]);
    }

    /// Values printed by the Mac's ColorMath.swift (swiftc, 2026-12-10).
    [Fact]
    public void SameColorsAsTheMac()
    {
        Assert.Equal("#E68F39", ColorMath.SuggestDistinct([]));
        Assert.Equal("#6DE7F2", ColorMath.SuggestDistinct(["#3B82F6", "#22C55E", "#A855F7", "#F59E0B"]));
        Assert.Equal("#D7E639", ColorMath.SuggestDistinct(["#3B82F6"]));
        Assert.Equal("98cf0ae36e68f6a6e296cdb155efd9d3a1a98e6b", Sha1(string.Concat(ColorMath.Honeycomb().Select(c => c.Hex))));
        Assert.Equal("14e00f5d6b496139c7541466f55d9935441e0b64", Sha1(string.Concat(ColorMath.BasicGrid().SelectMany(r => r))));
        Assert.Equal(55.722339, ColorMath.DeltaE("#3B82F6", "#22C55E")!.Value, 5);
    }

    static string Sha1(string s) =>
        Convert.ToHexStringLower(System.Security.Cryptography.SHA1.HashData(System.Text.Encoding.UTF8.GetBytes(s)));

    [Fact]
    public void RoundsHalfAwayFromZeroLikeSwift()
    {
        // 0.5/255 steps: Swift's rounded() goes away from zero, not to even.
        Assert.Equal("#808080", ColorMath.Hex(new ColorMath.RGB(127.5 / 255, 127.5 / 255, 127.5 / 255)));
        Assert.Equal("#FF0000", ColorMath.Hex(ColorMath.FromHsb(0, 1, 1)));
    }
}

public class UnfamiliarWordsTests
{
    static Project Book(string text)
    {
        var chapters = new List<Chapter> { new("One", text.Split('\n').Select(t => new Paragraph(t)).ToList()) };
        return ProjectBuilder.Make(new ImportedBook("Test", "", chapters), "t.md");
    }

    static readonly HashSet<string> Known = ["the", "walked", "to", "and", "said", "she", "spirit", "of", "is", "here", "with", "everyone", "felt", "they", "in", "village"];

    [Fact]
    public void FindsSingleLowercaseForeignWords()
    {
        var p = Book("They walked to Nairobi and felt ubuntu in the village.\nThe spirit of Nairobi is here with everyone.");
        UnfamiliarWords.Refresh(p, Known.Contains);
        var terms = p.Pronunciations.Select(x => x.Term).ToHashSet();
        Assert.Contains("ubuntu", terms);
        Assert.Contains("Nairobi", terms);
        // The older finder still wants a lowercase word twice.
        var q = Book("They walked to Nairobi and felt ubuntu in the village.\nThe spirit of Nairobi is here with everyone.");
        PronunciationFinder.Refresh(q, Known.Contains);
        Assert.DoesNotContain("ubuntu", q.Pronunciations.Select(x => x.Term));
    }

    [Fact]
    public void MarkedAndRanges()
    {
        var p = Book("They walked to Nairobi and felt ubuntu.");
        UnfamiliarWords.Refresh(p, Known.Contains);
        Assert.Equal(UnfamiliarWordsMode.Ai, p.Settings.UnfamiliarMode);
        Assert.Equal(new HashSet<string> { "Nairobi", "ubuntu" }, UnfamiliarWords.Marked(p).Select(x => x.Term).ToHashSet());
        p.Settings.UnfamiliarWords = UnfamiliarWordsMode.Off;
        Assert.Empty(UnfamiliarWords.Marked(p));
        var r = UnfamiliarWords.Ranges(["Nairobi"], "In Nairobi’s streets, not Nairobis or xNairobi.");
        Assert.Single(r);
        Assert.Equal(new TextSpan(3, 7), r[0]);
    }

    [Fact]
    public void AiAnswersApply()
    {
        var p = Book("They walked to Nairobi and felt ubuntu.");
        UnfamiliarWords.Refresh(p, Known.Contains);
        var chunks = UnfamiliarPrompt.Chunks(p, new BookIndex(p));
        Assert.Single(chunks);
        Assert.Contains("[W1]", chunks[0].Messages[1].Content);
        Assert.Contains("English (United States)", chunks[0].Messages[0].Content);
        var ids = chunks[0].Labels.OrderBy(kv => kv.Key, StringComparer.Ordinal).ToList();
        string NameOf(Guid id) => p.Pronunciations.First(x => x.Id == id).Term;
        var reply = "Sure: {\"words\":[" + string.Join(",", ids.Select(kv => NameOf(kv.Value) == "ubuntu"
            ? $"{{\"id\":\"{kv.Key}\",\"unfamiliar\":true,\"origin\":\"Zulu\",\"sayItAs\":\"oo-BOON-too\"}}"
            : $"{{\"id\":\"{kv.Key}\",\"unfamiliar\":false,\"origin\":\"\",\"sayItAs\":\"\"}}")) + "]}";
        var answers = UnfamiliarPrompt.Parse(reply, chunks[0])!;
        Assert.Equal(1, UnfamiliarPrompt.Apply(answers, p));
        var u = p.Pronunciations.First(x => x.Term == "ubuntu");
        Assert.True(u.Origin == "Zulu" && u.SayItAs == "oo-BOON-too" && !u.Confirmed);
        Assert.True(p.Pronunciations.First(x => x.Term == "Nairobi").Dismissed);
        Assert.Empty(UnfamiliarPrompt.Chunks(p, new BookIndex(p)));
    }

    [Fact]
    public void SettingsAndOriginSurviveCoding()
    {
        var p = Book("They walked to Nairobi.");
        p.Settings.BookLanguage = "en_KE";
        p.Settings.UnfamiliarWords = UnfamiliarWordsMode.Dictionary;
        p.Pronunciations = [new Pronunciation { Term = "Nairobi", Origin = "Maasai" }];
        var back = ProjectJson.Decode(ProjectJson.Encode(p));
        Assert.True(back.Settings.Language == "en_KE" && back.Settings.UnfamiliarMode == UnfamiliarWordsMode.Dictionary);
        Assert.Equal("Maasai", back.Pronunciations[0].Origin);
        // Copies (undo snapshots) keep them too.
        var copy = p.Copy();
        Assert.Equal("en_KE", copy.Settings.BookLanguage);
        Assert.Equal("Maasai", copy.Pronunciations[0].Origin);
    }

    [Fact]
    public void MacShapedJsonLoadsAndSavesTheNewKeys()
    {
        var p = Book("She walked teh long way home.");
        var para = p.Chapters[0].Paragraphs[0].Id.ToString().ToUpperInvariant();
        var json = JsonNode.Parse(ProjectJson.Encode(p))!.AsObject();
        json["textEdits"] = JsonNode.Parse($$"""
            [{"after":"She walked the long way home.","before":"She walked teh long way home.","date":786000000.5,"id":"0E1C2A3B-4D5E-4F60-8172-93A4B5C6D7E8","paragraphID":"{{para}}"}]
            """);
        json["settings"]!["bookLanguage"] = "en_ZA";
        json["settings"]!["unfamiliarWords"] = "dictionary";
        json["pronunciations"] = JsonNode.Parse("""
            [{"addedByUser":false,"confirmed":false,"dismissed":false,"id":"11111111-2222-4333-8444-555555555555","notes":"","occurrences":1,"origin":"Zulu","sayItAs":"","term":"ubuntu"}]
            """);
        var loaded = ProjectJson.Decode(System.Text.Encoding.UTF8.GetBytes(json.ToJsonString()));
        Assert.Equal("en_ZA", loaded.Settings.BookLanguage);
        Assert.Equal(UnfamiliarWordsMode.Dictionary, loaded.Settings.UnfamiliarWords);
        Assert.Equal("Zulu", loaded.Pronunciations[0].Origin);
        var e = Assert.Single(loaded.TextEdits!);
        Assert.Equal(786000000.5, e.Date.Seconds);
        Assert.Null(e.Extra);
        Assert.False(loaded.Settings.Extra?.ContainsKey("bookLanguage") ?? false);
        Assert.False(loaded.Extra?.ContainsKey("textEdits") ?? false);

        var saved = JsonNode.Parse(ProjectJson.Encode(loaded))!;
        Assert.Equal("en_ZA", (string?)saved["settings"]!["bookLanguage"]);
        Assert.Equal("dictionary", (string?)saved["settings"]!["unfamiliarWords"]);
        Assert.Equal("Zulu", (string?)saved["pronunciations"]![0]!["origin"]);
        var edit = saved["textEdits"]![0]!.AsObject();
        Assert.Equal(["after", "before", "date", "id", "paragraphID"], edit.Select(kv => kv.Key).ToArray());
        Assert.Equal(786000000.5, (double)edit["date"]!);
        Assert.Equal("0E1C2A3B-4D5E-4F60-8172-93A4B5C6D7E8", (string?)edit["id"]);
        Assert.Equal(para, (string?)edit["paragraphID"]);

        // Left out when there are none, like the Mac writes nil.
        var plain = JsonNode.Parse(ProjectJson.Encode(Book("Hello.")))!.AsObject();
        Assert.False(plain.ContainsKey("textEdits"));
        Assert.False(plain["settings"]!.AsObject().ContainsKey("bookLanguage"));
        Assert.False(plain["settings"]!.AsObject().ContainsKey("unfamiliarWords"));
    }
}

public class TextEditTests
{
    static Project Book()
    {
        var text = "“Come here,” said Tom. “Now.”\nShe walked teh long way home.";
        var chapters = new List<Chapter> { new("One", text.Split('\n').Select(t => new Paragraph(t)).ToList()) };
        return ProjectBuilder.Make(new ImportedBook("Test", "", chapters), "t.md");
    }

    [Fact]
    public void EditAndRevertKeepLines()
    {
        var p = Book();
        var para = p.Chapters[0].Paragraphs[1];
        Assert.Null(TextEdits.Edit(para.Id, "She walked the long way home.", p, out var e));
        Assert.Equal("She walked the long way home.", p.Chapters[0].Paragraphs[1].Text);
        Assert.Single(p.TextEdits!);
        Assert.Equal(TextEdits.Refusal.Unchanged, TextEdits.Edit(para.Id, "She walked the long way home.", p, out _));
        Assert.Equal(TextEdits.Refusal.Empty, TextEdits.Edit(para.Id, "  ", p, out _));
        Assert.Null(TextEdits.Revert(e!, p));
        Assert.Equal("She walked teh long way home.", p.Chapters[0].Paragraphs[1].Text);
        Assert.Null(p.TextEdits);
    }

    [Fact]
    public void RefusesHeadingsAndMissingParagraphs()
    {
        var p = Book();
        p.Chapters[0].Paragraphs.Insert(0, new Paragraph("One", ParagraphStyle.Heading));
        Assert.Equal(TextEdits.Refusal.NotEditable, TextEdits.Edit(p.Chapters[0].Paragraphs[0].Id, "Two", p, out _));
        Assert.Equal(TextEdits.Refusal.NotFound, TextEdits.Edit(Guid.NewGuid(), "Two", p, out _));
    }

    [Fact]
    public void EditInsideDialogueKeepsTheNarratorsSpeaker()
    {
        var p = Book();
        var first = p.Chapters[0].Paragraphs[0];
        var tom = new BookCharacter("Tom", "#3B82F6");
        p.Characters.Add(tom);
        foreach (var l in p.Lines.Where(l => l.ParagraphID == first.Id)) { l.SpeakerID = tom.Id; l.Source = AssignmentSource.User; }
        int before = p.Lines.Count(l => l.ParagraphID == first.Id);
        Assert.Null(TextEdits.Edit(first.Id, "“Come here,” said Tom. “Right now.”", p, out _));
        var after = p.Lines.Where(l => l.ParagraphID == first.Id).ToList();
        Assert.Equal(before, after.Count);
        Assert.All(after, l => Assert.True(l.SpeakerID == tom.Id && l.Source == AssignmentSource.User));
    }

    [Fact]
    public void EditThatWouldLoseYourLineIsRefused()
    {
        var p = Book();
        var first = p.Chapters[0].Paragraphs[0];
        var tom = new BookCharacter("Tom", "#3B82F6");
        p.Characters.Add(tom);
        foreach (var l in p.Lines.Where(l => l.ParagraphID == first.Id)) { l.SpeakerID = tom.Id; l.Source = AssignmentSource.User; }
        Assert.Equal(TextEdits.Refusal.WouldLoseYourLine, TextEdits.Edit(first.Id, "Come here, said Tom. Now.", p, out _));
        Assert.Equal("“Come here,” said Tom. “Now.”", p.Chapters[0].Paragraphs[0].Text);
        Assert.Null(p.TextEdits);
    }

    [Fact]
    public void NarrowestChange()
    {
        Assert.Equal(("c", "h"), TextEdits.Narrowest("the cat sat", "the hat sat"));
        var (o, r) = TextEdits.Narrowest("a a a", "a b a");
        Assert.Equal("a b a", ReplaceFirst("a a a", o, r));
        var (o2, r2) = TextEdits.Narrowest("abc", "abcd");
        Assert.Equal("abcd", ReplaceFirst("abc", o2, r2));
        var (o3, r3) = TextEdits.Narrowest("smile 😀 now", "smile 😃 now");
        Assert.Equal("smile 😃 now", ReplaceFirst("smile 😀 now", o3, r3));
        Assert.Equal(2, o3.Length);
    }

    [Fact]
    public void RevertAllPutsEveryParagraphBack()
    {
        var p = Book();
        var para = p.Chapters[0].Paragraphs[1];
        Assert.Null(TextEdits.Edit(para.Id, "She walked the long way home.", p, out _));
        Assert.Null(TextEdits.Edit(para.Id, "She walked the long way home again.", p, out _));
        Assert.Equal(2, p.TextEdits!.Count);
        Assert.Equal(0, TextEdits.RevertAll(p));
        Assert.Equal("She walked teh long way home.", p.Chapters[0].Paragraphs[1].Text);
        Assert.Null(p.TextEdits);
    }

    static string ReplaceFirst(string s, string find, string with)
    {
        int at = s.IndexOf(find, StringComparison.Ordinal);
        return s[..at] + with + s[(at + find.Length)..];
    }
}
