import Cocoa
import QuartzCore

enum WeatherKind: String, CaseIterable {
    case snow, rain, embers, petals, starfall, fireflies

    var title: String {
        switch self {
        case .snow: return "Snow"
        case .rain: return "Rain"
        case .embers: return "Embers"
        case .petals: return "Petals"
        case .starfall: return "Shooting Stars"
        case .fireflies: return "Fireflies"
        }
    }

    var line: String {
        switch self {
        case .snow: return "it's snowing…"
        case .rain: return "rain…"
        case .embers: return "embers…"
        case .petals: return "petals…"
        case .starfall: return "make a wish."
        case .fireflies: return "fireflies…"
        }
    }

    static func forSkin(_ id: String) -> WeatherKind {
        switch id {
        case "frost": return .snow
        case "ink": return .rain
        case "ember": return .embers
        case "paper": return .petals
        case "abyss": return .starfall
        case "lantern": return .fireflies
        default: return .snow
        }
    }
}

/// Three times of year Void notices (Behaviour → Seasonal Touches). Only the date on your Mac: nothing about where
/// you are. December snow is just for fun, wherever you live.
enum Season: String, Equatable {
    case halloween, december, newYear

    /// The ordinary Gregorian calendar in your time zone, whatever calendar your Mac shows.
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    static func on(_ date: Date, calendar: Calendar = Season.calendar) -> Season? {
        let c = calendar.dateComponents([.month, .day], from: date)
        switch (c.month ?? 0, c.day ?? 0) {
        case (10, 24...31): return .halloween
        case (12, 31), (1, 1): return .newYear
        case (12, _): return .december
        default: return nil
        }
    }

    /// What Void says the first time it sees you that day.
    static func greeting(on date: Date, calendar: Calendar = Season.calendar) -> String? {
        guard let s = on(date, calendar: calendar) else { return nil }
        switch s {
        case .halloween: return "boo."
        case .december: return "snow's coming…"
        case .newYear: return calendar.component(.month, from: date) == 1 ? "happy new year ✦" : "last night of the year ✦"
        }
    }
}

/// Seasonal skies that aren't weather you can call (so they stay out of the weather buttons and ⌘K).
enum SeasonSky: String {
    case bats, fireworks
    var line: String { self == .bats ? "bats…" : "✦ ✦ ✦" }
}

/// Weather across the whole desktop for a minute. Core Animation emitters animate it in the
/// window server, so it costs Void almost nothing; clicks pass straight through.
final class WeatherOverlay {
    private var panels: [NSPanel] = []
    private var emitters: [CAEmitterLayer] = []
    private(set) var active: WeatherKind?
    private var generation = 0

    /// A seasonal sky, also running for a while across every screen.
    private(set) var sky: SeasonSky?
    var firstPanel: NSPanel? { panels.first }

    func start(_ kind: WeatherKind, duration: TimeInterval = 60) {
        open(duration: duration) { WeatherOverlay.emitter(kind, size: $0) }
        active = kind
    }

    func startSky(_ s: SeasonSky, duration: TimeInterval = 35) {
        open(duration: duration) { WeatherOverlay.skyEmitter(s, size: $0) }
        sky = s
    }

    private func open(duration: TimeInterval, _ make: (CGSize) -> CAEmitterLayer) {
        stop(immediately: true)
        generation += 1
        let gen = generation
        for screen in NSScreen.screens {
            let panel = NSPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.ignoresMouseEvents = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
            view.wantsLayer = true
            let emitter = make(screen.frame.size)
            view.layer?.addSublayer(emitter)
            panel.contentView = view
            panel.orderFrontRegardless()
            panels.append(panel)
            emitters.append(emitter)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            if self?.generation == gen { self?.stop() }
        }
    }

