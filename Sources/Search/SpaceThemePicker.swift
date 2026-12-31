import SwiftUI

/// Colour…: the space's theme, in one popover by its icon (SpaceTheme.swift).
/// At the top, whether the column is light, dark or as the app; then the
/// field the colours are picked on, a row of ready ones, and how much of the
/// colour and of the grain there is. Every pick is made to the space at
/// once, so the window is the preview; a click elsewhere keeps it, Escape
/// puts back what was there.
///
/// The field is a plain grid of dots, as Arc's, but over the colours each
/// spot gives, where Arc's is over black and a colour is only found by
/// dragging there.
struct SpaceThemePicker: View {
    @ObservedObject var browser: Browser
    let id: UUID
    @Environment(\.colorScheme) private var scheme
    /// The spot a drag has hold of.
    @State private var held: Int?

    static let width: CGFloat = 272

    private var space: Space { browser.spaces.first { $0.id == id } ?? browser.space }
    private var theme: SpaceTheme { space.shownTheme }
    private var plain: Bool { space.look == nil }
    /// The colours shown are the column's, in its light or dark.
    private var dark: Bool { space.theme?.side.map { $0 == .dark } ?? (scheme == .dark) }

    var body: some View {
        VStack(spacing: 12) {
            modes
            ThemeField(spots: plain ? [] : theme.spots, dark: dark, held: $held) { spots in
                browser.editTheme(id) { $0.spots = spots }
            }
            .frame(height: 168)
            counts
            ready
            amount("Intensity", \.intensity)
            amount("Grain", \.grain)
        }
        .padding(14)
        .frame(width: Self.width)
    }

    // MARK: pieces

    private var modes: some View {
        let chosen = space.theme?.side
        return HStack(spacing: 6) {
            mode(nil, "circle.lefthalf.filled", "Sidebar like the app", chosen)
            mode(.light, "sun.max", "Light sidebar", chosen)
            mode(.dark, "moon", "Dark sidebar", chosen)
        }
    }

    private func mode(_ side: Look?, _ symbol: String, _ name: String, _ chosen: Look?) -> some View {
        ThemeButton(symbol: symbol, name: name, on: side == chosen) { browser.setSideLook(id, to: side) }
    }

    private var counts: some View {
        HStack(spacing: 6) {
            ThemeButton(symbol: "minus", name: "Remove a Colour", off: plain || theme.spots.count < 2) {
                browser.editTheme(id) { $0.spots.removeLast() }
            }
            ThemeButton(symbol: "plus", name: "Add a Colour", off: !plain && theme.spots.count >= SpaceTheme.most) {
                browser.editTheme(id) { theme in
                    // With no colour yet, the first ones are the ones shown.
                    guard !plain, let last = theme.spots.last else { return }
                    theme.spots.append(.init(x: (last.x + 0.18).truncatingRemainder(dividingBy: 1), y: min(last.y + 0.12, 0.9)))
                }
            }
        }
    }

    /// None, then eight hues: a click moves the first colour there and the
    /// others by as much, so a pair picked for how it goes together stays one.
    private var ready: some View {
        HStack(spacing: 0) {
            ColourSwatches.swatch(selected: plain, name: "No colour", action: { browser.clearColour(id) }) {
                ZStack {
                    Circle().strokeBorder(Palette.faint, lineWidth: 1)
                    Rectangle().fill(Palette.faint).frame(width: 1, height: ColourSwatches.dot - 4).rotationEffect(.degrees(45))
                }
            }
            ForEach(Self.hues, id: \.name) { hue in
                Spacer(minLength: 0)
                Button {
                    browser.editTheme(id) { theme in
                        guard let first = theme.spots.first else { return }
                        theme.spots = theme.spots.map { spot in
                            let x = (spot.x + hue.x - first.x).truncatingRemainder(dividingBy: 1)
                            return .init(x: x < 0 ? x + 1 : x, y: spot.y)
                        }
                        theme.spots[0].y = min(first.y, 0.1)
                    }
                } label: {
                    Circle().fill(SpaceTheme.Spot(x: hue.x, y: 0.1).colour(dark: dark).vivid)
                        .frame(width: ColourSwatches.dot, height: ColourSwatches.dot)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(hue.name)
                .accessibilityLabel(hue.name)
            }
        }
    }

    static let hues: [(name: String, x: Double)] = [
        ("Red", 0.07), ("Orange", 0.15), ("Amber", 0.24), ("Green", 0.41),
        ("Teal", 0.53), ("Blue", 0.70), ("Violet", 0.83), ("Pink", 0.97),
    ]

    private func amount(_ name: String, _ key: WritableKeyPath<SpaceTheme, Double>) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(name)
                Spacer()
                Text("\(Int((theme[keyPath: key] * 100).rounded()))%").monospacedDigit()
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.muted)
            .accessibilityHidden(true)
            Slider(value: Binding(get: { theme[keyPath: key] },
                                  set: { value in browser.editTheme(id) { $0[keyPath: key] = value } }), in: 0...1)
                .controlSize(.small)
                .labelsHidden()
                .accessibilityLabel(name)
        }
        .opacity(plain ? 0.45 : 1)
        .disabled(plain)
    }
}

