import AppKit
import InnerVoiceKit
import SwiftUI

/// A character's color: Automatic, or any color from four pickers (InnerVoice's palette, a
/// color wheel, a honeycomb and a basic grid), typed as hex, RGB or HSL, or one of the
/// narrator's custom colors. Colors other characters use are marked, a color too close to
/// one of them is named, and Suggest Distinct Color finds the one farthest from all of them.
/// Never red (kept for Who's Speaking?). `pick(nil)` means Automatic.
struct ColorPickerGrid: View {
    let selected: String
    var automatic: Bool
    /// Other characters' names and colors.
    var others: [(name: String, hex: String)] = []
    var pick: (String?) -> Void

    enum Tab: String, CaseIterable, Identifiable {
        case palette = "Palette", wheel = "Wheel", honeycomb = "Honeycomb", basic = "Basic"
        var id: String { rawValue }
        var help: String {
            switch self {
            case .palette: "InnerVoice’s colors, by family"
            case .wheel: "Any color: hue around the wheel, strength toward the edge, brightness below"
            case .honeycomb: "A honeycomb of colors, lighter in the middle"
            case .basic: "Basic colors in rows of shades"
            }
        }
    }

    @AppStorage("colors.tab", store: ReadingStyle.store) private var tabRaw = Tab.palette.rawValue
    @State private var draft = ""
    @State private var hexField = ""
    @State private var redWarning = false

