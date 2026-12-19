import AppKit

// Draw a simple board and wheels at each of the Mac icon sizes.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for edge in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = edge * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
        let tile = NSBezierPath(roundedRect: NSRect(x: 64, y: 64, width: 896, height: 896), xRadius: 215, yRadius: 215)
        NSGradient(starting: NSColor(red: 0.16, green: 0.20, blue: 0.29, alpha: 1),
                   ending: NSColor(red: 0.025, green: 0.04, blue: 0.085, alpha: 1))!.draw(in: tile, angle: -65)
        ctx.translateBy(x: 512, y: 512)
        ctx.rotate(by: 0.5)
        for wheel in [-198, 198] {
            NSColor(red: 0.99, green: 0.38, blue: 0.16, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: wheel-56, y: -165, width: 112, height: 112)).fill()
        }
        let board = NSBezierPath()
        board.move(to: NSPoint(x: -337, y: 99))
        board.curve(to: NSPoint(x: -186, y: 24), controlPoint1: NSPoint(x: -284, y: 43), controlPoint2: NSPoint(x: -261, y: 24))
        board.line(to: NSPoint(x: 186, y: 24))
        board.curve(to: NSPoint(x: 337, y: 99), controlPoint1: NSPoint(x: 261, y: 24), controlPoint2: NSPoint(x: 284, y: 43))
        board.lineCapStyle = .round
        board.lineWidth = 79
        NSColor.white.setStroke()
        board.stroke()
        let name = "icon_\(edge)x\(edge)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
