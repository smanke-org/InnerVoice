// The character color chooser (the Mac's Views/ColorChooser.swift): Automatic, then
// Palette, Wheel, Honeycomb and Basic tabs, the color as hex, RGB and HSL (Enter applies),
// Suggest Distinct, Custom Colors (this PC, every book), dots on colors other characters
// use, and a warning when the color looks like another character's. Every pick goes through
// CharacterPalette.IsTooRed: red is kept for Who's Speaking?.

using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using InnerVoice.App.UI;
using InnerVoice.Core;

namespace InnerVoice.App.Controls;

public sealed class ColorChooser : UserControl
{
    public static readonly string[] Tabs = ["Palette", "Wheel", "Honeycomb", "Basic"];
    static readonly string[] TabTips =
    [
        "InnerVoice’s colors, by family",
        "Any color: hue around the wheel, strength toward the edge, brightness below",
        "A honeycomb of colors, lighter in the middle",
        "Basic colors in rows of shades",
    ];
    public const int MaxCustom = 16;
    public const string RedWarning = "Red is kept for Who’s Speaking? Pick another color.";

    readonly Func<(string Hex, bool Automatic)> selected;
    readonly Func<List<(string Name, string Hex)>> others;
    readonly Action<string?> pick;
    string draft = "";
    bool redWarning;
    readonly StackPanel root = new() { Spacing = Look.Md, Width = 410, Margin = new Thickness(Look.Lg) };

    /// `selected`: the character's color now; `others`: every other character's name and
    /// color; `pick`: null = Automatic.
    public ColorChooser(Func<(string Hex, bool Automatic)> selected, Func<List<(string Name, string Hex)>> others, Action<string?> pick)
    {
        this.selected = selected;
        this.others = others;
        this.pick = pick;
        Content = root;
        Build();
    }

    /// The color shown (a draft while the wheel drags or after a refused red).
    public string Current => draft.Length > 0 ? draft : selected().Hex;
    bool Automatic => selected().Automatic && draft.Length == 0;
    /// The status line shown under the values, or null (for tests).
    public string? Status { get; private set; }
    public string Tab => Array.IndexOf(Tabs, AppSettings.Current.ColorTab) >= 0 ? AppSettings.Current.ColorTab : "Palette";

    /// Redraws from the character's color (after the document changed).
    public void Reload()
    {
        draft = "";
        redWarning = false;
        Build();
    }

    /// Shows `hex`; picks it when `commit`, unless it's reddish.
    public void Choose(string hex, bool commit)
    {
        draft = hex;
        redWarning = CharacterPalette.IsTooRed(hex);
        if (commit && !redWarning)
        {
            pick(hex);
            draft = hex;
        }
        // The wheel keeps itself while it's dragged (rebuilding it would drop the drag).
        Build(keepBody: Tab == "Wheel");
    }

    /// Suggest Distinct: the color farthest from every other character's.
    public void SuggestDistinct() => Choose(ColorMath.SuggestDistinct(others().Select(o => o.Hex)), commit: true);

    public void ShowTab(string tab)
    {
        if (Array.IndexOf(Tabs, tab) < 0) return;
        AppSettings.Update(x => x.ColorTab = tab);
        Build();
    }

    Control? body;

    void Build(bool keepBody = false)
    {
        root.Children.Clear();
        root.Children.Add(Ui.Headline("Color"));
        root.Children.Add(AutomaticRow());
        root.Children.Add(TabBar());
        if (!keepBody || body is null)
        {
            body = Tab switch
            {
                "Wheel" => new ColorWheel(Current, others(), Choose),
                "Honeycomb" => HoneycombTab(),
                "Basic" => BasicTab(),
                _ => PaletteTab(),
            };
            body.HorizontalAlignment = Tab == "Palette" ? HorizontalAlignment.Stretch : HorizontalAlignment.Center;
        }
        root.Children.Add(body);
        root.Children.Add(new Border { Height = 1, Background = Look.Brush(Look.Separator) });
        root.Children.Add(ValuesRow());
        root.Children.Add(CustomRow());
        root.Children.Add(StatusRow());
    }

