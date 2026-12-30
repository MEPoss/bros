// Composes the sound of the first launch, from nothing: no samples, no recordings.
// Usage: swiftc -O Sounds/intro.swift -o <tmp>/intro && <tmp>/intro Resources/intro.m4a
// The times match IntroTime in Sources/Search/IntroScene.swift.
import AVFoundation

let rate = 48000.0, length = 10.5
let count = Int(rate * length)
let tau = 2 * Double.pi
struct Bus { var l = [Double](repeating: 0, count: count), r = [Double](repeating: 0, count: count) }
var dry = Bus(), wet = Bus()   // wet goes through the reverb only

func hz(_ midi: Double) -> Double { 440 * pow(2, (midi - 69) / 12) }
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t)
}
/// pan -1...1, equal power. `send` is the share that goes to the reverb.
func add(_ i: Int, _ v: Double, pan: Double, send: Double) {
    guard i >= 0, i < count else { return }
    let a = (pan + 1) * .pi / 4, l = v * cos(a), r = v * sin(a)
    dry.l[i] += l; dry.r[i] += r
    wet.l[i] += l * send; wet.r[i] += r * send
}
var seed: UInt64 = 7
func noise() -> Double {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return Double(Int64(bitPattern: seed) >> 11) / Double(1 << 52)
}

/// A glass bar struck softly: the upper partials ring briefly, the body stays.
func bell(_ at: Double, _ midi: Double, gain: Double, pan: Double, ring: Double = 1.6, bright: Double = 1) {
    let f = hz(midi), start = Int(at * rate)
    let partials: [(Double, Double, Double)] = [(1, 1, 1), (2.001, 0.32, 0.62), (3.01, 0.13, 0.4),
                                                (4.17, 0.10, 0.2), (6.8, 0.05, 0.09)]
    for i in 0..<Int(min(ring * 4, length - at) * rate) {
        let t = Double(i) / rate
        var v = 0.0
        for (n, (ratio, level, life)) in partials.enumerated() where f * ratio < 16000 {
            v += sin(tau * f * ratio * t) * level * (n > 1 ? bright : 1) * exp(-t / (ring * life))
        }
        add(start + i, v * gain * (1 - exp(-t / 0.004)), pan: pan, send: 0.55)
    }
}

/// A warm chord voice: slightly detuned saws, whose harmonics open and close with `open`.
func pad(_ midi: Double, gain: Double, pan: Double, level: (Double) -> Double, open: (Double) -> Double) {
    for (n, cents) in [-7.0, 0.5, 6.0].enumerated() {
        let f = hz(midi + cents / 100), shift = Double(n) * 2.1 + midi
        for h in 1...14 where f * Double(h) < 9000 {
            let fh = f * Double(h), step = tau * fh / rate
            var phase = shift * Double(h)
            for i in 0..<count {
                phase += step
                let t = Double(i) / rate, e = level(t)
                if e < 1e-4 { continue }
                let cut = open(t), x = fh / cut
                add(i, sin(phase) / Double(h) / (1 + x * x * x) * e * gain * (1 + 0.12 * sin(tau * 0.31 * t + shift)),
                    pan: pan + Double(n - 1) * 0.35, send: 0.4)
            }
        }
    }
}

/// Air: noise through a moving band.
func air(from a: Double, to b: Double, gain: Double, level: (Double) -> Double, center: (Double) -> Double, q: Double,
         pan: (Double) -> Double) {
    var low = [0.0, 0.0], band = [0.0, 0.0]
    for i in Int(a * rate)..<Int(b * rate) {
        let t = Double(i) / rate, g = 2 * sin(.pi * min(center(t), 7000) / rate), p = pan(t)
        for c in 0..<2 {
            low[c] += g * band[c]
            band[c] += g * (noise() - low[c] - band[c] / q)
            add(i, band[c] * level(t) * gain, pan: c == 0 ? max(-1, p - 0.6) : min(1, p + 0.6), send: 0.35)
        }
    }
}