    private var tab: Tab { Tab(rawValue: tabRaw) ?? .palette }
    private var current: String { draft.isEmpty ? selected : draft }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("Color").font(.headline)
            automaticRow
            Picker("Picker", selection: $tabRaw) {
                ForEach(Tab.allCases) { t in Text(t.rawValue).tag(t.rawValue).help(t.help) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Group {
                switch tab {
                case .palette: paletteTab
                case .wheel: ColorWheel(hex: current, others: others) { hex, done in choose(hex, commit: done) }
                case .honeycomb: Honeycomb(selected: automatic ? nil : current, others: others) { choose($0, commit: true) }
                case .basic: BasicGrid(selected: automatic ? nil : current, others: others) { choose($0, commit: true) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            Divider()
            valuesRow
            CustomColorsRow(selected: automatic ? nil : current, others: others) { choose($0, commit: true) } add: { current }
            status
        }
        .padding(Space.lg)
        .frame(width: 410)
        .onAppear { hexField = selected }
        .onChange(of: selected) { draft = ""; hexField = selected }
    }

    private var automaticRow: some View {
        Button { draft = ""; redWarning = false; pick(nil) } label: {
            HStack(spacing: Space.sm) {
                Image(systemName: automatic ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(automatic ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Automatic")
                    Text("Blues and greens for men, pinks and purples for women, warm colors until the book says")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Let InnerVoice match the color to the character")
        .accessibilityLabel("Automatic")
        .accessibilityValue(automatic ? "On" : "Off")
    }

    private var paletteTab: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(CharacterPalette.Family.allCases, id: \.self) { family in
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(family.title).font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(28), spacing: Space.sm), count: 8), alignment: .leading, spacing: Space.sm) {
                        ForEach(CharacterPalette.swatches(family)) { s in
                            SwatchButton(hex: s.hex, name: s.name, selected: !automatic && current.uppercased() == s.hex.uppercased(),
                                         usedBy: usedBy(s.hex, others)) { choose(s.hex, commit: true) }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The color as hex, RGB and HSL, each editable.
    private var valuesRow: some View {
        let c = ColorMath.rgb(hex: current) ?? ColorMath.RGB(r: 0.5, g: 0.5, b: 0.5)
        let hsl = ColorMath.hsl(c)
        return VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(hexString: current))
                    .frame(width: 40, height: 40)
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.xs) {
                        Text("Hex").font(.caption).foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                        TextField("#3B82F6", text: $hexField)
                            .font(.body.monospaced())
                            .frame(width: 84)
                            .onSubmit {
                                if let h = ColorMath.normalizedHex(hexField) { choose(h, commit: true) } else { hexField = current }
                            }
                            .help("Type a color as #RRGGBB and press Return")
                            .accessibilityLabel("Hex color")
                        Spacer()
                        Button("Suggest Distinct", systemImage: "wand.and.stars") {
                            choose(ColorMath.suggestDistinct(from: others.map(\.hex)), commit: true)
                        }
                        .controlSize(.small)
                        .help("Pick the color farthest from every other character’s, so each stands out on the page")
                    }
                    HStack(spacing: Space.xs) {
                        NumberBox("R", Int((c.r * 255).rounded()), 0...255) { set(r: $0) }
                        NumberBox("G", Int((c.g * 255).rounded()), 0...255) { set(g: $0) }
                        NumberBox("B", Int((c.b * 255).rounded()), 0...255) { set(b: $0) }
                    }
                    HStack(spacing: Space.xs) {
                        NumberBox("H", Int(hsl.hue.rounded()) % 360, 0...359) { choose(ColorMath.hex(ColorMath.rgb(hue: Double($0), saturation: hsl.saturation, lightness: hsl.lightness)), commit: true) }
                        NumberBox("S", Int((hsl.saturation * 100).rounded()), 0...100) { choose(ColorMath.hex(ColorMath.rgb(hue: hsl.hue, saturation: Double($0) / 100, lightness: hsl.lightness)), commit: true) }
                        NumberBox("L", Int((hsl.lightness * 100).rounded()), 0...100) { choose(ColorMath.hex(ColorMath.rgb(hue: hsl.hue, saturation: hsl.saturation, lightness: Double($0) / 100)), commit: true) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if redWarning {
            Label("Red is kept for Who’s Speaking? Pick another color.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if !automatic, let n = ColorMath.tooCloseNeighbor(of: current, among: others) {
            HStack(spacing: Space.xs) {
                Circle().fill(Color(hexString: n.hex)).frame(width: 10, height: 10)
                Text("Looks like \(n.name)’s color. Try Suggest Distinct for one that stands out.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func set(r: Int? = nil, g: Int? = nil, b: Int? = nil) {
        guard let c = ColorMath.rgb(hex: current) else { return }
        let n = ColorMath.RGB(r: r.map { Double($0) / 255 } ?? c.r, g: g.map { Double($0) / 255 } ?? c.g, b: b.map { Double($0) / 255 } ?? c.b)
        choose(ColorMath.hex(n), commit: true)
    }

    /// Shows `hex` while dragging; picks it when `commit` (unless it's reddish).
    private func choose(_ hex: String, commit: Bool) {
        draft = hex
        hexField = hex
        redWarning = CharacterPalette.isTooRed(hex)
        if commit, !redWarning { pick(hex) }
    }
}

/// Names of characters using `hex` (exactly), for marking swatches.
private func usedBy(_ hex: String, _ others: [(name: String, hex: String)]) -> [String] {
    others.filter { $0.hex.uppercased() == hex.uppercased() }.map(\.name)
}

/// A round swatch; a dot marks a color another character already uses.
private struct SwatchButton: View {
    let hex: String
    var name: String
    var selected: Bool
    var usedBy: [String]
    var size: CGFloat = 24
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color(hexString: hex))
                .frame(width: size, height: size)
                .overlay(Circle().strokeBorder(.separator.opacity(0.6)))
                .overlay(Circle().strokeBorder(.primary.opacity(selected ? 0.9 : 0), lineWidth: 2).padding(-3))
                .overlay(alignment: .center) {
                    if !usedBy.isEmpty { UsedDot(hex: hex) }
                }
        }
        .buttonStyle(.plain)
        .help(usedBy.isEmpty ? name : "\(name), used by \(usedBy.joined(separator: ", "))")
        .accessibilityLabel(name)
        .accessibilityValue(usedBy.isEmpty ? "" : "Used by \(usedBy.joined(separator: ", "))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The "already used" dot, black or white to show on the swatch.
private struct UsedDot: View {
    let hex: String
    var body: some View {
        let l = ColorMath.lab(ColorMath.rgb(hex: hex) ?? .init(r: 0.5, g: 0.5, b: 0.5)).L
        Circle().fill(l > 60 ? Color.black.opacity(0.65) : Color.white.opacity(0.9)).frame(width: 6, height: 6)
    }
}

/// A small labeled number field (R, G, B, H, S, L).
private struct NumberBox: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    var set: (Int) -> Void
    @State private var text = ""

    init(_ label: String, _ value: Int, _ range: ClosedRange<Int>, set: @escaping (Int) -> Void) {
        self.label = label
        self.value = value
        self.range = range
        self.set = set
    }

    var body: some View {
        HStack(spacing: 2) {
            Text(label).font(.caption).foregroundStyle(.secondary).frame(width: 12, alignment: .leading)
            TextField("", text: $text)
                .font(.body.monospacedDigit())
                .frame(width: 42)
                .onSubmit {
                    if let v = Int(text.trimmingCharacters(in: .whitespaces)) { set(min(range.upperBound, max(range.lowerBound, v))) }
                    text = "\(value)"
                }
                .accessibilityLabel(fullName)
        }
        .onAppear { text = "\(value)" }
        .onChange(of: value) { text = "\(value)" }
        .help("\(fullName), \(range.lowerBound) to \(range.upperBound). Press Return to use it.")
    }

    private var fullName: String {
        ["R": "Red", "G": "Green", "B": "Blue", "H": "Hue", "S": "Saturation", "L": "Lightness"][label] ?? label
    }
}

/// Hue around the disc, saturation from the middle out, brightness on the slider. Other
/// characters' colors show as small rings.
struct ColorWheel: View {
    let hex: String
    var others: [(name: String, hex: String)]
    /// (hex, done): done is false while dragging.
    var pick: (String, Bool) -> Void
    @State private var brightness: Double?

    private let size: CGFloat = 200

    var body: some View {
        let hsb = ColorMath.hsb(ColorMath.rgb(hex: hex) ?? .init(r: 1, g: 1, b: 1))
        let v = brightness ?? hsb.brightness
        VStack(spacing: Space.sm) {
            ZStack {
                Circle()
                    .fill(AngularGradient(colors: stride(from: 0, through: 360, by: 30).map { Color(hue: Double($0) / 360, saturation: 1, brightness: 1) },
                                          center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: size / 2))
                Circle().fill(Color.black.opacity(1 - v))
                ForEach(Array(others.enumerated()), id: \.offset) { _, o in
                    let p = ColorMath.hsb(ColorMath.rgb(hex: o.hex) ?? .init(r: 1, g: 1, b: 1))
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.7), lineWidth: 1)
                        .background(Circle().fill(Color(hexString: o.hex)))
                        .frame(width: 10, height: 10)
                        .position(point(hue: p.hue, saturation: p.saturation))
                        .help(o.name)
                        .accessibilityHidden(true)
                }
                Circle()
                    .strokeBorder(.white, lineWidth: 2)
                    .background(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 3))
                    .frame(width: 16, height: 16)
                    .position(point(hue: hsb.hue, saturation: hsb.saturation))
                    .allowsHitTesting(false)
            }
            .frame(width: size, height: size)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { pick(color(at: $0.location, brightness: v), false) }
                .onEnded { pick(color(at: $0.location, brightness: v), true) })
            .accessibilityElement()
            .accessibilityLabel("Color wheel")
            .accessibilityValue("Hue \(Int(hsb.hue)) degrees, saturation \(Int(hsb.saturation * 100)) percent")
            .accessibilityAdjustableAction { dir in
                let h = hsb.hue + (dir == .increment ? 10 : -10)
                pick(ColorMath.hex(ColorMath.rgb(hue: h, saturation: max(hsb.saturation, 0.5), brightness: v)), true)
            }
            HStack(spacing: Space.sm) {
                Image(systemName: "sun.min").foregroundStyle(.secondary).accessibilityHidden(true)
                Slider(value: Binding(get: { v }, set: { brightness = $0 }), in: 0.2...1) { editing in
                    pick(ColorMath.hex(ColorMath.rgb(hue: hsb.hue, saturation: hsb.saturation, brightness: v)), !editing)
                    if !editing { brightness = nil }
                }
                .accessibilityLabel("Brightness")
                Image(systemName: "sun.max").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            .frame(width: size)
        }
    }

    private func point(hue: Double, saturation: Double) -> CGPoint {
        let a = hue * .pi / 180, r = saturation * Double(size) / 2
        return CGPoint(x: size / 2 + r * cos(a), y: size / 2 + r * sin(a))
    }

    private func color(at p: CGPoint, brightness v: Double) -> String {
        let dx = p.x - size / 2, dy = p.y - size / 2
        var h = atan2(dy, dx) * 180 / .pi
        if h < 0 { h += 360 }
        let s = min(1, hypot(dx, dy) / (size / 2))
        return ColorMath.hex(ColorMath.rgb(hue: h, saturation: s, brightness: v))
    }
}

/// A hexagon of hexagons with a gray strip under it.
struct Honeycomb: View {
    var selected: String?
    var others: [(name: String, hex: String)]
    var pick: (String) -> Void

    private let cells = ColorMath.honeycomb()
    private let r: CGFloat = 10.5   // center to corner

    var body: some View {
        let w = r * sqrt(3)
        let width = w * 13 + 2, height = r * 1.5 * 12 + r * 2 + 2
        VStack(spacing: Space.md) {
            Canvas { ctx, _ in
                for c in cells {
                    let p = center(c, width: width, height: height)
                    let path = hexagon(at: p)
                    ctx.fill(path, with: .color(Color(hexString: c.hex)))
                    ctx.stroke(path, with: .color(.black.opacity(0.08)), lineWidth: 0.5)
                    if !usedBy(c.hex, others).isEmpty {
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(.black.opacity(0.6)))
                    }
                    if c.hex.uppercased() == selected?.uppercased() {
                        ctx.stroke(hexagon(at: p, inset: 1), with: .color(.white), lineWidth: 2)
                        ctx.stroke(hexagon(at: p, inset: -0.5), with: .color(.black), lineWidth: 1)
                    }
                }
            }
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .onTapGesture(coordinateSpace: .local) { loc in
                if let c = cells.min(by: { dist(center($0, width: width, height: height), loc) < dist(center($1, width: width, height: height), loc) }),
                   dist(center(c, width: width, height: height), loc) < r { pick(c.hex) }
            }
            .accessibilityElement()
            .accessibilityLabel("Honeycomb of colors")
            .accessibilityHint("Click a cell to use its color")
            HStack(spacing: 3) {
                ForEach(ColorMath.grays(9), id: \.self) { g in
                    SwatchButton(hex: g, name: g == "#FFFFFF" ? "White" : g == "#000000" ? "Black" : "Gray \(g)",
                                 selected: g.uppercased() == selected?.uppercased(), usedBy: usedBy(g, others), size: 20) { pick(g) }
                }
            }
        }
    }

    private func center(_ c: ColorMath.Cell, width: CGFloat, height: CGFloat) -> CGPoint {
        let w = r * sqrt(3)
        return CGPoint(x: width / 2 + w * (CGFloat(c.q) + CGFloat(c.r) / 2), y: height / 2 + r * 1.5 * CGFloat(c.r))
    }

    private func hexagon(at p: CGPoint, inset: CGFloat = 0) -> Path {
        let rr = r - 0.5 - inset
        var path = Path()
        for i in 0..<6 {
            let a = (Double(i) * 60 - 90) * .pi / 180
            let pt = CGPoint(x: p.x + rr * cos(a), y: p.y + rr * sin(a))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }

    private func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}

/// Basic colors: 12 hues in rows of shades, then grays.
struct BasicGrid: View {
    var selected: String?
    var others: [(name: String, hex: String)]
    var pick: (String) -> Void

    var body: some View {
        Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(Array(ColorMath.basicGrid().enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row, id: \.self) { hex in
                        Button { pick(hex) } label: {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color(hexString: hex))
                                .frame(width: 20, height: 20)
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator.opacity(0.6)))
                                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.primary, lineWidth: hex.uppercased() == selected?.uppercased() ? 2 : 0).padding(-2))
                                .overlay { if !usedBy(hex, others).isEmpty { UsedDot(hex: hex) } }
                        }
                        .buttonStyle(.plain)
                        .help(usedBy(hex, others).isEmpty ? hex : "\(hex), used by \(usedBy(hex, others).joined(separator: ", "))")
                        .accessibilityLabel(hex)
                    }
                }
            }
        }
        .padding(.vertical, Space.xs)
    }
}

