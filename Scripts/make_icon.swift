import AppKit

// Renders the MonitorX app icon (U6: minimalist open-bottom monitor frame + dual-line telemetry)
// into an .iconset directory across all macOS sizes (16px to 1024px).
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS standard icon inset & continuous squircle corner radius
    let inset = s * 0.055
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let squircle = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle grounded drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.012),
        blur: s * 0.03,
        color: NSColor.black.withAlphaComponent(0.36).cgColor
    )
    NSColor.black.setFill()
    squircle.fill()
    ctx.restoreGState()

    // Background obsidian slate gradient + restrained studio sheen
    ctx.saveGState()
    squircle.addClip()
    let bg = NSGradient(colors: [
        NSColor(red: 0.115, green: 0.125, blue: 0.160, alpha: 1),
        NSColor(red: 0.045, green: 0.050, blue: 0.068, alpha: 1)
    ])!
    bg.draw(in: rect, angle: -90)

    // Very subtle warm ambient depth behind the orange telemetry peak (non-neon, restrained)
    let warmGlow = NSGradient(colors: [
        NSColor(red: 1.0, green: 0.353, blue: 0.122, alpha: 0.13),
        NSColor(red: 1.0, green: 0.353, blue: 0.122, alpha: 0.0)
    ])!
    warmGlow.draw(
        fromCenter: CGPoint(x: rect.minX + rect.width * 0.62, y: rect.minY + rect.height * 0.56),
        radius: 0,
        toCenter: CGPoint(x: rect.minX + rect.width * 0.62, y: rect.minY + rect.height * 0.56),
        radius: rect.width * 0.46,
        options: []
    )

    // Top subtle Liquid Glass sheen
    let topSheen = NSGradient(colors: [
        NSColor.white.withAlphaComponent(0.11),
        NSColor.white.withAlphaComponent(0.0)
    ])!
    topSheen.draw(
        in: CGRect(x: rect.minX, y: rect.minY + rect.height * 0.58, width: rect.width, height: rect.height * 0.42),
        angle: -90
    )
    ctx.restoreGState()

    // Coordinate helper: map 128x128 SVG top-left coordinates into CoreGraphics bottom-left inside `rect`.
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(
            x: rect.minX + (x / 128.0) * rect.width,
            y: rect.maxY - (y / 128.0) * rect.height
        )
    }
    func scale(_ v: CGFloat) -> CGFloat { (v / 128.0) * rect.width }

    // Size-adaptive stroke weight so 16px/32px icons stay razor-sharp and readable
    let isTiny = px <= 32
    let mainStroke = scale(isTiny ? 8.2 : (px <= 64 ? 6.4 : 5.4))

    // 1. Open-bottom minimalist Monitor frame (top-left SVG: x 22..106, y 28..88, r=10, bottom gap 42..86)
    let frame = CGMutablePath()
    let r = scale(10.5)
    frame.move(to: pt(43, 88))
    frame.addLine(to: pt(32.5, 88))
    frame.addArc(tangent1End: pt(22, 88), tangent2End: pt(22, 77.5), radius: r)
    frame.addLine(to: pt(22, 38.5))
    frame.addArc(tangent1End: pt(22, 28), tangent2End: pt(32.5, 28), radius: r)
    frame.addLine(to: pt(95.5, 28))
    frame.addArc(tangent1End: pt(106, 28), tangent2End: pt(106, 38.5), radius: r)
    frame.addLine(to: pt(106, 77.5))
    frame.addArc(tangent1End: pt(106, 88), tangent2End: pt(95.5, 88), radius: r)
    frame.addLine(to: pt(85, 88))

    ctx.saveGState()
    ctx.addPath(frame)
    ctx.setStrokeColor(NSColor(red: 0.96, green: 0.97, blue: 0.985, alpha: 0.96).cgColor)
    ctx.setLineWidth(mainStroke)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // 2. Floating minimalist stand bar
    ctx.saveGState()
    let stand = CGMutablePath()
    stand.move(to: pt(48, 100))
    stand.addLine(to: pt(80, 100))
    ctx.addPath(stand)
    ctx.setStrokeColor(NSColor(red: 0.96, green: 0.97, blue: 0.985, alpha: isTiny ? 0.58 : 0.45).cgColor)
    ctx.setLineWidth(mainStroke)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // 3. Subtle crossing dashed reference line (omitted at tiny 16-32px sizes for optical clarity)
    if !isTiny {
        ctx.saveGState()
        let dash = CGMutablePath()
        dash.move(to: pt(38, 49))
        dash.addLine(to: pt(90, 71))
        ctx.addPath(dash)
        ctx.setStrokeColor(NSColor(red: 0.96, green: 0.97, blue: 0.985, alpha: 0.24).cgColor)
        ctx.setLineWidth(scale(3.1))
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [scale(3.2), scale(6.2)])
        ctx.strokePath()
        ctx.restoreGState()
    }

    // 4. Primary International Orange telemetry fold inside the screen
    ctx.saveGState()
    let wave = CGMutablePath()
    wave.move(to: pt(37, 71))
    wave.addLine(to: pt(55.5, 45.5))
    wave.addLine(to: pt(72, 69.5))
    wave.addLine(to: pt(90.5, 43.5))
    ctx.addPath(wave)
    ctx.setStrokeColor(NSColor(red: 1.0, green: 0.353, blue: 0.122, alpha: 1.0).cgColor)
    ctx.setLineWidth(mainStroke)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Subtle crisp inner glass rim border
    let edge = NSBezierPath(
        roundedRect: rect.insetBy(dx: s * 0.0025, dy: s * 0.0025),
        xRadius: cornerRadius, yRadius: cornerRadius
    )
    edge.lineWidth = max(1.0, s * 0.004)
    NSColor.white.withAlphaComponent(0.18).setStroke()
    edge.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
