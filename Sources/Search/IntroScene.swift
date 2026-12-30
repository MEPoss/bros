import MetalKit

/// The app has a Float of its own, the floating video.
private typealias Real = Swift.Float

/// The moments of the intro, in seconds. Sounds/intro.swift follows the same ones.
enum IntroTime {
    static let night = 1.3      // the desktop is gone: from here on the window can appear behind
    static let swing = 1.3      // the needle starts to search
    static let beat = 0.5       // from one piece of the globe to the next
    static let pieces = 6
    static let north = 4.4      // it finds it, and everything is the icon
    static let open = 5.7
    static let landed = 6.75    // the icon is on the welcome page
    static let end = 7.0
    static func piece(_ i: Int) -> Double { swing + beat * (Double(i) + 0.5) }
}

/// Draws the intro at any given moment: a compass needle looking for the north,
/// the globe that wakes up around it piece by piece, the Pathfinder icon, the welcome page.
/// Everything stands on one grid of square dots, the icon's own (Icon/bussola-globo/genera.py).
final class IntroScene {
    let device: MTLDevice
    /// Where the icon goes at the end, in points from the top left of the screen: centre and side of the
    /// whole picture, margins included. Without one it dissolves with the dark.
    var target: (center: CGPoint, side: CGFloat)?

    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let picture: MTLTexture

    private struct Uniforms {
        var screen = SIMD4<Real>()   // width, height, pixels per point, time
        var light = SIMD4<Real>()    // dark closing in, dark opening, light from the edges, light behind the needle
        var place = SIMD4<Real>()    // centre of the icon, side of its plate, side of a dot
        var needle = SIMD4<Real>()   // angle, size, opacity, speed
        var globe = SIMD4<Real>()    // sphere, outline, meridian, parallels: how much of each is there
        var plate = SIMD4<Real>()    // plate, sheen position, flash, picture instead of drawing
        var home = SIMD4<Real>()     // where the dots start from: they stay put when the icon leaves
        var waves = (SIMD4<Real>(), SIMD4<Real>())   // age of the ring each beat sends out
    }