/// A small button of the picker, lit while it is the one chosen.
private struct ThemeButton: View {
    let symbol: String
    let name: String
    var on = false
    var off = false
    let act: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: act) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(on ? Palette.ink : Palette.muted)
                .frame(width: 30, height: 26)
                .background(Palette.ink.opacity(on ? 0.13 : hovering && !off ? 0.06 : 0), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(off ? 0.35 : 1)
        .disabled(off)
        .onHover { hovering = $0 }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The field of dots, and the colours picked on it. A press anywhere takes
/// the nearest one there; each can also be tabbed to and moved with the arrows.
private struct ThemeField: View {
    let spots: [SpaceTheme.Spot]
    let dark: Bool
    @Binding var held: Int?
    let change: ([SpaceTheme.Spot]) -> Void
    @FocusState private var focused: Int?

    /// Room at the edges for a whole colour, so every hue can be reached;
    /// the dots go on past it in the colour of the nearest one that can.
    private static let inset: CGFloat = 17
    private static let step: CGFloat = 11

    var body: some View {
        GeometryReader { geo in
            let room = CGSize(width: geo.size.width - Self.inset * 2, height: geo.size.height - Self.inset * 2)
            ZStack(alignment: .topLeading) {
                FieldColours(dark: dark, inset: Self.inset)
                Canvas { context, size in
                    let across = Int(size.width / Self.step), down = Int(size.height / Self.step)
                    for i in 0..<across {
                        for j in 0..<down {
                            let at = CGPoint(x: (CGFloat(i) + 0.5) * size.width / CGFloat(across),
                                             y: (CGFloat(j) + 0.5) * size.height / CGFloat(down))
                            let radius = 1.1
                            context.fill(Path(ellipseIn: CGRect(x: at.x - radius, y: at.y - radius, width: radius * 2, height: radius * 2)),
                                         with: .color(.white.opacity(dark ? 0.35 : 0.8)))
                        }
                    }
                }
                .accessibilityHidden(true)
                ForEach(spots.indices, id: \.self) { index in
                    let size: CGFloat = index == 0 ? 34 : 26
                    Circle().fill(spots[index].colour(dark: dark).vivid)
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .overlay(Circle().inset(by: -2).stroke(Palette.ink.opacity(focused == index ? 0.8 : 0), lineWidth: 1.5))
                        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
                        .frame(width: size, height: size)
                        .focusable()
                        .focused($focused, equals: index)
                        .focusEffectDisabled()
                        .onMoveCommand { way in
                            switch way {
                            case .left: nudge(index, -0.02, 0)
                            case .right: nudge(index, 0.02, 0)
                            case .up: nudge(index, 0, -0.04)
                            case .down: nudge(index, 0, 0.04)
                            @unknown default: break
                            }
                        }
                        .accessibilityElement()
                        .accessibilityLabel("Colour \(index + 1)")
                        .accessibilityHint("Arrow keys move it: hue across, vivid up")
                        .accessibilityValue("Hue \(Int(spots[index].x * 360)) degrees, \(Int((1 - spots[index].y) * 100))% vivid")
                        .accessibilityAdjustableAction { nudge(index, $0 == .increment ? 0.02 : -0.02, 0) }
                        .position(place(spots[index], room))
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        // None yet: the press makes the first.
                        guard !spots.isEmpty else { return change([spot(value.location, room)]) }
                        let index = held.flatMap { spots.indices.contains($0) ? $0 : nil } ?? nearest(value.startLocation, room)
                        held = index
                        var moved = spots
                        moved[index] = spot(value.location, room)
                        change(moved)
                    }
                    .onEnded { _ in held = nil }
            )
        }
        .background(Palette.ground)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
    }

    private func place(_ spot: SpaceTheme.Spot, _ room: CGSize) -> CGPoint {
        CGPoint(x: Self.inset + spot.x * room.width, y: Self.inset + spot.y * room.height)
    }

    private func spot(_ point: CGPoint, _ room: CGSize) -> SpaceTheme.Spot {
        .init(x: (point.x - Self.inset) / room.width, y: (point.y - Self.inset) / room.height)
    }

    private func nearest(_ point: CGPoint, _ room: CGSize) -> Int {
        spots.indices.min { a, b in
            let (one, two) = (place(spots[a], room), place(spots[b], room))
            return hypot(one.x - point.x, one.y - point.y) < hypot(two.x - point.x, two.y - point.y)
        } ?? 0
    }

    private func nudge(_ index: Int, _ x: Double, _ y: Double) {
        guard spots.indices.contains(index) else { return }
        var moved = spots
        moved[index] = .init(x: spots[index].x + x, y: spots[index].y + y)
        change(moved)
    }
}

/// The field's own colours, each where it is picked: rows of the hues, from
/// vivid to quiet. Apart from the dots, so a drag doesn't draw it again.
private struct FieldColours: View {
    let dark: Bool
    let inset: CGFloat

    var body: some View {
        Canvas { context, size in
            let row: CGFloat = 4
            for top in stride(from: 0, to: size.height, by: row) {
                let y = (top + row / 2 - inset) / (size.height - inset * 2)
                let stops = (0...36).map { step -> Gradient.Stop in
                    let x = Double(step) / 36
                    return .init(color: SpaceTheme.Spot(x: x, y: y).colour(dark: dark).vivid, location: x)
                }
                context.fill(Path(CGRect(x: 0, y: top, width: size.width, height: row + 0.5)),
                             with: .linearGradient(Gradient(stops: stops), startPoint: CGPoint(x: inset, y: 0), endPoint: CGPoint(x: size.width - inset, y: 0)))
            }
        }
        .accessibilityHidden(true)
    }
}
