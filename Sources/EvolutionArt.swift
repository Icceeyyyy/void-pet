import Cocoa

/// The extras each skin grows at Elder (stage 3) and Ascended (stage 4).
/// Drawn in local coordinates (feet at 0,0, y up), around the figure: a back pass and a front pass.
extension VoidRenderer {
    private static let beaconGlow = makeGradient([(0, rgb(1.0, 0.86, 0.45, 0.75)), (0.35, rgb(1.0, 0.65, 0.22, 0.25)),
                                                  (1, rgb(1.0, 0.5, 0.1, 0))])
    private static let orbGlow = makeGradient([(0, rgb(1, 1, 0.92)), (0.35, rgb(1.0, 0.85, 0.4, 0.9)), (1, rgb(1.0, 0.6, 0.15, 0))])
    private static let wingFire = makeGradient([(0, rgb(1.0, 0.42, 0.06, 0.95)), (0.55, rgb(1.0, 0.72, 0.2, 0.7)),
                                                (1, rgb(1.0, 0.95, 0.6, 0))])
    private static let flameFire = makeGradient([(0, rgb(1.0, 0.45, 0.05, 0.95)), (0.6, rgb(1.0, 0.8, 0.25, 0.8)),
                                                 (1, rgb(1.0, 1.0, 0.75, 0))])

    struct OrbitPoint { var p: CGPoint; var front: Bool; var i: Int; var angle: Double }

    func orbit(_ c: CGPoint, rx: Double, ry: Double, count: Int, speed: Double, t: Double, phase: Double = 0) -> [OrbitPoint] {
        (0..<count).map { i in
            let a = t * speed + phase + Double(i) * 2 * .pi / Double(count)
            return OrbitPoint(p: CGPoint(x: Double(c.x) + cos(a) * rx, y: Double(c.y) + sin(a) * ry),
                              front: sin(a) < 0, i: i, angle: a)
        }
    }

    // MARK: Passes

    func drawStageBack(_ ctx: CGContext, _ p: Pose, _ g: Geo, _ h: HoodGeo, _ body: CGPath) {
        guard stage >= 3 else { return }
        ctx.saveGState()
        switch style.id {
        case "ink": if stage >= 4 { drawEnso(ctx, p, h) } else { drawScythe(ctx, p, g) }
        case "frost":
            if stage >= 4 { drawAurora(ctx, p, h); drawIceOrbit(ctx, p, g, front: false) }
        case "abyss":
            if stage >= 4 { drawBlackHole(ctx, p, h, front: false) }
            drawMoons(ctx, p, h, front: false)
        case "ember": if stage >= 4 { drawWings(ctx, p, g) }
        case "paper":
            drawCranes(ctx, p, g, front: false)
            if stage >= 4 { drawTalismans(ctx, p, g, front: false) }
        case "lantern": if stage >= 4 { drawBeaconRays(ctx, p, g) }
        default: break
        }
        ctx.restoreGState()
    }

    func drawStageFront(_ ctx: CGContext, _ p: Pose, _ g: Geo, _ h: HoodGeo, _ body: CGPath) {
        guard stage >= 3 else { return }
        ctx.saveGState()
        switch style.id {
        case "ink": drawInkDrips(ctx, p)
        case "frost":
            drawShoulderShards(ctx, h)
            drawIcicleCrown(ctx, h)
            if stage >= 4 { drawIceOrbit(ctx, p, g, front: true) }
        case "abyss":
            drawMoons(ctx, p, h, front: true)
            if stage >= 4 { drawBlackHole(ctx, p, h, front: true) }
        case "ember": drawFlames(ctx, p, g, h)
        case "paper":
            drawCranes(ctx, p, g, front: true)
            if stage >= 4 { drawTalismans(ctx, p, g, front: true) }
        case "lantern":
            if stage >= 4 { drawBeacon(ctx, p, g, body) }
            drawMoths(ctx, p, g)
        default: break
        }
        ctx.restoreGState()
    }

    // MARK: Ink — drips and the ensō

