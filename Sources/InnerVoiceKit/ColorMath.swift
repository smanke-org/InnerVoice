import Foundation

/// Color conversions and "how different do these look" for the character color chooser.
/// Distance is CIEDE2000 (ΔE00) in CIELAB, D65: about 2 is barely visible, 10 is clearly a
/// different color, and below `tooClose` two highlights are easy to mix up on the page.
public enum ColorMath {
    /// Highlights closer than this are hard to tell apart in the manuscript.
    public static let tooClose = 12.0

    public struct RGB: Hashable, Sendable {
        public var r, g, b: Double   // 0…1
        public init(r: Double, g: Double, b: Double) {
            self.r = min(1, max(0, r)); self.g = min(1, max(0, g)); self.b = min(1, max(0, b))
        }
    }

    // MARK: Hex

    public static func rgb(hex: String) -> RGB? {
        guard let (r, g, b) = CharacterPalette.rgb(hex) else { return nil }
        return RGB(r: r, g: g, b: b)
    }

    public static func hex(_ c: RGB) -> String {
        func b(_ v: Double) -> Int { Int((v * 255).rounded()) }
        return String(format: "#%02X%02X%02X", b(c.r), b(c.g), b(c.b))
    }

    /// "#abc", "abc", "aabbcc", "#AABBCC" → "#AABBCC"; nil when it isn't a color.
    public static func normalizedHex(_ text: String) -> String? {
        var h = text.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        guard h.count == 6, h.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + h.uppercased()
    }

    // MARK: HSB (the wheel) and HSL (the fields)

    /// Hue 0…360, saturation and brightness 0…1.
    public static func rgb(hue: Double, saturation s: Double, brightness v: Double) -> RGB {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60
        let c = v * s, x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = v - c
        let (r, g, b): (Double, Double, Double) = switch Int(h) {
        case 0: (c, x, 0)
        case 1: (x, c, 0)
        case 2: (0, c, x)
        case 3: (0, x, c)
        case 4: (x, 0, c)
        default: (c, 0, x)
        }
        return RGB(r: r + m, g: g + m, b: b + m)
    }

    public static func hsb(_ c: RGB) -> (hue: Double, saturation: Double, brightness: Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        return (hue(c, mx, d), mx == 0 ? 0 : d / mx, mx)
    }

    public static func rgb(hue: Double, saturation s: Double, lightness l: Double) -> RGB {
        let v = l + s * min(l, 1 - l)
        return rgb(hue: hue, saturation: v == 0 ? 0 : 2 * (1 - l / v), brightness: v)
    }

