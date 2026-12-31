import AppKit
import SwiftUI

// A space's theme, as Arc's editor makes one: up to three colours picked on
// a field of dots, how strongly they show, how much grain lies over them,
// and whether the column is light or dark, whatever the rest of the app is.
//
// It takes the place of the space's colour and gradient (SpaceGradient.swift)
// once one is picked, and only then: a space without a theme is washed, read
// and written exactly as before. Those are held to a faint band on purpose,
// so the greys keep their step; asked for a vivid column, that band is what
// made it look washed out, on glass above all, where the colour never covers
// more than a third (GlassGround.mostTint). A theme goes up to the colour
// itself, on glass too, and the greys and inks over it change instead
// (Greys.themed).
//
// What is kept is where each colour was picked, not the colour: the same
// place is a bright colour in a light column and a deep one in a dark one,
// so the ink reads on both and "same as the app" can change by itself.

struct SpaceTheme: Codable, Equatable, Hashable {
    /// Where on the field a colour was picked, 0 to 1 each way: the hue
    /// across, and from vivid at the top to quiet at the foot.
    struct Spot: Codable, Equatable, Hashable {
        var x: Double
        var y: Double

        init(x: Double, y: Double) {
            self.x = Self.held(x)
            self.y = Self.held(y)
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            self.init(x: try fields.decode(Double.self, forKey: .x), y: try fields.decode(Double.self, forKey: .y))
        }

        private static func held(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0.5 }

        /// The spot a colour from before themes sits nearest to.
        init(near colour: OKLab) {
            let degrees = atan2(colour.b, colour.a) * 180 / .pi
            self.init(x: (degrees < 0 ? degrees + 360 : degrees) / 360, y: 1 - (colour.chroma - 0.05) / 0.17)
        }

        /// The colour there. Light enough for black ink in a light column,
        /// deep enough for white in a dark one.
        func colour(dark: Bool) -> OKLab {
            let chroma = 0.05 + 0.17 * (1 - y)
            return OKLab(lightness: dark ? 0.28 + 0.13 * (1 - y) : 0.74 + 0.12 * y, chroma: dark ? chroma * 0.8 : chroma, hue: x * 360)
        }
    }

    /// None is no colour of its own: the space's colour or gradient stands.
    var spots: [Spot] = []
    /// The way the colours run, as a gradient's (SpaceGradient.angle).
    var angle: Double = SpaceGradient.defaultAngle
    /// How much of the colour covers the ground, nought to one.
    var intensity: Double = 0.85
    /// How much grain lies over it, nought to one.
    var grain: Double = 0.35
    /// The column light or dark; nil for the same as the app.
    var side: Look?

    static let most = 3
    /// Grain at one: plain to see, where the wash's is only felt.
    static let mostGrain = 0.32

    init(spots: [Spot] = [], angle: Double = SpaceGradient.defaultAngle) {
        self.spots = spots
        self.angle = angle
    }

    private enum CodingKeys: String, CodingKey { case spots, angle, intensity, grain, side }

    /// Never fails, as a gradient's never does: a theme that doesn't read
    /// would otherwise cost the whole list of spaces.
    init(from decoder: Decoder) throws {
        guard let fields = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func amount(_ key: CodingKeys, or usual: Double) -> Double {
            guard let value = try? fields.decode(Double.self, forKey: key), value.isFinite else { return usual }
            return min(max(value, 0), 1)
        }
        spots = Array(((try? fields.decode([Spot].self, forKey: .spots)) ?? []).prefix(Self.most))
        if let value = try? fields.decode(Double.self, forKey: .angle), value.isFinite { angle = value }
        intensity = amount(.intensity, or: intensity)
        grain = amount(.grain, or: grain)
        side = (try? fields.decode(String.self, forKey: .side)).flatMap(Look.init(rawValue:)).flatMap { $0 == .system ? nil : $0 }
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(spots, forKey: .spots)
        try fields.encode(angle, forKey: .angle)
        try fields.encode(intensity, forKey: .intensity)
        try fields.encode(grain, forKey: .grain)
        try fields.encodeIfPresent(side?.rawValue, forKey: .side)
    }

