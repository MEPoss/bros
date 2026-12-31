import AppKit
import SwiftUI
import XCTest
@testable import Search

/// A space's theme (SpaceTheme.swift): kept beside what was there, read
/// without ever costing the list, covering the ground as far as asked, and
/// readable whatever is picked; and a column light or dark on its own.
@MainActor
final class SpaceThemeTests: XCTestCase {
    override class func setUp() {
        TestWorld.enter()
        super.setUp()
    }

    private func read(_ theme: String) throws -> [Space] {
        try JSONDecoder().decode([Space].self, from: Data(#"[{"id":"00000000-0000-0000-0000-000000000001","name":"P","colour":4,"theme":\#(theme)}]"#.utf8))
    }

    func testASpaceFromBeforeThemesIsUnchanged() throws {
        let space = Space.first()
        XCTAssertNil(space.look)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode([space]), as: UTF8.self).contains("theme"))
    }

    func testAThemeIsKeptAndADamagedOneCostsNothing() throws {
        var space = Space.first()
        var theme = SpaceTheme(spots: [.init(x: 0.2, y: 0.1), .init(x: 0.9, y: 1)], angle: 45)
        theme.intensity = 1; theme.grain = 0.5; theme.side = .light
        space.theme = theme
        XCTAssertEqual(try JSONDecoder().decode([Space].self, from: JSONEncoder().encode([space]))[0].theme, theme)
        for damaged in ["3", "[]", #"{"spots":"x"}"#, #"{"spots":[{"x":1}],"side":"green"}"#] {
            let back = try read(damaged)
            XCTAssertEqual(back[0].look, .colour(4), damaged)
        }
        let wild = try read(#"{"spots":[{"x":9,"y":-4}],"intensity":7,"grain":-1,"side":"system"}"#)[0].theme
        XCTAssertEqual(wild?.spots, [.init(x: 1, y: 0)])
        XCTAssertEqual(wild?.intensity, 1)
        XCTAssertEqual(wild?.grain, 0)
        XCTAssertNil(wild?.side)
    }

    func testPickingClearingAndPuttingBack() throws {
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let previous = browser.prefs.usesSpaces
        defer { browser.prefs.usesSpaces = previous }
        browser.prefs.usesSpaces = true
        let id = browser.space.id
        browser.setSpaceColour(id, to: 4)
        browser.setSideLook(id, to: .light)
        XCTAssertEqual(browser.sideLook, .light)
        XCTAssertEqual(browser.wash, .colour(4), "light alone leaves the colour as it was")
        browser.editTheme(id) { $0.intensity = 1 }
        guard case .theme(let theme)? = browser.wash else { return XCTFail("a theme now") }
        XCTAssertEqual(theme.spots.count, 1, "begun from the colour it wore")
        XCTAssertEqual(theme.side, .light)
        XCTAssertTrue(browser.sideVivid)
        browser.clearColour(id)
        XCTAssertNil(browser.wash)
        XCTAssertEqual(browser.sideLook, .light, "no colour, still light")
        browser.restoreLook(id, colour: 4, gradient: nil)
        XCTAssertEqual(browser.wash, .colour(4))
        XCTAssertNil(browser.space.theme)
        browser.prefs.usesSpaces = false
        XCTAssertNil(browser.sideLook)
        browser.themeWrite?.cancel()
        browser.setSpaceColour(id, to: 0)
    }

    func testAThemeSyncsAsAnItemOfItsOwn() throws {
        var space = Space(id: UUID(), name: "S", colour: 1)
        space.theme = SpaceTheme(spots: [.init(x: 0.3, y: 0.2)])
        let items = SyncItems.spaces([space])
        let key = SyncItems.themeKey(space.id)
        XCTAssertTrue(SyncItems.understood(key, try XCTUnwrap(items[key])))
        let back = SyncItems.applySpaces(items, to: [], profile: Profile.personalID, home: Space.firstID)
        XCTAssertEqual(back.first { $0.id == space.id }?.theme, space.theme)
    }

    // MARK: - reading on it

    private func luminance(_ c: (Double, Double, Double)) -> Double { 0.2126 * c.0 + 0.7152 * c.1 + 0.0722 * c.2 }
    private func contrast(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }
    private func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

    /// Every colour of the field, light and dark, from none of it to all,
    /// with the greys that go with each (Browser.sideGreys): the titles reach
    /// 4.5 to 1 on the ground and on the live tab's.
    func testTitlesReadOnEveryColour() throws {
        for dark in [false, true] {
            let look = try XCTUnwrap(NSAppearance(named: dark ? .darkAqua : .aqua))
            for (greys, amounts) in [(Greys.themed, [0.5, 0.85, 1]), (.tinted, [0, 0.25, 0.49])] {
            var inks: [(NSColor, String)] = [], lit = NSColor.clear
            look.performAsCurrentDrawingAppearance {
                inks = [(NSColor(greys.muted), "muted"), (Palette.NS.ink, "ink")]
                    .map { (NSColor(cgColor: $0.0.cgColor)?.usingColorSpace(.sRGB) ?? .black, $0.1) }
                lit = NSColor(cgColor: NSColor(greys.wash).cgColor)?.usingColorSpace(.sRGB) ?? .clear
            }
            var worst: [String: Double] = [:]
            for amount in amounts {
                for x in stride(from: 0.0, through: 1, by: 0.025) {
                    for y in stride(from: 0.0, through: 1, by: 0.25) {
                        let ground = dark ? 0.075 : 0.955
                        let c = SpaceTheme.Spot(x: x, y: y).colour(dark: dark).srgb
                        let on = [c.0, c.1, c.2].map { $0 * amount + ground * (1 - amount) }
                        for (ink, name) in inks {
                            for tab in [0, lit.alphaComponent] {
                                let under = on.map { $0 * (1 - tab) + lit.redComponent * tab }
                                let over = zip(under, [ink.redComponent, ink.greenComponent, ink.blueComponent]).map { $0 * (1 - ink.alphaComponent) + $1 * ink.alphaComponent }
                                func l(_ v: [Double]) -> Double { luminance((linear(v[0]), linear(v[1]), linear(v[2]))) }
                                worst[name] = min(worst[name] ?? 99, contrast(l(under), l(over)))
                            }
                        }
                    }
                }
            }
            print("contrast", dark ? "dark" : "light", amounts, worst)
            for (name, value) in worst { XCTAssertGreaterThanOrEqual(value, 4.5, "\(name), \(dark ? "dark" : "light")") }
            }
        }
    }

    // MARK: - drawn

    private func picture(_ view: some View, app dark: Bool, size: CGSize) throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        if let folder = ProcessInfo.processInfo.environment["THEME_SHOTS"] {
            shot += 1
            try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(folder)/\(name.filter(\.isLetter))-\(shot).png"))
        }
        return rep
    }
    private var shot = 0