    Control AutomaticRow()
    {
        bool on = selected().Automatic && draft.Length == 0;
        var b = new Button
        {
            Background = Brushes.Transparent, Padding = new Thickness(0), HorizontalAlignment = HorizontalAlignment.Stretch,
            Content = Ui.Row(Look.Sm, Ui.Text(on ? "◉" : "○", 15),
                Ui.Column(0, Ui.Text("Automatic", 13), Ui.Caption("Blues and greens for men, pinks and purples for women, warm colors until the book says", TextWrapping.Wrap))),
        };
        ToolTip.SetTip(b, "Let InnerVoice match the color to the character");
        Avalonia.Automation.AutomationProperties.SetName(b, "Automatic");
        b.Click += (_, _) => { draft = ""; redWarning = false; pick(null); Build(); };
        return b;
    }

    Control TabBar()
    {
        var bar = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Center };
        for (int i = 0; i < Tabs.Length; i++)
        {
            var t = Tabs[i];
            var b = new ToggleButton { Content = t, IsChecked = Tab == t, Padding = new Thickness(12, 3) };
            ToolTip.SetTip(b, TabTips[i]);
            b.Click += (_, _) => ShowTab(t);
            bar.Children.Add(b);
        }
        return bar;
    }

    static List<string> UsedBy(string hex, List<(string Name, string Hex)> others) =>
        others.Where(o => string.Equals(o.Hex, hex, StringComparison.OrdinalIgnoreCase)).Select(o => o.Name).ToList();

    bool IsSelected(string hex) => !Automatic && string.Equals(Current, hex, StringComparison.OrdinalIgnoreCase);

    /// A round swatch; a dot marks a color another character already uses.
    Control Swatch(string hex, string name, double size, List<(string Name, string Hex)> others, bool round = true)
    {
        var used = UsedBy(hex, others);
        var fill = new Border
        {
            Width = size, Height = size, CornerRadius = new CornerRadius(round ? size / 2 : 4),
            Background = new SolidColorBrush(Look.Hex(hex)),
            BorderBrush = Look.Brush(Look.Separator), BorderThickness = new Thickness(1),
        };
        if (used.Count > 0)
        {
            var l = ColorMath.Lab(ColorMath.Rgb(hex) ?? new ColorMath.RGB(0.5, 0.5, 0.5)).L;
            fill.Child = new Avalonia.Controls.Shapes.Ellipse
            {
                Width = 6, Height = 6, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
                Fill = new SolidColorBrush(l > 60 ? Color.FromArgb(166, 0, 0, 0) : Color.FromArgb(230, 255, 255, 255)),
            };
        }
        var ring = new Border
        {
            Padding = new Thickness(2), CornerRadius = new CornerRadius(round ? size / 2 + 3 : 6), BorderThickness = new Thickness(2),
            BorderBrush = IsSelected(hex) ? Look.Brush(Look.Ink) : Brushes.Transparent, Child = fill,
        };
        var b = new Button { Padding = new Thickness(0), Background = Brushes.Transparent, BorderThickness = new Thickness(0), Content = ring };
        ToolTip.SetTip(b, used.Count == 0 ? name : $"{name}, used by {string.Join(", ", used)}");
        Avalonia.Automation.AutomationProperties.SetName(b, name);
        b.Click += (_, _) => Choose(hex, commit: true);
        return b;
    }

    Control PaletteTab()
    {
        var all = others();
        var col = new StackPanel { Spacing = Look.Sm };
        foreach (var family in new[] { CharacterPalette.Family.Masculine, CharacterPalette.Family.Feminine, CharacterPalette.Family.Neutral })
        {
            col.Children.Add(Ui.Caption(family.Title()));
            var grid = new UniformGrid { Columns = 8, HorizontalAlignment = HorizontalAlignment.Left };
            foreach (var s in CharacterPalette.SwatchesIn(family)) grid.Children.Add(Swatch(s.Hex, s.Name, 24, all));
            col.Children.Add(grid);
        }
        return col;
    }

    Control HoneycombTab()
    {
        var all = others();
        var grays = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2, HorizontalAlignment = HorizontalAlignment.Center };
        foreach (var g in ColorMath.Grays(9))
            grays.Children.Add(Swatch(g, g == "#FFFFFF" ? "White" : g == "#000000" ? "Black" : $"Gray {g}", 20, all));
        return new StackPanel
        {
            Spacing = Look.Md,
            Children = { new HoneycombView(Automatic ? null : Current, all, hex => Choose(hex, commit: true)), grays },
        };
    }

    Control BasicTab()
    {
        var all = others();
        var col = new StackPanel { Spacing = 2 };
        foreach (var row in ColorMath.BasicGrid())
        {
            var r = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2 };
            foreach (var hex in row) r.Children.Add(Swatch(hex, hex, 20, all, round: false));
            col.Children.Add(r);
        }
        return col;
    }

    /// The color as hex, RGB and HSL, each editable (Enter applies).
    Control ValuesRow()
    {
        var c = ColorMath.Rgb(Current) ?? new ColorMath.RGB(0.5, 0.5, 0.5);
        var hsl = ColorMath.Hsl(c);
        var preview = new Border
        {
            Width = 40, Height = 40, CornerRadius = new CornerRadius(6), Background = new SolidColorBrush(Look.Hex(Current)),
            BorderBrush = Look.Brush(Look.Separator), BorderThickness = new Thickness(1), VerticalAlignment = VerticalAlignment.Top,
        };
        var hex = new TextBox { Text = Current, Width = 96, PlaceholderText = "#3B82F6", FontFamily = new FontFamily("Consolas, Menlo, monospace") };
        ToolTip.SetTip(hex, "Type a color as #RRGGBB and press Enter");
        Avalonia.Automation.AutomationProperties.SetName(hex, "Hex color");
        hex.KeyDown += (_, e) =>
        {
            if (e.Key != Key.Enter) return;
            e.Handled = true;
            if (ColorMath.NormalizedHex(hex.Text ?? "") is { } h) Choose(h, commit: true);
            else hex.Text = Current;
        };
        var suggest = Ui.Button("Suggest Distinct", SuggestDistinct,
            tip: "Pick the color farthest from every other character’s, so each stands out on the page");
        var line1 = Ui.Row(Look.Sm, Label("Hex", 28), hex, suggest);
        var line2 = Ui.Row(Look.Sm,
            NumberBox("R", "Red", Byte(c.R), 255, v => Set(c, r: v)),
            NumberBox("G", "Green", Byte(c.G), 255, v => Set(c, g: v)),
            NumberBox("B", "Blue", Byte(c.B), 255, v => Set(c, b: v)));
        var line3 = Ui.Row(Look.Sm,
            NumberBox("H", "Hue", (int)Math.Round(hsl.Hue, MidpointRounding.AwayFromZero) % 360, 359,
                v => Choose(ColorMath.Hex(ColorMath.FromHsl(v, hsl.Saturation, hsl.Lightness)), commit: true)),
            NumberBox("S", "Saturation", (int)Math.Round(hsl.Saturation * 100, MidpointRounding.AwayFromZero), 100,
                v => Choose(ColorMath.Hex(ColorMath.FromHsl(hsl.Hue, v / 100.0, hsl.Lightness)), commit: true)),
            NumberBox("L", "Lightness", (int)Math.Round(hsl.Lightness * 100, MidpointRounding.AwayFromZero), 100,
                v => Choose(ColorMath.Hex(ColorMath.FromHsl(hsl.Hue, hsl.Saturation, v / 100.0)), commit: true)));
        return Ui.Row(Look.Sm, preview, Ui.Column(Look.Xs, line1, line2, line3));
    }

    static int Byte(double v) => (int)Math.Round(v * 255, MidpointRounding.AwayFromZero);

    void Set(ColorMath.RGB c, int? r = null, int? g = null, int? b = null) =>
        Choose(ColorMath.Hex(new ColorMath.RGB(r is { } rr ? rr / 255.0 : c.R, g is { } gg ? gg / 255.0 : c.G, b is { } bb ? bb / 255.0 : c.B)), commit: true);

    static TextBlock Label(string text, double width)
    {
        var t = Ui.Caption(text);
        t.Width = width;
        t.VerticalAlignment = VerticalAlignment.Center;
        return t;
    }

    static Control NumberBox(string label, string fullName, int value, int max, Action<int> set)
    {
        var box = new TextBox { Text = value.ToString(), Width = 52 };
        ToolTip.SetTip(box, $"{fullName}, 0 to {max}. Press Enter to use it.");
        Avalonia.Automation.AutomationProperties.SetName(box, fullName);
        box.KeyDown += (_, e) =>
        {
            if (e.Key != Key.Enter) return;
            e.Handled = true;
            if (int.TryParse((box.Text ?? "").Trim(), out var v)) set(Math.Clamp(v, 0, max));
            else box.Text = value.ToString();
        };
        return Ui.Row(2, Label(label, 12), box);
    }

    /// Custom Colors: saved on this PC for every book, newest first, at most 16.
    Control CustomRow()
    {
        var all = others();
        var saved = AppSettings.Current.CustomColors.Select(ColorMath.NormalizedHex).OfType<string>().ToList();
        var add = Ui.Button("+", () =>
        {
            var h = Current;
            if (CharacterPalette.IsTooRed(h)) { redWarning = true; draft = h; Build(); return; }
            AppSettings.Update(x => x.CustomColors = new[] { h }.Concat(saved.Where(s => !string.Equals(s, h, StringComparison.OrdinalIgnoreCase))).Take(MaxCustom).ToList());
            Build();
        }, tip: "Save the color shown to Custom Colors");
        Avalonia.Automation.AutomationProperties.SetName(add, "Add Color");
        var head = new DockPanel();
        DockPanel.SetDock(add, Dock.Right);
        head.Children.Add(add);
        head.Children.Add(Label("Custom Colors", 200));
        var col = new StackPanel { Spacing = Look.Xs, Children = { head } };
        if (saved.Count == 0)
        {
            var empty = Ui.Caption("Colors you add show here, on every book.");
            empty.Opacity = 0.7;
            col.Children.Add(empty);
        }
        else
        {
            var grid = new UniformGrid { Columns = 10, HorizontalAlignment = HorizontalAlignment.Left };
            foreach (var h in saved)
            {
                var s = Swatch(h, h, 18, all);
                var remove = new MenuItem { Header = "Remove from Custom Colors" };
                remove.Click += (_, _) =>
                {
                    AppSettings.Update(x => x.CustomColors = saved.Where(o => o != h).ToList());
                    Build();
                };
                s.ContextMenu = new ContextMenu { Items = { remove } };
                grid.Children.Add(s);
            }
            col.Children.Add(grid);
        }
        return col;
    }

    Control StatusRow()
    {
        Status = null;
        if (redWarning)
        {
            Status = RedWarning;
            return Ui.Caption("⚠ " + RedWarning, TextWrapping.Wrap);
        }
        if (!Automatic && ColorMath.TooCloseNeighbor(Current, others()) is { } n)
        {
            Status = $"Looks like {n.Name}’s color. Try Suggest Distinct for one that stands out.";
            return Ui.Row(Look.Xs, Ui.Dot(n.Hex, 10), Ui.Caption(Status, TextWrapping.Wrap));
        }
        return new Panel();
    }
}