    var coloured: Bool { !spots.isEmpty }
    /// Whether it says anything at all; one that doesn't is kept as none.
    var usable: Bool { coloured || side != nil }

    /// The colours it is drawn with, mixed as a gradient's are.
    func stops(count: Int = 24, dark: Bool) -> [Gradient.Stop] {
        let lab = spots.map { $0.colour(dark: dark) }
        guard let first = lab.first else { return [] }
        guard lab.count > 1 else { return [.init(color: first.vivid, location: 0), .init(color: first.vivid, location: 1)] }
        return (0..<count).map { step in
            let t = Double(step) / Double(count - 1)
            return Gradient.Stop(color: OKLab.along(lab, at: t).vivid, location: t)
        }
    }

    /// The theme a space's first pick starts from: the colours it wears now,
    /// or a green into teal, so the field never opens empty-handed.
    static func starting(from space: Space) -> SpaceTheme {
        let gradient = space.gradient.flatMap { $0.usable ? $0 : nil }
        var spots = (gradient?.colours ?? []).compactMap(OKLab.init(hex:)).map(Spot.init(near:))
        if spots.isEmpty, space.colour > 0, Spaces.colours.indices.contains(space.colour),
           let c = NSColor(Spaces.colours[space.colour]).usingColorSpace(.sRGB) {
            spots = [Spot(near: OKLab(r: c.redComponent, g: c.greenComponent, b: c.blueComponent))]
        }
        if spots.isEmpty { spots = [Spot(x: 0.42, y: 0.25), Spot(x: 0.60, y: 0.40)] }
        return SpaceTheme(spots: Array(spots.prefix(most)), angle: gradient?.angle ?? SpaceGradient.defaultAngle)
    }
}

extension OKLab {
    /// The colour in Display P3, which every Mac screen of late shows: a
    /// good deal more vivid than sRGB can say. One past P3 as well gives up
    /// only as much chroma as it must, as `srgb` does.
    var vivid: Color {
        func p3(_ colour: OKLab) -> (Double, Double, Double) {
            let (r, g, b) = colour.linear
            return (0.8224621 * r + 0.1775380 * g,
                    0.0331941 * r + 0.9668058 * g,
                    0.0170827 * r + 0.0723974 * g + 0.9105199 * b)
        }
        func fits(_ c: (Double, Double, Double)) -> Bool { min(c.0, c.1, c.2) >= -1e-6 && max(c.0, c.1, c.2) <= 1 + 1e-6 }
        var out = p3(self)
        if !fits(out) {
            var low = 0.0, high = 1.0
            for _ in 0..<12 {
                let mid = (low + high) / 2
                if fits(p3(OKLab(L: L, a: a * mid, b: b * mid))) { low = mid } else { high = mid }
            }
            out = p3(OKLab(L: L, a: a * low, b: b * low))
        }
        func encode(_ c: Double) -> Double {
            let c = min(max(c, 0), 1)
            return c <= 0.0031308 ? 12.92 * c : 1.055 * pow(c, 1 / 2.4) - 0.055
        }
        return Color(.displayP3, red: encode(out.0), green: encode(out.1), blue: encode(out.2))
    }
}

// MARK: - the window's part

extension Browser {
    /// The theme of the space on screen, while spaces are on.
    var washTheme: SpaceTheme? { prefs.usesSpaces && !makingSpace ? washSpace.theme : nil }

    /// The column's own light or dark, or nil for the app's.
    var sideLook: Look? { washTheme?.side }

    /// Whether the greys over the column are the theme's: from half its
    /// colour up. Under that the ground is still nearly the plain one, where
    /// a lighter live tab would not show.
    var sideVivid: Bool { washTheme.map { $0.coloured && $0.intensity >= 0.5 } ?? false }

