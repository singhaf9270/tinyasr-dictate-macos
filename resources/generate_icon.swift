import Cocoa

let args = CommandLine.arguments
guard args.count >= 2 else { exit(1) }
let outDir = args[1]

let sizes: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    let inset = s * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let radius = cardRect.width * 0.225

    let path = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.11, green: 0.44, blue: 0.98, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.45, green: 0.20, blue: 0.94, alpha: 1.0)
    )
    gradient?.draw(in: path, angle: -45)

    NSColor.white.withAlphaComponent(0.22).setStroke()
    path.lineWidth = max(1.0, s * 0.012)
    path.stroke()

    let glowSize = cardRect.width * 0.62
    let glowRect = NSRect(
        x: (s - glowSize) / 2,
        y: (s - glowSize) / 2,
        width: glowSize,
        height: glowSize
    )
    let glowPath = NSBezierPath(ovalIn: glowRect)
    NSColor.white.withAlphaComponent(0.14).setFill()
    glowPath.fill()

    if let symbol = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil) {
        let config = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .bold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        if let styled = symbol.withSymbolConfiguration(config) {
            let symSize = styled.size
            let drawRect = NSRect(
                x: (s - symSize.width) / 2,
                y: (s - symSize.height) / 2,
                width: symSize.width,
                height: symSize.height
            )
            styled.draw(in: drawRect)
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for (sz, name) in sizes {
    if let data = renderIcon(size: sz) {
        let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
        try? data.write(to: url)
    }
}