    /// Stops new particles; the ones already falling finish their trip, then the overlay closes.
    func stop(immediately: Bool = false) {
        guard !panels.isEmpty else { return }
        let old = panels
        for e in emitters { e.birthRate = 0 }
        panels = []
        emitters = []
        active = nil
        sky = nil
        let close = { for p in old { p.orderOut(nil) } }
        if immediately { close() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 14, execute: close) }
    }

    /// Bats crossing the top of the screen (Halloween), or fireworks bursting over it (New Year).
    static func skyEmitter(_ s: SeasonSky, size: CGSize) -> CAEmitterLayer {
        let e = CAEmitterLayer()
        e.frame = CGRect(origin: .zero, size: size)
        switch s {
        case .bats:
            e.emitterShape = .rectangle
            e.emitterPosition = CGPoint(x: -40, y: size.height * 0.74)
            e.emitterSize = CGSize(width: 1, height: size.height * 0.3)
            let c = CAEmitterCell()
            c.contents = bat
            c.birthRate = 0.7
            c.lifetime = 16
            c.velocity = 170
            c.velocityRange = 70
            c.emissionLongitude = 0               // to the right
            c.emissionRange = 0.22
            c.yAcceleration = 4
            c.scale = 0.95
            c.scaleRange = 0.35
            c.spinRange = 0.4
            c.alphaRange = 0.2
            e.emitterCells = [c]
        case .fireworks:
            e.emitterShape = .line
            e.emitterPosition = CGPoint(x: size.width / 2, y: -10)
            e.emitterSize = CGSize(width: size.width * 0.7, height: 1)
            e.renderMode = .unordered        // additive would draw nothing on a see-through window
            let spark = CAEmitterCell()
            spark.contents = dot
            spark.birthRate = 1400
            spark.lifetime = 2.0
            spark.velocity = 175
            spark.velocityRange = 45
            spark.emissionRange = .pi * 2
            spark.yAcceleration = -60
            spark.scale = 0.5
            spark.scaleSpeed = -0.12
            spark.alphaSpeed = -0.42
            spark.color = rgb(1, 0.55, 0.35)        // saturated, so bursts show on light wallpapers too
            spark.redRange = 0.2
            spark.greenRange = 0.55
            spark.blueRange = 0.8
            let burst = CAEmitterCell()            // a moment at the top of each rocket's climb
            burst.birthRate = 8
            burst.beginTime = 1.5
            burst.duration = 0.12
            burst.lifetime = 0.25
            burst.velocity = 0
            burst.emitterCells = [spark]
            let rocket = CAEmitterCell()
            rocket.contents = glow(rgb(1, 0.85, 0.5, 0.9), core: rgb(1, 1, 0.9))
            rocket.birthRate = 0.9
            rocket.lifetime = 1.65
            rocket.velocity = min(size.height * 0.62, 560)
            rocket.velocityRange = 70
            rocket.emissionLongitude = .pi         // up: on a line emitter the angle is measured from the line's normal
            rocket.emissionRange = 0.22
            rocket.yAcceleration = -90
            rocket.scale = 0.3
            rocket.emitterCells = [burst]
            e.emitterCells = [rocket]
        }
        return e
    }

    // MARK: Particle art

    /// A bright spark: a solid centre with a soft edge.
    private static let dot = image(CGSize(width: 12, height: 12)) { ctx in
        let g = makeGradient([(0, rgb(1, 1, 1, 1)), (0.45, rgb(1, 1, 1, 0.95)), (1, rgb(1, 1, 1, 0))])
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: 6, y: 6), startRadius: 0, endCenter: CGPoint(x: 6, y: 6), endRadius: 6, options: [])
    }

    private static let bat = image(CGSize(width: 44, height: 20)) { ctx in
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 22, y: 12))
        p.addQuadCurve(to: CGPoint(x: 2, y: 15), control: CGPoint(x: 12, y: 19))
        p.addQuadCurve(to: CGPoint(x: 8, y: 9), control: CGPoint(x: 6, y: 11))
        p.addQuadCurve(to: CGPoint(x: 14, y: 8), control: CGPoint(x: 11, y: 10))
        p.addQuadCurve(to: CGPoint(x: 20, y: 5), control: CGPoint(x: 17, y: 8))
        p.addLine(to: CGPoint(x: 22, y: 7))
        p.addLine(to: CGPoint(x: 24, y: 5))
        p.addQuadCurve(to: CGPoint(x: 30, y: 8), control: CGPoint(x: 27, y: 8))
        p.addQuadCurve(to: CGPoint(x: 36, y: 9), control: CGPoint(x: 33, y: 10))
        p.addQuadCurve(to: CGPoint(x: 42, y: 15), control: CGPoint(x: 38, y: 11))
        p.addQuadCurve(to: CGPoint(x: 22, y: 12), control: CGPoint(x: 32, y: 19))
        p.closeSubpath()
        p.addEllipse(in: CGRect(x: 19, y: 5, width: 6, height: 9))
        p.move(to: CGPoint(x: 20, y: 13)); p.addLine(to: CGPoint(x: 21, y: 16)); p.addLine(to: CGPoint(x: 22, y: 13))
        p.move(to: CGPoint(x: 22, y: 13)); p.addLine(to: CGPoint(x: 23, y: 16)); p.addLine(to: CGPoint(x: 24, y: 13))
        ctx.addPath(p)
        ctx.setFillColor(rgb(0.09, 0.06, 0.12, 0.95))
        ctx.fillPath()
        // A faint pale rim, so bats still show against a dark wallpaper.
        ctx.addPath(p)
        ctx.setStrokeColor(rgb(0.78, 0.72, 0.9, 0.55))
        ctx.setLineWidth(0.9)
        ctx.strokePath()
    }

    private static func image(_ size: CGSize, _ draw: (CGContext) -> Void) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(ctx)
        return ctx.makeImage()
    }

    private static let flake = image(CGSize(width: 24, height: 24)) { ctx in
        ctx.translateBy(x: 12, y: 12)
        ctx.setLineCap(.round)
        for (w, c) in [(3.2, rgb(0.45, 0.62, 0.85, 0.5)), (1.6, rgb(1, 1, 1, 1))] {
            ctx.setStrokeColor(c)
            ctx.setLineWidth(w)
            for k in 0..<3 {
                let a = Double(k) * .pi / 3
                ctx.move(to: CGPoint(x: -cos(a) * 9, y: -sin(a) * 9))
                ctx.addLine(to: CGPoint(x: cos(a) * 9, y: sin(a) * 9))
            }
            ctx.strokePath()
        }
    }

    private static let drop = image(CGSize(width: 4, height: 40)) { ctx in
        let g = makeGradient([(0, rgb(0.75, 0.85, 1.0, 0)), (1, rgb(0.8, 0.88, 1.0, 0.85))])
        ctx.addPath(CGPath(roundedRect: CGRect(x: 1, y: 0, width: 2, height: 40), cornerWidth: 1, cornerHeight: 1, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(g, start: CGPoint(x: 2, y: 40), end: CGPoint(x: 2, y: 0), options: [])
    }

    private static func glow(_ color: CGColor, core: CGColor) -> CGImage? {
        image(CGSize(width: 24, height: 24)) { ctx in
            let g = makeGradient([(0, core), (0.3, color), (1, withAlpha(color, 0))])
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 12, y: 12), startRadius: 0, endCenter: CGPoint(x: 12, y: 12),
                                   endRadius: 12, options: [])
        }
    }

    private static let petal = image(CGSize(width: 18, height: 12)) { ctx in
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 1, y: 6))
        path.addQuadCurve(to: CGPoint(x: 17, y: 6), control: CGPoint(x: 9, y: 13))
        path.addQuadCurve(to: CGPoint(x: 1, y: 6), control: CGPoint(x: 9, y: -1))
        ctx.addPath(path)
        ctx.setFillColor(rgb(1.0, 0.78, 0.86, 0.95))
        ctx.fillPath()
        ctx.addPath(path)
        ctx.setStrokeColor(rgb(0.85, 0.5, 0.62, 0.8))
        ctx.setLineWidth(0.8)
        ctx.strokePath()
    }

    /// The direction shooting stars fly in (radians); the streak is drawn pointing the same way.
    private static let starSlope = -Double.pi / 2 - 0.65

    private static let streak = image(CGSize(width: 92, height: 92)) { ctx in
        ctx.translateBy(x: 46, y: 46)
        ctx.rotate(by: CGFloat(starSlope))
        ctx.translateBy(x: -45, y: -3)
        let g = makeGradient([(0, rgb(1, 1, 1, 0)), (0.85, rgb(0.85, 0.85, 1, 0.7)), (1, rgb(1, 1, 1, 1))])
        ctx.addPath(CGPath(roundedRect: CGRect(x: 0, y: 2, width: 90, height: 2), cornerWidth: 1, cornerHeight: 1, transform: nil))
        ctx.clip()
        ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: 90, y: 0), options: [])
    }

    static func emitter(_ kind: WeatherKind, size: CGSize) -> CAEmitterLayer {
        let e = CAEmitterLayer()
        e.frame = CGRect(origin: .zero, size: size)
        e.emitterShape = .line
        e.emitterPosition = CGPoint(x: size.width / 2, y: size.height + 20)
        e.emitterSize = CGSize(width: size.width * 1.2, height: 1)
        e.renderMode = .unordered
        let c = CAEmitterCell()
        c.emissionLongitude = -.pi / 2       // down (layer y grows upward here)
        switch kind {
        case .snow:
            c.contents = flake
            c.birthRate = Float(size.width / 55)
            c.lifetime = 16
            c.velocity = 45
            c.velocityRange = 22
            c.yAcceleration = -4
            c.xAcceleration = 5
            c.emissionRange = 0.35
            c.spin = 0.3
            c.spinRange = 0.9
            c.scale = 0.42
            c.scaleRange = 0.25
            c.alphaRange = 0.3
        case .rain:
            c.contents = drop
            c.birthRate = Float(size.width / 30)
            c.lifetime = 2.6
            c.velocity = 720
            c.velocityRange = 120
            c.emissionLongitude = -.pi / 2 - 0.12
            c.scale = 0.55
            c.scaleRange = 0.25
            c.alphaRange = 0.4
            c.color = rgb(1, 1, 1, 0.55)
        case .embers:
            e.emitterPosition = CGPoint(x: size.width / 2, y: -10)
            c.contents = glow(rgb(1.0, 0.55, 0.1, 0.9), core: rgb(1, 0.95, 0.7))
            c.birthRate = Float(size.width / 70)
            c.lifetime = 14
            c.velocity = 55
            c.velocityRange = 30
            c.emissionLongitude = .pi / 2
            c.emissionRange = 0.45
            c.yAcceleration = 6
            c.xAcceleration = 3
            c.scale = 0.32
            c.scaleRange = 0.2
            c.alphaSpeed = -0.06
        case .petals:
            c.contents = petal
            c.birthRate = Float(size.width / 90)
            c.lifetime = 20
            c.velocity = 38
            c.velocityRange = 16
            c.xAcceleration = 9
            c.emissionRange = 0.5
            c.spin = 0.8
            c.spinRange = 1.8
            c.scale = 0.75
            c.scaleRange = 0.35
        case .starfall:
            c.contents = streak
            c.birthRate = 0.7
            c.lifetime = 2.2
            c.velocity = 650
            c.velocityRange = 150
            c.emissionLongitude = CGFloat(starSlope)
            c.emissionRange = 0.03
            c.scale = 0.9
            c.scaleRange = 0.4
            c.alphaSpeed = -0.35
            let dust = CAEmitterCell()
            dust.contents = glow(rgb(0.8, 0.75, 1.0, 0.8), core: rgb(1, 1, 1))
            dust.birthRate = Float(size.width / 160)
            dust.lifetime = 14
            dust.velocity = 18
            dust.velocityRange = 10
            dust.emissionLongitude = -.pi / 2
            dust.scale = 0.18
            dust.scaleRange = 0.1
            dust.alphaRange = 0.5
            e.emitterCells = [c, dust]
            return e
        case .fireflies:
            e.emitterShape = .rectangle
            e.emitterPosition = CGPoint(x: size.width / 2, y: size.height * 0.25)
            e.emitterSize = CGSize(width: size.width, height: size.height * 0.45)
            c.contents = glow(rgb(0.75, 1.0, 0.3, 0.9), core: rgb(1, 1, 0.8))
            c.birthRate = Float(size.width / 220)
            c.lifetime = 9
            c.velocity = 12
            c.velocityRange = 10
            c.emissionRange = .pi * 2
            c.scale = 0.35
            c.scaleRange = 0.15
            c.alphaSpeed = -0.1
        }
        e.emitterCells = [c]
        return e
    }
}