/// Hue around the wheel, saturation toward the edge, brightness on the slider below.
sealed class ColorWheel : StackPanel
{
    const int Size = 200;
    readonly Action<string, bool> pick;
    readonly WheelDisc disc;
    double brightness;

    public ColorWheel(string hex, List<(string Name, string Hex)> others, Action<string, bool> pick)
    {
        this.pick = pick;
        var hsb = ColorMath.Hsb(ColorMath.Rgb(hex) ?? new ColorMath.RGB(1, 1, 1));
        brightness = hsb.Brightness;
        Spacing = Look.Sm;
        disc = new WheelDisc(hsb.Hue, hsb.Saturation, brightness, others) { Width = Size, Height = Size };
        Avalonia.Automation.AutomationProperties.SetName(disc, "Color wheel");
        disc.Picked += (h, s, done) => pick(ColorMath.Hex(ColorMath.FromHsb(h, s, brightness)), done);
        var slider = new Slider { Minimum = 0.2, Maximum = 1, Value = Math.Max(0.2, brightness), Width = Size - 40 };
        Avalonia.Automation.AutomationProperties.SetName(slider, "Brightness");
        slider.PropertyChanged += (_, e) =>
        {
            if (e.Property != RangeBase.ValueProperty) return;
            brightness = slider.Value;
            disc.Brightness = brightness;
            pick(ColorMath.Hex(ColorMath.FromHsb(disc.Hue, disc.Saturation, brightness)), false);
        };
        slider.AddHandler(PointerReleasedEvent, (_, _) => pick(ColorMath.Hex(ColorMath.FromHsb(disc.Hue, disc.Saturation, brightness)), true),
            Avalonia.Interactivity.RoutingStrategies.Tunnel | Avalonia.Interactivity.RoutingStrategies.Bubble, handledEventsToo: true);
        Children.Add(disc);
        Children.Add(Ui.Row(Look.Xs, Ui.Caption("☾"), slider, Ui.Caption("☀")));
    }
}