/// A piece of the globe falling into place: a small wooden knock with a metal edge.
func tick(_ at: Double, gain: Double, pan: Double) {
    let start = Int(at * rate)
    for i in 0..<Int(0.16 * rate) {
        let t = Double(i) / rate
        let wood = sin(tau * 410 * t) * exp(-t / 0.020) + 0.6 * sin(tau * 1130 * t) * exp(-t / 0.011)
        let edge = 0.35 * sin(tau * 3270 * t) * exp(-t / 0.007) + 0.5 * noise() * exp(-t / 0.0025)
        add(start + i, (wood + edge) * gain * (1 - exp(-t / 0.0004)), pan: pan, send: 0.3)
    }
}

/// A plucked string (Karplus and Strong), warmer than the bell.
func pluck(_ at: Double, _ midi: Double, gain: Double, pan: Double, ring: Double, dull: Double = 0.5) {
    let period = rate / hz(midi), n = Int(period), part = period - Double(n)
    var line = (0..<n + 1).map { _ in noise() }
    for _ in 0..<3 { for i in 1..<line.count { line[i] = (line[i] + line[i - 1]) / 2 } }
    let keep = pow(10, -3 * period / rate / ring)
    var k = 0, last = 0.0
    for i in 0..<Int(min(ring, length - at) * rate) {
        let a = line[k], b = line[(k + 1) % line.count], v = b + (a - b) * part
        last += (1 - dull * 0.6) * (v - last)
        line[k] = last * keep
        k = (k + 1) % line.count
        add(Int(at * rate) + i, v * gain, pan: pan, send: 0.45)
    }
}

let swing = 1.3, beat = 0.5, north = 4.4, open = 5.7, landed = 6.75
func piece(_ i: Int) -> Double { swing + beat * (Double(i) + 0.5) }

// The dark closes in.
air(from: 0, to: 1.7, gain: 0.10, level: { smooth(0, 1.0, $0) * (1 - smooth(1.05, 1.7, $0)) },
    center: { 2400 - 2050 * smooth(0, 1.3, $0) }, q: 1.3, pan: { _ in 0 })
bell(0.78, 74, gain: 0.030, pan: 0, ring: 1.3, bright: 0.4)
// D and A under the search.
for (m, g) in [(38.0, 0.085), (45.0, 0.045)] {
    pad(m, gain: g, pan: 0, level: { smooth(0.6, 2.2, $0) * (1 - smooth(north - 0.1, north + 0.3, $0)) },
        open: { 170 + 420 * smooth(1.3, north, $0) })
}
// The needle turning: hardly a breath, on the side it goes to.
for (at, way, force) in [(1.70, 0.45, 1.0), (3.00, -0.45, 0.8), (3.98, 0.25, 0.6)] {
    air(from: at - 0.55, to: at + 0.55, gain: 0.05 * force, level: { smooth(at - 0.55, at, $0) * (1 - smooth(at, at + 0.55, $0)) },
        center: { 380 + 500 * exp(-pow(($0 - at) / 0.3, 2)) }, q: 1.8, pan: { _ in way })
}
for i in 0..<6 { tick(piece(i), gain: 0.035 + 0.006 * Double(i), pan: i % 2 == 0 ? 0.15 : -0.15) }
// What each beat wakes up: the sphere in three notes, the outline, the meridian, the parallels.
for (i, m) in [50.0, 57, 62, 64, 69, 73].enumerated() {
    let side: Double = i % 2 == 0 ? -0.35 : 0.35
    pluck(piece(i) + 0.005, m, gain: 0.17 + 0.012 * Double(i), pan: side, ring: 2.6)
    if i > 1 { bell(piece(i) + 0.02, m + 12, gain: 0.016 + 0.004 * Double(i), pan: -side, ring: 1.0, bright: 0.6) }
}
// The north: G major 9, wide, not home yet.
for (n, m) in [43.0, 50, 59, 62, 66, 69].enumerated() {
    pad(m, gain: n == 0 ? 0.095 : 0.052, pan: Double(n % 2 * 2 - 1) * 0.35,
        level: { smooth(north - 0.03, north + 0.12, $0) * (1 - smooth(open - 0.05, open + 0.4, $0)) },
        open: { 380 + 2100 * smooth(north - 0.02, north + 0.08, $0) * exp(-max(0, $0 - north) / 0.7) + 500 * smooth(north + 0.4, open, $0) })
}
tick(north, gain: 0.20, pan: 0)
pluck(north, 43, gain: 0.26, pan: 0, ring: 3.2)
for (i, m) in [74.0, 78, 81, 86].enumerated() {
    bell(north + 0.03 + 0.055 * Double(i), m, gain: 0.050 - 0.006 * Double(i), pan: Double(i % 2 * 2 - 1) * 0.35, ring: 1.7)
}
var thump = 0.0
for i in 0..<Int(1.1 * rate) {
    let t = Double(i) / rate
    thump += tau * (hz(26) + 55 * exp(-t / 0.035)) / rate
    add(Int(north * rate) + i, sin(thump) * 0.26 * exp(-t / 0.26) * (1 - exp(-t / 0.003)), pan: 0, send: 0.1)
}
// The dark opens, the icon goes to its place: D, home, when it lands.
air(from: open - 0.45, to: open + 1.2, gain: 0.085, level: { smooth(open - 0.45, open + 0.15, $0) * (1 - smooth(open + 0.3, open + 1.2, $0)) },
    center: { 450 + 3300 * smooth(open - 0.4, open + 0.9, $0) }, q: 1.1, pan: { _ in 0 })
