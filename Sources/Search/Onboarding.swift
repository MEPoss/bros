import MetalKit
import SwiftUI

/// Pathfinder's welcome, in place of Search's (Welcome.swift, left as it comes): what it is, what to bring over,
/// where the tabs go, links from other apps. Or, after the update that brought the intro, a page with the news.
/// The colour is the one the intro leaves (Intro.swift); at the end it opens dot by dot on the browser.
struct Onboarding: View {
    @ObservedObject var browser: Browser
    @ObservedObject var prefs: Preferences
    @ObservedObject private var intro = Intro.shared
    @ObservedObject private var likeArc = LikeArc.shared

    @State private var page = 0
    @State private var left: CFTimeInterval?

    // Bringing things over.
    @State private var sources: [ImportSource] = []
    @State private var unreadable: [String] = []
    @State private var source: ImportSource?
    @State private var wantsPasswords = true
    @State private var wantsBookmarks = true
    @State private var wantsHistory = true
    @State private var bringing = false
    @State private var brought: String?

    @State private var arcSaid: String?
    @State private var isDefault = Links.isDefault
    @State private var handsOff = SyncDefault.startsNow().handoff

    static let deep = Color(red: 0.55, green: 0.19, blue: 0.01)

    var body: some View {
        ZStack {
            OnboardingGround(left: left)
                .background(left == nil ? Color(red: 0.48, green: 0.16, blue: 0.01) : .clear)
            ZStack {
                if intro.news {
                    news
                } else {
                    switch page {
                    case 0: welcome
                    case 1: bring
                    case 2: tabs
                    default: links
                    }
                }
            }
            .id(page)
            .transition(.asymmetric(insertion: .offset(x: 44).combined(with: .opacity),
                                    removal: .offset(x: -44).combined(with: .opacity)))
            .padding(24)
            .opacity(intro.flying || left != nil ? 0 : 1)
            .animation(.easeOut(duration: 0.25), value: left)
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .animation(Motion.glide, value: page)
        .transition(.opacity)
    }

    // MARK: - the pages

    private var welcome: some View {
        sheet("Welcome to \(Brand.name)", "A browser that treats your open tabs like files.") {
            points([
                ("folder", "Tabs work like files", "Every page you open lands in the Workspace. Sort it into folders, give it a status or a due date."),
                ("tray.and.arrow.down", "Keep a page, close its tab", "What you keep stays in its folder after the tab is gone. Press ⌥⌘S."),
                ("keyboard", "Move without the mouse", "⌘K opens the Workspace. The arrows take you through folders and links."),
            ])
        } buttons: {
            main("Continue") { next() }
        }
    }

    private var news: some View {
        sheet("What's new in \(Brand.name)", "Version \(Updater.version)") {
            points([
                ("sparkles", "An entrance", "The one you have just seen, with its own sound. It plays only once."),
                ("app.dashed", "Five icons for the Dock", "Pick one in Settings › Appearance › App icon."),
                ("arrow.triangle.2.circlepath", "Your Macs, kept alike", "Sync Macs goes through a folder of yours, in Settings › General."),
            ])
        } buttons: {
            main("Continue") { finish() }
        }
    }

    private var bring: some View {
        sheet("Bring your things over", "Nothing in the other browser changes.") {
            VStack(alignment: .leading, spacing: 20) {
                if let chosen = source {
                    if sources.count > 1 { picker(chosen) } else { Text("From \(chosen.name)").font(.system(size: 14, weight: .semibold)) }
                    if chosen.importsPasswords {
                        choice("Passwords", "They go into your keychain. macOS asks once for the key.", $wantsPasswords)
                    } else {
                        Text(chosen.passwordsInPasswordsApp
                             ? "\(chosen.name) keeps passwords in the Passwords app: export them there, then bring in the file below."
                             : "Passwords from \(chosen.name) aren't supported yet.")
                    }
                    choice("Bookmarks", "Folders and all.", $wantsBookmarks)
                    choice("History", "So the address field knows where you go.", $wantsHistory)
                } else if unreadable.isEmpty {
                    Text("No other browser found on this Mac.")
                }
                if !unreadable.isEmpty { Text(unreadable.joined(separator: "\n")) }
                if let brought { Label(brought, systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)) }
                Button("From a file another browser exported…") { browser.importFile() }
                    .buttonStyle(.plain).underline()
            }
            .font(.system(size: 13))
            .fixedSize(horizontal: false, vertical: true)
            .disabled(bringing)
        } buttons: {
            if source == nil || brought != nil {
                main("Continue") { next() }
            } else {
                second("Not now") { next() }.disabled(bringing)
                main(bringing ? "Bringing…" : "Bring them in") { bringAll() }
                    .disabled(bringing || !(wantsBookmarks || wantsHistory || (wantsPasswords && source?.importsPasswords == true)))
            }
        }
        .onAppear {   // looks through the other browsers' folders: only here
            guard sources.isEmpty else { return }
            sources = ImportSource.installed()
            source = sources.first
            unreadable = Chromium.unreadable().map(\.message)
        }
    }

