using System.Text;
using InnerVoice.Core;
using InnerVoice.Core.AI;
using InnerVoice.Core.Import;

namespace InnerVoice.Core.Tests;

/// Gender-focused tagging (the Mac's GenderTaggingTests): Narrator + Two Voices asks the AI
/// mainly for each line's gender.
public class GenderTaggingTests
{
    static ImportedBook Book(params string[] paragraphs) =>
        new("Test", "", [new Chapter("Chapter 1", paragraphs.Select(t => new Paragraph(t, ParagraphStyle.Body, null)).ToList())]);

    static string Prompt(Project p) => AttributionPrompt.Chunks(p, new BookIndex(p), 0)[0].Messages[^1].Content;

    [Fact]
    public void NarratorPlusTwoVoicesAsksMainlyForGender()
    {
        var p = ProjectBuilder.Make(Book("“Hi,” said Tom.", "“Who's there?”", "“Me.”"), "t");
        p.Characters.First(c => c.Name == "Tom").Gender = CharacterGender.Male;
        var full = Prompt(p);
        Assert.DoesNotContain("one voice for every man", full);
        Assert.DoesNotContain("Tom (a man)", full);

        p.Settings.CastingStyle = CastingStyle.Shared;
        Assert.True(p.Settings.TagsForGender && !p.Settings.TagsForCharacters);
        var gender = Prompt(p);
        Assert.Contains("one voice for every man and one for every woman", gender);
        Assert.Contains("Tom (a man)", gender);
        // The paragraph comes after the cast (and any hints), before the passage.
        Assert.True(gender.IndexOf("one voice for every man", StringComparison.Ordinal) < gender.IndexOf("Passage from", StringComparison.Ordinal));
        Assert.Contains("speaker's gender: high when it must be a man (or a woman) even if you can't tell which one.\n\nPassage from", gender);
    }

    [Fact]
    public void AliasesAndGenderShareTheParentheses()
    {
        var p = ProjectBuilder.Make(Book("“Hi,” said Tom.", "“Who's there?”"), "t");
        var tom = p.Characters.First(c => c.Name == "Tom");
        tom.Gender = CharacterGender.Male;
        tom.Aliases = ["Tommy"];
        p.Settings.CastingStyle = CastingStyle.Shared;
        Assert.Contains("Tom (also Tommy; a man)", Prompt(p));
        tom.Gender = CharacterGender.Other;
        Assert.Contains("Tom (also Tommy)", Prompt(p));
        Assert.DoesNotContain("Tom (also Tommy;", Prompt(p));
    }

    [Fact]
    public void StylesThatGiveCharactersTheirOwnVoicesTagForCharacters()
    {
        var s = new ProjectSettings();
        Assert.True(s.TagsForCharacters);
        foreach (var style in new[] { CastingStyle.FullCast, CastingStyle.FirstPerson })
        {
            s.CastingStyle = style;
            Assert.True(s.TagsForCharacters && !s.TagsForGender);
        }
        s.CastingStyle = CastingStyle.OneVoice;
        Assert.True(!s.TagsForCharacters && !s.TagsForGender);
    }

    [Fact]
    public void TheFlagIsSavedUnderTheMacsName()
    {
        var p = ProjectBuilder.Make(Book("“Hi,” said Tom."), "t");
        p.Settings.TaggedForGender = true;
        var json = Encoding.UTF8.GetString(ProjectJson.Encode(p));
        Assert.Contains("\"taggedForGender\":true", json.Replace(" ", ""));
        Assert.DoesNotContain("tagsForGender", json);
        Assert.DoesNotContain("tagsForCharacters", json);
        Assert.True(ProjectJson.Decode(ProjectJson.Encode(p)).Settings.TaggedForGender);
    }
}
