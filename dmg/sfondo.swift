// Sfondo della finestra di installazione: nero, arancione e dither come sito e icona.
//   swift dmg/sfondo.swift NOME [CARTELLA]   scrive sfondo.png e sfondo@2x.png
// La parte sinistra e una grande freccia di puntini che punta la cartella.
// I nomi delle icone li scrive il Finder, sempre in nero: li sotto l'arancione resta chiaro.
// Le posizioni delle icone sono le stesse di finestra.py.
// Si vedono 508 punti, o 478 se il Finder mostra la barra del percorso: il centro sta a meta, 246.
import AppKit
let nome = CommandLine.arguments.dropFirst().first ?? "Pathfinder"
let qui = CommandLine.arguments.count > 2 ? URL(fileURLWithPath: CommandLine.arguments[2]) : URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let W = 760.0, H = 540.0, cella = 4.0
func col(_ h: Int, _ a: Double = 1) -> NSColor { NSColor(srgbRed: Double(h >> 16 & 255)/255, green: Double(h >> 8 & 255)/255, blue: Double(h & 255)/255, alpha: a) }
let toni = [0x060505, 0x2E1003, 0x7A3206, 0xD95F0F, 0xFF7A1A, 0xFFA04D].map { col($0) }
let forza = 0.4   // quanto si vede il dither: 0 sfumatura liscia, 1 puntini pieni
let bayer: [[Double]] = [[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]]
func morbido(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(max((x-a)/(b-a), 0), 1); return t*t*(3-2*t) }

// Un solo campo di luce: freccia e globo sono fatti degli stessi puntini.
let mezzo = 246.0, punta = CGPoint(x: 418, y: mezzo), C = CGPoint(x: 574, y: mezzo), R = 152.0
func luce(_ x: Double, _ y: Double, tondo: Bool) -> Double {
    let d = x - (punta.x - 0.52 * abs(y - punta.y))                // negativo dentro la freccia
    let alto = 0.26 + 0.74 * morbido(80, 222, y)                   // scuro in alto, dietro al titolo
    let dentro = (0.64 + 0.32 * morbido(-330, -30, d)) * alto      // si accende verso la punta
    let a = (x-C.x)/R, b = (y-C.y)/R, q = a*a + b*b
    // Il globo del logo: luce da destra, buio verso la freccia.
    let globo = tondo ? 0.10 + 0.86 * morbido(-0.36, 0.72, a*0.50 + b*0.10 + max(0, 1-q).squareRoot()*0.62) : 0.04
    return dentro + (globo - dentro) * morbido(-44, 26, d)
}
func disegna(_ k: Double) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W*k), pixelsHigh: Int(H*k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    r.size = NSSize(width: W, height: H)
    let g = NSGraphicsContext(bitmapImageRep: r)!.cgContext; g.translateBy(x: 0, y: H); g.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g, flipped: true)
    toni[0].setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    // Due passate: tutto il campo, poi il globo ritagliato netto sul suo cerchio.
    let c = NSBezierPath(ovalIn: NSRect(x: C.x-R, y: C.y-R, width: 2*R, height: 2*R))
    for tondo in [false, true] {
    g.saveGState(); if tondo { c.addClip() }
    for j in 0..<Int(H/cella) { for i in 0..<Int(W/cella) {
        let v = min(0.999, max(0, luce((Double(i)+0.5)*cella, (Double(j)+0.5)*cella, tondo: tondo))) * Double(toni.count-1)
        let f = v.truncatingRemainder(dividingBy: 1), punto = f > (bayer[j%4][i%4]+0.5)/16 ? 1.0 : 0.0
        toni[Int(v)].blended(withFraction: f + (punto - f) * forza, of: toni[Int(v)+1])!.setFill()
        NSRect(x: Double(i)*cella, y: Double(j)*cella, width: cella, height: cella).fill()
    } }
    g.restoreGState()
    }

    // La griglia del logo, sfumata verso la freccia e dietro al nome della cartella.
    g.saveGState(); g.beginTransparencyLayer(auxiliaryInfo: nil)
    g.saveGState(); g.translateBy(x: C.x, y: C.y); g.rotate(by: .pi/6); col(0xFFDCBD, 0.7).setStroke()
    let m = NSBezierPath(ovalIn: NSRect(x: -0.56*R, y: -R, width: 1.12*R, height: 2*R)); m.lineWidth = 2; m.stroke()
    for t in [-0.5, 0, 0.5] { let h = (1-t*t).squareRoot()*R; let p = NSBezierPath(); p.move(to: NSPoint(x: -h, y: t*R)); p.line(to: NSPoint(x: h, y: t*R)); p.lineWidth = 2; p.stroke() }
    g.restoreGState()
    c.lineWidth = 2.5; col(0xFFDCBD).setStroke(); c.stroke()
    g.setBlendMode(.destinationOut)
    func spegni(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ pieno: Double) {
        g.saveGState(); g.translateBy(x: x, y: y); g.scaleBy(x: rx, y: ry)
        g.drawRadialGradient(CGGradient(colorsSpace: nil, colors: [col(0).cgColor, col(0).cgColor, col(0, 0).cgColor] as CFArray, locations: [0, pieno, 1])!, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: []); g.restoreGState() }
    spegni(C.x, mezzo+82, 88, 27, 0.6)
    g.endTransparencyLayer(); g.restoreGState()

    func scrivi(_ s: String, _ p: CGPoint, _ f: NSFont, _ h: Int, centro: Bool = false, stretta: Double = 0) {
        let t = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: col(h), .kern: stretta]); let d = t.size()
        t.draw(at: NSPoint(x: centro ? p.x - d.width/2 : p.x, y: p.y)) }
    scrivi("Drag \(nome) to Applications", CGPoint(x: W/2, y: 35), .systemFont(ofSize: 28, weight: .bold), 0xFFFFFF, centro: true, stretta: -0.7)
    return r.representation(using: .png, properties: [:])!
}
try! disegna(1).write(to: qui.appendingPathComponent("sfondo.png"))
try! disegna(2).write(to: qui.appendingPathComponent("sfondo@2x.png"))