    /// In a dark app a light column's ground is the light one, dynamic
    /// greys and all, and what lies outside it stays dark.
    func testAColumnLightInADarkApp() throws {
        _ = NSApplication.shared
        let browser = Browser(record: WindowRecord())
        defer { browser.closeAll() }
        let previous = (browser.prefs.usesSpaces, browser.prefs.glass)
        defer { (browser.prefs.usesSpaces, browser.prefs.glass) = previous }
        browser.prefs.usesSpaces = true
        browser.prefs.glass = false
        let id = browser.space.id
        defer { browser.setSpaceTheme(id, to: nil); browser.themeWrite?.cancel() }
        browser.setSideLook(id, to: .light)
        let rep = try picture(HStack(spacing: 0) { Palette.frame.sideDressed(browser); Palette.frame }, app: true, size: CGSize(width: 80, height: 40))
        func white(_ x: Double) -> CGFloat { rep.colorAt(x: Int(Double(rep.pixelsWide) * x), y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB)?.greenComponent ?? -1 }
        XCTAssertEqual(white(0.25), 0.955, accuracy: 0.02)
        XCTAssertEqual(white(0.75), 0.075, accuracy: 0.02)

        for side in [Look.light, .dark] {
            browser.setSideLook(id, to: side)
            browser.editTheme(id) { $0.spots = [.init(x: 0.42, y: 0.1), .init(x: 0.6, y: 0.3)]; $0.intensity = 1; $0.grain = 0.35 }
            _ = try picture(SideBar(browser: browser, prefs: browser.prefs, onFrame: true).sideDressed(browser), app: true, size: CGSize(width: 240, height: 500))
            _ = try picture(SpaceThemePicker(browser: browser, id: id).background(Color(nsColor: .windowBackgroundColor)), app: true, size: CGSize(width: 272, height: 400))
        }
        _ = try picture(SpaceThemePicker(browser: browser, id: id).background(Color(nsColor: .windowBackgroundColor)), app: false, size: CGSize(width: 272, height: 400))
        // Grain aside, all of the colour: nothing of the ground is left.
        browser.editTheme(id) { $0.spots = [.init(x: 0.42, y: 0.1)]; $0.grain = 0; $0.side = .light }
        let full = try picture(ZStack { Palette.frame; SpaceWash(look: browser.wash) }.sideDressed(browser), app: true, size: CGSize(width: 40, height: 40))
        let got = try XCTUnwrap(full.colorAt(x: 20, y: 20)?.usingColorSpace(.displayP3)), want = NSColor(SpaceTheme.Spot(x: 0.42, y: 0.1).colour(dark: false).vivid).usingColorSpace(.displayP3)!
        XCTAssertEqual(got.greenComponent, want.greenComponent, accuracy: 0.04)
        XCTAssertEqual(got.redComponent, want.redComponent, accuracy: 0.08)
    }
}
