// Ported from the PDF part of Sources/InnerVoiceKit/Import/EpubPdfReaders.swift. PdfPig reads
// the words and their positions (PDF page space, origin bottom left, like PDFKit); the
// paragraph logic from `dropRunningLines` on is the Mac's, line for line.

using System.Text.RegularExpressions;
using UglyToad.PdfPig;
using UglyToad.PdfPig.Content;

namespace InnerVoice.Core.Import;

public static class PdfReader
{
    public readonly record struct Rect(double X, double Y, double Width, double Height)
    {
        public double MinX => X;
        public double MaxX => X + Width;
        public double MinY => Y;
        public double MaxY => Y + Height;
        public double MidX => X + Width / 2;
    }

    public sealed record PdfLine(string Text, Rect Rect, int Page, double FontSize, List<TextSpan> Italic, bool Bold);

    /// A line of text read from a page image, in PDF page space (origin bottom left).
    public readonly record struct OcrLine(string Text, Rect Rect);

    /// Reads one page's printed lines from its image (page index, page width and height in
    /// points). Set by the app (Windows' PDF renderer and OCR); null where there is none.
    public static Func<string, int, double, double, IReadOnlyList<OcrLine>>? PageImages { get; set; }

    static readonly AsyncLocal<bool> fromImages = new();
    /// Read every page from its image and ignore the PDF's own text ("Read Page Images" when
    /// importing): for PDFs whose fonts store the wrong letters. Flows into Task.Run.
    public static bool FromImages { get => fromImages.Value; set => fromImages.Value = value; }

    public static List<RawBlock> Read(string path)
    {
        var name = Path.GetFileName(path);
        PdfDocument document;
        try { document = PdfDocument.Open(path); }
        catch (Exception e) when (e.Message.Contains("password", StringComparison.OrdinalIgnoreCase) || e.GetType().Name.Contains("Encrypt"))
        {
            throw new ImportException($"Unable to read “{name}”. The PDF is locked with a password.");
        }
        catch (Exception)
        {
            throw new ImportException($"Unable to read “{name}”. The PDF is damaged or locked.");
        }
        using (document)
        {
            var lines = new List<PdfLine>();
            var heights = new List<double>();
            var widths = new List<double>();
            foreach (var page in document.GetPages())
            {
                heights.Add(page.Height);
                widths.Add(page.Width);
                lines.AddRange(LinesOf(page, page.Number - 1));
            }
            int totalChars = lines.Sum(l => l.Text.Length);
            if (FromImages)
            {
                var reader = PageImages ?? throw new ImportException("This PC can't read pages from their images.");
                var ocr = new Dictionary<int, IReadOnlyList<OcrLine>>();
                for (int i = 0; i < widths.Count; i++) ocr[i] = reader(path, i, widths[i], heights[i]);
                if (totalChars < 200)
                {
                    // A scan with no text: the lines come from the images too.
                    lines = ocr.OrderBy(kv => kv.Key).SelectMany(kv => kv.Value
                            .OrderByDescending(o => o.Rect.MinY + o.Rect.Height / 2).ThenBy(o => o.Rect.MinX)
                            .Select(o => new PdfLine(Tidy(o.Text), o.Rect, kv.Key, Math.Round(o.Rect.Height * 0.9), [], false)))
                        .Where(l => l.Text.Length > 0).ToList();
                    if (lines.Sum(l => l.Text.Length) < 200) throw new ImportException($"“{name}” has no text in it.");
                }
                else
                {
                    lines = JoinSplitLines(lines);
                    lines = WordsFromImages(lines, ocr);
                }
                lines = DropRunningLines(lines, document.NumberOfPages, heights);
                return Paragraphs(lines);
            }
            if (totalChars < 200)
            {
                if (document.NumberOfPages > 0)
                    throw new ImportException($"“{name}” has no text, only pictures of pages. Open it again and choose Read Page Images.");
                throw new ImportException($"“{name}” has no text in it.");
            }
            lines = JoinSplitLines(lines);
            lines = DropRunningLines(lines, document.NumberOfPages, heights);
            return Paragraphs(lines);
        }
    }