    public static func hsl(_ c: RGB) -> (hue: Double, saturation: Double, lightness: Double) {
        let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b), d = mx - mn
        let l = (mx + mn) / 2
        let s = (l == 0 || l == 1) ? 0 : d / (1 - abs(2 * l - 1))
        return (hue(c, mx, d), s, l)
    }

    private static func hue(_ c: RGB, _ mx: Double, _ d: Double) -> Double {
        guard d > 0 else { return 0 }
        var h: Double
        if mx == c.r { h = ((c.g - c.b) / d).truncatingRemainder(dividingBy: 6) }
        else if mx == c.g { h = (c.b - c.r) / d + 2 }
        else { h = (c.r - c.g) / d + 4 }
        h *= 60
        return h < 0 ? h + 360 : h
    }

    // MARK: Lab and ΔE00

    public static func lab(_ c: RGB) -> (L: Double, a: Double, b: Double) {
        func lin(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        let r = lin(c.r), g = lin(c.g), b = lin(c.b)
        let x = (0.4124564 * r + 0.3575761 * g + 0.1804375 * b) / 0.95047
        let y = (0.2126729 * r + 0.7151522 * g + 0.0721750 * b)
        let z = (0.0193339 * r + 0.1191920 * g + 0.9503041 * b) / 1.08883
        func f(_ t: Double) -> Double { t > 216.0 / 24389 ? cbrt(t) : (24389.0 / 27 * t + 16) / 116 }
        let fx = f(x), fy = f(y), fz = f(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    /// CIEDE2000 color difference.
    public static func deltaE(_ c1: RGB, _ c2: RGB) -> Double {
        let (L1, a1, b1) = lab(c1), (L2, a2, b2) = lab(c2)
        let rad = Double.pi / 180
        let C1 = hypot(a1, b1), C2 = hypot(a2, b2), Cbar = (C1 + C2) / 2
        let G = 0.5 * (1 - sqrt(pow(Cbar, 7) / (pow(Cbar, 7) + pow(25, 7))))
        let a1p = (1 + G) * a1, a2p = (1 + G) * a2
        let C1p = hypot(a1p, b1), C2p = hypot(a2p, b2)
        func hp(_ b: Double, _ a: Double) -> Double {
            guard a != 0 || b != 0 else { return 0 }
            let h = atan2(b, a) / rad
            return h < 0 ? h + 360 : h
        }
        let h1p = hp(b1, a1p), h2p = hp(b2, a2p)
        let dLp = L2 - L1, dCp = C2p - C1p
        var dhp = 0.0
        if C1p * C2p != 0 {
            dhp = h2p - h1p
            if dhp > 180 { dhp -= 360 } else if dhp < -180 { dhp += 360 }
        }
        let dHp = 2 * sqrt(C1p * C2p) * sin(dhp / 2 * rad)
        let Lbp = (L1 + L2) / 2, Cbp = (C1p + C2p) / 2
        var hbp = h1p + h2p
        if C1p * C2p != 0 {
            if abs(h1p - h2p) > 180 { hbp += (h1p + h2p < 360) ? 360 : -360 }
            hbp /= 2
        }
        let T = 1 - 0.17 * cos((hbp - 30) * rad) + 0.24 * cos(2 * hbp * rad)
            + 0.32 * cos((3 * hbp + 6) * rad) - 0.20 * cos((4 * hbp - 63) * rad)
        let dTheta = 30 * exp(-pow((hbp - 275) / 25, 2))
        let Rc = 2 * sqrt(pow(Cbp, 7) / (pow(Cbp, 7) + pow(25, 7)))
        let Sl = 1 + 0.015 * pow(Lbp - 50, 2) / sqrt(20 + pow(Lbp - 50, 2))
        let Sc = 1 + 0.045 * Cbp, Sh = 1 + 0.015 * Cbp * T
        let Rt = -sin(2 * dTheta * rad) * Rc
        return sqrt(pow(dLp / Sl, 2) + pow(dCp / Sc, 2) + pow(dHp / Sh, 2) + Rt * (dCp / Sc) * (dHp / Sh))
    }

    public static func deltaE(hex a: String, _ b: String) -> Double? {
        guard let x = rgb(hex: a), let y = rgb(hex: b) else { return nil }
        return deltaE(x, y)
    }

    // MARK: Distinct colors

    public struct Neighbor: Hashable, Sendable {
        public var name: String
        public var hex: String
        public var distance: Double
    }

    /// The closest of `others` (name, hex) to `hex`, when it's closer than `tooClose`.
    public static func tooCloseNeighbor(of hex: String, among others: [(name: String, hex: String)]) -> Neighbor? {
        others.compactMap { o in deltaE(hex: hex, o.hex).map { Neighbor(name: o.name, hex: o.hex, distance: $0) } }
            .filter { $0.distance < tooClose }
            .min { $0.distance < $1.distance }
    }

    /// A color as far as possible from every color in `used`, never reddish and light or
    /// strong enough to read black or white text over (brightness 0.55…0.95).
    public static func suggestDistinct(from used: [String]) -> String {
        let existing = used.compactMap { rgb(hex: $0) }
        var best = "#3B82F6", bestScore = -1.0
        for hueStep in 0..<72 {
            let h = Double(hueStep) * 5
            // Well clear of red (Who's Speaking?), not just outside isTooRed.
            guard h >= 30, h <= 330 else { continue }
            for (s, v) in [(0.75, 0.9), (0.55, 0.95), (0.9, 0.75), (0.4, 0.85), (0.85, 0.6)] {
                let c = rgb(hue: h, saturation: s, brightness: v)
                let hx = hex(c)
                guard !CharacterPalette.isTooRed(hx) else { continue }
                let score = existing.map { deltaE(c, $0) }.min() ?? 100
                if score > bestScore { bestScore = score; best = hx }
            }
        }
        return best
    }

    // MARK: Grids

    /// One cell of the honeycomb: axial coordinates (q, r) and its color.
    public struct Cell: Hashable, Sendable, Identifiable {
        public var q: Int
        public var r: Int
        public var hex: String
        public var id: String { "\(q),\(r)" }
    }

    /// A hexagon of hexagons (radius 6: 127 cells): white in the middle, hue around, stronger
    /// and darker toward the edge, like a classic Office color honeycomb.
    public static func honeycomb(radius: Int = 6) -> [Cell] {
        var out: [Cell] = []
        for q in -radius...radius {
            for r in max(-radius, -q - radius)...min(radius, -q + radius) {
                let ring = max(abs(q), abs(r), abs(-q - r))
                let x = Double(q) + Double(r) / 2, y = Double(r) * sqrt(3) / 2
                let angle = atan2(y, x) * 180 / .pi
                let t = Double(ring) / Double(radius)
                let l = ring == 0 ? 1 : 0.92 - 0.55 * t
                let s = ring == 0 ? 0 : min(1, 0.55 + 0.45 * t)
                out.append(Cell(q: q, r: r, hex: hex(rgb(hue: angle < 0 ? angle + 360 : angle, saturation: s, lightness: l))))
            }
        }
        return out
    }

    /// White to black in `count` steps, for the strip under the honeycomb.
    public static func grays(_ count: Int = 9) -> [String] {
        (0..<count).map { i in
            let v = 1 - Double(i) / Double(max(1, count - 1))
            return hex(RGB(r: v, g: v, b: v))
        }
    }

    /// The basic-colors grid: 12 hues × 6 shades (light to dark), then grays.
    public static func basicGrid() -> [[String]] {
        let shades: [(Double, Double)] = [(0.3, 1), (0.5, 1), (0.75, 0.95), (0.9, 0.8), (0.9, 0.6), (0.9, 0.4)]
        var rows: [[String]] = shades.map { s, v in (0..<12).map { hex(rgb(hue: Double($0) * 30, saturation: s, brightness: v)) } }
        rows.append(grays(12))
        return rows
    }
}
