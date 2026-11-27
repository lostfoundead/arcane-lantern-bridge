// Arcane Lantern Bridge: draws the app icon concepts in CoreGraphics (no image files needed).
//   swiftc -O make_icons.swift -o make_icons
//   ./make_icons sheet <out.png>              all concepts side by side, labelled A to F
//   ./make_icons icon <A-F> <out.iconset>     one concept at every size macOS wants, for iconutil
import AppKit
import CoreGraphics

let mint = CGColor(srgbRed: 0.373, green: 0.816, blue: 0.541, alpha: 1)          // #5FD08A, Theme.accent
let mintLight = CGColor(srgbRed: 0.70, green: 0.96, blue: 0.80, alpha: 1)
let mintDark = CGColor(srgbRed: 0.13, green: 0.42, blue: 0.25, alpha: 1)
func gray(_ v: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: v, green: v, blue: v, alpha: a) }
func mintA(_ a: CGFloat) -> CGColor { mint.copy(alpha: a)! }

func linear(_ c: CGContext, _ colors: [CGColor], _ from: CGPoint, _ to: CGPoint, _ locs: [CGFloat]? = nil) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locs)!
    c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func radial(_ c: CGContext, _ colors: [CGColor], _ center: CGPoint, _ r0: CGFloat, _ r1: CGFloat, _ locs: [CGFloat]? = nil, _ c1: CGPoint? = nil) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: locs)!
    c.drawRadialGradient(g, startCenter: center, startRadius: r0, endCenter: c1 ?? center, endRadius: r1, options: [.drawsAfterEndLocation])
}
func clipped(_ c: CGContext, _ path: CGPath, _ body: () -> Void) { c.saveGState(); c.addPath(path); c.clip(); body(); c.restoreGState() }
func circle(_ center: CGPoint, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil) }
func rrect(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

/// The macOS icon tile (1024 grid: 824 square, 185 corner), dark graphite with a soft top light and a drop shadow.
let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
let tile = rrect(tileRect, 185)
func drawTile(_ c: CGContext, top: CGFloat = 0.19, bottom: CGFloat = 0.06) {
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: gray(0, 0.55))
    c.addPath(tile); c.setFillColor(gray(0.1)); c.fillPath()
    c.restoreGState()
    clipped(c, tile) {
        linear(c, [gray(top), gray(bottom)], CGPoint(x: 512, y: 924), CGPoint(x: 512, y: 100))
        radial(c, [gray(1, 0.10), gray(1, 0)], CGPoint(x: 512, y: 980), 0, 620)
    }
    c.saveGState(); c.addPath(tile); c.setStrokeColor(gray(1, 0.10)); c.setLineWidth(3); c.strokePath(); c.restoreGState()
}

/// A rounded 3:2 frame drawn as a raised mint bar with a lit top edge and a glow.
func mintFrame(_ c: CGContext, _ r: CGRect, width w: CGFloat, glow: CGFloat = 40) {
    let outer = rrect(r, w * 0.9)
    let inner = rrect(r.insetBy(dx: w, dy: w), w * 0.3)
    let ring = CGMutablePath(); ring.addPath(outer); ring.addPath(inner)
    c.saveGState(); c.setShadow(offset: .zero, blur: glow, color: mintA(0.75))
    c.addPath(ring); c.setFillColor(mint); c.fillPath(using: .evenOdd); c.restoreGState()
    c.saveGState(); c.addPath(ring); c.clip(using: .evenOdd)
    linear(c, [mintLight, mint, mintDark], CGPoint(x: r.midX, y: r.maxY), CGPoint(x: r.midX, y: r.minY), [0, 0.45, 1])
    c.restoreGState()
}

// MARK: - the concepts

