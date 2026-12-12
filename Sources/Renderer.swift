import Cocoa

// MARK: - Small helpers

@inline(__always) func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inline(__always) func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }

func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    let t = clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
}

func approach(_ x: inout Double, _ target: Double, _ rate: Double, _ dt: Double) {
    x += (target - x) * (1 - exp(-rate * dt))
}

func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: w, green: w, blue: w, alpha: a) }

private let rgbSpace = CGColorSpaceCreateDeviceRGB()

func makeGradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
    CGGradient(colorsSpace: rgbSpace, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

func withAlpha(_ c: CGColor, _ a: CGFloat) -> CGColor { c.copy(alpha: a) ?? c }

/// Deterministic random numbers so the ink hatching is identical every frame.
struct RNG {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 &+ 0x2545_F491_4F6C_DD1D }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state >> 11) / Double(UInt64(1) << 53)
    }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * next() }
}

// MARK: - Pose

/// Everything the renderer needs to know to draw one frame of Void.
/// Units are "local points": Void is ~135 tall, feet at y = 0, y grows upward.
struct Pose {
    var t: Double = 0            // seconds, drives idle ripples
    var breathPhase: Double = 0
    var walkPhase: Double = 0
    var walkAmount: Double = 0   // 0…1
    var facing: Double = 1       // -1 left, 1 right
    var wind: Double = 0         // -1…1, cloak blown to the left/right
    var sway: Double = 0         // pendulum offset of the lower cloak
    var billow: Double = 0       // 0…1, hem lifting (falling / floating)
    var crouch: Double = 0       // 0…1, sitting / sleeping
    var squash: Double = 0       // landing squash (+) / stretch (-)
    var lookX: Double = 0        // -1…1, where the hood is turned
    var lookY: Double = 0        // -1…1
    var alpha: Double = 1
    var hover: Double = 0        // height above the ground (local points)
    var bob: Double = 0
    var dangle: Double = 0       // legs swinging when lifted
    var sink: Double = 0         // 0…1, sunk into a portal
    var headOnly = false         // peeking: the cloak is out of sight, so skip its inking
    var portal: Double = 0       // 0…1, how open the floor portal is
    var glow: Double = 0         // 0…1, a soft flash of light
    var weary: Double = 0        // 0…1, low battery
    var mouth: Double = 0        // 0…1, hood opening widens (hungry for a file)
    var rotation: Double = 0     // radians: ±π/2 clinging to a wall, π hanging upside down
    var staticNoise: Double = 0  // 0…1, signal trouble (offline): brief RGB tears on any skin
}

struct Geo {
    var shoulderY: Double
    var hemY: Double
    var shoulderHW: Double
    var hemHW: Double
}

// MARK: - Renderer

/// The shape you can click. Cloak and hood are kept apart: as one path, the part where they overlap
/// would count as a hole (they're drawn in opposite directions).
struct Silhouette {
    let body: CGPath
    let hood: CGPath
    func contains(_ p: CGPoint) -> Bool { hood.contains(p) || body.contains(p) }
    var boundingBox: CGRect { body.boundingBox.union(hood.boundingBox) }
}

final class VoidRenderer {
    let style: Style
    /// Evolution stage, 1 (Hatchling) … 4 (Ascended).
    let stage: Int

    private struct Tatter { var um, len, skew, phase, j1, j2: Double }
    private struct Stroke { var u, v0, v1, slant, width, alpha, phase: Double }
    private struct Star { var x, y, r, phase, speed: Double }
    private struct Speck { var u, v, r, phase: Double }

    private var hemU: [Double] = []
    private var hemNotch: [Double] = []
    private var tatters: [Tatter] = []
    private var folds: [Stroke] = []
    private var cross: [Stroke] = []
    private var creases: [Stroke] = []
    private var highlights: [Stroke] = []
    private var stars: [Star] = []
    private var specks: [Speck] = []
    private var edgeJag: [Double] = []
    private let edgeSamples = 22

    /// Tips of the tattered hem from the last frame (local coords) — smoke rises from here.
    private(set) var hemTips: [CGPoint] = []

    private let bodyGradient: CGGradient
    private let hoodGradient: CGGradient
    private let hemShade: CGGradient
    private let voidGlow: CGGradient
    private let shadowGradient = makeGradient([(0, gray(0, 0.30)), (1, gray(0, 0))])
    private let glowGradient = makeGradient([(0, rgb(1, 1, 1, 0.5)), (1, rgb(1, 1, 1, 0))])
    private let lanternGlow = makeGradient([(0, rgb(1.0, 0.80, 0.38, 0.6)), (0.35, rgb(1.0, 0.62, 0.22, 0.22)),
                                            (1, rgb(1.0, 0.5, 0.1, 0))])
    private let emberGlow = makeGradient([(0, rgb(1.0, 0.70, 0.25, 0.9)), (1, rgb(1.0, 0.30, 0.05, 0))])
    private let emberHem = makeGradient([(0, rgb(1.0, 0.35, 0.05, 0)), (1, rgb(1.0, 0.42, 0.08, 0.6))])
    private let portalGradient: CGGradient
    private let portalGlow: CGGradient