sealed class WheelDisc : Control
{
    readonly List<(string Name, string Hex)> others;
    WriteableBitmap? bitmap;
    double bitmapBrightness = -1;
    public double Hue, Saturation;
    double brightness;
    public event Action<double, double, bool>? Picked;
    bool dragging;

    public WheelDisc(double hue, double saturation, double brightness, List<(string Name, string Hex)> others)
    {
        Hue = hue; Saturation = saturation; this.brightness = brightness; this.others = others;
        Cursor = new Cursor(StandardCursorType.Cross);
    }

    public double Brightness { get => brightness; set { brightness = value; InvalidateVisual(); } }

    Point PointFor(double hue, double s)
    {
        double a = hue * Math.PI / 180, r = s * Bounds.Width / 2;
        return new Point(Bounds.Width / 2 + r * Math.Cos(a), Bounds.Height / 2 + r * Math.Sin(a));
    }

    void PickAt(Point p, bool done)
    {
        double dx = p.X - Bounds.Width / 2, dy = p.Y - Bounds.Height / 2;
        double h = Math.Atan2(dy, dx) * 180 / Math.PI;
        if (h < 0) h += 360;
        Hue = h;
        Saturation = Math.Min(1, Math.Sqrt(dx * dx + dy * dy) / (Bounds.Width / 2));
        InvalidateVisual();
        Picked?.Invoke(Hue, Saturation, done);
    }

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        dragging = true;
        e.Pointer.Capture(this);
        PickAt(e.GetPosition(this), false);
        e.Handled = true;
    }

    protected override void OnPointerMoved(PointerEventArgs e)
    {
        if (dragging) PickAt(e.GetPosition(this), false);
    }

    protected override void OnPointerReleased(PointerReleasedEventArgs e)
    {
        if (!dragging) return;
        dragging = false;
        e.Pointer.Capture(null);
        PickAt(e.GetPosition(this), true);
    }

    public override void Render(DrawingContext ctx)
    {
        int size = (int)Math.Max(1, Bounds.Width);
        if (bitmap is null || bitmapBrightness != brightness || bitmap.PixelSize.Width != size)
        {
            bitmap = Disc(size, brightness);
            bitmapBrightness = brightness;
        }
        ctx.DrawImage(bitmap, new Rect(0, 0, size, size));
        foreach (var o in others)
        {
            var p = ColorMath.Hsb(ColorMath.Rgb(o.Hex) ?? new ColorMath.RGB(1, 1, 1));
            ctx.DrawEllipse(new SolidColorBrush(Look.Hex(o.Hex)), new Pen(Look.Brush(Look.Ink), 1), PointFor(p.Hue, p.Saturation), 5, 5);
        }
        var at = PointFor(Hue, Saturation);
        ctx.DrawEllipse(null, new Pen(new SolidColorBrush(Color.FromArgb(128, 0, 0, 0)), 3), at, 8, 8);
        ctx.DrawEllipse(null, new Pen(Brushes.White, 2), at, 8, 8);
    }

    static WriteableBitmap Disc(int size, double v)
    {
        var bmp = new WriteableBitmap(new PixelSize(size, size), new Vector(96, 96), PixelFormat.Bgra8888, AlphaFormat.Premul);
        using var fb = bmp.Lock();
        var row = new byte[size * 4];
        double c = size / 2.0;
        for (int y = 0; y < size; y++)
        {
            for (int x = 0; x < size; x++)
            {
                double dx = x + 0.5 - c, dy = y + 0.5 - c, d = Math.Sqrt(dx * dx + dy * dy) / c;
                int i = x * 4;
                if (d > 1) { row[i] = row[i + 1] = row[i + 2] = row[i + 3] = 0; continue; }
                double h = Math.Atan2(dy, dx) * 180 / Math.PI;
                if (h < 0) h += 360;
                var rgb = ColorMath.FromHsb(h, d, v);
                double alpha = Math.Clamp((1 - d) * c, 0, 1); // soft edge
                row[i] = (byte)(rgb.B * 255 * alpha); row[i + 1] = (byte)(rgb.G * 255 * alpha); row[i + 2] = (byte)(rgb.R * 255 * alpha); row[i + 3] = (byte)(255 * alpha);
            }
            System.Runtime.InteropServices.Marshal.Copy(row, 0, fb.Address + y * fb.RowBytes, row.Length);
        }
        return bmp;
    }
}