    /// Keeps the PDF's lines (where they sit, so paragraphs come out right) and takes each
    /// line's words from the page image. (The Mac's PDFReader.wordsFromImages.)
    public static List<PdfLine> WordsFromImages(List<PdfLine> lines, IReadOnlyDictionary<int, IReadOnlyList<OcrLine>> ocr)
    {
        bool curly = lines.Any(l => l.Text.Contains('“') || l.Text.Contains('’'));
        var output = new List<PdfLine>(lines.Count);
        foreach (var line in lines)
        {
            var r = line.Rect;
            var found = (ocr.TryGetValue(line.Page, out var page) ? page : []).Where(o =>
                Math.Min(o.Rect.MaxY, r.MaxY) - Math.Max(o.Rect.MinY, r.MinY) > Math.Min(o.Rect.Height, r.Height) * 0.5
                && o.Rect.MaxX > r.MinX - 4 && o.Rect.MinX < r.MaxX + 4).ToList();
            if (found.Count == 0) { output.Add(line); continue; }
            double h = found.Min(o => o.Rect.Height);
            found.Sort((a, b) =>
            {
                double ma = a.Rect.MinY + a.Rect.Height / 2, mb = b.Rect.MinY + b.Rect.Height / 2;
                return Math.Abs(ma - mb) > h * 0.5 ? mb.CompareTo(ma) : a.Rect.MinX.CompareTo(b.Rect.MinX);
            });
            var text = Tidy(string.Join(" ", found.Select(o => o.Text)), curly);
            output.Add(text.Length == 0 ? line : line with { Text = text, Italic = [] });
        }
        return output;
    }