for (n, m) in [38.0, 50, 57, 64, 66, 69].enumerated() {
    pad(m, gain: n == 0 ? 0.095 : 0.048, pan: Double(n % 2 * 2 - 1) * 0.4,
        level: { smooth(open + 0.1, landed, $0) * exp(-max(0, $0 - landed) / 1.5) * (1 - smooth(9.2, 10.3, $0)) },
        open: { 350 + 1300 * smooth(open, landed, $0) * exp(-max(0, $0 - landed) / 1.4) })
}
tick(landed, gain: 0.10, pan: 0)
pluck(landed, 62, gain: 0.16, pan: -0.1, ring: 3)
pluck(landed + 0.01, 69, gain: 0.10, pan: 0.15, ring: 3)
bell(landed + 0.01, 86, gain: 0.040, pan: 0.1, ring: 1.6)
bell(landed + 0.10, 90, gain: 0.022, pan: -0.2, ring: 1.6)

// Reverb: eight delay lines feeding each other, losing the highs at every turn.
func reverb(_ input: Bus) -> Bus {
    let sizes = [1687, 1931, 2221, 2473, 2797, 3083, 3407, 3727]
    var lines = sizes.map { [Double](repeating: 0, count: $0) }, at = [Int](repeating: 0, count: 8)
    var dull = [Double](repeating: 0, count: 8), out = Bus()
    let keep = sizes.map { pow(10, -3 * Double($0) / rate / 3.4) }
    let late = Int(0.018 * rate)
    for i in 0..<count {
        let inL = i >= late ? input.l[i - late] : 0, inR = i >= late ? input.r[i - late] : 0
        var x = (0..<8).map { lines[$0][at[$0]] }
        for k in 0..<8 { dull[k] += 0.42 * (x[k] - dull[k]); x[k] = dull[k] * keep[k] }
        out.l[i] = x[0] + x[2] - x[4] + x[6]
        out.r[i] = x[1] + x[3] - x[5] + x[7]
        let mean = x.reduce(0, +) / 4
        for k in 0..<8 {
            lines[k][at[k]] = x[k] - mean + (k % 2 == 0 ? inL : inR) * 0.5
            at[k] = (at[k] + 1) % sizes[k]
        }
    }
    return out
}
let room = reverb(wet)

var peak = 0.0
for i in 0..<count {
    let end = 1 - smooth(length - 0.8, length - 0.02, Double(i) / rate)
    dry.l[i] = tanh((dry.l[i] + room.l[i] * 0.75) * 1.1) * end
    dry.r[i] = tanh((dry.r[i] + room.r[i] * 0.75) * 1.1) * end
    peak = max(peak, abs(dry.l[i]), abs(dry.r[i]))
}
let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
buffer.frameLength = AVAudioFrameCount(count)
let level = 0.5 / peak   // -6 dB: present, never loud
for i in 0..<count {
    buffer.floatChannelData![0][i] = Float(dry.l[i] * level)
    buffer.floatChannelData![1][i] = Float(dry.r[i] * level)
}
do {
    let file = try AVAudioFile(forWriting: URL(fileURLWithPath: CommandLine.arguments[1]),
                               settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate,
                                          AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 192000])
    try file.write(from: buffer)
}