    init(style base: Style = .ink, stage: Int = 2, seed: UInt64 = 11) {
        let style = Evolution.shaped(base, stage: stage)
        self.style = style
        self.stage = stage
        bodyGradient = makeGradient(style.body)
        hoodGradient = makeGradient(style.hood)
        hemShade = makeGradient([(0, gray(0, 0)), (1, gray(0.02, style.hemShade))])
        voidGlow = makeGradient([(0, style.faceGlow), (1, rgb(0, 0, 0))])
        portalGradient = makeGradient([(0, rgb(0, 0, 0)), (0.72, rgb(0.03, 0.01, 0.06)),
                                       (1, withAlpha(style.portalRim, 0.9))])
        portalGlow = makeGradient([(0, withAlpha(style.portalRim, 0.45)), (1, withAlpha(style.portalRim, 0))])

        var r = RNG(seed)

        // Tattered hem: boundaries + one ragged strip between each pair.
        var u = -1.0
        hemU.append(u)
        hemNotch.append(0)
        while u < 0.999 {
            var w = r.range(0.08, 0.2)
            if u + w > 0.92 { w = 1 - u }
            let next = u + w
            let mid = (u + next) / 2
            var len = r.range(3, 12)
            if r.next() < 0.32 { len += r.range(5, 11) }   // the occasional long ragged strip
            len += abs(mid) * 7 + max(0, -mid) * 4
            tatters.append(Tatter(um: lerp(u, next, r.range(0.35, 0.65)), len: len,
                                  skew: r.range(-0.22, 0.22) + mid * 0.3, phase: r.range(0, 6.283),
                                  j1: r.range(-1.1, 1.1), j2: r.range(-1.1, 1.1)))
            u = next
            hemU.append(u)
            hemNotch.append(u >= 0.999 ? 0 : r.range(0, 0.045))
        }

        for k in 0...edgeSamples {
            let edge = k == 0 || k == edgeSamples
            edgeJag.append(edge ? 0 : (k % 2 == 0 ? 1 : -0.4) * r.range(0.3, 1.0))
        }

        // Ink hatching that follows the drape of the cloak.
        let nf = 42
        for i in 0..<nf {
            let fu = -0.96 + 1.92 * (Double(i) + r.range(-0.35, 0.35)) / Double(nf - 1)
            let d = (fu + 1) / 2
            let v0 = d > 0.55 ? r.range(0.0, 0.2) : r.range(0.1, 0.6)
            let v1 = d < 0.45 && r.next() < 0.6 ? v0 + r.range(0.25, 0.6) : 1.45
            folds.append(Stroke(u: fu, v0: v0, v1: v1, slant: r.range(-0.07, 0.07), width: r.range(0.35, 0.75),
                                alpha: 0.12 + 0.55 * pow(d, 1.6), phase: r.range(0, 6.283)))
        }
        for _ in 0..<36 {
            let cu = r.range(-0.15, 0.95)
            let v0 = r.range(0.1, 0.75)
            cross.append(Stroke(u: cu, v0: v0, v1: v0 + r.range(0.25, 0.6), slant: r.range(0.45, 0.75),
                                width: r.range(0.35, 0.65), alpha: 0.3 + 0.35 * (cu + 1) / 2, phase: r.range(0, 6.283)))
        }
        for cu in [-0.66, -0.34, -0.02, 0.33, 0.66] {
            creases.append(Stroke(u: cu + r.range(-0.05, 0.05), v0: r.range(0.04, 0.22), v1: 1.35,
                                  slant: r.range(-0.12, 0.12), width: r.range(1.1, 2.0),
                                  alpha: cu < 0 ? 0.42 : 0.6, phase: r.range(0, 6.283)))
        }
        for _ in 0..<7 {
            let hu = r.range(-0.95, -0.35)
            let v0 = r.range(0.1, 0.5)
            highlights.append(Stroke(u: hu, v0: v0, v1: v0 + r.range(0.2, 0.45), slant: r.range(-0.05, 0.05),
                                     width: r.range(0.8, 1.6), alpha: r.range(0.25, 0.5), phase: r.range(0, 6.283)))
        }
        for _ in 0..<style.stars {
            stars.append(Star(x: r.range(-0.7, 0.7), y: r.range(-0.5, 0.75), r: r.range(0.35, 0.75),
                              phase: r.range(0, 6.283), speed: r.range(0.8, 2.2)))
        }
        for _ in 0..<style.cloakStars {
            specks.append(Speck(u: r.range(-0.92, 0.92), v: r.range(0.06, 1.05), r: r.range(0.3, 0.8),
                                phase: r.range(0, 6.283)))
        }
    }

    // MARK: Geometry

    func geometry(_ p: Pose) -> Geo {
        let c = p.crouch
        let breathe = sin(p.breathPhase) * 0.8
        let hemY = 20 - 11 * c
        return Geo(shoulderY: hemY + (78 - 16 * c) * style.bodyLength + breathe + p.bob,
                   hemY: hemY,
                   shoulderHW: (17 + 3 * c) * style.width,
                   hemHW: (40 + 12 * c) * style.width)
    }

    /// A point on the cloak. u: -1 (left edge) … 1 (right edge); v: 0 (shoulders) … 1 (hem).
    func P(_ u: Double, _ v: Double, _ p: Pose, _ g: Geo) -> CGPoint {
        let vv = max(v, 0)
        var hw = g.shoulderHW + (g.hemHW - g.shoulderHW) * pow(vv, 0.85)
        hw *= u < 0 ? 1 + 0.12 * vv : 1 - 0.06 * vv      // the left side flares out, like the sketch
        let v2 = vv * vv
        var x = u * hw
        var y = g.shoulderY + (g.hemY - g.shoulderY) * v
        y += 4 * v2 * max(0, -u)
        x += p.wind * 15 * pow(vv, 1.5)
        x += p.sway * v2
        x += sin(p.t * 2.3 + u * 2.2 + vv * 4) * (1.0 + 1.6 * abs(p.wind) + 1.2 * p.billow) * v2
        x += sin(p.walkPhase) * 1.4 * p.walkAmount * v2
        x += p.billow * 9 * u * v2
        let trailing = max(0, p.wind >= 0 ? u : -u)
        y += abs(p.wind) * 10 * v2 * trailing
        y += p.billow * 15 * v2 * (0.55 + 0.45 * abs(u))
        return CGPoint(x: x, y: y)
    }

    struct HoodGeo { var hx, hy, tipX, tipY, sway, k: Double }

    func hoodGeo(_ p: Pose, _ g: Geo) -> HoodGeo {
        let k = style.headScale
        let hx = p.lookX * 1.6 + p.sway * 0.03 + p.wind * 0.8
        let hy = g.shoulderY
        let tipX = hx + (2.5 - p.wind * 3 + p.lookX * 1.5) * k
        let tipY = hy + (34 + p.lookY * 1.5) * k
        return HoodGeo(hx: hx, hy: hy, tipX: tipX, tipY: tipY, sway: p.sway * 0.08, k: k)
    }

    /// Where an emote bubble should hang, in local coords.
    func emoteAnchor(_ p: Pose) -> CGPoint {
        let h = hoodGeo(p, geometry(p))
        return CGPoint(x: h.tipX + 12, y: h.tipY + 2 - p.sink * sinkDepth)
    }

