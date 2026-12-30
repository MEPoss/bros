import AVFoundation
import MetalKit
import SwiftUI

/// Once for everyone, on a new installation or after the update that brought it: a full screen animation with
/// its sound (IntroScene.swift). It ends with the colours of the icon becoming the
/// window, on the onboarding or, for who had Pathfinder already, on a page with the news (Onboarding.swift). The window waits behind, unseen, until the picture covers the desktop.
@MainActor
final class Intro: NSObject, ObservableObject, MTKViewDelegate {
    static let shared = Intro()
    /// Only in the test copy: plays every time, and the welcome with it.
    static let always = Bundle.main.object(forInfoDictionaryKey: "PathfinderAlwaysPlaysIntro") as? Bool == true
    private static let key = "intro.played"

    /// The onboarding's words wait until the window is made.
    @Published private(set) var flying = false
    /// The onboarding shows the news: this is an update. Put back when it is left.
    @Published var news = false
    /// The ground of the onboarding.
    weak var landing: NSView?

    private var panel: IntroPanel?
    private var screen: NSScreen?
    private var scene: IntroScene?
    private var sound: AVAudioPlayer?
    private var shown: CFTimeInterval = 0   // on screen, maybe not drawn yet: a locked Mac draws nothing
    private(set) var start: CFTimeInterval?   // the ground of the onboarding keeps the same time
    private var name: NSTextField?
    private var held: [NSWindow] = []
    private weak var hidden: NSWindow?  // the onboarding's, out of sight until the blob has become it
    private weak var front: NSWindow?   // the window that had the keys, to give them back
    private var running = false, opened = false, aimed = false, given = false, leaving = false
    private let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

    /// Not had yet, and opened by itself rather than by a link (then it waits for the next time). Never one the
    /// bench drives or that starts hidden, nor over VoiceOver, which would have nothing to read.
    private static func due() -> Bool {
        guard Brand.isFork, !Shared.prefs.bench, !NSApp.isHidden,
              !NSWorkspace.shared.isVoiceOverEnabled else { return false }
        return always || !Store.settings.bool(forKey: key)
    }

    func playIfDue() {
        guard !running, Self.due(), let screen = NSScreen.main,
              let icon = Self.picture() else { return }
        Store.settings.set(true, forKey: Self.key)
        running = true
        flying = true
        news = Shared.prefs.welcomed && !Self.always
        self.screen = screen
        front = NSApp.keyWindow
        for window in NSApp.windows where window.contentView != nil && !(window is NSPanel) { hold(window) }
        // The shaders take a moment to compile.
        DispatchQueue.global(qos: .userInitiated).async {
            let scene = IntroScene(icon: icon)
            let sound = Bundle.main.url(forResource: "intro", withExtension: "m4a").flatMap { try? AVAudioPlayer(contentsOf: $0) }
            sound?.prepareToPlay()
            DispatchQueue.main.async { self.begin(scene, sound) }
        }
    }

    /// A browser window that comes while the desktop still shows stays out of sight.
    func hold(_ window: NSWindow) {
        guard running, !opened, !held.contains(window) else { return }
        held.append(window)
        if front == nil { front = window }
        window.alphaValue = 0
    }

