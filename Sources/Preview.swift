import Cocoa
import ImageIO
import UniformTypeIdentifiers

/// Offscreen previews of the designs: a static sheet and an animated GIF.
extension Offscreen {
    /// Every skin at every stage: big on dark, actual size on light.
    static func evolutions(to path: String, zoom: CGFloat) {
        let styles = Style.all
        let cellW: CGFloat = 300, cellH: CGFloat = 300, headerH: CGFloat = 56
        let W = Int(cellW * 4 * zoom), H = Int((cellH * CGFloat(styles.count) + headerH) * zoom)
        render(width: W, height: H, to: path) { ctx in
            ctx.scaleBy(x: zoom, y: zoom)
            let top = cellH * CGFloat(styles.count)
            ctx.setFillColor(gray(0.1))
            ctx.fill(CGRect(x: 0, y: top, width: cellW * 4, height: headerH))
            let title = NSAttributedString(string: "Void evolutions: 4 stages × 6 skins = 24 forms", attributes: [
                .font: NSFont.boldSystemFont(ofSize: 15), .foregroundColor: NSColor(white: 0.95, alpha: 1)])
            title.draw(at: CGPoint(x: 12, y: top + 30))
            for st in 1...4 {
                let need = Evolution.thresholds[st - 1]
                let t = NSAttributedString(string: "Stage \(st) · \(Evolution.titles[st - 1])" + (need > 0 ? " · \(need) XP" : " · from the start"),
                                           attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.7, alpha: 1)])
                t.draw(at: CGPoint(x: CGFloat(st - 1) * cellW + 12, y: top + 8))
            }
            for (row, style) in styles.enumerated() {
                let y0 = CGFloat(styles.count - 1 - row) * cellH
                for stage in 1...4 {
                    let x0 = CGFloat(stage - 1) * cellW
                    let cell = CGRect(x: x0, y: y0, width: cellW, height: cellH)
                    ctx.saveGState()
                    ctx.clip(to: cell)
                    ctx.setFillColor(gray(0.17))
                    ctx.fill(CGRect(x: x0, y: y0, width: 170, height: cellH))
                    ctx.setFillColor(gray(0.94))
                    ctx.fill(CGRect(x: x0 + 170, y: y0, width: 130, height: cellH))
                    let r = VoidRenderer(style: style, stage: stage)
                    var p = Pose()
                    p.t = 1.3 + Double(stage) * 0.7
                    p.lookX = 0.15
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: x0, y: y0, width: 170, height: cellH))
                    r.draw(in: ctx, pose: p, feet: CGPoint(x: x0 + 85, y: y0 + 30), scale: 1.05)
                    ctx.restoreGState()
                    ctx.saveGState()
                    ctx.clip(to: CGRect(x: x0 + 170, y: y0, width: 130, height: cellH))
                    r.draw(in: ctx, pose: p, feet: CGPoint(x: x0 + 235, y: y0 + 30), scale: 1.0)
                    ctx.restoreGState()
                    let name = NSAttributedString(string: Evolution.names(style.id)[stage - 1], attributes: [
                        .font: NSFont.boldSystemFont(ofSize: 13), .foregroundColor: NSColor(white: 0.95, alpha: 1)])
                    name.draw(at: CGPoint(x: x0 + 10, y: y0 + cellH - 24))
                    let blurb = NSAttributedString(string: Evolution.blurbs(style.id)[stage - 1], attributes: [
                        .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor(white: 0.62, alpha: 1)])
                    blurb.draw(with: CGRect(x: x0 + 10, y: y0 + cellH - 52, width: 155, height: 26),
                               options: [.usesLineFragmentOrigin])
                    let small = NSAttributedString(string: "actual size", attributes: [
                        .font: NSFont.systemFont(ofSize: 8), .foregroundColor: NSColor(white: 0.5, alpha: 1)])
                    small.draw(at: CGPoint(x: x0 + 214, y: y0 + 8))
                    ctx.restoreGState()
                    ctx.setStrokeColor(gray(0.3))
                    ctx.stroke(cell.insetBy(dx: 0.5, dy: 0.5))
                }
            }
        }
    }

    /// All designs side by side, running the real behaviour code: walk → portal whoosh → reappear → poke.
    static func designsGIF(to path: String, styles: [Style] = Style.all, stage: Int = 2) {
        let cellW: CGFloat = 200, cellH: CGFloat = 250
        let fps = 25.0, total = 5.4, dt = 1 / fps
        let pets: [Pet] = styles.map { st in
            let p = Pet(style: st, stage: stage)
            p.boundsOverride = Pet.Bounds(minX: 40, maxX: 160, floor: 0)
            p.scale = 1.1
            p.place(at: CGPoint(x: 70, y: 0))
            p.start()
            return p
        }
        let W = Int(cellW * CGFloat(styles.count)), H = Int(cellH)
        let frames = Int(total * fps)
        guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL,
                                                         UTType.gif.identifier as CFString, frames, nil) else { return }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary as String:
                                                [kCGImagePropertyGIFLoopCount as String: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary as String: [kCGImagePropertyGIFDelayTime as String: dt]] as CFDictionary
        let events: [(Double, (Pet) -> Void)] = [
            (1.0, { $0.scriptWalk(to: 140) }),
            (2.6, { $0.vanish(to: .floor(CGPoint(x: 62, y: 0))) }),
            (4.35, { $0.poke() }),
        ]
        var next = 0
        let far = CGPoint(x: -10_000, y: -10_000)
        for f in 0..<frames {
            let t = Double(f) * dt
            while next < events.count && t >= events[next].0 {
                for p in pets { events[next].1(p) }
                next += 1
            }
            for p in pets { p.update(dt: dt, mouse: far, mouseOver: false) }

            guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ctx.setFillColor(gray(0.9))
            ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
            for (i, p) in pets.enumerated() {
                let x0 = CGFloat(i) * cellW
                ctx.saveGState()
                ctx.clip(to: CGRect(x: x0, y: 0, width: cellW, height: cellH))
                _ = p.draw(in: ctx, origin: CGPoint(x: -x0, y: -38))
                ctx.restoreGState()
                let label = NSAttributedString(string: "\(i + 1). \(stage == 2 ? styles[i].name : Evolution.names(styles[i].id)[stage - 1])", attributes: [
                    .font: NSFont.boldSystemFont(ofSize: 11), .foregroundColor: NSColor(white: 0.25, alpha: 1),
                ])
                label.draw(at: CGPoint(x: x0 + 10, y: 8))
                if i > 0 {
                    ctx.setFillColor(gray(0.8))
                    ctx.fill(CGRect(x: x0, y: 0, width: 1, height: cellH))
                }
            }
            NSGraphicsContext.restoreGraphicsState()
            if let img = ctx.makeImage() { CGImageDestinationAddImage(dest, img, frameProps) }
        }
        CGImageDestinationFinalize(dest)
    }

    /// The README's top picture: one skin in ten everyday poses, on a light and a dark desktop.
    static func preview(to path: String, zoom: CGFloat, style: Style) {
        let cellW: CGFloat = 160, rowH: CGFloat = 224, size: CGFloat = 0.9
        let poses: [(String, String?, (inout Pose) -> Void)] = [
            ("idle", nil, { $0.lookX = 0.15 }),
            ("look left", nil, { $0.lookX = -0.85 }),
            ("walk right", nil, { $0.walkAmount = 1; $0.walkPhase = 1.2; $0.wind = -0.42; $0.lookX = 0.55 }),
            ("walk left", nil, { $0.walkAmount = 1; $0.walkPhase = 2.6; $0.facing = -1; $0.wind = 0.42; $0.lookX = -0.55 }),
            ("float", nil, { $0.hover = 20; $0.billow = 0.3; $0.dangle = 1; $0.wind = -0.25 }),
            ("sit", nil, { $0.crouch = 1; $0.lookX = -0.3 }),
            ("sleep", nil, { $0.crouch = 1; $0.lookY = -1 }),
            ("dragged", "!", { $0.hover = 16; $0.wind = 0.85; $0.billow = 0.1; $0.dangle = 1 }),
            ("falling", nil, { $0.hover = 22; $0.billow = 0.9; $0.wind = 0.15; $0.dangle = 1 }),
            ("poked", "?", { $0.squash = -0.12; $0.lookX = 0.3 }),
        ]
        let W = Int(cellW * CGFloat(poses.count) * zoom), H = Int(rowH * 2 * zoom)
        render(width: W, height: H, to: path) { ctx in
            ctx.scaleBy(x: zoom, y: zoom)
            let renderer = VoidRenderer(style: style)
            for row in 0..<2 {
                let dark = row == 1
                let y0 = dark ? 0 : rowH
                let band = CGRect(x: 0, y: y0, width: cellW * CGFloat(poses.count), height: rowH)
                ctx.saveGState()
                ctx.clip(to: band)
                ctx.setFillColor(dark ? gray(0.21) : gray(0.96))
                ctx.fill(band)
                for (i, item) in poses.enumerated() {
                    var p = Pose()
                    p.t = 0.6 + Double(i) * 0.9
                    item.2(&p)
                    let feet = CGPoint(x: CGFloat(i) * cellW + cellW / 2 - 8, y: y0 + 32 + CGFloat(p.hover) * size)
                    _ = renderer.draw(in: ctx, pose: p, feet: feet, scale: size)
                    if let text = item.1 {
                        let a = renderer.emoteAnchor(p)
                        drawBubble(ctx, text: text, anchor: CGPoint(x: feet.x + a.x * size, y: feet.y + a.y * size), scale: size, alpha: 1, pop: 1)
                    }
                    let cap = NSAttributedString(string: item.0, attributes: [
                        .font: NSFont.systemFont(ofSize: 9.5),
                        .foregroundColor: dark ? NSColor(white: 0.7, alpha: 1) : NSColor(white: 0.35, alpha: 1),
                    ])
                    cap.draw(at: CGPoint(x: CGFloat(i) * cellW + 6, y: y0 + 8))
                }
                ctx.restoreGState()
            }
        }
    }

    static func designs(to path: String, zoom: CGFloat, styles: [Style] = Style.all) {
        let panelW: CGFloat = 600, rowH: CGFloat = 340
        let W = Int(panelW * 2 * zoom), H = Int(rowH * CGFloat(styles.count) * zoom)
        render(width: W, height: H, to: path) { ctx in
            ctx.scaleBy(x: zoom, y: zoom)
            for (row, style) in styles.enumerated() {
                let y0 = CGFloat(styles.count - 1 - row) * rowH
                for side in 0..<2 {
                    let x0 = CGFloat(side) * panelW
                    let dark = side == 1
                    ctx.setFillColor(dark ? gray(0.16) : gray(0.95))
                    ctx.fill(CGRect(x: x0, y: y0, width: panelW, height: rowH))
                    ctx.setStrokeColor(gray(dark ? 0.25 : 0.85))
                    ctx.stroke(CGRect(x: x0, y: y0, width: panelW, height: rowH).insetBy(dx: 0.5, dy: 0.5))

                    let renderer = VoidRenderer(style: style)
                    var big = Pose()
                    big.t = 0.6
                    big.lookX = 0.15
                    renderer.draw(in: ctx, pose: big, feet: CGPoint(x: x0 + 130, y: y0 + 30), scale: 2.2)

                    let smalls: [(String, (inout Pose) -> Void)] = [
                        ("walking", { $0.walkAmount = 1; $0.walkPhase = 1.2; $0.wind = -0.42; $0.lookX = 0.55 }),
                        ("sitting", { $0.crouch = 1; $0.lookX = -0.3 }),
                        ("floating", { $0.hover = 26; $0.billow = 0.3; $0.dangle = 1; $0.wind = -0.25 }),
                        ("portal", { $0.portal = 1; $0.sink = 0.45; $0.billow = 0.6 }),
                    ]
                    for (i, item) in smalls.enumerated() {
                        var p = Pose()
                        p.t = 0.6 + Double(i)
                        item.1(&p)
                        let fx = x0 + 300 + CGFloat(i) * 78
                        renderer.draw(in: ctx, pose: p, feet: CGPoint(x: fx, y: y0 + 42 + CGFloat(p.hover)), scale: 1)
                        let cap = NSAttributedString(string: item.0, attributes: [
                            .font: NSFont.systemFont(ofSize: 9),
                            .foregroundColor: dark ? NSColor(white: 0.6, alpha: 1) : NSColor(white: 0.45, alpha: 1),
                        ])
                        cap.draw(at: CGPoint(x: fx - cap.size().width / 2, y: y0 + 14))
                    }

                    let title = NSAttributedString(string: "\(row + 1). \(style.name)", attributes: [
                        .font: NSFont.boldSystemFont(ofSize: 15),
                        .foregroundColor: dark ? NSColor(white: 0.92, alpha: 1) : NSColor(white: 0.1, alpha: 1),
                    ])
                    title.draw(at: CGPoint(x: x0 + 270, y: y0 + rowH - 30))
                    let blurb = NSAttributedString(string: style.blurb, attributes: [
                        .font: NSFont.systemFont(ofSize: 10.5),
                        .foregroundColor: dark ? NSColor(white: 0.7, alpha: 1) : NSColor(white: 0.35, alpha: 1),
                    ])
                    blurb.draw(at: CGPoint(x: x0 + 270, y: y0 + rowH - 48))
                    if side == 0 {
                        let note = NSAttributedString(string: "big: 2.2× zoom · small: actual size", attributes: [
                            .font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor(white: 0.55, alpha: 1),
                        ])
                        note.draw(at: CGPoint(x: x0 + 270, y: y0 + rowH - 64))
                    }
                }
            }
        }
    }
}