    /// Cleans up text read from an image: quote marks read as accented letters or asterisks,
    /// straight quotes made curly when the book uses curly ones, a hyphen opening a word or
    /// standing alone made a dash.
    public static string Tidy(string text, bool curly = true)
    {
        var sb = new System.Text.StringBuilder();
        for (int i = 0; i < text.Length; i++)
        {
            char c = text[i];
            if (c >= '\u1E00' && c < '\u1F00')
            {
                bool before = i > 0 && char.IsLetter(text[i - 1]), after = i + 1 < text.Length && char.IsLetter(text[i + 1]);
                sb.Append(before && after ? "\" " : "\"");
            }
            else sb.Append(c);
        }
        var words = sb.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries).Select(w =>
        {
            if (w.Length > 1 && w[0] == '*' && char.IsLetter(w[1])) w = "\"" + w[1..];
            if (w is "-" or "--") return "—";
            if (w.Length > 1 && w[0] == '-' && char.IsLetter(w[1])) w = "—" + w[1..];
            if (!curly) return w;
            var o = new System.Text.StringBuilder();
            for (int i = 0; i < w.Length; i++)
            {
                char c = w[i];
                char? prev = i > 0 ? w[i - 1] : null;
                bool opens = prev is null or '—' or '(' or '“';
                if (c == '"') o.Append(opens ? '“' : '”');
                else if (c == '\'') o.Append(opens && i + 1 < w.Length && char.IsLetter(w[i + 1]) ? '‘' : '’');
                else o.Append(c);
            }
            return o.ToString();
        });
        return string.Join(" ", words);
    }

    /// The page's words grouped into lines by baseline, top to bottom (PDFKit's
    /// selectionsByLine).
    static IEnumerable<PdfLine> LinesOf(Page page, int index)
    {
        var words = page.GetWords().Where(w => !string.IsNullOrWhiteSpace(w.Text)).ToList();
        var rows = new List<List<Word>>();
        foreach (var w in words.OrderByDescending(w => w.BoundingBox.Bottom).ThenBy(w => w.BoundingBox.Left))
        {
            double size = w.Letters.Count > 0 ? w.Letters.Max(l => l.PointSize) : w.BoundingBox.Height;
            var row = rows.FirstOrDefault(r => Math.Abs(Baseline(r[0]) - Baseline(w)) < Math.Max(2, size * 0.35));
            if (row is null) rows.Add([w]); else row.Add(w);
        }
        foreach (var row in rows)
        {
            row.Sort((a, b) => a.BoundingBox.Left.CompareTo(b.BoundingBox.Left));
            var text = new System.Text.StringBuilder();
            var italic = new List<TextSpan>();
            bool bold = true;
            double size = 0;
            var spaces = Spaces(row);
            for (int i = 0; i < row.Count; i++)
            {
                var w = row[i];
                if (i > 0 && spaces[i - 1]) text.Append(' ');
                int start = text.Length;
                var t = Ligatures(w.Text.Replace("\u00AD", ""));
                text.Append(t);
                var fontName = w.Letters.Count > 0 ? (w.Letters[0].FontName ?? "") : "";
                var lower = fontName.ToLowerInvariant();
                if (!(lower.Contains("bold") || lower.Contains("black") || lower.Contains("heavy"))) bold = false;
                if (lower.Contains("italic") || lower.Contains("oblique")) italic.Add(new TextSpan(start, t.Length));
                size = Math.Max(size, w.Letters.Count > 0 ? w.Letters.Max(l => l.PointSize) : 0);
            }
            var s = text.ToString().Trim();
            if (s.Length == 0) continue;
            double left = row.Min(w => w.BoundingBox.Left), right = row.Max(w => w.BoundingBox.Right);
            double bottom = row.Min(w => w.BoundingBox.Bottom), top = row.Max(w => w.BoundingBox.Top);
            yield return new PdfLine(s, new Rect(left, bottom, right - left, top - bottom), index, size,
                ManuscriptImporter.MergeRanges(italic, s.Length), bold);
        }
    }

    /// A justified line squeezed out with wide letter spacing comes out as letters with gaps
    /// between them ("c o n c e r n e d .") and can come out as several pieces on one baseline;
    /// each piece started a paragraph of its own (it sits mid-line, like an indent). Puts the
    /// letters back together, then joins pieces on the same baseline into one line.
    /// (The Mac's PDFReader.joinSplitLines.)
    public static List<PdfLine> JoinSplitLines(List<PdfLine> lines)
    {
        var output = new List<PdfLine>();
        foreach (var original in lines)
        {
            var line = original;
            var closed = CloseLetterSpacing(line.Text);
            // Italic offsets no longer match; a spaced-out line is rarely italic.
            if (closed != line.Text) line = line with { Text = closed, Italic = [] };
            if (output.Count > 0 && output[^1] is var prev && prev.Page == line.Page)
            {
                double overlap = Math.Min(prev.Rect.MaxY, line.Rect.MaxY) - Math.Max(prev.Rect.MinY, line.Rect.MinY);
                bool sameBaseline = overlap > Math.Min(prev.Rect.Height, line.Rect.Height) * 0.6;
                if (sameBaseline && line.Rect.MinX >= prev.Rect.MaxX - 2)
                {
                    int offset = prev.Text.Length + 1;
                    double minX = Math.Min(prev.Rect.MinX, line.Rect.MinX), minY = Math.Min(prev.Rect.MinY, line.Rect.MinY);
                    double maxX = Math.Max(prev.Rect.MaxX, line.Rect.MaxX), maxY = Math.Max(prev.Rect.MaxY, line.Rect.MaxY);
                    output[^1] = prev with
                    {
                        Text = prev.Text + " " + line.Text,
                        Italic = [.. prev.Italic, .. line.Italic.Select(r => new TextSpan(r.Location + offset, r.Length))],
                        Rect = new Rect(minX, minY, maxX - minX, maxY - minY),
                        FontSize = Math.Max(prev.FontSize, line.FontSize),
                        Bold = prev.Bold && line.Bold,
                    };
                    continue;
                }
            }
            output.Add(line);
        }
        return output;
    }

    /// "or c o n c e r n e d ." → "or concerned.": three or more single characters in a row,
    /// each followed by one space, are one spaced-out word.
    public static string CloseLetterSpacing(string text)
    {
        var tokens = text.Split(' ');
        if (tokens.Length < 3) return text;
        var result = new List<string>();
        var run = new List<string>();
        void Flush()
        {
            if (run.Count >= 3) result.Add(string.Concat(run)); else result.AddRange(run);
            run.Clear();
        }
        foreach (var t in tokens)
        {
            if (new System.Globalization.StringInfo(t).LengthInTextElements == 1) run.Add(t);
            else { Flush(); result.Add(t); }
        }
        Flush();
        return string.Join(' ', result);
    }

    /// Whether a space goes after each word of a row (one fewer than words). A gap wider than
    /// a fraction of the font size is a space, except inside a letter-spaced stretch (a
    /// justified line squeezed out letter by letter, which comes out one letter per word):
    /// there only gaps clearly wider than the letter spacing are spaces between words.
    static bool[] Spaces(List<Word> row)
    {
        var gaps = new double[Math.Max(0, row.Count - 1)];
        var spaces = new bool[gaps.Length];
        for (int i = 0; i < gaps.Length; i++)
        {
            gaps[i] = row[i + 1].BoundingBox.Left - row[i].BoundingBox.Right;
            double em = row[i].Letters.Count > 0 ? row[i].Letters[^1].PointSize : 10;
            spaces[i] = gaps[i] > em * 0.12;
        }
        static bool Single(Word w) => new System.Globalization.StringInfo(w.Text).LengthInTextElements == 1;
        int start = 0;
        while (start < row.Count)
        {
            // A run of single letters, each set apart from the next.
            int end = start;
            while (end + 1 < row.Count && Single(row[end]) && Single(row[end + 1]) && spaces[end]) end++;
            if (end - start + 1 >= 3)
            {
                var inRun = gaps[start..end].Order().ToArray();
                double letterGap = inRun[inRun.Length / 2];
                for (int i = start; i < end; i++) spaces[i] = gaps[i] > letterGap * 1.6;
            }
            start = end + 1;
        }
        return spaces;
    }

    /// PDFKit spells out typographic ligatures ("ﬁ" → "fi"); so does this.
    static string Ligatures(string s) => s.Any(c => c is >= '\uFB00' and <= '\uFB06') ? s.Normalize(System.Text.NormalizationForm.FormKC) : s;

    static double Baseline(Word w) => w.Letters.Count > 0 ? w.Letters[0].StartBaseLine.Y : w.BoundingBox.Bottom;

    static readonly Regex PageNumber = new(@"^(page\s*)?[0-9ivxlcdm]+(\s*(of|/)\s*[0-9]+)?$", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant);

    /// Removes page numbers and lines that repeat near the top or bottom of many pages.
    public static List<PdfLine> DropRunningLines(List<PdfLine> lines, int pageCount, List<double> pageHeights)
    {
        static string Key(string s) => new(s.ToLowerInvariant().Where(c => !char.IsDigit(c) && !char.IsWhiteSpace(c)).ToArray());
        bool NearEdge(PdfLine l)
        {
            double h = l.Page < pageHeights.Count ? pageHeights[l.Page] : 792;
            return l.Rect.MinY < h * 0.09 || l.Rect.MaxY > h * 0.91;
        }
        var counts = new Dictionary<string, int>();
        foreach (var l in lines.Where(NearEdge)) counts[Key(l.Text)] = counts.GetValueOrDefault(Key(l.Text)) + 1;
        int threshold = Math.Max(3, pageCount / 4);
        return lines.Where(l =>
        {
            if (!NearEdge(l)) return true;
            var t = l.Text.Trim();
            if (PageNumber.IsMatch(t)) return false;
            var k = Key(t);
            return k.Length != 0 && counts.GetValueOrDefault(k) < threshold;
        }).ToList();
    }

    static double Median(IEnumerable<double> values)
    {
        var s = values.OrderBy(v => v).ToList();
        return s.Count == 0 ? 0 : s[s.Count / 2];
    }

    /// The left edge of each page's text block. A printed book mirrors its margins, so one
    /// margin for the whole book reads every indent on the other side as a plain line. A low
    /// percentile of the page's line starts finds the edge; a page with few lines uses its
    /// side of the spread.
    public static Dictionary<int, double> PageLefts(List<PdfLine> lines)
    {
        static double Edge(List<double> xs) { xs.Sort(); return xs[xs.Count / 10]; }
        var byPage = new Dictionary<int, List<double>>();
        var bySide = new Dictionary<int, List<double>>();
        foreach (var l in lines)
        {
            if (!byPage.TryGetValue(l.Page, out var bp)) byPage[l.Page] = bp = [];
            bp.Add(l.Rect.MinX);
            if (!bySide.TryGetValue(l.Page % 2, out var bs)) bySide[l.Page % 2] = bs = [];
            bs.Add(l.Rect.MinX);
        }
        var side = bySide.ToDictionary(kv => kv.Key, kv => Edge([.. kv.Value]));
        return byPage.ToDictionary(kv => kv.Key, kv => kv.Value.Count >= 4 ? Edge([.. kv.Value]) : side.TryGetValue(kv.Key % 2, out var e) ? e : Edge([.. kv.Value]));
    }

    public static List<RawBlock> Paragraphs(List<PdfLine> pdfLines)
    {
        if (pdfLines.Count == 0) return [];
        var lefts = PageLefts(pdfLines);
        var lines = pdfLines.Select(l => l with { Rect = l.Rect with { X = l.Rect.X - lefts.GetValueOrDefault(l.Page) } }).ToList();
        double bodySize = Median(lines.Select(l => l.FontSize).Where(s => s > 0));
        double left = Median(lines.Select(l => l.Rect.MinX));
        double right = Median(lines.Select(l => l.Rect.MaxX));
        double width = Math.Max(1, right - left);
        var gaps = new List<double>();
        for (int i = 1; i < lines.Count; i++)
        {
            if (lines[i].Page != lines[i - 1].Page) continue;
            double g = lines[i - 1].Rect.MinY - lines[i].Rect.MinY;
            if (g > 0) gaps.Add(g);
        }
        double lineGap = Math.Max(1, Median(gaps));

        var blocks = new List<RawBlock>();
        var text = new System.Text.StringBuilder();
        var italic = new List<TextSpan>();
        int? level = null;
        bool centered = false;
        void Flush()
        {
            var t = text.ToString().Trim(' ', '\t');
            if (t.Length > 0) blocks.Add(new RawBlock(t, ManuscriptImporter.MergeRanges(italic, t.Length), level, false, centered));
            text.Clear();
            italic = [];
            level = null;
            centered = false;
        }
        for (int i = 0; i < lines.Count; i++)
        {
            var line = lines[i];
            bool isHeadingSize = bodySize > 0 && line.FontSize >= bodySize * 1.25;
            bool isCentered = Math.Abs(line.Rect.MidX - (left + right) / 2) < width * 0.06 && line.Rect.Width < width * 0.7;
            bool startsNew = i == 0;
            if (i > 0)
            {
                var prev = lines[i - 1];
                bool samePage = prev.Page == line.Page;
                double gap = samePage ? prev.Rect.MinY - line.Rect.MinY : lineGap;
                bool indented = line.Rect.MinX > left + Math.Max(8, width * 0.025);
                bool prevShort = prev.Rect.MaxX < right - width * 0.12;
                bool prevHeading = bodySize > 0 && prev.FontSize >= bodySize * 1.25;
                startsNew = gap > lineGap * 1.45 || indented || (prevShort && samePage) || prevHeading != isHeadingSize || (isCentered && !samePage);
                // A page that ends mid-sentence carries on.
                if (!samePage && !indented && !prevShort && !isHeadingSize) startsNew = false;
                if (!samePage && prevShort && prev.Text.Length > 0 && !".!?”\"’:".Contains(prev.Text[^1])) startsNew = false;
            }
            if (startsNew)
            {
                Flush();
                if (isHeadingSize) level = line.FontSize >= bodySize * 1.6 ? 1 : 2;
                else if (line.Bold && line.Text.Length < 60) level = 2;
                centered = isCentered;
            }
            if (text.Length > 0)
            {
                if (text[^1] == '-' && line.Text.Length > 0 && char.IsLower(line.Text[0])) text.Length--; // hyphenated across lines
                else if (text[^1] != '—') text.Append(' ');
            }
            int offset = text.Length;
            text.Append(line.Text);
            italic.AddRange(line.Italic.Select(r => new TextSpan(r.Location + offset, r.Length)));
        }
        Flush();
        return blocks;
    }
}
