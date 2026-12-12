// "Read Page Images" when importing a PDF: Windows draws each page (Windows.Data.Pdf) and reads
// its lines (Windows.Media.Ocr), on this PC. The Mac does the same with PDFKit and Vision.

using InnerVoice.Core.Import;
#if WINDOWS
using global::Windows.Data.Pdf;
using global::Windows.Graphics.Imaging;
using global::Windows.Media.Ocr;
using global::Windows.Storage;
using global::Windows.Storage.Streams;
#endif

namespace InnerVoice.App.Services;

public static class PageImageReader
{
    /// Hands the reader to the importer; without WinRT (tests, other systems) it stays unset
    /// and the import offers no choice.
    public static void Install()
    {
#if WINDOWS
        if (OperatingSystem.IsWindowsVersionAtLeast(10, 0, 10240)) PdfReader.PageImages = Read;
#endif
    }

#if WINDOWS
    static readonly object gate = new();
    static string? loadedPath;
    static PdfDocument? loaded;

    static IReadOnlyList<PdfReader.OcrLine> Read(string path, int index, double width, double height)
    {
        if (!OperatingSystem.IsWindowsVersionAtLeast(10, 0, 10240)) return [];
        lock (gate)
        {
            if (loadedPath != path)
            {
                var file = StorageFile.GetFileFromPathAsync(Path.GetFullPath(path)).AsTask().GetAwaiter().GetResult();
                loaded = PdfDocument.LoadFromFileAsync(file).AsTask().GetAwaiter().GetResult();
                loadedPath = path;
            }
            if (loaded is null || index >= loaded.PageCount) return [];
            using var page = loaded.GetPage((uint)index);
            // About 1,400 pixels across, like the Mac: enough for book type.
            double scale = Math.Max(2, 1400 / Math.Max(width, 1));
            using var stream = new InMemoryRandomAccessStream();
            page.RenderToStreamAsync(stream, new PdfPageRenderOptions { DestinationWidth = (uint)(width * scale) })
                .AsTask().GetAwaiter().GetResult();
            var decoder = BitmapDecoder.CreateAsync(stream).AsTask().GetAwaiter().GetResult();
            using var bitmap = decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied)
                .AsTask().GetAwaiter().GetResult();
            var engine = OcrEngine.TryCreateFromLanguage(new global::Windows.Globalization.Language("en-US"))
                         ?? OcrEngine.TryCreateFromUserProfileLanguages();
            if (engine is null) return [];
            var result = engine.RecognizeAsync(bitmap).AsTask().GetAwaiter().GetResult();
            double px = bitmap.PixelWidth / width, py = bitmap.PixelHeight / height;
            var lines = new List<PdfReader.OcrLine>();
            foreach (var line in result.Lines)
            {
                if (line.Words.Count == 0) continue;
                double left = line.Words.Min(w => w.BoundingRect.X), right = line.Words.Max(w => w.BoundingRect.X + w.BoundingRect.Width);
                double top = line.Words.Min(w => w.BoundingRect.Y), bottom = line.Words.Max(w => w.BoundingRect.Y + w.BoundingRect.Height);
                // Pixels from the top left to points from the bottom left (PDF page space).
                lines.Add(new PdfReader.OcrLine(line.Text,
                    new PdfReader.Rect(left / px, height - bottom / py, (right - left) / px, (bottom - top) / py)));
            }
            return lines;
        }
    }
#endif
}
