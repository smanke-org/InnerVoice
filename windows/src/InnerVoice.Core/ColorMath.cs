// Ported from Sources/InnerVoiceKit/ColorMath.swift. Results equal the Mac's (same hex
// strings): channels round half away from zero like Swift's `rounded()`.

namespace InnerVoice.Core;

/// Color conversions and "how different do these look" for the character color chooser.
/// Distance is CIEDE2000 (ΔE00) in CIELAB, D65: about 2 is barely visible, 10 is clearly a
/// different color, and below `TooClose` two highlights are easy to mix up on the page.
public static class ColorMath
{
    /// Highlights closer than this are hard to tell apart in the manuscript.
    public const double TooClose = 12.0;

    public readonly record struct RGB
    {
        public double R { get; }
        public double G { get; }
        public double B { get; }
        public RGB(double r, double g, double b)
        {
            R = Math.Min(1, Math.Max(0, r)); G = Math.Min(1, Math.Max(0, g)); B = Math.Min(1, Math.Max(0, b));
        }
    }

    // Hex

    public static RGB? Rgb(string hex) =>
        CharacterPalette.Rgb(hex) is var (r, g, b) ? new RGB(r, g, b) : null;

    public static string Hex(RGB c)
    {
        static int B(double v) => (int)Math.Round(v * 255, MidpointRounding.AwayFromZero);
        return $"#{B(c.R):X2}{B(c.G):X2}{B(c.B):X2}";
    }

    /// "#abc", "abc", "aabbcc", "#AABBCC" → "#AABBCC"; null when it isn't a color.
    public static string? NormalizedHex(string text)
    {
        var h = text.Trim(' ', '\t').Trim('#');
        if (h.Length == 3) h = string.Concat(h.Select(ch => $"{ch}{ch}"));
        if (h.Length != 6 || !h.All(Uri.IsHexDigit)) return null;
        return "#" + h.ToUpperInvariant();
    }

    // HSB (the wheel) and HSL (the fields)

    /// Hue 0…360, saturation and brightness 0…1.
    public static RGB FromHsb(double hue, double s, double v)
    {
        double h = ((hue % 360) + 360) % 360 / 60;
        double c = v * s, x = c * (1 - Math.Abs(h % 2 - 1)), m = v - c;
        var (r, g, b) = (int)h switch
        {
            0 => (c, x, 0.0),
            1 => (x, c, 0.0),
            2 => (0.0, c, x),
            3 => (0.0, x, c),
            4 => (x, 0.0, c),
            _ => (c, 0.0, x),
        };
        return new RGB(r + m, g + m, b + m);
    }

    public static (double Hue, double Saturation, double Brightness) Hsb(RGB c)
    {
        double mx = Math.Max(c.R, Math.Max(c.G, c.B)), mn = Math.Min(c.R, Math.Min(c.G, c.B)), d = mx - mn;
        return (Hue(c, mx, d), mx == 0 ? 0 : d / mx, mx);
    }

    public static RGB FromHsl(double hue, double s, double l)
    {
        double v = l + s * Math.Min(l, 1 - l);
        return FromHsb(hue, v == 0 ? 0 : 2 * (1 - l / v), v);
    }

    public static (double Hue, double Saturation, double Lightness) Hsl(RGB c)
    {
        double mx = Math.Max(c.R, Math.Max(c.G, c.B)), mn = Math.Min(c.R, Math.Min(c.G, c.B)), d = mx - mn;
        double l = (mx + mn) / 2;
        double s = (l == 0 || l == 1) ? 0 : d / (1 - Math.Abs(2 * l - 1));
        return (Hue(c, mx, d), s, l);
    }

    static double Hue(RGB c, double mx, double d)
    {
        if (!(d > 0)) return 0;
        double h;
        if (mx == c.R) h = ((c.G - c.B) / d) % 6;
        else if (mx == c.G) h = (c.B - c.R) / d + 2;
        else h = (c.R - c.G) / d + 4;
        h *= 60;
        return h < 0 ? h + 360 : h;
    }