/// A: a lens seen straight on, metal barrel and dark glass, with the 3:2 frame glowing inside.
func conceptA(_ c: CGContext) {
    drawTile(c)
    let o = CGPoint(x: 512, y: 512)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -18), blur: 30, color: gray(0, 0.7))
    c.addPath(circle(o, 330)); c.setFillColor(gray(0.2)); c.fillPath(); c.restoreGState()
    clipped(c, circle(o, 330)) { linear(c, [gray(0.52), gray(0.22), gray(0.10)], CGPoint(x: 300, y: 860), CGPoint(x: 720, y: 170), [0, 0.5, 1]) }
    for (r, v) in [(318, 0.30), (300, 0.62), (282, 0.18), (262, 0.40)] as [(CGFloat, CGFloat)] {
        c.addPath(circle(o, r)); c.setStrokeColor(gray(v, 0.9)); c.setLineWidth(5); c.strokePath()
    }
    clipped(c, circle(o, 250)) {
        radial(c, [CGColor(srgbRed: 0.04, green: 0.12, blue: 0.08, alpha: 1), gray(0.01)], o, 0, 250)
    }
    mintFrame(c, CGRect(x: 512 - 128, y: 512 - 86, width: 256, height: 172), width: 20, glow: 50)
    clipped(c, circle(o, 250)) {
        c.addPath(circle(CGPoint(x: 430, y: 640), 170)); c.setFillColor(gray(1, 0.07)); c.fillPath()
        radial(c, [gray(1, 0.35), gray(1, 0)], CGPoint(x: 400, y: 680), 0, 70)
    }
}

/// B: a metal aperture, six shaded blades, mint light through the opening.
func conceptB(_ c: CGContext) {
    drawTile(c)
    let o = CGPoint(x: 512, y: 512)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -16), blur: 28, color: gray(0, 0.7))
    c.addPath(circle(o, 320)); c.setFillColor(gray(0.25)); c.fillPath(); c.restoreGState()
    clipped(c, circle(o, 320)) { linear(c, [gray(0.6), gray(0.28), gray(0.12)], CGPoint(x: 330, y: 840), CGPoint(x: 700, y: 180), [0, 0.5, 1]) }
    clipped(c, circle(o, 270)) {
        radial(c, [mintLight, mint, mintDark, gray(0.02)], o, 0, 270, [0, 0.18, 0.5, 1])
        for i in 0..<6 {
            let a = CGFloat(i) * .pi / 3
            c.saveGState(); c.translateBy(x: o.x, y: o.y); c.rotate(by: a)
            let blade = CGMutablePath()
            blade.move(to: CGPoint(x: 70, y: -40)); blade.addLine(to: CGPoint(x: 330, y: -150))
            blade.addLine(to: CGPoint(x: 330, y: 170)); blade.addLine(to: CGPoint(x: 10, y: 80)); blade.closeSubpath()
            c.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: gray(0, 0.6))
            c.addPath(blade); c.setFillColor(gray(0.2)); c.fillPath()
            c.addPath(blade); c.clip()
            linear(c, [gray(0.40 - CGFloat(i % 2) * 0.08), gray(0.12)], CGPoint(x: 40, y: 60), CGPoint(x: 300, y: -120))
            c.restoreGState()
        }
    }
    c.addPath(circle(o, 270)); c.setStrokeColor(gray(0.08)); c.setLineWidth(10); c.strokePath()
}

/// C: the open-gate frame as a thick mint slab on dark glass, the 16:9 lines engraved inside.
func conceptC(_ c: CGContext) {
    drawTile(c, top: 0.16, bottom: 0.04)
    let r = CGRect(x: 512 - 260, y: 512 - 174, width: 520, height: 348)
    let depth: CGFloat = 22
    for k in stride(from: depth, to: 0, by: -2) {
        mintFrameFlat(c, r.offsetBy(dx: 0, dy: -k), width: 44, color: mintDark)
    }
    mintFrame(c, r, width: 44, glow: 60)
    for y in [r.minY + 62, r.maxY - 62] {
        c.saveGState(); c.setLineDash(phase: 0, lengths: [26, 20]); c.setLineWidth(10); c.setLineCap(.round)
        c.setStrokeColor(mintA(0.55)); c.move(to: CGPoint(x: r.minX + 70, y: y)); c.addLine(to: CGPoint(x: r.maxX - 70, y: y)); c.strokePath()
        c.restoreGState()
    }
}
func mintFrameFlat(_ c: CGContext, _ r: CGRect, width w: CGFloat, color: CGColor) {
    let ring = CGMutablePath(); ring.addPath(rrect(r, w * 0.9)); ring.addPath(rrect(r.insetBy(dx: w, dy: w), w * 0.3))
    c.addPath(ring); c.setFillColor(color); c.fillPath(using: .evenOdd)
}