    init?(icon: CGImage) {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Self.source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "introVertex")
        d.fragmentFunction = library.makeFunction(name: "introFragment")
        d.colorAttachments[0].pixelFormat = .bgra8Unorm
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: d) else { return nil }

        let n = 1024
        let t = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: n, height: n, mipmapped: true)
        guard let picture = device.makeTexture(descriptor: t),
              let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                                          | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(icon, in: CGRect(x: 0, y: 0, width: n, height: n))
        picture.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: context.data!, bytesPerRow: n * 4)
        if let commands = queue.makeCommandBuffer(), let blit = commands.makeBlitCommandEncoder() {
            blit.generateMipmaps(for: picture)
            blit.endEncoding()
            commands.commit()
        }
        self.device = device; self.queue = queue; self.pipeline = pipeline; self.picture = picture
    }

    // MARK: Movement

    private static func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// 0 to 1 with a small bounce, `time` being about when it first arrives.
    private static func spring(_ t: Double, time: Double, damping: Double = 0.7) -> Double {
        guard t > 0 else { return 0 }
        let w = 2.6 / time, wd = w * (1 - damping * damping).squareRoot()
        return 1 - exp(-damping * w * t) * (cos(wd * t) + damping * w / wd * sin(wd * t))
    }

    /// The lean of the icon's needle, and of the Earth.
    private static let north = 30 * Double.pi / 180

    /// Where it turns back while it searches, in degrees from the north: a real needle, heavy and held back
    /// by its liquid, that goes past, comes back, less each time, and finds it on the chord.
    private static let turns: [(at: Double, off: Double)] = [
        (IntroTime.swing - 0.35, -62), (2.45, 34), (3.55, -15), (IntroTime.north, 0),
    ]

    /// One unbroken movement: it slows down into every turn and out of it, like a pendulum.
    private static func angle(_ t: Double) -> Double {
        var off = t < turns[0].at ? turns[0].off : 0
        for (a, b) in zip(turns, turns.dropFirst()) where t >= a.at && t < b.at {
            off = a.off + (b.off - a.off) * (1 - cos(.pi * (t - a.at) / (b.at - a.at))) / 2
        }
        return north + off * .pi / 180
    }

    private func frame(at t: Double, size: CGSize, scale: CGFloat) -> Uniforms {
        typealias T = IntroTime
        let smooth = Self.smooth, w = Double(size.width), h = Double(size.height)
        // Dots on whole pixels, 64 to the side of the icon.
        let dot = max(1, (min(w, h) * 0.36 / 64 * Double(scale)).rounded()) / Double(scale)
        let side = dot * 64
        let cx = (w / 2 * Double(scale)).rounded() / Double(scale), cy = (h / 2 * Double(scale)).rounded() / Double(scale)
        func after(_ i: Int, _ time: Double) -> Double { smooth(0, time, t - T.piece(i)) }

        var u = Uniforms()
        u.screen = SIMD4(Real(w), Real(h), Real(scale), Real(t))
        u.home = SIMD4(Real(cx - side / 2), Real(cy - side / 2), 0, 0)
        let opening = max(0, t - T.open)
        u.light = SIMD4(Real(smooth(0, T.night, t)), Real(opening <= 0 ? 0 : smooth(0, 1.0, opening)),
                        Real(smooth(0.7, 2.6, t)), Real(smooth(0.8, 1.6, t) * (1 - 0.75 * smooth(T.north, T.north + 0.5, t))))

        // The needle.
        let a = Self.angle(t), speed = (Self.angle(t + 0.004) - Self.angle(t - 0.004)) / 0.008
        let born = Self.spring(t - 0.75, time: 0.5)
        u.needle = SIMD4(Real(a), Real(born), Real(smooth(0.75, 0.95, t)), Real(speed))

        // What every beat adds: the sphere in three goes, its outline, a meridian, the parallels.
        let sphere = 0.30 * after(0, 0.45) + 0.32 * after(1, 0.45) + 0.38 * after(2, 0.5)
        u.globe = SIMD4(Real(sphere), Real(after(3, 0.48)), Real(after(4, 0.48)), Real(after(5, 0.42)))
        let since = t - T.north
        u.plate = SIMD4(Real(smooth(-0.06, 0.2, since)), Real(-1.6 + 3.2 * smooth(0.35, 1.25, since)),
                        Real(since < 0 ? 0 : exp(-since / 0.16)), Real(smooth(0.02, 0.32, since)))
        func age(_ i: Int) -> Real { Real(t - (i < T.pieces ? T.piece(i) : T.north)) }
        u.waves = (SIMD4(age(0), age(1), age(2), age(3)), SIMD4(age(4), age(5), age(6), 0))

        // The icon: a small jump when it is whole, a breath in, then off to the welcome page.
        let jump = 1 + 0.05 * exp(-max(0, since) / 0.14) * (since > 0 ? 1 : 0)
        let breath = 1 - 0.07 * smooth(T.open - 0.4, T.open, t)
        var x = cx, y = cy, plate = side * jump * breath
        if let target {
            let k = min(1, opening / (T.landed - T.open))
            let p = k * k * k * (k * (6 * k - 15) + 10)
            let end = Double(target.side) * 824 / 1024
            let bow = sin(.pi * p) * hypot(Double(target.center.x) - cx, Double(target.center.y) - cy) * 0.12
            x += (Double(target.center.x) - cx) * p + bow
            y += (Double(target.center.y) - cy) * p
            plate = exp(log(plate) + (log(end) - log(plate)) * p)   // the same pace at every size
        }
        u.home.z = Real(target == nil ? 1 - smooth(0.1, 0.6, opening) : 1)   // nowhere to go: it fades
        u.place = SIMD4(Real(x), Real(y), Real(plate), Real(dot))
        return u
    }

    // MARK: Drawing

    @discardableResult
    func draw(at time: Double, size: CGSize, scale: CGFloat, pass: MTLRenderPassDescriptor, present: MTLDrawable? = nil) -> MTLCommandBuffer? {
        guard let commands = queue.makeCommandBuffer(), let e = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        var u = frame(at: time, size: size, scale: scale)
        e.setRenderPipelineState(pipeline)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        e.setFragmentTexture(picture, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
        if let present { commands.present(present) }
        commands.commit()
        return commands
    }

    // Compiled when the intro starts: SwiftPM's command line build does not compile .metal files.
    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float4 screen, light, place, needle, globe, plate, home, waves[2]; };
    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_zero);

    static float hash(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }
    static float2 spin(float2 v, float a) { float c = cos(a), s = sin(a); return float2(c * v.x - s * v.y, s * v.x + c * v.y); }
    static float box(float2 p, float h, float r) {
        float2 q = abs(p) - h + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }
    static float triangle(float2 p, float2 a, float2 b, float2 c) {
        float2 e0 = b - a, e1 = c - b, e2 = a - c, v0 = p - a, v1 = p - b, v2 = p - c;
        float2 q0 = v0 - e0 * saturate(dot(v0, e0) / dot(e0, e0));
        float2 q1 = v1 - e1 * saturate(dot(v1, e1) / dot(e1, e1));
        float2 q2 = v2 - e2 * saturate(dot(v2, e2) / dot(e2, e2));
        float s = sign(e0.x * e2.y - e0.y * e2.x);
        float2 d = min(min(float2(dot(q0, q0), s * (v0.x * e0.y - v0.y * e0.x)),
                           float2(dot(q1, q1), s * (v1.x * e1.y - v1.y * e1.x))),
                       float2(dot(q2, q2), s * (v2.x * e2.y - v2.y * e2.x)));
        return -sqrt(d.x) * sign(d.y);
    }

    // The icon's ordered dither: the same matrix, the same five tones.
    static float bayer(float2 cell) {
        const float m[16] = { 0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5 };
        int2 c = int2(cell) & 3;
        return (m[c.y * 4 + c.x] + 0.5) / 16.0;
    }
    static float3 tone(float v, float2 cell) {
        const float3 tones[5] = { float3(0.078, 0.027, 0.0), float3(0.290, 0.114, 0.016), float3(0.659, 0.282, 0.039),
                                  float3(1.0, 0.478, 0.102), float3(1.0, 0.627, 0.302) };
        v = clamp(v, 0.0, 0.9999) * 4.0;
        int i = int(v) + (fract(v) > bayer(cell) ? 1 : 0);
        return tones[min(i, 4)];
    }

    struct Full { float4 position [[position]]; };
    vertex Full introVertex(uint i [[vertex_id]]) {
        return { float4(i == 1 ? 3.0 : -1.0, i == 2 ? 3.0 : -1.0, 0, 1) };
    }

    fragment float4 introFragment(Full in [[stage_in]], constant Uniforms& u [[buffer(0)]], texture2d<float> picture [[texture(0)]]) {
        float2 p = in.position.xy / u.screen.z, size = u.screen.xy, home = u.home.xy;
        float t = u.screen.w, pitch = u.place.w, side = u.place.z, reach = length(size) * 0.5;
        float2 cell = floor((p - home) / pitch), mid = home + (cell + 0.5) * pitch;   // the dot this pixel is in
        float2 grid = cell + 4096.0;
        float2 middle = home + pitch * 32.0;

        // The dark: closes in from the edges, opens again from the middle.
        float far = length(mid - middle) / reach, mask = (bayer(grid) * 0.8 + hash(grid) * 0.2);
        float closing = saturate((u.light.x * 1.9 - (1.0 - far)) / 0.9);
        float opening = saturate((u.light.y * 1.6 - far) / 0.55);
        float dark = u.light.x >= 1.0 ? 1.0 : step(mask, closing);
        if (u.light.y > 0.0) { dark *= step(opening, mask); }

        // Light on the dots behind: a glow from all around the screen, breathing slowly, the needle's own,
        // the rings it sends out.
        float2 off = (mid - middle) / (size * 0.5);
        float round = length(off), way = atan2(off.y, off.x);
        float swell = 0.07 * sin(way * 3.0 + t * 0.8) + 0.05 * sin(way * 5.0 - t * 1.1);
        float v = u.light.z * 0.46 * pow(saturate((round + swell - 0.62) / 0.80), 1.5);
        float r = length(mid - middle) / size.y;
        v += u.light.w * 0.16 * exp(-r * 6.5);
        for (int i = 0; i < 7; i++) {
            float age = u.waves[i / 4][i % 4];
            if (age <= 0.0 || age > 2.0) { continue; }
            bool last = i == 6;
            float at = 0.10 + age * (last ? 0.95 : 0.50), width = last ? 0.07 : 0.035;
            float band = (r - at) / width;
            v += (last ? 0.62 : 0.24) * exp(-band * band) * exp(-age / (last ? 0.42 : 0.36));
        }
        // The edges of the dark glow as they pass.
        float edge = u.light.x < 1.0 ? closing * (1.0 - closing) * 4.0 : opening * (1.0 - opening) * 4.0;
        v += edge * 0.45;
        float3 back = v * 4.0 > bayer(grid) ? tone(max(0.0, v - 0.02), grid) : float3(0.0);
        float4 out = float4(back, 1.0) * dark;

        // The icon, in its own units: 1024 to the side, as in genera.py.
        float unit = side / 1024.0;
        float2 q = (p - u.place.xy) / unit;
        float px = 1.0 / (unit * u.screen.z);
        // Whole until the real icon covers it, or the rings would show through the two.
        if (u.plate.w < 1.0 && max(abs(q.x), abs(q.y)) < 760.0) {
            float4 art = float4(0);
            float2 own = floor((q + 512.0) / 16.0), at = (own + 0.5) * 16.0 - 512.0;

            float plate = clamp(0.5 - box(q, 512.0, 235.0) / px, 0.0, 1.0) * u.plate.x;
            float ground = pow(saturate((at.y - 48.0) / 464.0), 1.3) * 0.9;
            float3 floorTone = ground > bayer(own + 64.0) ? float3(0.353, 0.141, 0.020) : float3(0.03);
            art = float4(floorTone, 1.0) * plate;

            // The sphere, lit from where the needle points.
            float2 b = at / 372.0;
            float disc = dot(b, b);
            float ball = clamp(0.5 - (length(q) - 372.0) / px, 0.0, 1.0);
            float fill = u.globe.x;
            if (ball > 0.0 && fill > 0.0) {
                float2 aim = spin(float2(0.0, -0.794), u.needle.x + 0.190);
                float lit = max(0.0, b.x * aim.x + b.y * aim.y + sqrt(max(0.0, 1.0 - disc)) * 0.61);
                float value = pow(lit, 1.25) + 0.03;
                // It fills up from the middle, dot by dot.
                float there = saturate((fill * 1.7 - sqrt(disc)) / 0.7);
                float seen = step(bayer(own + 64.0), there);
                float3 s = tone(value * mix(0.45, 1.0, fill), own + 64.0);
                art = mix(art, float4(s, 1.0), ball * seen);
            }

            // Its lines, each drawn from one end to the other.
            float2 g = spin(q, -0.523599);
            float turn = fract(atan2(g.x, -g.y) / 6.283185 + 1.0);
            float line = 0.0;
            if (u.globe.y > 0.0) {
                float w = clamp(0.5 - (abs(length(q) - 363.0) - 9.0) / px, 0.0, 1.0);
                line = max(line, w * step(turn, u.globe.y * 1.001));
            }
            float inside = step(length(q), 363.0);
            if (u.globe.z > 0.0) {
                float2 e = g / float2(208.0, 363.0);
                float k = length(e), d = abs(k - 1.0) * k / max(length(e / float2(208.0, 363.0)), 1e-5);
                float w = clamp(0.5 - (d - 6.5) / px, 0.0, 1.0);
                line = max(line, 0.8 * w * inside * step(abs(g.y) / 363.0, u.globe.z * 1.02));
            }
            if (u.globe.w > 0.0) {
                float d = min(abs(g.y), min(abs(g.y - 186.0), abs(g.y + 186.0)));
                float w = clamp(0.5 - (d - 6.5) / px, 0.0, 1.0);
                line = max(line, 0.8 * w * inside * step(abs(g.x) / 363.0, u.globe.w * 1.02));
            }
            art = mix(art, float4(1.0, 0.863, 0.741, 1.0), line);

            // The needle, and where it was a moment ago.
            float grown = max(u.needle.y, 0.001), fast = saturate(abs(u.needle.w) / 9.0);
            for (int i = 9; i >= 0; i--) {
                if (i > 0 && fast < 0.02) { continue; }
                float2 n = spin(q, -(u.needle.x - u.needle.w * 0.0045 * float(i))) / grown;
                float up = triangle(n, float2(-108, -7), float2(0, -322), float2(108, -7)) - 7.0;
                float down = triangle(n, float2(-108, 7), float2(0, 322), float2(108, 7)) - 7.0;
                float shown = u.needle.z * (i == 0 ? 1.0 : 0.13 * fast * (1.0 - float(i) / 10.0));
                if (i == 0) {   // its shadow on the globe
                    float2 low = n - spin(float2(0, 16), -u.needle.x);
                    float shade = min(triangle(low, float2(-108, -7), float2(0, -322), float2(108, -7)),
                                      triangle(low, float2(-108, 7), float2(0, 322), float2(108, 7)));
                    float dim = 0.45 * exp(-max(shade, 0.0) / 26.0) * u.needle.z * art.a;
                    art.rgb *= 1.0 - dim;
                }
                float bright = clamp(0.5 - up / px, 0.0, 1.0), warm = clamp(0.5 - down / px, 0.0, 1.0);
                float rim = exp(-abs(min(up, down)) / 5.0) * 0.25;
                float3 white = mix(float3(1.0), float3(0.98, 0.90, 0.84), saturate((n.y + 322.0) / 322.0)) ;
                float3 amber = mix(float3(0.86, 0.47, 0.19), float3(0.45, 0.24, 0.09), saturate(n.y / 322.0)) + rim;
                art = mix(art, float4(white, 1.0), bright * shown * 0.96);
                art = mix(art, float4(amber, 1.0), warm * shown * 0.90);
            }
            out = art + out * (1.0 - art.a);
        }

        // Then the real one, the picture the welcome page shows.
        float2 uv = (p - u.place.xy) / (side * 1024.0 / 824.0) + 0.5;
        float4 icon = picture.sample(smp, uv);
        if (u.plate.w > 0.001) {
            float2 s = (p - u.place.xy) / (side * 0.5);
            float sweep = s.x * 0.8 + s.y * 0.6 - u.plate.y;
            icon.rgb += exp(-sweep * sweep / 0.05) * 0.13 * float3(1.0, 0.86, 0.72) * icon.a;
            icon *= u.plate.w * u.home.z;
            out = icon + out * (1.0 - icon.a);
        }
        // The moment it finds the north.
        float glow = u.plate.z * (0.55 * exp(-length(p - middle) / side * 2.4));
        out.rgb += glow * float3(1.0, 0.72, 0.45) * out.a;
        return float4(saturate(out.rgb), out.a);
    }
    """
}