    /// The tip of the hood above the feet, and how much of it to show so the whole face clears an edge.
    func headMetrics(_ p: Pose) -> (tip: Double, show: Double) {
        let h = hoodGeo(p, geometry(p))
        return (h.tipY, 45 * h.k)
    }

    /// Centre of the hood opening, in local coords (things get swallowed here).
    func mouthPoint(_ p: Pose) -> CGPoint {
        let h = hoodGeo(p, geometry(p))
        return CGPoint(x: h.hx + p.lookX * 4.2 * h.k, y: h.hy + 14 * h.k)
    }

    // MARK: Draw

    /// How far Void has to drop to be completely inside a portal. Taller forms, and extras such as
    /// crowns and halos, need more, so each look is measured once (sinking also stretches it by 25%).
    private(set) lazy var sinkDepth: Double = topReach * 1.25 + 14

    /// The tallest point this look ever draws, above its feet.
    private(set) lazy var topReach: Double = {
        var top = 120.0
        for t in stride(from: 0.0, to: 12.0, by: 0.75) {
            var p = Pose()
            p.t = t
            p.breathPhase = .pi / 2
            p.billow = 0.65
            top = max(top, extent(of: p).above)
        }
        return top
    }()

    /// How far the drawing reaches above and below the feet, in unscaled points.
    func extent(of p: Pose) -> (above: Double, below: Double) {
        let w = 480, h = 520, ground = 160
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return (0, 0) }
        draw(in: ctx, pose: p, feet: CGPoint(x: w / 2, y: ground), scale: 1)
        let px = data.assumingMemoryBound(to: UInt8.self)
        var first = -1, last = -1                                  // rows from the top that contain anything
        for row in 0..<h where (0..<w).contains(where: { px[(row * w + $0) * 4 + 3] > 8 }) {
            if first < 0 { first = row }
            last = row
        }
        guard first >= 0 else { return (0, 0) }
        return (Double(h - first - ground), Double(ground - (h - 1 - last)))
    }

    /// Draws Void with its feet at `feet` (in ctx coordinates). Returns the silhouette in ctx coordinates.
    @discardableResult
    func draw(in ctx: CGContext, pose p: Pose, feet: CGPoint, scale s: CGFloat) -> Silhouette {
        let g = geometry(p)
        let h = hoodGeo(p, g)

        ctx.saveGState()
        ctx.translateBy(x: feet.x, y: feet.y)
        // Clinging to a wall or hanging upside down turns the whole figure around its feet.
        let rot = CGFloat(p.rotation)
        if rot != 0 { ctx.rotate(by: rot) }
        ctx.scaleBy(x: s, y: s)
        var xf = CGAffineTransform(translationX: feet.x, y: feet.y).rotated(by: rot).scaledBy(x: s, y: s)

        if abs(p.rotation) < 0.1 { drawShadow(ctx, p) }
        if p.glow > 0.01 { drawGlow(ctx, p, g) }
        if p.portal > 0.001 { drawPortal(ctx, p) }

        if p.sink > 0.001 {
            // Sinking into the portal: everything below the floor line disappears.
            ctx.clip(to: CGRect(x: -400, y: 0, width: 800, height: 1000))
            let k = CGFloat(p.sink)
            let drop = CGFloat(sinkDepth) * k
            ctx.translateBy(x: 0, y: -drop)
            ctx.scaleBy(x: 1 - 0.3 * k, y: 1 + 0.25 * k)
            xf = xf.translatedBy(x: 0, y: -drop).scaledBy(x: 1 - 0.3 * k, y: 1 + 0.25 * k)
        }

        let sq = CGFloat(p.squash)
        ctx.scaleBy(x: 1 + sq * 0.55, y: 1 - sq)
        xf = xf.scaledBy(x: 1 + sq * 0.55, y: 1 - sq)

        // An offscreen layer is only needed while fading, so overlapping parts don't show through.
        let fading = p.alpha < 0.999
        if fading {
            ctx.setAlpha(CGFloat(p.alpha))
            ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        }

        let body = bodyPath(p, g)
        let hood = hoodOutline(h, closed: true)
        let face = facePath(p, h)
        let staticBurst = p.staticNoise > 0.5 && (p.t * 2.3).truncatingRemainder(dividingBy: 1) < 0.12
        let glitching = (style.glitch && glitchActive(p.t)) || staticBurst
        drawStageBack(ctx, p, g, h, body)
        if glitching { drawGlitchGhosts(ctx, body, hood, p.t) }
        drawFigure(ctx, p, g, h, body, hood, face)
        drawStageFront(ctx, p, g, h, body)
        if glitching { drawGlitchTears(ctx, p, g, h, body, hood, face) }

        if fading { ctx.endTransparencyLayer() }
        ctx.restoreGState()

        return Silhouette(body: body.copy(using: &xf) ?? body, hood: hood.copy(using: &xf) ?? hood)
    }

    private func drawFigure(_ ctx: CGContext, _ p: Pose, _ g: Geo, _ h: HoodGeo,
                            _ body: CGPath, _ hood: CGPath, _ face: CGPath) {
        drawLegs(ctx, p, g)
        if let halo = style.halo {
            ctx.setStrokeColor(halo)
            ctx.setLineWidth(4)
            ctx.setLineJoin(.round)
            ctx.addPath(body)
            ctx.addPath(hood)
            ctx.strokePath()
        }
        drawBody(ctx, body, p, g)
        if style.lantern { drawLanternLight(ctx, body, p, g) }
        drawHood(ctx, hood: hood, face: face, p, h)
        if style.lantern { drawLantern(ctx, p, g) }
    }

    // MARK: Glitch

    /// A short burst of glitching every few seconds.
    private func glitchActive(_ t: Double) -> Bool {
        let phase = (t + 1.2).truncatingRemainder(dividingBy: 2.7)
        return phase < 0.2 || (phase > 0.32 && phase < 0.4)
    }

    /// Cyan and magenta copies of the silhouette pulled apart, like a broken signal.
    private func drawGlitchGhosts(_ ctx: CGContext, _ body: CGPath, _ hood: CGPath, _ t: Double) {
        let k = 2.4 + 1.4 * sin(t * 90)
        for (dx, color) in [(-k, rgb(1.0, 0.2, 0.75, 0.7)), (k, rgb(0.2, 1.0, 0.95, 0.7))] {
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(dx), y: 0)
            ctx.addPath(body)
            ctx.addPath(hood)
            ctx.setFillColor(color)
            ctx.fillPath()
            ctx.restoreGState()
        }
    }

    /// A few horizontal slices of the figure redrawn out of place.
    private func drawGlitchTears(_ ctx: CGContext, _ p: Pose, _ g: Geo, _ h: HoodGeo,
                                 _ body: CGPath, _ hood: CGPath, _ face: CGPath) {
        var r = RNG(UInt64(p.t * 24) &+ 7)
        for _ in 0..<3 {
            let y = r.range(8, 135), hgt = r.range(2, 7), dx = r.range(-8, 8)
            ctx.saveGState()
            ctx.clip(to: CGRect(x: -140, y: y, width: 280, height: hgt))
            ctx.translateBy(x: CGFloat(dx), y: 0)
            drawFigure(ctx, p, g, h, body, hood, face)
            ctx.restoreGState()
        }
    }

    private func scanlines(_ ctx: CGContext, in rect: CGRect) {
        let path = CGMutablePath()
        var y = rect.minY
        while y < rect.maxY {
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            y += 2.4
        }
        ctx.addPath(path)
        ctx.setStrokeColor(withAlpha(style.hatch, 0.17))
        ctx.setLineWidth(0.6)
        ctx.strokePath()
    }

    private func drawShadow(_ ctx: CGContext, _ p: Pose) {
        let k = clamp(1 - p.hover / 80, 0.15, 1) * (1 - p.portal) * (1 - p.sink)
        guard k > 0.01 else { return }
        let w = (36 + 10 * p.crouch) * style.width * k
        ctx.saveGState()
        ctx.setAlpha(CGFloat(p.alpha * k))
        ctx.translateBy(x: 0, y: CGFloat(-p.hover))
        ctx.scaleBy(x: 1, y: 0.16)
        ctx.drawRadialGradient(shadowGradient, startCenter: .zero, startRadius: 0, endCenter: .zero,
                               endRadius: CGFloat(w), options: [])
        ctx.restoreGState()
    }

    private func drawGlow(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        let c = CGPoint(x: 0, y: g.shoulderY * 0.6)
        ctx.drawRadialGradient(glowGradient, startCenter: c, startRadius: 0, endCenter: c,
                               endRadius: CGFloat(90 * p.glow), options: [])
    }

    private func drawPortal(_ ctx: CGContext, _ p: Pose) {
        let open = p.portal
        let rx = (30 * style.width + 6) * open
        let ry = rx * 0.3
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(-p.hover))

        ctx.saveGState()
        ctx.scaleBy(x: 1, y: 0.3)
        ctx.drawRadialGradient(portalGlow, startCenter: .zero, startRadius: 0, endCenter: .zero,
                               endRadius: CGFloat(rx * 1.6), options: [])
        ctx.restoreGState()

        let rect = CGRect(x: -rx, y: -ry, width: 2 * rx, height: 2 * ry)
        ctx.saveGState()
        ctx.addEllipse(in: rect)
        ctx.clip()
        ctx.saveGState()
        ctx.scaleBy(x: 1, y: 0.3)
        ctx.drawRadialGradient(portalGradient, startCenter: .zero, startRadius: 0, endCenter: .zero,
                               endRadius: CGFloat(rx), options: [])
        ctx.restoreGState()
        // Swirling arms of the vortex.
        ctx.setLineCap(.round)
        ctx.setStrokeColor(withAlpha(style.portalRim, 0.55))
        ctx.setLineWidth(0.9)
        for k in 0..<3 {
            let a0 = p.t * 5 + Double(k) * 2.094
            let path = CGMutablePath()
            var a = 0.0
            while a <= 2.4 {
                let rr = rx * (0.9 - 0.65 * a / 2.4)
                let pt = CGPoint(x: cos(a0 + a) * rr, y: sin(a0 + a) * rr * 0.3)
                if a == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                a += 0.2
            }
            ctx.addPath(path)
        }
        ctx.strokePath()
        ctx.restoreGState()

        ctx.addEllipse(in: rect)
        ctx.setStrokeColor(withAlpha(style.portalRim, 0.9))
        ctx.setLineWidth(1.2)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private func drawLegs(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        guard p.crouch < 0.7 else { return }
        ctx.saveGState()
        ctx.setAlpha(CGFloat(1 - p.crouch / 0.7))
        ctx.setFillColor(style.ink)
        for side in [-1.0, 1.0] {
            let ph = p.walkPhase + (side > 0 ? Double.pi : 0)
            let stride = sin(ph) * 3.2 * p.walkAmount
            let lift = max(0, -cos(ph)) * 2.6 * p.walkAmount
            let dang = p.dangle * sin(p.t * 4 + side * 1.3) * 1.8
            let x = side * 4.6 * style.width + stride + dang
            let footY = lift - p.dangle * 1.5
            let top = g.hemY + 12
            ctx.fill(CGRect(x: x - 2.4, y: footY + 2, width: 4.8, height: top - footY - 2))
            ctx.fillEllipse(in: CGRect(x: x - 3.4 + p.facing * 1.2, y: footY, width: 6.8, height: 3.8))
        }
        ctx.restoreGState()
    }

    private func bodyPath(_ p: Pose, _ g: Geo) -> CGPath {
        let path = CGMutablePath()
        let n = edgeSamples
        for k in 0...n {
            let v = Double(k) / Double(n)
            var pt = P(-1, v, p, g)
            pt.x -= CGFloat(edgeJag[k] * 2.4 * smoothstep(0.5, 1, v))
            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }

        var tips: [CGPoint] = []
        let ground = CGFloat(-p.hover + 0.6)
        let lenScale = style.tatter * (1 + 0.35 * p.weary)
        for (i, t) in tatters.enumerated() {
            let b0 = P(hemU[i], 1 - hemNotch[i], p, g)
            let b1 = P(hemU[i + 1], 1 - hemNotch[i + 1], p, g)
            let base = P(t.um, 1, p, g)
            let len = min(24, t.len * lenScale * (1 - 0.5 * p.crouch) * (1 + 0.2 * abs(p.wind) + 0.1 * p.billow))
            var a = t.skew + p.wind * 0.75 + sin(p.t * 2.8 + t.phase) * 0.12 * (1 + abs(p.wind) + p.billow)
            a += (p.billow * 0.9 + p.crouch * 0.9) * t.um
            a = clamp(a, -1.05, 1.05)
            var tip = CGPoint(x: Double(base.x) + sin(a) * len, y: Double(base.y) - cos(a) * len)
            if tip.y < ground { tip.y = ground }
            let m1 = CGPoint(x: b0.x + (tip.x - b0.x) * 0.55 + CGFloat(t.j1), y: b0.y + (tip.y - b0.y) * 0.55)
            let m2 = CGPoint(x: tip.x + (b1.x - tip.x) * 0.45 + CGFloat(t.j2), y: tip.y + (b1.y - tip.y) * 0.45)
            if i == 0 { path.addLine(to: b0) }
            path.addLine(to: m1)
            path.addLine(to: tip)
            path.addLine(to: m2)
            path.addLine(to: b1)
            tips.append(tip)
        }

        for k in stride(from: n, through: 0, by: -1) {
            let v = Double(k) / Double(n)
            var pt = P(1, v, p, g)
            pt.x += CGFloat(edgeJag[n - k] * 2.4 * smoothstep(0.5, 1, v))
            path.addLine(to: pt)
        }
        let top = P(0, 0, p, g)
        let left = P(-1, 0, p, g)
        path.addCurve(to: left, control1: CGPoint(x: top.x + 14, y: top.y + 9),
                      control2: CGPoint(x: top.x - 14, y: top.y + 9))
        path.closeSubpath()
        hemTips = tips
        return path
    }

    /// Strokes many hatch lines with only a few draw calls by bucketing them by opacity and width.
    private func strokeBatch(_ ctx: CGContext, _ strokes: [Stroke], _ p: Pose, _ g: Geo, color: CGColor, alpha: Double) {
        guard alpha > 0.01 else { return }
        var buckets: [Int: CGMutablePath] = [:]
        for s in strokes {
            let key = Int((s.alpha * alpha * 10).rounded()) * 100 + Int((s.width * 4).rounded())
            let path = buckets[key] ?? CGMutablePath()
            var v = s.v0
            var first = true
            while v <= s.v1 + 1e-6 {
                let u = s.u + s.slant * (v - s.v0) + sin(v * 7 + s.phase) * 0.012
                let pt = P(u, v, p, g)
                if first { path.move(to: pt); first = false } else { path.addLine(to: pt) }
                v += 0.07
            }
            buckets[key] = path
        }
        for (key, path) in buckets {
            ctx.addPath(path)
            ctx.setStrokeColor(withAlpha(color, CGFloat(key / 100) / 10))
            ctx.setLineWidth(CGFloat(key % 100) / 4)
            ctx.strokePath()
        }
    }

    private func drawBody(_ ctx: CGContext, _ body: CGPath, _ p: Pose, _ g: Geo) {
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        let hw = CGFloat(g.hemHW + 10)
        ctx.drawLinearGradient(bodyGradient, start: CGPoint(x: -hw, y: 0), end: CGPoint(x: hw, y: 0),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.setLineCap(.round)
        if !p.headOnly {
            strokeBatch(ctx, highlights, p, g, color: gray(1), alpha: style.highlight * (1 - 0.5 * p.weary))
            strokeBatch(ctx, folds + cross + creases, p, g, color: style.hatch, alpha: style.hatchAlpha)
        }

        for sp in specks {
            let tw = 0.5 + 0.5 * sin(p.t * 1.7 + sp.phase)
            let pt = P(sp.u, sp.v, p, g)
            ctx.setFillColor(withAlpha(style.starColor, CGFloat(0.2 + 0.7 * tw)))
            ctx.fillEllipse(in: CGRect(x: Double(pt.x) - sp.r, y: Double(pt.y) - sp.r, width: sp.r * 2, height: sp.r * 2))
        }
        if style.scanlines { scanlines(ctx, in: body.boundingBox) }

        ctx.drawLinearGradient(hemShade, start: CGPoint(x: 0, y: g.hemY + 34), end: CGPoint(x: 0, y: g.hemY - 14),
                               options: [.drawsAfterEndLocation])
        if style.embers {
            let flick = 0.8 + 0.2 * sin(p.t * 9) * sin(p.t * 5.3)
            ctx.setAlpha(CGFloat(flick))
            ctx.drawLinearGradient(emberHem, start: CGPoint(x: 0, y: g.hemY + 8), end: CGPoint(x: 0, y: g.hemY - 14),
                                   options: [.drawsAfterEndLocation])
            ctx.setAlpha(1)
        }
        ctx.restoreGState()

        ctx.addPath(body)
        ctx.setStrokeColor(style.ink)
        ctx.setLineWidth(style.outline)
        ctx.setLineJoin(.round)
        ctx.strokePath()

        if style.embers {
            for (i, tip) in hemTips.enumerated() where i % 3 == 1 {
                let f = 0.55 + 0.45 * sin(p.t * 7 + Double(i) * 1.7)
                ctx.drawRadialGradient(emberGlow, startCenter: tip, startRadius: 0, endCenter: tip,
                                       endRadius: CGFloat(2.2 + 1.8 * f), options: [])
            }
        }

        if style.frostFringe {
            // Ice glints twinkling on the tips of the hem.
            ctx.setLineCap(.round)
            ctx.setStrokeColor(rgb(1, 1, 1, 0.95))
            ctx.setLineWidth(0.65)
            for (i, tip) in hemTips.enumerated() where i % 2 == 0 {
                let tw = 0.5 + 0.5 * sin(p.t * 2.6 + Double(i) * 2.1)
                let r = 1.0 + 1.8 * tw, d = r * 0.55
                ctx.move(to: CGPoint(x: tip.x - r, y: tip.y)); ctx.addLine(to: CGPoint(x: tip.x + r, y: tip.y))
                ctx.move(to: CGPoint(x: tip.x, y: tip.y - r)); ctx.addLine(to: CGPoint(x: tip.x, y: tip.y + r))
                ctx.move(to: CGPoint(x: tip.x - d, y: tip.y - d)); ctx.addLine(to: CGPoint(x: tip.x + d, y: tip.y + d))
                ctx.move(to: CGPoint(x: tip.x - d, y: tip.y + d)); ctx.addLine(to: CGPoint(x: tip.x + d, y: tip.y - d))
            }
            ctx.strokePath()
        }

        if style.flowers {
            // Tiny flowers and leaves caught in the hem.
            let petals = [rgb(1.0, 0.72, 0.84), rgb(1.0, 0.98, 0.92), rgb(1.0, 0.84, 0.32), rgb(0.80, 0.74, 1.0)]
            for (i, tip) in hemTips.enumerated() where i % 3 == 0 {
                let c = CGPoint(x: tip.x, y: tip.y + 4.5)
                ctx.setFillColor(rgb(0.32, 0.58, 0.24))
                ctx.fillEllipse(in: CGRect(x: c.x - 4.2, y: c.y - 1.8, width: 3.4, height: 1.7))
                ctx.fillEllipse(in: CGRect(x: c.x + 0.8, y: c.y - 2.4, width: 3.4, height: 1.7))
                ctx.setFillColor(petals[(i / 3) % petals.count])
                for k in 0..<5 {
                    let a = Double(k) * 2 * .pi / 5 + Double(i)
                    ctx.fillEllipse(in: CGRect(x: Double(c.x) + cos(a) * 1.35 - 1.05, y: Double(c.y) + sin(a) * 1.35 - 1.05,
                                               width: 2.1, height: 2.1))
                }
                ctx.setFillColor(rgb(1.0, 0.78, 0.2))
                ctx.fillEllipse(in: CGRect(x: c.x - 0.7, y: c.y - 0.7, width: 1.4, height: 1.4))
            }
        }
    }

    // MARK: Lantern

    func lanternGeo(_ p: Pose, _ g: Geo) -> (pivot: CGPoint, angle: Double) {
        let side = p.facing >= 0 ? 1.0 : -1.0
        let pivot = CGPoint(x: side * (g.shoulderHW + 9 * style.width) + p.sway * 0.3 + p.wind * 4, y: g.shoulderY - 24)
        let angle = sin(p.t * 1.7) * 0.06 + sin(p.walkPhase) * 0.2 * p.walkAmount - p.sway * 0.02 - p.wind * 0.35
        return (pivot, angle)
    }

    private func drawLanternLight(_ ctx: CGContext, _ body: CGPath, _ p: Pose, _ g: Geo) {
        let (pivot, _) = lanternGeo(p, g)
        let c = CGPoint(x: pivot.x, y: pivot.y - 13)
        let flick = CGFloat(0.85 + 0.15 * sin(p.t * 13) * sin(p.t * 7.3))
        ctx.saveGState()
        ctx.setAlpha(flick)
        // Warm light falling on the cloak…
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        ctx.drawRadialGradient(lanternGlow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 62, options: [])
        ctx.restoreGState()
        // …and a small halo around the flame itself.
        ctx.setAlpha(flick * 0.55)
        ctx.drawRadialGradient(lanternGlow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 22, options: [])
        ctx.restoreGState()
    }

    private func drawLantern(_ ctx: CGContext, _ p: Pose, _ g: Geo) {
        let (pivot, angle) = lanternGeo(p, g)
        let flick = CGFloat(0.85 + 0.15 * sin(p.t * 13) * sin(p.t * 7.3))
        ctx.saveGState()
        // The hand, hidden in a fold of the sleeve.
        ctx.setFillColor(withAlpha(style.ink, 0.92))
        ctx.fillEllipse(in: CGRect(x: pivot.x - 3.6, y: pivot.y - 1.5, width: 7.2, height: 5.5))
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: CGFloat(angle))
        if stage == 3 { ctx.scaleBy(x: 1.35, y: 1.35) }   // the Lamplighter's bigger lantern
        ctx.setStrokeColor(style.ink)
        ctx.setLineWidth(0.9)
        ctx.move(to: CGPoint(x: 0, y: 0))
        ctx.addLine(to: CGPoint(x: 0, y: -5))
        ctx.strokePath()
        // Cap
        let cap = CGMutablePath()
        cap.move(to: CGPoint(x: -2, y: -5)); cap.addLine(to: CGPoint(x: 2, y: -5))
        cap.addLine(to: CGPoint(x: 4.4, y: -8)); cap.addLine(to: CGPoint(x: -4.4, y: -8)); cap.closeSubpath()
        ctx.addPath(cap); ctx.setFillColor(gray(0.08)); ctx.fillPath()
        // Glass with the flame
        let glass = CGRect(x: -3.8, y: -18.5, width: 7.6, height: 10.5)
        ctx.saveGState()
        ctx.addPath(CGPath(roundedRect: glass, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil))
        ctx.clip()
        ctx.setFillColor(rgb(1.0, 0.86, 0.5, 0.95 * flick))
        ctx.fill(glass)
        let fc = CGPoint(x: 0, y: -13.5)
        ctx.drawRadialGradient(makeGradient([(0, rgb(1, 1, 0.9)), (1, rgb(1.0, 0.65, 0.2, 0.9))]),
                               startCenter: fc, startRadius: 0, endCenter: fc, endRadius: 4.5 * flick, options: [])
        ctx.restoreGState()
        ctx.setStrokeColor(gray(0.08))
        ctx.setLineWidth(0.9)
        ctx.addPath(CGPath(roundedRect: glass, cornerWidth: 1.6, cornerHeight: 1.6, transform: nil))
        ctx.move(to: CGPoint(x: 0, y: -8)); ctx.addLine(to: CGPoint(x: 0, y: -18.5))
        ctx.strokePath()
        ctx.setFillColor(gray(0.08))
        ctx.fill(CGRect(x: -4.4, y: -20.5, width: 8.8, height: 2.2))
        ctx.restoreGState()
    }

    // MARK: Hood

    /// The hood rises out of a capelet draped over the shoulders — one piece of fabric.
    private func hoodOutline(_ h: HoodGeo, closed: Bool) -> CGMutablePath {
        let hx = h.hx, hy = h.hy, k = h.k
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: hx + x * k, y: hy + y * k) }
        let tip = CGPoint(x: h.tipX, y: h.tipY)
        let path = CGMutablePath()
        path.move(to: pt(-25, -8))
        path.addCurve(to: pt(-14, 13), control1: pt(-21, -1), control2: pt(-15.5, 5))
        path.addCurve(to: tip, control1: pt(-13, 22), control2: CGPoint(x: h.tipX - 7 * k, y: h.tipY - 2 * k))
        path.addCurve(to: pt(13, 13), control1: CGPoint(x: h.tipX + 6 * k, y: h.tipY - 2.5 * k), control2: pt(13.5, 21))
        path.addCurve(to: pt(24, -8), control1: pt(14.5, 5), control2: pt(20, -1))
        if closed {
            addDrape(path, h)
            path.closeSubpath()
        }
        return path
    }

    /// Lower edge of the capelet, from the right shoulder back to the left one.
    private func addDrape(_ path: CGMutablePath, _ h: HoodGeo) {
        let hx = h.hx, hy = h.hy, sw = h.sway, k = h.k
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: hx + x * k, y: hy + y * k) }
        path.addCurve(to: pt(sw, -17), control1: pt(18, -13), control2: pt(9 + sw, -17))
        path.addCurve(to: pt(-25, -8), control1: pt(-9 + sw, -17), control2: pt(-19, -13))
    }

    /// The opening of the hood: an arch of darkness that runs down into the neckline.
    private func facePath(_ p: Pose, _ h: HoodGeo) -> CGPath {
        let k = h.k
        let m = p.mouth
        let fx = h.hx + p.lookX * 4.2 * k
        let fw = 8.6 * k * (1 - 0.2 * abs(p.lookX)) * (1 + 0.22 * m)
        let ly = p.lookY * 2 * k
        let hy = h.hy
        let top = hy + (26 + 3 * m) * k + ly
        let vx = h.hx + p.lookX * 2.5 * k
        let vy = hy - (9 + 2 * m) * k
        let path = CGMutablePath()
        path.move(to: CGPoint(x: fx - fw, y: hy + 7 * k + ly))
        path.addCurve(to: CGPoint(x: fx + p.lookX * 1.2 * k, y: top),
                      control1: CGPoint(x: fx - fw - 1.5 * k, y: hy + 17 * k + ly), control2: CGPoint(x: fx - 5 * k, y: top - 0.5 * k))
        path.addCurve(to: CGPoint(x: fx + fw, y: hy + 7 * k + ly),
                      control1: CGPoint(x: fx + 5 * k, y: top - 0.5 * k), control2: CGPoint(x: fx + fw + 1.5 * k, y: hy + 17 * k + ly))
        path.addCurve(to: CGPoint(x: vx, y: vy),
                      control1: CGPoint(x: fx + fw - 0.5 * k, y: hy + 1 * k), control2: CGPoint(x: vx + 3 * k, y: vy + 3 * k))
        path.addCurve(to: CGPoint(x: fx - fw, y: hy + 7 * k + ly),
                      control1: CGPoint(x: vx - 3 * k, y: vy + 3 * k), control2: CGPoint(x: fx - fw + 0.5 * k, y: hy + 1 * k))
        path.closeSubpath()
        return path
    }

    private func drawHood(_ ctx: CGContext, hood: CGPath, face: CGPath, _ p: Pose, _ h: HoodGeo) {
        let hx = h.hx, hy = h.hy, k = h.k
        ctx.saveGState()
        ctx.addPath(hood)
        ctx.clip()
        ctx.drawLinearGradient(hoodGradient, start: CGPoint(x: hx - 26 * k, y: hy + 20 * k), end: CGPoint(x: hx + 26 * k, y: hy),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.setLineCap(.round)
        let ha = CGFloat(style.hatchAlpha)
        // Hatching on the shadow side.
        ctx.setLineWidth(0.5)
        ctx.setStrokeColor(withAlpha(style.hatch, 0.55 * ha))
        var x = hx + k
        while x < hx + 30 * k {
            ctx.move(to: CGPoint(x: x, y: hy - 20 * k))
            ctx.addLine(to: CGPoint(x: x + 10 * k, y: hy + 38 * k))
            x += 1.6
        }
        ctx.strokePath()
        // Fabric folds hugging the opening.
        ctx.setStrokeColor(withAlpha(style.hatch, 0.45 * ha))
        ctx.setLineWidth(0.7)
        let fx = hx + p.lookX * 4.2 * k
        for i in 1...2 {
            let d = Double(i) * 2.6 * k
            ctx.move(to: CGPoint(x: fx - 8.6 * k - d, y: hy + 2 * k))
            ctx.addCurve(to: CGPoint(x: fx + 8.6 * k + d, y: hy + 2 * k),
                         control1: CGPoint(x: fx - 11 * k - d * 1.2, y: hy + 32 * k + d * 0.8),
                         control2: CGPoint(x: fx + 11 * k + d * 1.2, y: hy + 32 * k + d * 0.8))
        }
        ctx.strokePath()
        // Hanging folds of the capelet.
        ctx.setStrokeColor(withAlpha(style.hatch, 0.55 * ha))
        ctx.setLineWidth(0.85)
        for i in 0..<3 {
            let d = Double(i) * 3.2
            ctx.move(to: CGPoint(x: hx + (-21 + d) * k, y: hy - (5 + d * 0.35) * k))
            ctx.addCurve(to: CGPoint(x: hx + (20 - d) * k, y: hy - (5 + d * 0.35) * k),
                         control1: CGPoint(x: hx + (-8 + h.sway) * k, y: hy + (-17 + d * 0.9) * k),
                         control2: CGPoint(x: hx + (8 + h.sway) * k, y: hy + (-17 + d * 0.9) * k))
        }
        ctx.strokePath()
        if style.scanlines { scanlines(ctx, in: hood.boundingBox) }
        ctx.restoreGState()

        let outline = hoodOutline(h, closed: false)
        if let rim = style.rim {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: hx - 40 * k, y: hy + 8 * k, width: 40 * k + (h.tipX - hx) + 5 * k, height: 40 * k))
            ctx.addPath(outline)
            ctx.setStrokeColor(rim)
            ctx.setLineWidth(3.0)
            ctx.strokePath()
            ctx.restoreGState()
        }

        ctx.setLineJoin(.round)
        ctx.setStrokeColor(style.ink)
        ctx.addPath(outline)
        ctx.setLineWidth(style.outline)
        ctx.strokePath()
        let drape = CGMutablePath()
        drape.move(to: CGPoint(x: hx + 24 * k, y: hy - 8 * k))
        addDrape(drape, h)
        ctx.addPath(drape)
        ctx.setLineWidth(style.outline * 0.77)
        ctx.strokePath()

        // The face: nothing but void, and maybe a few faint specks of starlight.
        ctx.saveGState()
        ctx.addPath(face)
        ctx.clip()
        let fb = face.boundingBox
        let c = CGPoint(x: fb.midX, y: CGFloat(hy + 15 * k))
        ctx.drawRadialGradient(voidGlow, startCenter: c, startRadius: 0, endCenter: c,
                               endRadius: fb.width * 0.6, options: [.drawsAfterEndLocation])
        for st in stars {
            let tw = 0.5 + 0.5 * sin(p.t * st.speed + st.phase)
            let a = min(1, (0.08 + 0.32 * tw) * style.starBrightness) * (1 - 0.7 * max(0, -p.lookY))
            let sx = Double(fb.midX) + st.x * Double(fb.width) * 0.32
            let sy = hy + 15 * k + st.y * 7 * k
            ctx.setFillColor(withAlpha(style.starColor, CGFloat(a)))
            if style.squareStars {
                ctx.fill(CGRect(x: (sx - st.r).rounded(), y: (sy - st.r).rounded(), width: st.r * 1.8, height: st.r * 1.8))
            } else {
                ctx.fillEllipse(in: CGRect(x: sx - st.r, y: sy - st.r, width: st.r * 2, height: st.r * 2))
            }
        }
        ctx.restoreGState()
        ctx.addPath(face)
        ctx.setStrokeColor(gray(0.0))
        ctx.setLineWidth(1.1)
        ctx.strokePath()
    }
}