/// D: an image sensor chip, graphite package with pins, the 3:2 area glowing mint and the 16:9 band lighter inside it.
func conceptD(_ c: CGContext) {
    drawTile(c)
    let chip = CGRect(x: 512 - 250, y: 512 - 250, width: 500, height: 500)
    for i in 0..<7 {
        let t = chip.minX + 70 + CGFloat(i) * 60
        for (x, y, w, h) in [(t, chip.maxY - 4, 26, 46), (t, chip.minY - 42, 26, 46), (chip.minX - 42, t, 46, 26), (chip.maxX - 4, t, 46, 26)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
            let pin = rrect(CGRect(x: x, y: y, width: w, height: h), 6)
            clipped(c, pin) { linear(c, [gray(0.75), gray(0.35)], CGPoint(x: x, y: y + h), CGPoint(x: x + w, y: y)) }
        }
    }
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -16), blur: 26, color: gray(0, 0.7))
    c.addPath(rrect(chip, 46)); c.setFillColor(gray(0.2)); c.fillPath(); c.restoreGState()
    clipped(c, rrect(chip, 46)) { linear(c, [gray(0.34), gray(0.14)], CGPoint(x: 400, y: 760), CGPoint(x: 640, y: 260)) }
    c.addPath(rrect(chip.insetBy(dx: 18, dy: 18), 32)); c.setStrokeColor(gray(1, 0.10)); c.setLineWidth(4); c.strokePath()
    let area = CGRect(x: 512 - 165, y: 512 - 110, width: 330, height: 220)
    c.saveGState(); c.setShadow(offset: .zero, blur: 50, color: mintA(0.8))
    c.addPath(rrect(area, 14)); c.setFillColor(mint); c.fillPath(); c.restoreGState()
    clipped(c, rrect(area, 14)) {
        linear(c, [mintLight, mint, mintDark], CGPoint(x: 512, y: area.maxY), CGPoint(x: 512, y: area.minY), [0, 0.5, 1])
        c.setFillColor(gray(1, 0.18)); c.fill(CGRect(x: area.minX, y: 512 - 93, width: area.width, height: 186))
        for k in stride(from: area.minX + 22, to: area.maxX, by: 22) {
            c.setFillColor(gray(0, 0.06)); c.fill(CGRect(x: k, y: area.minY, width: 2, height: area.height))
        }
    }
}

/// E: viewfinder corners in raised mint around a 3:2 frame, a mint record dot in the middle.
func conceptE(_ c: CGContext) {
    drawTile(c, top: 0.17, bottom: 0.05)
    let r = CGRect(x: 512 - 270, y: 512 - 180, width: 540, height: 360)
    let len: CGFloat = 120, w: CGFloat = 42
    for (x, y, sx, sy) in [(r.minX, r.maxY, 1, -1), (r.maxX, r.maxY, -1, -1), (r.minX, r.minY, 1, 1), (r.maxX, r.minY, -1, 1)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x, y: y + sy * len)); p.addLine(to: CGPoint(x: x, y: y)); p.addLine(to: CGPoint(x: x + sx * len, y: y))
        let stroke = p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10)
        for k in stride(from: CGFloat(18), to: 0, by: -2) {
            c.addPath(stroke); c.saveGState(); c.translateBy(x: 0, y: -k); c.addPath(stroke); c.setFillColor(mintDark); c.fillPath(); c.restoreGState()
        }
        c.saveGState(); c.setShadow(offset: .zero, blur: 36, color: mintA(0.7)); c.addPath(stroke); c.setFillColor(mint); c.fillPath(); c.restoreGState()
        clipped(c, stroke) { linear(c, [mintLight, mint, mintDark], CGPoint(x: x, y: y + 30), CGPoint(x: x, y: y - 30)) }
    }
    let o = CGPoint(x: 512, y: 512)
    c.saveGState(); c.setShadow(offset: .zero, blur: 50, color: mintA(0.8)); c.addPath(circle(o, 70)); c.setFillColor(mint); c.fillPath(); c.restoreGState()
    clipped(c, circle(o, 70)) { radial(c, [mintLight, mint, mintDark], CGPoint(x: 490, y: 545), 0, 95) }
}