    /// The greys to go with the theme's colours, or nil with none.
    var sideGreys: Greys? { washTheme?.coloured == true ? (sideVivid ? .themed : .tinted) : nil }

    func setSpaceTheme(_ id: UUID, to theme: SpaceTheme?) {
        guard let at = spaces.firstIndex(where: { $0.id == id }) else { return }
        let theme = theme.flatMap { $0.usable ? $0 : nil }
        guard spaces[at].theme != theme else { return }
        spaces[at].theme = theme
        // A drag across the field changes it on every frame: shown at once,
        // written once it has been still a moment.
        themeWrite?.cancel()
        let write = DispatchWorkItem { [weak self] in
            guard let self else { return }
            themeWrite = nil
            Spaces.write(spaces, profile: profileID)
        }
        themeWrite = write
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: write)
    }

    /// The space's theme changed by `change`: its own, or a first one from
    /// the colours it wears.
    func editTheme(_ id: UUID, _ change: (inout SpaceTheme) -> Void) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        var theme = space.shownTheme
        change(&theme)
        setSpaceTheme(id, to: theme)
    }

    /// The column light, dark, or as the app. Only that: a space that wears
    /// a colour from before themes keeps it as it is.
    func setSideLook(_ id: UUID, to side: Look?) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        var theme = space.theme ?? SpaceTheme()
        theme.side = side
        setSpaceTheme(id, to: theme)
    }

    /// No colour at all, the light or dark of the column kept.
    func clearColour(_ id: UUID) {
        guard let space = spaces.first(where: { $0.id == id }) else { return }
        setSpaceColour(id, to: 0)
        var theme = space.theme ?? SpaceTheme()
        theme.spots = []
        setSpaceTheme(id, to: theme)
    }

    /// The window's buttons follow the column they lie on: inactive ones are
    /// a grey made for the appearance they are in.
    func dressLights(_ window: NSWindow?) {
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window?.standardWindowButton(kind)?.appearance = sideLook?.appearance
        }
    }
}

extension Space {
    /// What the picker shows: the theme it has, or the one a first pick would make.
    var shownTheme: SpaceTheme {
        if let theme, theme.coloured { return theme }
        var first = SpaceTheme.starting(from: self)
        first.side = theme?.side
        return first
    }
}

/// The light or dark the column has of its own, and the greys to go with a
/// theme, for everything that lies on its ground: the ground itself, the
/// column, the strip and the bookmarks bar. The page, Settings and every
/// panel stay outside it, and stay the app's.
struct SideDress: ViewModifier {
    @ObservedObject var browser: Browser
    @Environment(\.colorScheme) private var app
    @Environment(\.greys) private var greys

    func body(content: Content) -> some View {
        content
            .environment(\.greys, browser.sideGreys ?? greys)
            .environment(\.colorScheme, browser.sideLook.map { $0 == .dark ? .dark : .light } ?? app)
    }
}

extension View {
    func sideDressed(_ browser: Browser) -> some View { modifier(SideDress(browser: browser)) }
}

// MARK: - drawing

/// A theme's colours across the window, without their intensity.
struct ThemeColours: View {
    let theme: SpaceTheme
    @Environment(\.washRoom) private var room
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { geo in
            let ends = SpaceGradient(colours: [], angle: theme.angle).points(frame: geo.frame(in: .global), room: room)
            LinearGradient(stops: theme.stops(dark: scheme == .dark), startPoint: ends.start, endPoint: ends.end)
        }
    }
}

/// A theme over the ground: its colours at their intensity, and its grain.
struct ThemeWash: View {
    let theme: SpaceTheme

    var body: some View {
        ZStack {
            ThemeColours(theme: theme).opacity(theme.intensity)
            if theme.grain > 0 {
                Image(nsImage: Grain.tile)
                    .resizable(resizingMode: .tile)
                    .opacity(theme.grain * SpaceTheme.mostGrain)
            }
        }
        .allowsHitTesting(false)
    }
}