    private var tabs: some View {
        sheet("Where do you want your tabs?", "Change your mind any time with ⇧⌘S.") {
            VStack(spacing: 18) {
                HStack(spacing: 20) {
                    way("Down the side", side: true)
                    way("Across the top", side: false)
                }
                if let arcSaid { Text(arcSaid).font(.system(size: 13)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            }
        } buttons: {
            if arcSaid != nil, likeArc.undoable(prefs) {
                second("Undo") {
                    withAnimation(Motion.glide) { likeArc.undo(prefs) }
                    arcSaid = nil
                }
            } else if !prefs.looksLikeArc {
                second("Set Up Like Arc") { arcSaid = LikeArc.said(withAnimation(Motion.glide) { likeArc.setUp(prefs) }) }
            }
            main("Continue") { next() }
        }
    }

    private var links: some View {
        sheet(isDefault ? "Links open in \(Brand.name)" : "Open links in \(Brand.name)?",
              isDefault ? "It is your default browser." : "Links from Mail, Slack and other apps go to your default browser.") {
            choice("Handoff", "Pick up the page in front on your iPhone and iPad.", $handsOff)
        } buttons: {
            if isDefault {
                main("Start browsing") { finish() }
            } else {
                second("Not now") { finish() }
                main("Make it the default") { Links.becomeDefault { _ in isDefault = Links.isDefault } }
            }
        }
    }

    // MARK: - doing

    private func next() { page += 1 }

    private func finish() {
        guard left == nil else { return }
        if intro.news {
            intro.news = false
        } else {
            SyncDefault.welcomeLeft(sync: ICloudSync.shared.on, handoff: handsOff, prefs: prefs, icloud: ICloudSync.shared)
            prefs.welcomed = true
        }
        guard !Motion.reduced, IntroKit.shared != nil else { return withAnimation(Motion.settle) { browser.welcoming = false } }
        left = CACurrentMediaTime()
        DispatchQueue.main.asyncAfter(deadline: .now() + OnboardingGround.leaving) { browser.welcoming = false }
    }

    private func bringAll() {
        guard let source else { return }
        let profile = source.usual   // the one used most recently
        bringing = true
        var lines: [String] = []
        let group = DispatchGroup()
        if wantsPasswords, source.importsPasswords {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                let outcome = Result { try source.read(profile: profile) }
                DispatchQueue.main.async {
                    switch outcome {
                    case .success(let found):
                        let kept = browser.keep(found)
                        ImportRecords.note(source.name, passwords: kept)
                        lines.append("\(kept) passwords" + (found.undecrypted > 0 ? " (\(found.undecrypted) couldn't be decrypted)" : ""))
                    case .failure(Chromium.Trouble.noPassphrase): lines.append("passwords: macOS didn't hand over the key")
                    case .failure(Mozilla.Trouble.primaryPassword): lines.append("passwords: \(source.name) has a primary password, export them from it")
                    case .failure: lines.append("passwords: nothing readable")
                    }
                    group.leave()
                }
            }
        }
        if wantsBookmarks { lines.append("\(browser.takeBookmarks(from: source, profile: profile).added) bookmarks") }
        if wantsHistory {
            group.enter()
            browser.takePlaces(from: source, profile: profile) { count in
                lines.append("\(count) places")
                group.leave()
            }
        }
        group.notify(queue: .main) {
            bringing = false
            brought = lines.joined(separator: " · ")
            browser.relist()
        }
    }

    // MARK: - pieces

    private func sheet(_ title: String, _ line: String, @ViewBuilder content: () -> some View, @ViewBuilder buttons: () -> some View) -> some View {
        VStack(spacing: 0) {
            Text(title).font(.system(size: 34, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text(line).font(.system(size: 16)).padding(.top, 8)
            content().frame(maxWidth: 520).padding(.top, 34)
            HStack(spacing: 12) { buttons() }.padding(.top, 36)
        }
        .multilineTextAlignment(.center)
    }

    private func points(_ points: [(symbol: String, title: String, text: String)]) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            ForEach(points, id: \.title) { point in
                HStack(spacing: 16) {
                    Image(systemName: point.symbol).font(.system(size: 24)).frame(width: 40).accessibilityHidden(true)
                    lines(point.title, point.text)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func lines(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14, weight: .semibold))
            Text(text).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
    }

    private func main(_ title: String, act: @escaping () -> Void) -> some View {
        Button(title, action: act).buttonStyle(OnboardingButton(filled: true)).keyboardShortcut(.defaultAction)
    }

    private func second(_ title: String, act: @escaping () -> Void) -> some View {
        Button(title, action: act).buttonStyle(OnboardingButton(filled: false))
    }

    private func choice(_ title: String, _ text: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on) { lines(title, text) }.toggleStyle(OnboardingSwitch())
    }

    private func picker(_ chosen: ImportSource) -> some View {
        HStack(spacing: 4) {
            ForEach(sources.indices, id: \.self) { i in
                let mine = sources[i] == chosen
                Button { source = sources[i]; brought = nil } label: {
                    Text(sources[i].name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(mine ? Self.deep : .white)
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background(.white.opacity(mine ? 1 : 0), in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(mine ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.white.opacity(0.16), in: Capsule())
    }

    /// One of the two ways, as a small drawing of the window.
    private func way(_ title: String, side: Bool) -> some View {
        let chosen = prefs.sidebar == side, ink = chosen ? Self.deep : .white
        func tab(_ i: Int) -> some View { RoundedRectangle(cornerRadius: 3).fill(ink.opacity(i == 0 ? 0.75 : 0.28)).frame(height: 9) }
        return Button { withAnimation(Motion.glide) { prefs.sidebar = side } } label: {
            VStack(spacing: 10) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(chosen ? 1 : 0.2))
                    if side {
                        HStack(spacing: 0) {
                            VStack(spacing: 6) { ForEach(0..<5, id: \.self) { tab($0) } }
                                .frame(width: 52).padding(11).frame(maxHeight: .infinity, alignment: .top)
                            Rectangle().fill(ink.opacity(0.2)).frame(width: 1)
                        }
                    } else {
                        VStack(spacing: 0) {
                            HStack(spacing: 6) { ForEach(0..<4, id: \.self) { tab($0) } }.padding(11)
                            Rectangle().fill(ink.opacity(0.2)).frame(height: 1)
                        }
                    }
                }
                .frame(width: 226, height: 126)
                Label(title, systemImage: chosen ? "checkmark.circle.fill" : "circle").font(.system(size: 14, weight: .semibold))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

private struct OnboardingButton: ButtonStyle {
    let filled: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(filled ? Onboarding.deep : .white)
            .padding(.horizontal, 22)
            .frame(minWidth: 140, minHeight: 36)
            .background(.white.opacity(filled ? (hovering ? 0.9 : 1) : (hovering ? 0.26 : 0.16)), in: Capsule())
            .opacity(!enabled ? 0.5 : configuration.isPressed ? 0.7 : 1)
            .contentShape(Capsule())
            .onHover { hovering = $0 }
            .animation(Motion.quick, value: hovering)
    }
}

private struct OnboardingSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { withAnimation(Motion.settle) { configuration.isOn.toggle() } } label: {
            HStack(spacing: 14) {
                configuration.label
                Spacer()
                Capsule().fill(.white.opacity(configuration.isOn ? 1 : 0.3)).frame(width: 38, height: 22)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Onboarding.deep : .white).padding(3)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// The moving colour behind the pages, on the intro's own clock and dots. Still under Reduce Motion.
private struct OnboardingGround: NSViewRepresentable {
    static let leaving = 0.95
    let left: CFTimeInterval?

    func makeNSView(context: Context) -> Ground {
        let view = Ground(frame: .zero, device: IntroKit.shared?.device)
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.layer?.isOpaque = false
        view.delegate = view
        view.isPaused = Motion.reduced
        view.enableSetNeedsDisplay = Motion.reduced
        view.setAccessibilityElement(false)
        Intro.shared.landing = view
        return view
    }

    func updateNSView(_ view: Ground, context: Context) { view.left = left }

    final class Ground: MTKView, MTKViewDelegate {
        var left: CFTimeInterval?
        private let born = CACurrentMediaTime()

        nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
        nonisolated func draw(in view: MTKView) { MainActor.assumeIsolated { render() } }

        private func render() {
            guard bounds.width > 0, let screen = window?.screen ?? NSScreen.main else { return }
            let now = CACurrentMediaTime(), scale = drawableSize.width / bounds.width
            IntroKit.shared?.drawGround(at: isPaused ? 10 : now - (Intro.shared.start ?? born - 10),
                                        leaving: left.map { min(1, (now - $0) / (OnboardingGround.leaving - 0.05)) } ?? 0,
                                        size: bounds.size, scale: scale,
                                        dot: IntroScene.dot(screen.frame.size, scale: screen.backingScaleFactor), in: self)
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