    private func drawInkDrips(_ ctx: CGContext, _ p: Pose) {
        ctx.setFillColor(style.ink)
        ctx.setStrokeColor(style.ink)
        ctx.setLineCap(.round)
        for (i, tip) in hemTips.enumerated() where i % 3 == 1 {
            let ph = (p.t * 0.35 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
            let len = 2 + 10 * ph
            let fade = ph > 0.85 ? (1 - ph) / 0.15 : 1
            let x = Double(tip.x), y = Double(tip.y)
            ctx.setAlpha(CGFloat(fade))
            ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: x, y: y))
            ctx.addLine(to: CGPoint(x: x, y: y - len))
            ctx.strokePath()
            let r = 1.1 + 0.9 * ph
            ctx.fillEllipse(in: CGRect(x: x - r, y: y - len - r * 1.3, width: r * 2, height: r * 2.4))
        }
        ctx.setAlpha(1)
    }

    /// A Zen brush circle: thick where the brush lands, dry and thin where it lifts.
    private func drawEnso(_ ctx: CGContext, _ p: Pose, _ h: HoodGeo) {
        let k = h.k
        let cx = h.hx, cy = h.hy + 19 * k
        let r = 30.0 * k
        let start = 2.1 + p.t * 0.05
        let sweep = 5.45
        let n = 48
        ctx.setLineCap(.round)
        for i in 0..<n {
            let f0 = Double(i) / Double(n), f1 = Double(i + 1) / Double(n)
            let a0 = start + sweep * f0, a1 = start + sweep * f1
            let wob0 = 1 + 0.035 * sin(f0 * 11), wob1 = 1 + 0.035 * sin(f1 * 11)
            let w = 1.0 + 4.6 * pow(sin(Double.pi * min(1, f0 * 1.12)), 0.55) * (1 - 0.45 * f0)
            ctx.move(to: CGPoint(x: cx + cos(a0) * r * wob0, y: cy + sin(a0) * r * wob0))
            ctx.addLine(to: CGPoint(x: cx + cos(a1) * r * wob1, y: cy + sin(a1) * r * wob1))
            ctx.setLineWidth(CGFloat(w))
            ctx.setStrokeColor(withAlpha(style.ink, 0.9))
            ctx.strokePath()
        }
        // Dry-brush streaks along the outside of the stroke.
        ctx.setLineWidth(0.6)
        ctx.setStrokeColor(withAlpha(style.ink, 0.45))
        for j in 0..<3 {
            let rr = r + 2.4 + Double(j) * 1.3
            let a0 = start + 0.4 + Double(j) * 0.5, a1 = a0 + 2.6 - Double(j) * 0.6
            ctx.addArc(center: CGPoint(x: cx, y: cy), radius: CGFloat(rr), startAngle: CGFloat(a0), endAngle: CGFloat(a1), clockwise: false)
            ctx.strokePath()
        }
        // A small red seal where the stroke ends.
        let ae = start + sweep + 0.25
        let sx = cx + cos(ae) * (r - 1), sy = cy + sin(ae) * (r - 1)
        ctx.setFillColor(rgb(0.78, 0.1, 0.08, 0.92))
        ctx.fill(CGRect(x: sx - 2.6, y: sy - 2.6, width: 5.2, height: 5.2))
        ctx.setStrokeColor(rgb(1, 0.9, 0.85, 0.8))
        ctx.setLineWidth(0.5)
        ctx.stroke(CGRect(x: sx - 1.5, y: sy - 1.5, width: 3, height: 3))
    }

    /// Ink Reaper carries a slim scythe drawn in ink, its blade edged in red.
    private func drawScythe(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        let side = p.facing >= 0 ? 1.0 : -1.0
        let sway = sin(p.t * 1.3) * 0.03 + p.sway * 0.004
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(side * 25 * style.width), y: 4)
        ctx.rotate(by: CGFloat(-side * (0.18 + sway)))
        let top = g.shoulderY + 34
        ctx.setLineCap(.round)
        ctx.setStrokeColor(style.ink)
        ctx.setLineWidth(2.2)
        ctx.move(to: .zero)
        ctx.addLine(to: CGPoint(x: 0, y: top))
        ctx.strokePath()
        let blade = CGMutablePath()
        blade.move(to: CGPoint(x: 0, y: top))
        blade.addQuadCurve(to: CGPoint(x: -side * 30, y: top - 16), control: CGPoint(x: -side * 22, y: top + 8))
        blade.addQuadCurve(to: CGPoint(x: 0, y: top - 6), control: CGPoint(x: -side * 16, y: top - 2))
        blade.closeSubpath()
        ctx.addPath(blade)
        ctx.setFillColor(style.ink)
        ctx.fillPath()
        let edge = CGMutablePath()
        edge.move(to: CGPoint(x: -side * 1, y: top - 5.5))
        edge.addQuadCurve(to: CGPoint(x: -side * 29, y: top - 15.5), control: CGPoint(x: -side * 16, y: top - 1.5))
        ctx.addPath(edge)
        ctx.setStrokeColor(rgb(0.85, 0.1, 0.08, 0.9))
        ctx.setLineWidth(0.9)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: Frost — crown, shards, orbiting crystals, aurora

    private func drawCrystal(_ ctx: CGContext, at c: CGPoint, size s: Double, angle: Double, alpha: Double) {
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.rotate(by: CGFloat(angle))
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: s * 1.7))
        path.addLine(to: CGPoint(x: s * 0.7, y: 0))
        path.addLine(to: CGPoint(x: 0, y: -s * 1.7))
        path.addLine(to: CGPoint(x: -s * 0.7, y: 0))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.setFillColor(rgb(0.84, 0.95, 1.0, CGFloat(alpha)))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(rgb(0.25, 0.5, 0.78, CGFloat(alpha)))
        ctx.setLineWidth(0.6)
        ctx.strokePath()
        ctx.setStrokeColor(rgb(1, 1, 1, CGFloat(alpha)))
        ctx.move(to: CGPoint(x: -s * 0.2, y: s * 0.9))
        ctx.addLine(to: CGPoint(x: s * 0.25, y: -s * 0.4))
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawIcicleCrown(_ ctx: CGContext, _ h: HoodGeo) {
        let k = h.k
        let baseY = h.tipY - 6.5 * k
        let heights = [6.0, 9.5, 13.0, 9.5, 6.0]
        let crown = CGMutablePath()
        for (i, ht) in heights.enumerated() {
            let x = h.tipX + Double(i - 2) * 4.6 * k
            crown.move(to: CGPoint(x: x - 2.5 * k, y: baseY))
            crown.addLine(to: CGPoint(x: x, y: baseY + ht * k))
            crown.addLine(to: CGPoint(x: x + 2.5 * k, y: baseY))
            crown.closeSubpath()
        }
        let band = CGPath(roundedRect: CGRect(x: h.tipX - 12.5 * k, y: baseY - 1.8 * k, width: 25 * k, height: 3.4 * k),
                          cornerWidth: 1.5 * k, cornerHeight: 1.5 * k, transform: nil)
        for path in [crown as CGPath, band] {
            ctx.addPath(path)
            ctx.setFillColor(rgb(0.86, 0.95, 1.0))
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(rgb(0.22, 0.48, 0.76))
            ctx.setLineWidth(0.75)
            ctx.strokePath()
        }
        // A glint on the tallest spike.
        let gx = h.tipX, gy = baseY + 13 * k
        ctx.setStrokeColor(rgb(1, 1, 1, 0.95))
        ctx.setLineWidth(0.6)
        ctx.move(to: CGPoint(x: gx - 2.5, y: gy)); ctx.addLine(to: CGPoint(x: gx + 2.5, y: gy))
        ctx.move(to: CGPoint(x: gx, y: gy - 2.5)); ctx.addLine(to: CGPoint(x: gx, y: gy + 2.5))
        ctx.strokePath()
    }

    private func drawShoulderShards(_ ctx: CGContext, _ h: HoodGeo) {
        let k = h.k
        for side in [-1.0, 1.0] {
            let bx = h.hx + side * 21 * k, by = h.hy - 7 * k
            for j in 0..<3 {
                let jj = Double(j)
                let c = CGPoint(x: bx + side * jj * 2.6 * k, y: by + 2 + jj * 1.2)
                drawCrystal(ctx, at: c, size: (2.4 - jj * 0.4) * k, angle: -side * (0.5 + jj * 0.35), alpha: 0.95)
            }
        }
    }

    private func drawIceOrbit(_ ctx: CGContext, _ p: Pose, _ g: Geo, front: Bool) {
        let c = CGPoint(x: 0, y: g.shoulderY * 0.55)
        for o in orbit(c, rx: 52 * style.width, ry: 13, count: 6, speed: 0.55, t: p.t) where o.front == front {
            drawCrystal(ctx, at: o.p, size: front ? 4.0 : 3.0, angle: o.angle * 0.6, alpha: front ? 0.95 : 0.55)
        }
    }

    private func drawAurora(_ ctx: CGContext, _ p: Pose, _ h: HoodGeo) {
        let colors = [rgb(0.35, 1.0, 0.72), rgb(0.35, 0.86, 1.0), rgb(0.72, 0.55, 1.0)]
        let baseY = h.hy + 34 * h.k
        ctx.setLineCap(.round)
        for k in 0..<3 {
            let kk = Double(k)
            var prev: CGPoint?
            var x = -70.0
            while x <= 70 {
                let y = baseY + kk * 6 + sin(x * 0.07 + p.t * 0.9 + kk * 1.3) * 5 + cos(x * 0.03 - p.t * 0.5) * 3
                let pt = CGPoint(x: h.hx + x, y: y)
                if let pr = prev {
                    let fade = max(0, 1 - pow(abs(x) / 70, 2))
                    ctx.move(to: pr)
                    ctx.addLine(to: pt)
                    ctx.setStrokeColor(withAlpha(colors[k], CGFloat(0.3 * fade)))
                    ctx.setLineWidth(CGFloat(9 - 2.5 * kk))
                    ctx.strokePath()
                }
                prev = pt
                x += 4
            }
        }
    }

    // MARK: Abyss — moons and the black hole

    private func drawMoons(_ ctx: CGContext, _ p: Pose, _ h: HoodGeo, front: Bool) {
        let k = h.k
        let c = CGPoint(x: h.hx, y: h.hy + 18 * k)
        // A faint trail: back half behind the hood, front half in front of it.
        let trail = CGMutablePath()
        var a = front ? Double.pi : 0
        while a <= (front ? 2 * Double.pi : Double.pi) + 1e-6 {
            let pt = CGPoint(x: Double(c.x) + cos(a) * 31 * k, y: Double(c.y) + sin(a) * 8 * k)
            if trail.isEmpty { trail.move(to: pt) } else { trail.addLine(to: pt) }
            a += 0.1
        }
        ctx.addPath(trail)
        ctx.setStrokeColor(withAlpha(style.portalRim, 0.35))
        ctx.setLineWidth(0.7)
        ctx.strokePath()
        for o in orbit(c, rx: 31 * k, ry: 8 * k, count: 2, speed: 0.8, t: p.t) where o.front == front {
            let r = (o.i == 0 ? 4.8 : 3.5) * (front ? 1 : 0.85)
            let rect = CGRect(x: Double(o.p.x) - r, y: Double(o.p.y) - r, width: r * 2, height: r * 2)
            ctx.setFillColor(rgb(0.07, 0.03, 0.14))
            ctx.fillEllipse(in: rect)
            ctx.setStrokeColor(withAlpha(style.portalRim, front ? 0.95 : 0.55))
            ctx.setLineWidth(0.8)
            ctx.strokeEllipse(in: rect)
            ctx.setFillColor(rgb(0.8, 0.7, 1.0, front ? 0.7 : 0.35))
            ctx.fillEllipse(in: CGRect(x: Double(o.p.x) - r * 0.5, y: Double(o.p.y) + r * 0.15, width: r * 0.55, height: r * 0.45))
        }
    }

    private func drawBlackHole(_ ctx: CGContext, _ p: Pose, _ h: HoodGeo, front: Bool) {
        let k = h.k
        let c = CGPoint(x: h.hx, y: h.hy + 17 * k)
        let tilt = -0.16
        func ring(_ rx: Double, _ ry: Double, from a0: Double, to a1: Double) -> CGPath {
            let path = CGMutablePath()
            var a = a0
            var first = true
            while a <= a1 + 1e-6 {
                let x = cos(a) * rx, y = sin(a) * ry
                let pt = CGPoint(x: Double(c.x) + x * cos(tilt) - y * sin(tilt), y: Double(c.y) + x * sin(tilt) + y * cos(tilt))
                if first { path.move(to: pt); first = false } else { path.addLine(to: pt) }
                a += 0.08
            }
            return path
        }
        let rings: [(Double, Double, CGColor, CGFloat)] = [
            (64 * k, 12.5 * k, withAlpha(style.portalRim, 0.3), 4.2),
            (57 * k, 11 * k, rgb(1.0, 0.62, 0.25, 0.75), 2.6),
            (50 * k, 9.5 * k, rgb(0.92, 0.82, 1.0, 0.85), 1.4),
        ]
        ctx.setLineCap(.round)
        if !front {
            ctx.drawRadialGradient(makeGradient([(0, withAlpha(style.portalRim, 0.4)), (1, withAlpha(style.portalRim, 0))]),
                                   startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(62 * k), options: [])
            let disk = CGRect(x: Double(c.x) - 27 * k, y: Double(c.y) - 27 * k, width: 54 * k, height: 54 * k)
            ctx.setFillColor(rgb(0, 0, 0))
            ctx.fillEllipse(in: disk)
            ctx.setStrokeColor(rgb(0.9, 0.78, 1.0, 0.9))
            ctx.setLineWidth(1.4)
            ctx.strokeEllipse(in: disk.insetBy(dx: -1.2, dy: -1.2))
        }
        for (i, r) in rings.enumerated() {
            ctx.addPath(front ? ring(r.0, r.1, from: .pi, to: 2 * .pi) : ring(r.0, r.1, from: 0, to: .pi))
            ctx.setStrokeColor(r.2)
            ctx.setLineWidth(r.3)
            if i == 1 { ctx.setLineDash(phase: CGFloat(p.t * 18), lengths: [7, 3]) } else { ctx.setLineDash(phase: 0, lengths: []) }
            ctx.strokePath()
        }
        ctx.setLineDash(phase: 0, lengths: [])
    }

    // MARK: Ember — flames and wings

    private func flame(_ ctx: CGContext, base: CGPoint, height: Double, width: Double, lean: Double) {
        let bx = Double(base.x), by = Double(base.y)
        let tip = CGPoint(x: bx + lean, y: by + height)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: bx - width, y: by))
        path.addCurve(to: tip, control1: CGPoint(x: bx - width * 1.2, y: by + height * 0.45),
                      control2: CGPoint(x: bx + lean * 0.3 - width * 0.3, y: by + height * 0.75))
        path.addCurve(to: CGPoint(x: bx + width, y: by), control1: CGPoint(x: bx + lean * 0.3 + width * 0.3, y: by + height * 0.75),
                      control2: CGPoint(x: bx + width * 1.2, y: by + height * 0.45))
        path.addQuadCurve(to: CGPoint(x: bx - width, y: by), control: CGPoint(x: bx, y: by - width * 0.8))
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        ctx.drawLinearGradient(VoidRenderer.flameFire, start: CGPoint(x: bx, y: by - width), end: tip, options: [])
        ctx.restoreGState()
    }

    private func drawFlames(_ ctx: CGContext, _ p: Pose, _ g: Geo, _ h: HoodGeo) {
        let k = h.k
        for side in [-1.0, 1.0] {
            let f = 0.85 + 0.15 * sin(p.t * 11 + side * 2)
            flame(ctx, base: CGPoint(x: h.hx + side * 21 * k, y: h.hy - 8 * k), height: 14 * f * k, width: 3.6 * k,
                  lean: sin(p.t * 3 + side) * 2 - p.wind * 4)
        }
        for (i, tip) in hemTips.enumerated() where i % 3 == 0 {
            let f = 0.7 + 0.3 * sin(p.t * 13 + Double(i) * 1.9)
            flame(ctx, base: CGPoint(x: tip.x, y: tip.y + 1), height: 10 * f, width: 2.6, lean: sin(p.t * 4 + Double(i)) * 1.5 - p.wind * 3)
        }
    }

    private func drawWings(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        let sy = g.shoulderY
        let flap = sin(p.t * 2.2) * 0.08
        for side in [-1.0, 1.0] {
            for j in 0..<4 {
                let jj = Double(j)
                let flick = 0.94 + 0.06 * sin(p.t * 9 + jj * 1.7 + side)
                let base = CGPoint(x: side * 12, y: sy - 4 - jj * 5)
                let ang = 0.32 + jj * 0.3 + flap
                let len = (66 - jj * 9) * flick
                let tip = CGPoint(x: side * (12 + cos(ang) * len), y: Double(base.y) + sin(ang) * len * 0.75 + 6)
                let path = CGMutablePath()
                path.move(to: base)
                path.addQuadCurve(to: tip, control: CGPoint(x: side * (12 + len * 0.5), y: Double(base.y) + len * 0.5))
                path.addQuadCurve(to: CGPoint(x: side * 12, y: Double(base.y) - 8),
                                  control: CGPoint(x: side * (12 + len * 0.48), y: Double(base.y) + len * 0.05))
                path.closeSubpath()
                ctx.saveGState()
                ctx.addPath(path)
                ctx.clip()
                ctx.drawLinearGradient(VoidRenderer.wingFire, start: base, end: tip, options: [])
                ctx.restoreGState()
            }
        }
    }

    // MARK: Paper — cranes and talismans

    private func drawCrane(_ ctx: CGContext, at c: CGPoint, size s: Double, heading: Double, flap: Double, alpha: Double) {
        ctx.saveGState()
        ctx.translateBy(x: c.x, y: c.y)
        ctx.scaleBy(x: CGFloat(heading), y: 1)
        let bodyPath = CGMutablePath()
        bodyPath.move(to: CGPoint(x: -1.3 * s, y: 0.1 * s))
        bodyPath.addLine(to: CGPoint(x: 0, y: -0.45 * s))
        bodyPath.addLine(to: CGPoint(x: 1.2 * s, y: 0.05 * s))
        bodyPath.addLine(to: CGPoint(x: 1.75 * s, y: 0.7 * s))   // neck and head
        bodyPath.addLine(to: CGPoint(x: 0.9 * s, y: 0.25 * s))
        bodyPath.addLine(to: CGPoint(x: 0, y: 0.15 * s))
        bodyPath.closeSubpath()
        let wing = CGMutablePath()
        wing.move(to: CGPoint(x: -0.45 * s, y: 0.1 * s))
        wing.addLine(to: CGPoint(x: 0.4 * s, y: 0.1 * s))
        wing.addLine(to: CGPoint(x: -0.1 * s, y: (0.3 + 1.2 * flap) * s))
        wing.closeSubpath()
        for path in [wing as CGPath, bodyPath as CGPath] {
            ctx.addPath(path)
            ctx.setFillColor(rgb(0.98, 0.95, 0.88, CGFloat(alpha)))
            ctx.fillPath()
            ctx.addPath(path)
            ctx.setStrokeColor(withAlpha(style.ink, CGFloat(alpha * 0.85)))
            ctx.setLineWidth(0.55)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawCranes(_ ctx: CGContext, _ p: Pose, _ g: Geo, front: Bool) {
        let c = CGPoint(x: 0, y: g.shoulderY * 0.72)
        for o in orbit(c, rx: 48 * style.width, ry: 15, count: 3, speed: 0.45, t: p.t) where o.front == front {
            let heading = -sin(o.angle) >= 0 ? 1.0 : -1.0
            drawCrane(ctx, at: CGPoint(x: o.p.x, y: o.p.y + CGFloat(sin(p.t * 2 + Double(o.i)) * 2)),
                      size: front ? 5.2 : 4.0, heading: heading, flap: sin(p.t * 7 + Double(o.i) * 2), alpha: front ? 1 : 0.6)
        }
    }

    private func drawTalismans(_ ctx: CGContext, _ p: Pose, _ g: Geo, front: Bool) {
        let c = CGPoint(x: 0, y: g.shoulderY * 0.48)
        for o in orbit(c, rx: 58 * style.width, ry: 18, count: 4, speed: -0.3, t: p.t, phase: 0.6) where o.front == front {
            ctx.saveGState()
            ctx.translateBy(x: o.p.x, y: o.p.y)
            ctx.rotate(by: CGFloat(sin(p.t * 1.1 + Double(o.i)) * 0.35))
            let a = CGFloat(front ? 1 : 0.55)
            let rect = CGRect(x: -2.9, y: -7.2, width: 5.8, height: 14.4)
            ctx.setFillColor(rgb(0.98, 0.94, 0.84, a))
            ctx.fill(rect)
            ctx.setStrokeColor(withAlpha(style.ink, a * 0.8))
            ctx.setLineWidth(0.5)
            ctx.stroke(rect)
            ctx.setStrokeColor(rgb(0.78, 0.12, 0.08, a))
            ctx.setLineWidth(0.7)
            ctx.strokeEllipse(in: CGRect(x: -1.4, y: 3, width: 2.8, height: 2.8))
            for line in 0..<3 {
                let y = 0.5 - Double(line) * 2.6
                ctx.move(to: CGPoint(x: -1.6, y: y))
                ctx.addLine(to: CGPoint(x: 1.6, y: y))
            }
            ctx.strokePath()
            ctx.restoreGState()
        }
    }

    // MARK: Lantern — moths and the beacon

    private func lightCentre(_ p: Pose, _ g: Geo) -> CGPoint {
        let (pivot, _) = lanternGeo(p, g)
        if stage >= 4 { return CGPoint(x: Double(pivot.x), y: Double(pivot.y) + 10 + sin(p.t * 1.6) * 1.5) }
        return CGPoint(x: Double(pivot.x), y: Double(pivot.y) - 13 * (stage == 3 ? 1.35 : 1))
    }

    private func drawMoths(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        let c = lightCentre(p, g)
        for i in 0..<3 {
            let ii = Double(i)
            let a = p.t * (2.0 + ii * 0.4) + ii * 2.1
            let r = 9 + ii * 2.5
            let x = Double(c.x) + cos(a) * r, y = Double(c.y) + sin(a * 1.3) * r * 0.6
            let w = 3.6 * abs(sin(p.t * 22 + ii)) + 0.6
            for wing in [CGRect(x: x - w, y: y - 1.3, width: w, height: 2.6), CGRect(x: x, y: y - 1.3, width: w, height: 2.6)] {
                ctx.setFillColor(rgb(0.97, 0.93, 0.82, 0.95))
                ctx.fillEllipse(in: wing)
                ctx.setStrokeColor(rgb(0.3, 0.24, 0.16, 0.8))
                ctx.setLineWidth(0.4)
                ctx.strokeEllipse(in: wing)
            }
            ctx.setFillColor(rgb(0.35, 0.28, 0.2, 0.9))
            ctx.fillEllipse(in: CGRect(x: x - 0.4, y: y - 0.9, width: 0.8, height: 1.8))
        }
    }

    private func drawBeaconRays(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        let c = lightCentre(p, g)
        ctx.drawRadialGradient(VoidRenderer.beaconGlow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 52, options: [])
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.3)
        for i in 0..<10 {
            let a = Double(i) * .pi / 5 + p.t * 0.25
            let flick = 0.6 + 0.4 * sin(p.t * 3 + Double(i) * 1.7)
            ctx.move(to: CGPoint(x: Double(c.x) + cos(a) * 9, y: Double(c.y) + sin(a) * 9))
            ctx.addLine(to: CGPoint(x: Double(c.x) + cos(a) * (26 + 10 * flick), y: Double(c.y) + sin(a) * (26 + 10 * flick)))
            ctx.setStrokeColor(rgb(1.0, 0.85, 0.45, CGFloat(0.28 * flick)))
            ctx.strokePath()
        }
    }

    private func drawBeacon(_ ctx: CGContext, _ p: Pose, _ g: Geo, _ body: CGPath) {
        let c = lightCentre(p, g)
        let (pivot, _) = lanternGeo(p, g)
        // Warm light falling on the cloak.
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        ctx.drawRadialGradient(VoidRenderer.beaconGlow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 80, options: [])
        ctx.restoreGState()
        // The hand raised beneath it.
        ctx.setFillColor(withAlpha(style.ink, 0.92))
        ctx.fillEllipse(in: CGRect(x: pivot.x - 3.6, y: pivot.y - 1.5, width: 7.2, height: 5.5))
        // The orb.
        let pulse = 1 + 0.08 * sin(p.t * 3.1)
        ctx.drawRadialGradient(VoidRenderer.orbGlow, startCenter: c, startRadius: 0, endCenter: c,
                               endRadius: CGFloat(10 * pulse), options: [])
        ctx.setFillColor(rgb(1, 1, 0.94))
        ctx.fillEllipse(in: CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6))
    }
}