/// A hexagon of hexagons, lighter in the middle (ColorMath.Honeycomb).
sealed class HoneycombView : Control
{
    const double R = 10.5; // center to corner
    static readonly List<ColorMath.Cell> Cells = ColorMath.Honeycomb();
    readonly string? selected;
    readonly List<(string Name, string Hex)> others;
    readonly Action<string> pick;

    public HoneycombView(string? selected, List<(string Name, string Hex)> others, Action<string> pick)
    {
        this.selected = selected; this.others = others; this.pick = pick;
        double w = R * Math.Sqrt(3);
        Width = w * 13 + 2;
        Height = R * 1.5 * 12 + R * 2 + 2;
        Avalonia.Automation.AutomationProperties.SetName(this, "Honeycomb of colors");
        ToolTip.SetTip(this, "Click a cell to use its color");
    }

    Point Center(ColorMath.Cell c)
    {
        double w = R * Math.Sqrt(3);
        return new Point(Width / 2 + w * (c.Q + c.R / 2.0), Height / 2 + R * 1.5 * c.R);
    }

    static StreamGeometry Hexagon(Point p, double inset = 0)
    {
        double rr = R - 0.5 - inset;
        var g = new StreamGeometry();
        using var ctx = g.Open();
        for (int i = 0; i < 6; i++)
        {
            double a = (i * 60 - 90) * Math.PI / 180;
            var pt = new Point(p.X + rr * Math.Cos(a), p.Y + rr * Math.Sin(a));
            if (i == 0) ctx.BeginFigure(pt, true); else ctx.LineTo(pt);
        }
        ctx.EndFigure(true);
        return g;
    }

