using InnerVoice.Core.Import;

namespace InnerVoice.Core.Tests;

public class PdfPageImageTests
{
    static PdfReader.Rect R(double x, double y, double w, double h) => new(x, y, w, h);

    [Fact]
    public void LinesKeepTheirPlaceAndTakeTheImagesWords()
    {
        var lines = new List<PdfReader.PdfLine>
        {
            new("-ulian bated when his people called him jMr. Harlow.—", R(72, 700, 400, 14), 0, 12, [], false),
            new("“Fine,” she said.", R(72, 680, 120, 14), 0, 12, [], false),
            new("Nothing read here", R(72, 660, 200, 14), 0, 12, [], false),
        };
        var ocr = new Dictionary<int, IReadOnlyList<PdfReader.OcrLine>>
        {
            [0] =
            [
                new("Julian hated when his people called", R(71, 701, 250, 13)),
                new("him \"Mr. Harlow.\"", R(330, 701, 140, 13)),
                new("ỗWhat is itạshe asked. *Look", R(72, 681, 200, 13)),
            ],
        };
        var result = PdfReader.WordsFromImages(lines, ocr);
        Assert.Equal("Julian hated when his people called him “Mr. Harlow.”", result[0].Text);
        Assert.Equal("“What is it” she asked. “Look", result[1].Text);
        Assert.Equal("Nothing read here", result[2].Text);
        Assert.Equal(lines[0].Rect, result[0].Rect);
    }

    [Fact]
    public void TidyMakesDashesAndCurlyQuotes()
    {
        Assert.Equal("He paused — then “left.”", PdfReader.Tidy("He paused - then \"left.\""));
        Assert.Equal("it's", PdfReader.Tidy("it's", curly: false));
    }
}