/// The narrator's own colors (up to 16, kept on this Mac): click one to use it, Add saves the
/// color shown, right-click removes one.
struct CustomColorsRow: View {
    var selected: String?
    var others: [(name: String, hex: String)]
    var pick: (String) -> Void
    var add: () -> String
    @AppStorage("colors.custom", store: ReadingStyle.store) private var saved = ""

    private var colors: [String] { saved.split(separator: ",").map(String.init).filter { ColorMath.normalizedHex($0) != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text("Custom Colors").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Add Color", systemImage: "plus") {
                    let h = add()
                    guard !CharacterPalette.isTooRed(h) else { return }
                    saved = ([h] + colors.filter { $0 != h }).prefix(16).joined(separator: ",")
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Save the color shown to Custom Colors")
            }
            if colors.isEmpty {
                Text("Colors you add show here, on every book.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(22), spacing: 6), count: 10), alignment: .leading, spacing: 6) {
                    ForEach(colors, id: \.self) { h in
                        SwatchButton(hex: h, name: h, selected: h.uppercased() == selected?.uppercased(), usedBy: usedBy(h, others), size: 18) { pick(h) }
                            .contextMenu {
                                Button("Remove from Custom Colors") { saved = colors.filter { $0 != h }.joined(separator: ",") }
                            }
                    }
                }
            }
        }
    }
}
