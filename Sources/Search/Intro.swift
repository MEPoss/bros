import AVFoundation
import MetalKit
import SwiftUI

/// Once for everyone, on a new installation or after the update that brought it: a full screen animation with
/// its sound (IntroScene.swift). It ends with the icon in its place on the welcome page or, where there is no
/// welcome, with the icon fading over the browser as it was left. The window waits behind, unseen, until the picture covers the desktop.
@MainActor
final class Intro: NSObject, ObservableObject, MTKViewDelegate {
    static let shared = Intro()
    /// Only in the test copy: plays every time, and the welcome with it.
    static let always = Bundle.main.object(forInfoDictionaryKey: "PathfinderAlwaysPlaysIntro") as? Bool == true
    private static let key = "intro.played"

    /// The icon is on its way: the welcome page leaves its place empty.
    @Published private(set) var flying = false
    /// Where the welcome page draws the icon.
    fileprivate(set) weak var landing: NSView?

    private var panel: IntroPanel?
    private var screen: NSScreen?
    private var scene: IntroScene?
    private var sound: AVAudioPlayer?
    private var shown: CFTimeInterval = 0   // on screen, maybe not drawn yet: a locked Mac draws nothing
    private var start: CFTimeInterval?
    private var held: [NSWindow] = []
    private weak var front: NSWindow?   // the window that had the keys, to give them back
    private var running = false, opened = false, aimed = false, leaving = false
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
        guard let scene, let screen else { return done() }   // no Metal: straight to the welcome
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
        panel.contentView = view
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
    }

    /// The icon's place on the welcome page, if that is on this screen.
    private func aim() {
        aimed = true
        guard let landing, let window = landing.window, window.isVisible, let screen else { return flying = false }
        let spot = window.convertToScreen(landing.convert(landing.bounds, to: nil))
        guard screen.frame.contains(spot) else { return flying = false }
        scene?.target = (CGPoint(x: spot.midX - screen.frame.minX, y: screen.frame.maxY - spot.midY), spot.width)
    }

    private func fade(to alpha: CGFloat, duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel?.animator().alphaValue = alpha
        }
    }

    private func leave(after delay: TimeInterval, duration: TimeInterval) {
        leaving = true
        panel?.ignoresMouseEvents = true
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { self.fade(to: 0, duration: duration) }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + duration + 0.05) { self.done() }
    }

    private func done() {
        NotificationCenter.default.removeObserver(self)
        open()
        flying = false
        running = false
        let wasKey = panel?.isKeyWindow == true
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel = nil
        scene = nil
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
        if time > IntroTime.open - 0.1, !aimed, !leaving { aim() }
        scene.draw(at: time, size: size, scale: scale, pass: pass, present: drawable)
        if time > IntroTime.landed, !leaving {
            flying = false
            leave(after: 0.05, duration: IntroTime.end - IntroTime.landed)
        }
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

/// Behind the welcome's icon: tells the intro where it is.
struct IntroLanding: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Intro.shared.landing = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