/// F: a compact camera body in graphite, big lens, mint shutter button and a mint 3:2 frame in the glass.
func conceptF(_ c: CGContext) {
    drawTile(c, top: 0.2, bottom: 0.07)
    let body = CGRect(x: 512 - 300, y: 512 - 190, width: 600, height: 380)
    let bump = rrect(CGRect(x: body.minX + 40, y: body.maxY - 30, width: 150, height: 80), 22)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -18), blur: 30, color: gray(0, 0.7))
    c.addPath(bump); c.addPath(rrect(body, 70)); c.setFillColor(gray(0.2)); c.fillPath(); c.restoreGState()
    let shape = CGMutablePath(); shape.addPath(bump); shape.addPath(rrect(body, 70))
    clipped(c, shape) { linear(c, [gray(0.42), gray(0.2), gray(0.1)], CGPoint(x: 512, y: body.maxY + 50), CGPoint(x: 512, y: body.minY), [0, 0.45, 1]) }
    c.addPath(rrect(body.insetBy(dx: 4, dy: 4), 66)); c.setStrokeColor(gray(1, 0.12)); c.setLineWidth(4); c.strokePath()
    let sb = rrect(CGRect(x: body.maxX - 150, y: body.maxY - 4, width: 80, height: 34), 14)
    c.saveGState(); c.setShadow(offset: .zero, blur: 20, color: mintA(0.6)); c.addPath(sb); c.setFillColor(mint); c.fillPath(); c.restoreGState()
    clipped(c, sb) { linear(c, [mintLight, mintDark], CGPoint(x: 0, y: body.maxY + 30), CGPoint(x: 0, y: body.maxY)) }
    let o = CGPoint(x: 540, y: 500)
    c.saveGState(); c.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: gray(0, 0.7))
    c.addPath(circle(o, 170)); c.setFillColor(gray(0.15)); c.fillPath(); c.restoreGState()
    clipped(c, circle(o, 170)) { linear(c, [gray(0.5), gray(0.12)], CGPoint(x: 420, y: 680), CGPoint(x: 660, y: 330)) }
    for (r, v) in [(156, 0.55), (140, 0.15)] as [(CGFloat, CGFloat)] { c.addPath(circle(o, r)); c.setStrokeColor(gray(v)); c.setLineWidth(5); c.strokePath() }
    clipped(c, circle(o, 128)) { radial(c, [CGColor(srgbRed: 0.04, green: 0.12, blue: 0.08, alpha: 1), gray(0.01)], o, 0, 128) }
    mintFrame(c, CGRect(x: o.x - 66, y: o.y - 44, width: 132, height: 88), width: 13, glow: 30)
    clipped(c, circle(o, 128)) { radial(c, [gray(1, 0.35), gray(1, 0)], CGPoint(x: o.x - 50, y: o.y + 55), 0, 45) }
}

let concepts: [String: (CGContext) -> Void] = ["A": conceptA, "B": conceptB, "C": conceptC, "D": conceptD, "E": conceptE, "F": conceptF]

func render(_ draw: (CGContext) -> Void, size: Int) -> CGImage {
    let c = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    c.setAllowsAntialiasing(true); c.interpolationQuality = .high
    draw(c)
    return c.makeImage()!
}
func writePNG(_ img: CGImage, _ path: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let args = CommandLine.arguments
if args.count >= 3 && args[1] == "sheet" {
    let cell = 400, pad = 30, label = 50, cols = 3
    let names = ["A", "B", "C", "D", "E", "F"]
    let W = cols * cell + (cols + 1) * pad, H = 2 * (cell + label) + 3 * pad
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.setFillColor(gray(0.11)); c.fill(CGRect(x: 0, y: 0, width: W, height: H))
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    for (i, n) in names.enumerated() {
        let x = pad + (i % cols) * (cell + pad), y = H - pad - (i / cols + 1) * (cell + label) - (i / cols) * pad
        c.draw(render(concepts[n]!, size: cell), in: CGRect(x: x, y: y + label, width: cell, height: cell))
        let s = NSAttributedString(string: n, attributes: [.font: NSFont.systemFont(ofSize: 30, weight: .semibold),
                                                           .foregroundColor: NSColor(white: 0.85, alpha: 1)])
        s.draw(at: CGPoint(x: x + cell / 2 - 9, y: y + 6))
    }
    writePNG(c.makeImage()!, args[2])
} else if args.count >= 4 && args[1] == "icon", let draw = concepts[args[2]] {
    let dir = args[3]
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for (px, name) in [(16, "16x16"), (32, "16x16@2x"), (32, "32x32"), (64, "32x32@2x"), (128, "128x128"), (256, "128x128@2x"),
                       (256, "256x256"), (512, "256x256@2x"), (512, "512x512"), (1024, "512x512@2x")] {
        writePNG(render(draw, size: px), "\(dir)/icon_\(name).png")
    }
} else {
    print("usage: make_icons sheet <out.png> | make_icons icon <A-F> <out.iconset>")
    exit(2)
}