    // Lab and ΔE00

    public static (double L, double A, double B) Lab(RGB c)
    {
        static double Lin(double v) => v <= 0.04045 ? v / 12.92 : Math.Pow((v + 0.055) / 1.055, 2.4);
        double r = Lin(c.R), g = Lin(c.G), b = Lin(c.B);
        double x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047;
        double y = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b;
        double z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883;
        static double F(double t) => t > 216.0 / 24389 ? Math.Cbrt(t) : (24389.0 / 27 * t + 16) / 116;
        double fx = F(x), fy = F(y), fz = F(z);
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz));
    }

    /// CIEDE2000 color difference.
    public static double DeltaE(RGB c1, RGB c2)
    {
        var (L1, a1, b1) = Lab(c1);
        var (L2, a2, b2) = Lab(c2);
        const double rad = Math.PI / 180;
        double C1 = Hypot(a1, b1), C2 = Hypot(a2, b2), Cbar = (C1 + C2) / 2;
        double G = 0.5 * (1 - Math.Sqrt(Math.Pow(Cbar, 7) / (Math.Pow(Cbar, 7) + Math.Pow(25, 7))));
        double a1p = (1 + G) * a1, a2p = (1 + G) * a2;
        double C1p = Hypot(a1p, b1), C2p = Hypot(a2p, b2);
        static double Hp(double b, double a)
        {
            if (a == 0 && b == 0) return 0;
            double h = Math.Atan2(b, a) / rad;
            return h < 0 ? h + 360 : h;
        }
        double h1p = Hp(b1, a1p), h2p = Hp(b2, a2p);
        double dLp = L2 - L1, dCp = C2p - C1p;
        double dhp = 0;
        if (C1p * C2p != 0)
        {
            dhp = h2p - h1p;
            if (dhp > 180) dhp -= 360; else if (dhp < -180) dhp += 360;
        }
        double dHp = 2 * Math.Sqrt(C1p * C2p) * Math.Sin(dhp / 2 * rad);
        double Lbp = (L1 + L2) / 2, Cbp = (C1p + C2p) / 2;
        double hbp = h1p + h2p;
        if (C1p * C2p != 0)
        {
            if (Math.Abs(h1p - h2p) > 180) hbp += (h1p + h2p < 360) ? 360 : -360;
            hbp /= 2;
        }
        double T = 1 - 0.17 * Math.Cos((hbp - 30) * rad) + 0.24 * Math.Cos(2 * hbp * rad)
            + 0.32 * Math.Cos((3 * hbp + 6) * rad) - 0.20 * Math.Cos((4 * hbp - 63) * rad);
        double dTheta = 30 * Math.Exp(-Math.Pow((hbp - 275) / 25, 2));
        double Rc = 2 * Math.Sqrt(Math.Pow(Cbp, 7) / (Math.Pow(Cbp, 7) + Math.Pow(25, 7)));
        double Sl = 1 + 0.015 * Math.Pow(Lbp - 50, 2) / Math.Sqrt(20 + Math.Pow(Lbp - 50, 2));
        double Sc = 1 + 0.045 * Cbp, Sh = 1 + 0.015 * Cbp * T;
        double Rt = -Math.Sin(2 * dTheta * rad) * Rc;
        return Math.Sqrt(Math.Pow(dLp / Sl, 2) + Math.Pow(dCp / Sc, 2) + Math.Pow(dHp / Sh, 2) + Rt * (dCp / Sc) * (dHp / Sh));
    }

    static double Hypot(double a, double b) => Math.Sqrt(a * a + b * b);

    public static double? DeltaE(string a, string b) =>
        Rgb(a) is { } x && Rgb(b) is { } y ? DeltaE(x, y) : null;

    // Distinct colors

    public readonly record struct Neighbor(string Name, string Hex, double Distance);

    /// The closest of `others` (name, hex) to `hex`, when it's closer than `TooClose`.
    public static Neighbor? TooCloseNeighbor(string hex, IEnumerable<(string Name, string Hex)> others)
    {
        Neighbor? best = null;
        foreach (var o in others)
        {
            if (DeltaE(hex, o.Hex) is not { } d || !(d < TooClose)) continue;
            if (best is null || d < best.Value.Distance) best = new Neighbor(o.Name, o.Hex, d);
        }
        return best;
    }

    /// A color as far as possible from every color in `used`, never reddish and light or
    /// strong enough to read black or white text over (brightness 0.55…0.95).
    public static string SuggestDistinct(IEnumerable<string> used)
    {
        var existing = used.Select(Rgb).Where(c => c is not null).Select(c => c!.Value).ToList();
        string best = "#3B82F6";
        double bestScore = -1;
        var shades = new (double S, double V)[] { (0.75, 0.9), (0.55, 0.95), (0.9, 0.75), (0.4, 0.85), (0.85, 0.6) };
        for (int hueStep = 0; hueStep < 72; hueStep++)
        {
            double h = hueStep * 5;
            // Well clear of red (Who's Speaking?), not just outside IsTooRed.
            if (h < 30 || h > 330) continue;
            foreach (var (s, v) in shades)
            {
                var c = FromHsb(h, s, v);
                var hx = Hex(c);
                if (CharacterPalette.IsTooRed(hx)) continue;
                double score = existing.Count == 0 ? 100 : existing.Min(e => DeltaE(c, e));
                if (score > bestScore) { bestScore = score; best = hx; }
            }
        }
        return best;
    }

    // Grids

    /// One cell of the honeycomb: axial coordinates (q, r) and its color.
    public readonly record struct Cell(int Q, int R, string Hex)
    {
        public string Id => $"{Q},{R}";
    }

    /// A hexagon of hexagons (radius 6: 127 cells): white in the middle, hue around, stronger
    /// and darker toward the edge, like a classic Office color honeycomb.
    public static List<Cell> Honeycomb(int radius = 6)
    {
        var output = new List<Cell>();
        for (int q = -radius; q <= radius; q++)
        {
            for (int r = Math.Max(-radius, -q - radius); r <= Math.Min(radius, -q + radius); r++)
            {
                int ring = Math.Max(Math.Abs(q), Math.Max(Math.Abs(r), Math.Abs(-q - r)));
                double x = q + r / 2.0, y = r * Math.Sqrt(3) / 2;
                double angle = Math.Atan2(y, x) * 180 / Math.PI;
                double t = (double)ring / radius;
                double l = ring == 0 ? 1 : 0.92 - 0.55 * t;
                double s = ring == 0 ? 0 : Math.Min(1, 0.55 + 0.45 * t);
                output.Add(new Cell(q, r, Hex(FromHsl(angle < 0 ? angle + 360 : angle, s, l))));
            }
        }
        return output;
    }

    /// White to black in `count` steps, for the strip under the honeycomb.
    public static List<string> Grays(int count = 9) =>
        Enumerable.Range(0, count).Select(i =>
        {
            double v = 1 - (double)i / Math.Max(1, count - 1);
            return Hex(new RGB(v, v, v));
        }).ToList();

    /// The basic-colors grid: 12 hues × 6 shades (light to dark), then grays.
    public static List<List<string>> BasicGrid()
    {
        var shades = new (double S, double V)[] { (0.3, 1), (0.5, 1), (0.75, 0.95), (0.9, 0.8), (0.9, 0.6), (0.9, 0.4) };
        var rows = shades.Select(sv => Enumerable.Range(0, 12).Select(i => Hex(FromHsb(i * 30, sv.S, sv.V))).ToList()).ToList();
        rows.Add(Grays(12));
        return rows;
    }

    /// "R, G, B" (0…255) for the fields.
    public static (int R, int G, int B) Bytes(RGB c) =>
        ((int)Math.Round(c.R * 255, MidpointRounding.AwayFromZero), (int)Math.Round(c.G * 255, MidpointRounding.AwayFromZero), (int)Math.Round(c.B * 255, MidpointRounding.AwayFromZero));
}