// MARK: - Speech bubble

/// `shown`: only that many characters are drawn yet (a reply appearing word by word); the bubble is sized for all of
/// them from the start, so it doesn't grow as the words come.
func drawBubble(_ ctx: CGContext, text: String, anchor: CGPoint, scale s: CGFloat, alpha: CGFloat, pop: CGFloat,
                within canvas: CGRect = .null, below: Bool = false, tint: BubbleTint = .paper, shown: Int? = nil) {
    let font = NSFont(name: "Noteworthy-Bold", size: 15 * s) ?? NSFont.boldSystemFont(ofSize: 14 * s)
    let para = NSMutableParagraphStyle()
    para.alignment = .center
    para.lineBreakMode = .byWordWrapping
    let str = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: tint.text, .paragraphStyle: para])
    let hidden = shown.map { min(max($0, 0), str.length) }.map { NSRange(location: $0, length: str.length - $0) }
    let maxW = 200 * s
    let fit = str.boundingRect(with: CGSize(width: maxW, height: 400 * s), options: [.usesLineFragmentOrigin, .usesFontLeading])
    let sz = CGSize(width: ceil(fit.width), height: ceil(fit.height))
    let multi = sz.height > font.pointSize * 1.8
    let w = max(sz.width + 14 * s, 26 * s)
    let h = sz.height + (multi ? 8 : 2) * s
    var rect = CGRect(x: 2 * s, y: below ? -8 * s - h : 8 * s, width: w, height: h)
    // Keep the bubble inside Void's window; the tail still points at the hood.
    if !canvas.isNull {
        let overRight = anchor.x + rect.maxX + 4 - canvas.maxX
        if overRight > 0 { rect.origin.x -= min(overRight, rect.minX + w - 16 * s) }
        let overLeft = canvas.minX + 4 - (anchor.x + rect.minX)
        if overLeft > 0 { rect.origin.x += overLeft }
        // No room above the hood (top of the screen): slide down beside it.
        let overTop = anchor.y + rect.maxY + 3 - canvas.maxY
        if overTop > 0 && !below {
            rect.origin.y -= overTop
            rect.origin.x += min(overTop, 18 * s)
        }
    }

    ctx.saveGState()
    ctx.setAlpha(alpha)
    ctx.translateBy(x: anchor.x, y: anchor.y)
    ctx.scaleBy(x: pop, y: pop)

    let radius = min(h / 2, 12 * s)
    let body = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    let tailX = min(max(rect.minX + 10 * s, 6 * s), rect.maxX - 10 * s)
    let tail = CGMutablePath()
    tail.move(to: CGPoint(x: tailX - 4 * s, y: below ? rect.maxY - 3 * s : rect.minY + 3 * s))
    tail.addLine(to: CGPoint(x: -1 * s, y: 0))
    tail.addLine(to: CGPoint(x: tailX + 5 * s, y: below ? rect.maxY - 2 * s : rect.minY + 2 * s))
    tail.closeSubpath()

    // Stroke both at double width, then fill both: the fill hides the seam between bubble and tail.
    ctx.setStrokeColor(tint.stroke)
    ctx.setLineWidth(2.6 * s)
    ctx.setLineJoin(.round)
    ctx.addPath(tail); ctx.strokePath()
    ctx.addPath(body); ctx.strokePath()
    ctx.setFillColor(tint.fill)
    ctx.addPath(tail); ctx.fillPath()
    ctx.addPath(body); ctx.fillPath()

    if let hidden, hidden.length > 0 { str.addAttribute(.foregroundColor, value: NSColor.clear, range: hidden) }
    str.draw(with: CGRect(x: rect.midX - sz.width / 2 - 1, y: rect.minY + (h - sz.height) / 2, width: sz.width + 2, height: sz.height),
             options: [.usesLineFragmentOrigin, .usesFontLeading])
    ctx.restoreGState()
}