    public override void Render(DrawingContext ctx)
    {
        var edge = new Pen(new SolidColorBrush(Color.FromArgb(20, 0, 0, 0)), 0.5);
        var dot = new SolidColorBrush(Color.FromArgb(153, 0, 0, 0));
        foreach (var c in Cells)
        {
            var p = Center(c);
            ctx.DrawGeometry(new SolidColorBrush(Look.Hex(c.Hex)), edge, Hexagon(p));
            if (others.Any(o => string.Equals(o.Hex, c.Hex, StringComparison.OrdinalIgnoreCase))) ctx.DrawEllipse(dot, null, p, 2.5, 2.5);
            if (string.Equals(c.Hex, selected, StringComparison.OrdinalIgnoreCase))
            {
                ctx.DrawGeometry(null, new Pen(Brushes.White, 2), Hexagon(p, 1));
                ctx.DrawGeometry(null, new Pen(Brushes.Black, 1), Hexagon(p, -0.5));
            }
        }
    }

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        var at = e.GetPosition(this);
        static double Dist(Point a, Point b) => Math.Sqrt((a.X - b.X) * (a.X - b.X) + (a.Y - b.Y) * (a.Y - b.Y));
        var nearest = Cells.MinBy(c => Dist(Center(c), at));
        if (Dist(Center(nearest), at) < R) { pick(nearest.Hex); e.Handled = true; }
    }
}
