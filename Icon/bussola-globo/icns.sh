#!/bin/bash
# Rifa AppIcon.icns da Bussola.icon: serve Xcode 26 o successivo.
set -euo pipefail
cd "$(dirname "$0")"
T="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
W="$(mktemp -d)"
"$T" "$PWD/Bussola.icon" --export-image --output-file "$W/pieno.png" --platform macOS --rendition Default --width 1024 --height 1024 --scale 1 >/dev/null
cat > "$W/margini.swift" <<'S'
import AppKit
// La griglia di Apple: la piastra occupa 824 di 1024, con un'ombra leggera.
let a = CommandLine.arguments, m = NSImage(contentsOfFile: a[1])!
for p in [16, 32, 128, 256, 512] { for k in [1, 2] {
    let n = p * k, s = CGFloat(n) / 1024
    let b = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: b)
    NSGraphicsContext.current!.imageInterpolation = .high
    let o = NSShadow(); o.shadowColor = .black.withAlphaComponent(0.25); o.shadowBlurRadius = 24 * s
    o.shadowOffset = NSSize(width: 0, height: -10 * s); o.set()
    m.draw(in: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s))
    try! b.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(a[2])/icon_\(p)x\(p)\(k == 2 ? "@2x" : "").png"))
} }
S
mkdir "$W/AppIcon.iconset"
swift "$W/margini.swift" "$W/pieno.png" "$W/AppIcon.iconset"
iconutil -c icns "$W/AppIcon.iconset" -o AppIcon.icns