    private static func picture() -> CGImage? {
        var rect = CGRect(x: 0, y: 0, width: 1024, height: 1024)
        return NSApp.applicationIconImage.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    private func begin(_ scene: IntroScene?, _ sound: AVAudioPlayer?) {
        guard let scene, let screen else { return done() }   // no Metal: straight to the browser
        self.scene = scene
        self.sound = sound
        let panel = IntroPanel(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        // Above the menu bar and the Dock.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.skip = { [weak self] in self?.skip() }
        let view = IntroView(frame: CGRect(origin: .zero, size: screen.frame.size), device: scene.device)
        view.colorPixelFormat = .bgra8Unorm
        view.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.layer?.isOpaque = false
        view.preferredFramesPerSecond = max(60, screen.maximumFramesPerSecond)
        view.delegate = self
        view.setAccessibilityElement(false)
        // The name, under the icon.
        let side = IntroScene.dot(screen.frame.size, scale: screen.backingScaleFactor) * 64
        let name = NSTextField(labelWithString: Brand.name)
        name.font = .systemFont(ofSize: side * 0.165, weight: .semibold)
        name.textColor = .white
        name.alphaValue = 0
        name.sizeToFit()
        name.setFrameOrigin(NSPoint(x: view.bounds.midX - name.frame.width / 2, y: view.bounds.midY - side * 0.69 - name.frame.height / 2))
        name.setAccessibilityElement(false)
        self.name = name
        let content = NSView(frame: view.frame)
        content.addSubview(view)
        content.addSubview(name)
        panel.contentView = content
        panel.setFrame(screen.frame, display: true)
        self.panel = panel
        if still { panel.alphaValue = 0 }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        shown = CACurrentMediaTime()
        NSCursor.setHiddenUntilMouseMoves(true)
        if still { fade(to: 1, duration: 0.6) }
        NotificationCenter.default.addObserver(self, selector: #selector(left), name: NSApplication.didResignActiveNotification, object: nil)
    }

    /// Click, Esc, Space or Return. Not in the first second: a click too many on the icon, or a word being
    /// typed as the app opens, would lose it for good.
    private func skip() {
        guard !leaving, scene != nil, CACurrentMediaTime() - (start ?? shown) > 1 else { return }
        open()
        flying = false
        leave(after: 0.1, duration: 0.35)
        sound?.setVolume(0, fadeDuration: 0.6)
    }

    /// The user went to another app.
    @objc private func left() {
        guard !leaving else { return }
        // At launch macOS can pass the front back and forth: only if it is still elsewhere a moment later,
        // and not before the picture covers the desktop.
        let from = CACurrentMediaTime()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            guard !self.leaving, self.scene != nil, !NSApp.isActive,
                  let start = self.start, from - start > IntroTime.night + 0.5 else { return }
            self.open()
            self.flying = false
            self.sound?.setVolume(0, fadeDuration: 0.3)
            self.leave(after: 0, duration: 0.3)
        }
    }

    private func open() {
        guard !opened else { return }
        opened = true
        held.forEach { $0.alphaValue = 1 }
        held = []
        if news { (Browsers.front ?? Browsers.primary)?.welcoming = true }
    }

    /// Where the onboarding is, if that is on this screen.
    private func aim() {
        aimed = true
        guard let landing, let window = landing.window, window.isVisible, let screen,
              window.frame.intersects(screen.frame) else { return flying = false }
        let spot = window.convertToScreen(landing.convert(landing.bounds, to: nil))
        scene?.window = CGRect(x: spot.minX - screen.frame.minX, y: screen.frame.maxY - spot.maxY, width: spot.width, height: spot.height)
        window.alphaValue = 0
        hidden = window
    }

    private func reveal() {
        hidden?.alphaValue = 1
        hidden = nil
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel?.animator().alphaValue = alpha
        }
    }

    private func leave(after delay: TimeInterval, duration: TimeInterval) {
        leaving = true
        reveal()
        panel?.ignoresMouseEvents = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.fade(to: 0, duration: duration) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + duration + 0.05) { self.done() }
    }

    private func done() {
        NotificationCenter.default.removeObserver(self)
        open()
        reveal()
        flying = false
        running = false
        let wasKey = panel?.isKeyWindow == true
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        scene = nil
        name = nil
        if wasKey { (landing?.window ?? front)?.makeKeyAndOrderFront(nil) }
        // The last chord rings on after the picture is gone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.sound = nil }
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) { MainActor.assumeIsolated { render(view) } }

    private func render(_ view: MTKView) {
        guard let scene, let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        // Picture and sound start together, on the first frame that can be seen.
        if start == nil {
            start = CACurrentMediaTime()
            if still { sound?.currentTime = IntroTime.north - 0.4 }   // from the chord of the icon
            sound?.play()
        }
        let time = CACurrentMediaTime() - start!
        let size = view.bounds.size, scale = view.drawableSize.width / max(1, size.width)
        if still {   // the icon, still, then the welcome
            if time > 0.7 { open() }
            scene.draw(at: IntroTime.north + 0.95, size: size, scale: scale, pass: pass, present: drawable)
            if time > 2, !leaving {
                flying = false
                leave(after: 0, duration: 0.7)
            }
            return
        }
        if time > IntroTime.night + 0.1, !opened {
            open()
            if NSApp.isActive { panel?.makeKey() }
        }
        if time > IntroTime.open - 0.2, !aimed, !leaving { aim() }
        name?.alphaValue = min(1, max(0, (time - IntroTime.name) / 0.4)) * min(1, max(0, (IntroTime.open - 0.05 - time) / 0.25))
        scene.draw(at: time, size: size, scale: scale, pass: pass, present: drawable)
        if scene.window == nil {   // no onboarding on this screen: it all dissolves over the browser
            if time > IntroTime.open + 1, !leaving { leave(after: 0, duration: 0.3) }
            return
        }
        if time > IntroTime.landed, hidden != nil { reveal() }
        if time > IntroTime.text, !given, !leaving {   // from here on the clicks and the keys are the window's
            given = true
            withAnimation(.easeOut(duration: 0.45)) { flying = false }
            panel?.ignoresMouseEvents = true
            if NSApp.isActive { landing?.window?.makeKeyAndOrderFront(nil) }
        }
        if time > IntroTime.end, !leaving { leave(after: 0, duration: 0.1) }
    }
}

/// Takes its own keys: the browser windows leave it alone (ContentView.watchKeys).
final class IntroPanel: NSPanel {
    var skip: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func mouseDown(with event: NSEvent) { skip() }
    override func keyDown(with event: NSEvent) {
        if [36, 49, 53, 76].contains(event.keyCode) { skip() }   // Return, Space, Esc, Enter
    }
}

private final class IntroView: MTKView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
