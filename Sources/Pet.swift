import Cocoa

struct Particle {
    enum Kind { case smoke, dust, z, spark, swirl, icon, flake, pixel, firefly, steam, glyph, floater }
    var kind: Kind
    var p: CGPoint                // screen coordinates (centre of a swirl / target of an icon)
    var v: CGVector = .zero
    var r: Double
    var grow: Double = 0
    var age: Double = 0
    var life: Double
    var alpha: Double
    var ang: Double = 0           // swirl / icon orbit
    var rad: Double = 0
    var rad0: Double = 0
    var angVel: Double = 0
    var radVel: Double = 0
    var lift: Double = 0
    var image: NSImage? = nil
    var text: String? = nil       // glyph / floater: what to draw
    var color: CGColor? = nil
    var amount = 0                // floater: the XP it shows
}

/// What a drop onto Void will do.
enum DropMode {
    case keep, devour, digest, note, send
    var question: String {
        switch self {
        case .keep: return "keep it?"
        case .devour: return "devour?"
        case .digest: return "digest?"
        case .note: return "note?"
        case .send: return "send?"
        }
    }
}

struct Emote {
    var text: String
    var age = 0.0
    var life = 2.2
    /// Words a second as the text appears (a reply); 0 shows it all at once.
    var reveal = 0.0

    /// How much of the text shows now (whole words), or nil when it all does.
    var shown: Int? {
        guard reveal > 0 else { return nil }
        return Emote.prefix(of: text, words: Int(age * reveal) + 1)
    }

    /// How long the first `words` words of `text` are, in UTF-16 units (what NSAttributedString counts); nil when
    /// `text` has no more words than that.
    static func prefix(of text: String, words: Int) -> Int? {
        var seen = 0, inWord = false, offset = 0
        for c in text {
            if c == " " {
                if inWord { seen += 1; if seen == words { return offset } }
                inWord = false
            } else { inWord = true }
            offset += c.utf16.count
        }
        return nil
    }
}

/// Void's brain: a state machine, the springs that make the cloak move, and its reactions to you.
final class Pet {
    enum Mode { case appear, idle, walk, float, sit, sleep, dragged, falling, vanish, prejump, peek, focus, dance, climb, hang }
    enum ClimbPhase { case down, pause, up }
    enum Destination { case floor(CGPoint), behindWindow(CGWindowID, CGFloat, CGFloat), perch(CGWindowID), away }
    /// How Void keeps watch over a window: tucked behind it, over the menu bar (no room above), or up from the bottom of the screen.
    enum PerchKind { case behind, menuBar, bottom }
    struct Bounds { var minX: CGFloat; var maxX: CGFloat; var floor: CGFloat }

    private(set) var renderer: VoidRenderer
    var style: Style { renderer.style }
    var pose = Pose()
    private(set) var mode: Mode = .appear
    private var modeTime = 0.0
    private var modeDuration = 0.75

    /// Ground point under Void's feet, in screen coordinates.
    private(set) var pos = CGPoint.zero
    /// Height above the ground in local points (floating).
    private(set) var hover = 0.0
    var scale: CGFloat = 1
    var followCursor = false
    var climbWindows = true
    weak var world: World?
    /// Used by the offscreen previews instead of a real screen.
    var boundsOverride: Bounds?

    // Clones
    let isClone: Bool
    weak var master: Pet?
    private var lifetime = 12.0
    private var returning = false
    private(set) var finished = false
    var cloneRequest = 0

    // Travelling (Wi-Fi sharing)
    /// Gone through a portal, carrying files to another computer, until `comeHome`.
    private(set) var isAway = false
    /// Told once Void has finished slipping into the portal.
    var onAway: (() -> Void)?
    /// A Void from another computer, here with a delivery.
    private(set) var isVisitor = false
    private var visitHome: CGFloat = 0

    // Standing on a window
    private(set) var surface: CGWindowID = 0
    private var surfaceFrame = CGRect.zero
    private var coveredTime = 0.0

    // Clinging to the side of a window, or hanging from its top edge
    private var wallWindow: CGWindowID = 0
    private var wallFrame = CGRect.zero
    private var wallSide: CGFloat = 1          // +1: the wall is to Void's right (it clings to a window's left side)
    private var climbPhase = ClimbPhase.up
    private var climbTargetY: CGFloat = 0
    private var climbPause = 0.0

    // Peeking
    private var peekEdge: CGFloat = 0
    private var peekWindow: CGWindowID = 0
    private var peekTop: CGFloat = 0
    private var peekDepth = 175.0
    private var peekRetreat = false
    private(set) var behindWindow: CGWindowID?

    // Keeping watch over a chosen app's window
    /// The window Void should be peeking over right now (0: none).
    var perchWanted: CGWindowID = 0
    private(set) var perching = false
    private var perchKind = PerchKind.behind
    private var perchPause = 0.0               // you called it away: leave it be for a while
    private var perchShiftAt = 0.0
    private var duckUntil = 0.0
    private var popUntil = 0.0                 // poked: springs up for a moment
    private var perchLookY = 0.0
    private var perchLookMoving = false
    private var perchNear = false              // the cursor is close: be quick to notice it
    private var sleepOnArrival = false
    /// Over the menu bar there's no window in front to hide Void's body, so it's cut off at this height (screen y).
    var clipY: CGFloat? { mode == .peek && perching && perchKind == .menuBar ? peekTop : nil }
    /// Behind a window its body is cut off just under the window's edge too, so it can never show in front
    /// of the window, even for the moment it takes to fix the order after a click or an app switch.
    private var bodyEdge: CGFloat? {
        if let c = clipY { return c }
        return mode == .peek && peekWindow != 0 && behindWindow != nil ? peekTop - 22 * scale : nil
    }
    /// While peeking over a window only what's above its top edge can be touched.
    var touchableAbove: CGFloat? { mode == .peek && peekWindow != 0 ? peekTop : nil }
    private var refused: Set<CGWindowID> = []  // windows macOS wouldn't let Void go behind
    private var drowsy = false                 // you've been away while it keeps watch
    private var perchMovedAt = -10.0

    // Reactions
    var focusProgress: Double?
    /// Mac health moods.
    var overheated = false
    var offline = false
    private var steamClock = 0.0
    private var stickUntil = 0.0
    private var watchUntil = 0.0
    private var weary = 0.0
    private var glowLevel = 0.0
    private var fileHover = false
    private var fileMode = DropMode.keep
    private var autoSlept = false
    private var lastReaction = -100.0
    private var lowWarned = false
    private var fastPace = false
    private var pendingSay: String?
    /// Saying something, or about to (the greeting waits until Void has appeared).
    var isTalking: Bool { emote != nil || pendingSay != nil }
    private var gulpAt: Double?
    private var gulpSound: SFX = .pop
    private var gulpMessage = ""

    // Motion
    private var vel = CGVector.zero
    private var ballistic = false
    private var hoverTarget = 0.0
    private var floatHeight = 40.0
    private var targetX: CGFloat = 0
    private var walkOffEdge = false
    private var afterWalk: (() -> Void)?
    private var jumpTarget: CGPoint?
    private var destination: Destination?
    private var swayVel = 0.0
    private var squashVel = 0.0
    private var lastX: CGFloat = 0
    private var lastVX = 0.0
    private var dragVel = CGVector.zero
    private var grabOffset = CGPoint.zero

    private(set) var particles: [Particle] = []
    private(set) var emote: Emote?
    private var smokeClock = 0.0
    /// A reward trail in place of the skin's own motes (nil: the skin's own).
    var trail: Trail?
    var bubbleTint = BubbleTint.paper
    /// Showing a stage it has earned (3 or 4): sparkles drift around the hood.
    var trueForm = false
    private var sparkleClock = 0.0
    private var zClock = 0.0
    private var lookClock = 0.0
    private var lookWander = 0.0
    private var boredom = 0.0
    private var hoverClock = 0.0

    init(style: Style = .ink, stage: Int = 2, isClone: Bool = false) {
        renderer = VoidRenderer(style: style, stage: stage)
        self.isClone = isClone
        pose.sink = 1
    }

    func setLook(_ s: Style, stage: Int) { renderer = VoidRenderer(style: s, stage: stage) }
    var stage: Int { renderer.stage }

    var isSleeping: Bool { mode == .sleep }
    var isFocusing: Bool { mode == .focus }
    var isBeingDragged: Bool { mode == .dragged }
    /// Where Void's feet are on screen (lifted by floating).
    var feetOnScreen: CGPoint { CGPoint(x: pos.x, y: pos.y + CGFloat(hover) * scale) }
    var isClimbing: Bool { mode == .climb || mode == .hang }
    /// Tells the app about things that earn XP.
    var onEvent: ((Progress.Event) -> Void)?
    var isFileHovering: Bool { fileHover }
    var isVisibleEnough: Bool { pose.alpha > 0.5 && pose.sink < 0.6 }

    /// Ticks to skip between frames: calm poses don't need 60 fps.
    var frameSkip: Int {
        if particles.contains(where: { $0.kind == .icon || $0.kind == .swirl }) { return 0 }
        guard abs(pose.squash) < 0.01 else { return 0 }
        switch mode {
        case .dragged, .falling, .vanish, .appear, .prejump, .dance: return 0   // 60 fps
        case .peek:
            guard perching else { return peekRetreat ? 0 : 1 }
            if pose.t < duckUntil + 0.8 || perchWanted != peekWindow || pose.t - perchMovedAt < 0.6 || modeTime < 2 { return 0 }
            if perchNear || pose.t < popUntil + 0.6 { return 0 }
            if perchLookMoving { return 1 }
            return drowsy ? 5 : 2                                               // just a hood and a slow breath
        case .sleep: return 4                                                   // 12 fps
        case .idle, .sit, .focus: return 2                                      // 20 fps
        default: return 1                                                       // 30 fps
        }
    }

    // MARK: Placement

    func place(at p: CGPoint) {
        pos = p
        lastX = p.x
        lastVX = 0
    }

    /// Rise out of a portal (used at launch and after waking the Mac).
    func start(saying text: String? = nil) {
        pendingSay = text
        pose.sink = 1
        enter(.appear)
    }

    static func screen(containing p: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(p) }
    }

    private func activeScreen() -> NSScreen {
        if let s = Pet.screen(containing: CGPoint(x: pos.x, y: pos.y + 4)) { return s }
        if let s = NSScreen.screens.first(where: { $0.frame.minX <= pos.x && pos.x < $0.frame.maxX }) { return s }
        return NSScreen.main ?? NSScreen.screens[0]
    }

    func floorBounds() -> Bounds {
        if let o = boundsOverride { return o }
        let vf = activeScreen().visibleFrame
        let m = 48 * scale
        return Bounds(minX: vf.minX + m, maxX: vf.maxX - m, floor: Pet.floorY(activeScreen(), scale: scale))
    }

    /// Room kept below the feet when the desktop ends at the display's last row (Dock hidden or on a side).
    static let floorLift: CGFloat = 20

    /// Where Void stands on a screen: on the Dock, or just above the display's bottom edge so its feet,
    /// shadow and portals aren't cut off.
    static func floorY(_ scr: NSScreen, scale: CGFloat) -> CGFloat {
        max(scr.visibleFrame.minY, scr.frame.minY + (floorLift * scale).rounded())
    }

    func bounds() -> Bounds {
        guard surface != 0 else { return floorBounds() }
        let fb = floorBounds()
        let m = 18 * scale
        return Bounds(minX: max(surfaceFrame.minX + m, fb.minX), maxX: min(surfaceFrame.maxX - m, fb.maxX),
                      floor: surfaceFrame.maxY)
    }

    private func clampX(_ x: CGFloat, _ b: Bounds) -> CGFloat { min(max(x, b.minX), b.maxX) }

    private func toScreen(_ local: CGPoint) -> CGPoint {
        let x = Double(local.x), y = Double(local.y) + hover
        let r = pose.rotation
        return CGPoint(x: Double(pos.x) + (x * cos(r) - y * sin(r)) * Double(scale),
                       y: Double(pos.y) + (x * sin(r) + y * cos(r)) * Double(scale))
    }

    /// A local point (relative to the feet, unscaled) turned with Void and placed in a view.
    private func inView(_ local: CGPoint, feet: CGPoint) -> CGPoint {
        let x = Double(local.x), y = Double(local.y), r = pose.rotation
        return CGPoint(x: Double(feet.x) + (x * cos(r) - y * sin(r)) * Double(scale),
                       y: Double(feet.y) + (x * sin(r) + y * cos(r)) * Double(scale))
    }

    private func randomFloorSpot(anyScreen: Bool = false) -> CGPoint {
        if let o = boundsOverride { return CGPoint(x: CGFloat.random(in: o.minX...o.maxX), y: o.floor) }
        let scr = (anyScreen ? NSScreen.screens.randomElement() : nil) ?? activeScreen()
        let vf = scr.visibleFrame
        let m = 60 * scale
        return CGPoint(x: CGFloat.random(in: (vf.minX + m)...max(vf.minX + m + 1, vf.maxX - m)),
                       y: Pet.floorY(scr, scale: scale))
    }

    // MARK: Modes

    private func enter(_ m: Mode, duration: Double? = nil) {
        if mode == .peek && m != .peek {
            behindWindow = nil
            perching = false
            if peekWindow != 0 && m != .appear {
                // Leaving a window peek any other way: come back down to the floor out of sight.
                peekWindow = 0
                place(at: CGPoint(x: pos.x, y: floorBounds().floor))
            }
        }
        if m != .walk { fastPace = false }
        mode = m
        modeTime = 0
        switch m {
        case .idle:
            modeDuration = duration ?? Double.random(in: 2...5)
        case .float:
            modeDuration = duration ?? Double.random(in: 4...7)
            floatHeight = Double.random(in: 26...50)
            pose.facing = Bool.random() ? 1 : -1
        case .sit:
            modeDuration = duration ?? Double.random(in: 6...12)
        case .sleep:
            modeDuration = duration ?? Double.random(in: 25...50)
            zClock = 1.0
        case .vanish:
            modeDuration = 0.8
            world?.sound.play(.whoosh)
        case .appear:
            modeDuration = 0.75
            world?.sound.play(.whooshSoft, volume: 0.55)
        case .prejump:
            modeDuration = 0.28
        case .peek:
            modeDuration = duration ?? Double.random(in: 8...15)
            peekRetreat = false
        case .dance:
            modeDuration = duration ?? 10
        case .hang:
            modeDuration = duration ?? Double.random(in: 6...12)
        default:
            modeDuration = duration ?? 1
        }
    }

    private func pickNext(mouse: CGPoint, b: Bounds) {
        if isVisitor {
            // A visitor stays close to where it arrived, shuffling about while it waits.
            if Double.random(in: 0...1) < 0.35 { walk(to: visitHome + CGFloat.random(in: -50...50) * scale, b) }
            else { enter(.idle, duration: Double.random(in: 1.5...3)) }
            return
        }
        if isClone { cloneNext(b); return }
        if listening { enter(.idle, duration: 2); return }
        let sticking = pose.t < stickUntil
        if followCursor || sticking {
            let gap = (sticking ? 140 : 70) * scale
            if abs(mouse.x - pos.x) > gap {
                let side: CGFloat = mouse.x > pos.x ? -1 : 1
                walk(to: mouse.x + side * (sticking ? 100 * scale : 0), b)
                return
            }
        }
        let r = Double.random(in: 0..<1)
        if boredom > 150 && r < 0.3 && surface == 0 { enter(.sleep); return }
        if surface != 0 {
            switch r {
            case ..<0.24: walkSomewhere(b, offEdgeChance: 0.2)
            case ..<0.32: walkSomewhere(b, offEdgeChance: 1)
            case ..<0.44: startClimbDown(b)
            case ..<0.54: startHang(b)
            case ..<0.66: enter(.sit)
            case ..<0.78: enter(.idle)
            case ..<0.86: enter(.float)
            case ..<0.96: vanish(to: .floor(randomFloorSpot()))
            default: enter(.sleep)
            }
            return
        }
        switch r {
        case ..<0.32: walkSomewhere(b)
        case ..<0.44:
            enter(.idle)
            if Double.random(in: 0...1) < 0.2 { remark("…") }
        case ..<0.53: enter(.float)
        case ..<0.62: enter(.sit)
        case ..<0.70: if !jumpToWindow() { walkSomewhere(b) }
        case ..<0.76: if !startClimbFromFloor() { walkSomewhere(b) }
        case ..<0.84: startPeek(b)
        case ..<0.90: vanish(to: .floor(randomFloorSpot(anyScreen: true)))
        case ..<0.94: requestClones()
        default: enter(.idle, duration: Double.random(in: 5...9))
        }
    }

    private func walk(to x: CGFloat, _ b: Bounds, offEdge: Bool = false, then: (() -> Void)? = nil) {
        walkOffEdge = offEdge
        targetX = offEdge ? x : clampX(x, b)
        afterWalk = then
        if abs(targetX - pos.x) < 6 {
            afterWalk = nil
            if let then { then() } else { enter(.idle) }
            return
        }
        enter(.walk)
    }

    private func walkSomewhere(_ b: Bounds, offEdgeChance: Double = 0) {
        // Walking off an edge only makes sense on a window; on the floor the screen edge stops you.
        if surface != 0 && Double.random(in: 0...1) < offEdgeChance {
            let left = pos.x - b.minX < b.maxX - pos.x
            walk(to: left ? b.minX - 40 * scale : b.maxX + 40 * scale, b, offEdge: true)
            return
        }
        let dist = CGFloat.random(in: 80...420) * scale
        var dir: CGFloat = Bool.random() ? 1 : -1
        let probe = pos.x + dir * dist
        if probe > b.maxX || probe < b.minX { dir = -dir }
        walk(to: pos.x + dir * dist, b)
    }

    /// Script hook for the animated preview.
    func scriptWalk(to x: CGFloat) { walk(to: x, bounds()) }

    /// Debug hooks (VOID_DEBUG=jump,peek,clones) used to test behaviours on demand.
    func debugAction(_ name: String) {
        switch name {
        case "jump": _ = jumpToWindow()
        case "peek":
            if let w = findPeekWindow() { vanish(to: .behindWindow(w.0, w.1, w.2)) } else { NSLog("Void debug: no peek window") }
        case "edge": startPeek(floorBounds())
        case "clones": requestClones()
        case "walkoff": walkSomewhere(bounds(), offEdgeChance: 1)
        case "climbdown": startClimbDown(bounds())
        case "climbup": if !startClimbFromFloor() { NSLog("Void debug: no window to climb from the floor") }
        case "hang": startHang(bounds())
        case "swallow", "devour":
            // Animation only — no files are touched.
            let icon = NSWorkspace.shared.icon(forFile: "/System/Applications/TextEdit.app")
            swallow([icon, icon], from: CGPoint(x: pos.x + 160 * scale, y: pos.y + 140 * scale),
                    sound: name == "devour" ? .gulp : .pop, message: name == "devour" ? "*gulp*" : "kept · ⌘V")
        case "music": lastReaction = -100; react(to: .music)
        case "plug": pluggedIn()
        default: break
        }
    }

    var debugState: String {
        "mode=\(mode) pos=(\(Int(pos.x)),\(Int(pos.y))) surface=\(surface) behind=\(behindWindow.map(String.init) ?? "-") sink=\(String(format: "%.2f", pose.sink)) say=\(emote?.text ?? "-") icons=\(particles.filter { $0.kind == .icon }.count) glow=\(String(format: "%.2f", glowLevel)) focus=\(focusProgress.map { String(format: "%.2f", $0) } ?? "-")"
    }

    // MARK: Windows

    private func jumpToWindow() -> Bool {
        guard climbWindows, !isClone, let world else { return false }
        let s = scale
        let scr = activeScreen().frame
        let options = world.windows.platforms(scale: s).filter { p in
            let dy = p.y - pos.y
            let nx = min(max(pos.x, p.minX), p.maxX)
            return dy > 50 * s && dy < 620 * s && abs(nx - pos.x) < 520 * s && scr.contains(CGPoint(x: nx, y: p.y))
                && !world.windows.covered(CGPoint(x: nx, y: p.y + 4), inFrontOf: p.id)
        }
        guard let p = options.randomElement() else { return false }
        let nearest = min(max(pos.x, p.minX), p.maxX)
        var tx = min(max(pos.x + CGFloat.random(in: -80...80) * s, p.minX + 10 * s), p.maxX - 10 * s)
        if world.windows.covered(CGPoint(x: tx, y: p.y + 4), inFrontOf: p.id) { tx = nearest }
        jumpTarget = CGPoint(x: tx, y: p.y)
        pose.facing = tx >= pos.x ? 1 : -1
        enter(.prejump)
        return true
    }

    private func launchJump() {
        guard let t = jumpTarget else { enter(.idle); return }
        let s = Double(scale)
        let g = 1900 * s
        let dx = Double(t.x - pos.x), dy = Double(t.y - pos.y)
        var T = 0.45 + abs(dx) / 1500
        T = max(T, sqrt(2 * max(dy, 0) / g) * 1.18)
        vel = CGVector(dx: dx / T, dy: dy / T + 0.5 * g * T)
        ballistic = true
        surface = 0
        pos.y += 1
        jumpTarget = nil
        world?.sound.play(.flutter, volume: 0.5)
        enter(.falling)
    }

    private func landingPlatform(prevY: CGFloat) -> Platform? {
        guard climbWindows, !isClone, let world else { return nil }
        var best: Platform?
        for p in world.windows.platforms(scale: scale)
        where prevY >= p.y - 1 && pos.y <= p.y && pos.x >= p.minX && pos.x <= p.maxX {
            if world.windows.covered(CGPoint(x: pos.x, y: p.y + 4), inFrontOf: p.id) { continue }
            if best == nil || p.y > best!.y { best = p }
        }
        return best
    }

    private func land(y: CGFloat, on id: CGWindowID, frame: CGRect) {
        let impact = -Double(vel.dy) / Double(scale)
        pos.y = y
        surface = id
        surfaceFrame = frame
        coveredTime = 0
        vel = .zero
        ballistic = false
        pose.squash = min(0.3, impact / 2800)
        squashVel = 0
        if impact > 450 { spawnDust(Int(min(10, impact / 120))) }
        enter(.idle, duration: Double.random(in: 1...2.5))
    }

    private func fallOff() {
        let wasResting = mode == .sleep || mode == .sit
        surface = 0
        walkOffEdge = false
        afterWalk = nil
        vel = mode == .walk ? CGVector(dx: CGFloat(pose.facing) * 60 * scale, dy: 40 * scale) : .zero
        if wasResting { remark("!") }
        enter(.falling)
    }

    /// Keeps Void on whatever it's standing on — and carries it along when you move that window.
    private func groundCheck(_ dt: Double) {
        switch mode {
        case .dragged, .falling, .peek, .climb, .hang: return
        default: break
        }
        let s = scale
        if surface != 0 {
            guard let world, let f = world.windows.frameOf(surface) else { fallOff(); return }
            let dx = f.minX - surfaceFrame.minX, dy = f.maxY - surfaceFrame.maxY
            if dx != 0 || dy != 0 {
                pos.x += dx
                surfaceFrame = f
            }
            pos.y = f.maxY
            if mode == .vanish || mode == .appear { return }
            let minX = f.minX + 18 * s, maxX = f.maxX - 18 * s
            if pos.x < minX - 4 * s || pos.x > maxX + 4 * s { fallOff(); return }
            if world.windows.covered(CGPoint(x: pos.x, y: f.maxY + 4), inFrontOf: surface) {
                coveredTime += dt
                if coveredTime > 0.6 { fallOff(); return }
            } else {
                coveredTime = 0
            }
            if !walkOffEdge { pos.x = min(max(pos.x, minX), maxX) }
            return
        }
        let fb = floorBounds()
        if pos.y > fb.floor + 1 {
            // A portal can open on a wall or in mid-air: leave Void there until it's gone.
            if mode == .vanish || mode == .appear { return }
            vel = .zero
            enter(.falling)
        } else {
            pos.y = fb.floor
            pos.x = clampX(pos.x, fb)
        }
    }

    // MARK: Walls and hanging

    /// From a window's top: walk to an edge, roll over it and climb down the side.
    private func startClimbDown(_ b: Bounds) {
        guard surface != 0, climbWindows else { walkSomewhere(b); return }
        let id = surface
        let left = pos.x - b.minX < b.maxX - pos.x
        walk(to: left ? b.minX : b.maxX, b) { [weak self] in
            guard let self, let f = self.world?.windows.frameOf(id) else { self?.enter(.idle); return }
            self.beginWall(id, frame: f, side: left ? 1 : -1, fromTop: true)
        }
    }

    /// From the floor: walk up to a window whose bottom is close to the floor, hop onto its side and climb up.
    private func startClimbFromFloor() -> Bool {
        guard climbWindows, !isClone, surface == 0, let world else { return false }
        let s = scale
        let floor = floorBounds()
        let scr = activeScreen().frame
        let options = world.windows.platforms(scale: s).filter { p in
            p.frame.minY - floor.floor < 160 * s && p.frame.height > 160 * s && scr.contains(CGPoint(x: p.frame.midX, y: p.frame.midY))
        }
        for p in options.shuffled() {
            for side in [CGFloat(1), CGFloat(-1)].shuffled() {
                let wallX = side > 0 ? p.frame.minX : p.frame.maxX
                let standX = wallX - side * 14 * s
                guard standX > floor.minX, standX < floor.maxX, abs(standX - pos.x) < 600 * s,
                      !world.windows.covered(CGPoint(x: wallX - side * 4, y: p.frame.midY), inFrontOf: p.id) else { continue }
                walk(to: standX, floor) { [weak self] in
                    guard let self, let f = self.world?.windows.frameOf(p.id) else { self?.enter(.idle); return }
                    self.beginWall(p.id, frame: f, side: side, fromTop: false)
                }
                return true
            }
        }
        return false
    }

    private func beginWall(_ id: CGWindowID, frame f: CGRect, side: CGFloat, fromTop: Bool) {
        let s = scale
        wallWindow = id
        wallFrame = f
        wallSide = side
        surface = 0
        hover = 0
        let lowest = max(f.minY + 30 * s, floorBounds().floor + 50 * s)
        if fromTop {
            place(at: CGPoint(x: side > 0 ? f.minX : f.maxX, y: f.maxY - 4 * s))
            climbTargetY = max(lowest, f.maxY - CGFloat.random(in: 0.3...0.65) * f.height)
            climbPhase = .down
        } else {
            place(at: CGPoint(x: side > 0 ? f.minX : f.maxX, y: lowest))
            climbPhase = .up
            world?.sound.play(.flutter, volume: 0.4)
        }
        enter(.climb, duration: .infinity)
    }

    /// From a window's top: hook its feet over the edge and hang upside down for a while.
    private func startHang(_ b: Bounds) {
        guard surface != 0, climbWindows else { walkSomewhere(b); return }
        let id = surface
        let x = CGFloat.random(in: b.minX...max(b.minX + 1, b.maxX))
        walk(to: x, b) { [weak self] in
            guard let self, let f = self.world?.windows.frameOf(id) else { self?.enter(.idle); return }
            self.wallWindow = id
            self.wallFrame = f
            self.surface = 0
            self.enter(.hang)
        }
    }

    /// Back on top of the window, standing.
    private func mantle(_ f: CGRect) {
        let s = scale
        place(at: CGPoint(x: wallSide > 0 ? f.minX + 22 * s : f.maxX - 22 * s, y: f.maxY))
        surface = wallWindow
        surfaceFrame = f
        coveredTime = 0
        enter(.idle, duration: 1.2)
    }

    private func fallFromWall() {
        surface = 0
        vel = CGVector(dx: -wallSide * 60 * scale, dy: 20 * scale)
        ballistic = false
        enter(.falling)
    }

    // MARK: Peeking

    private func startPeek(_ b: Bounds) {
        if Bool.random(), let w = findPeekWindow() {
            vanish(to: .behindWindow(w.0, w.1, w.2))
            return
        }
        let fb = floorBounds()
        let left = pos.x - fb.minX < fb.maxX - pos.x
        walk(to: left ? fb.minX : fb.maxX, fb) { [weak self] in
            guard let self else { return }
            self.peekEdge = left ? -1 : 1
            self.peekWindow = 0
            self.enter(.peek)
        }
    }

    private func findPeekWindow() -> (CGWindowID, CGFloat, CGFloat)? {
        guard let world, !isClone else { return nil }
        let s = scale
        for w in world.windows.windows.prefix(6).shuffled() {
            let f = w.frame
            guard f.height >= 200 * s, f.width >= 220 * s,
                  let scr = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: f.midX, y: f.maxY - 2)) }),
                  f.maxY + 50 * s <= scr.visibleFrame.maxY else { continue }
            let x = CGFloat.random(in: (f.minX + 40 * s)...(f.maxX - 40 * s))
            let above = CGPoint(x: x, y: f.maxY + 22 * s), below = CGPoint(x: x, y: f.maxY - 30 * s)
            if world.windows.covered(above, inFrontOf: w.id) || world.windows.covered(below, inFrontOf: w.id) { continue }
            return (w.id, x, f.maxY)
        }
        return nil
    }

    /// The window server wouldn't put us behind that window: duck away.
    func abortPeek() {
        guard mode == .peek, peekWindow != 0 else { return }
        if perching { refused.insert(peekWindow) }
        peekDepth = 175
        peekRetreat = true
        peekWindow = 0
        behindWindow = nil
        reappear(at: randomFloorSpot())
    }

    private func updatePeek(dt: Double, mouse: CGPoint, look: inout Double?, walkT: inout Double, windT: inout Double) {
        let s = Double(scale)
        if perching {
            updatePerch(dt: dt, mouse: mouse, look: &look)
            return
        }
        if peekWindow != 0 {
            behindWindow = peekWindow
            guard let f = world?.windows.frameOf(peekWindow) else { abortPeek(); return }
            pos.x += f.minX - surfaceFrame.minX
            surfaceFrame = f
            peekTop = f.maxY
            let near = abs(Double(mouse.x - pos.x)) < 150 * s && abs(Double(mouse.y - peekTop)) < 170 * s
            if !peekRetreat && (near || modeTime > modeDuration) {
                peekRetreat = true
                if near { say("!") }
            }
            let target = peekRetreat ? 180.0 : 92 + sin(pose.t * 1.6) * 3
            approach(&peekDepth, target, peekRetreat ? 9 : 2.5, dt)
            pos.y = peekTop - CGFloat(peekDepth) * scale
            if peekRetreat && peekDepth > 168 {
                behindWindow = nil
                peekWindow = 0
                reappear(at: randomFloorSpot())
            }
            return
        }
        let scr = activeScreen().frame
        let peekX = peekEdge < 0 ? scr.minX - 4 * scale : scr.maxX + 4 * scale
        let hideX = peekEdge < 0 ? scr.minX - 95 * scale : scr.maxX + 95 * scale
        let near = abs(Double(mouse.x - pos.x)) < 210 * s && Double(mouse.y - pos.y) < 280 * s
        if !peekRetreat && (near || modeTime > modeDuration) {
            peekRetreat = true
            if near { say("!") }
        }
        let tx = peekRetreat ? hideX : peekX
        let speed = CGFloat((peekRetreat ? 300 : 40) * s * dt)
        if abs(tx - pos.x) <= speed {
            pos.x = tx
            if peekRetreat { reappear(at: randomFloorSpot()); return }
        } else {
            pos.x += tx > pos.x ? speed : -speed
            walkT = 1
            pose.walkPhase += dt * (peekRetreat ? 12 : 6)
            pose.facing = tx > pos.x ? 1 : -1
        }
        pos.y = floorBounds().floor
        if !peekRetreat { look = -Double(peekEdge) * 0.95 }
        windT = Double(peekEdge) * 0.15
    }

    // MARK: Keeping watch

    /// Modes Void can be called away from to go and watch a window.
    private var canPerch: Bool {
        guard !isClone, !isAway, !fileHover, !listening, pose.t > perchPause, gulpAt == nil else { return false }
        switch mode {
        case .idle, .walk, .sit, .float, .dance, .focus, .climb, .hang: return true
        case .peek: return !perching                                  // already peeking somewhere else
        case .sleep: return !autoSlept && modeDuration <= 60          // a nap of its own, not one you asked for
        default: return false
        }
    }

    private func perchKind(for f: CGRect, on scr: NSScreen) -> PerchKind {
        if f.maxY + 50 * scale <= scr.visibleFrame.maxY { return .behind }
        return scr.frame.maxY - f.maxY >= 20 ? .menuBar : .bottom
    }

    private func perchScreen(_ f: CGRect) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(CGPoint(x: f.midX, y: min(f.maxY, $0.frame.maxY) - 2)) }
    }

    /// Where along the window to pop up, or nil if there's nowhere sensible.
    private func perchX(_ id: CGWindowID, _ f: CGRect, _ kind: PerchKind, _ scr: NSScreen) -> CGFloat? {
        let s = scale
        let lo = max(f.minX, scr.frame.minX) + 46 * s, hi = min(f.maxX, scr.frame.maxX) - 46 * s
        guard lo < hi else { return nil }
        switch kind {
        case .menuBar:
            // Beside the notch, where menus rarely reach; without a notch, the middle of the bar.
            var spots = [scr.frame.midX]
            if let l = scr.auxiliaryTopLeftArea, let r = scr.auxiliaryTopRightArea, r.minX - l.maxX > 20 {
                spots = [l.maxX - 34 * s, r.minX + 34 * s]
            }
            return spots.first { $0 > lo && $0 < hi }
        case .bottom:
            return lo + (hi - lo) * 0.82
        case .behind:
            guard let world else { return nil }
            func clear(_ x: CGFloat) -> Bool {
                !world.windows.covered(CGPoint(x: x, y: f.maxY + 20 * s), inFrontOf: id)
                    && !world.windows.covered(CGPoint(x: x, y: f.maxY - 12 * s), inFrontOf: id)
            }
            for _ in 0..<8 {
                let x = CGFloat.random(in: lo...hi)
                if clear(x) { return x }
            }
            return (0...24).map { lo + (hi - lo) * CGFloat($0) / 24 }.first(where: clear)
        }
    }

    /// Checked before leaving the floor, so Void never portals off to a window it can't peek over.
    private func hasPerchSpot(_ id: CGWindowID) -> Bool {
        guard !refused.contains(id), let f = world?.windows.info(id)?.frame, let scr = perchScreen(f) else { return false }
        return perchX(id, f, perchKind(for: f, on: scr), scr) != nil
    }

    /// Slip in, hidden, behind the window's top edge. false: there's nowhere to peek from.
    private func beginPerch(_ id: CGWindowID) -> Bool {
        guard let f = world?.windows.frameOf(id), let scr = perchScreen(f) else { return false }
        let kind = perchKind(for: f, on: scr)
        guard let x = perchX(id, f, kind, scr) else { return false }
        surface = 0
        hover = 0
        vel = .zero
        pose.rotation = 0
        pose.sink = 0
        pose.portal = 0
        pose.sway = 0
        swayVel = 0
        peekWindow = id
        surfaceFrame = f
        perchKind = kind
        peekTop = kind == .bottom ? scr.frame.minY : f.maxY
        peekDepth = renderer.topReach + 14
        perchShiftAt = pose.t + Double.random(in: 45...90)
        place(at: CGPoint(x: x, y: peekTop - CGFloat(peekDepth) * scale))
        if mode != .peek { enter(.peek, duration: .infinity) }
        behindWindow = kind == .behind ? id : nil
        perching = true
        drowsy = false
        return true
    }

    private func leavePerch() {
        NSLog("Void: stopped peeking over \(peekWindow) (wanted: \(perchWanted))")
        perching = false
        peekWindow = 0
        behindWindow = nil
        reappear(at: randomFloorSpot())
    }

    private func updatePerch(dt: Double, mouse: CGPoint, look: inout Double?) {
        let s = Double(scale)
        let hidden = renderer.topReach + 14
        guard let f = world?.windows.frameOf(peekWindow), let scr = perchScreen(f) else { leavePerch(); return }
        // Ride along when the window moves; start over if it was resized so much that the spot is gone.
        pos.x += f.minX - surfaceFrame.minX
        let resized = f.size != surfaceFrame.size
        if f != surfaceFrame { perchMovedAt = pose.t }
        surfaceFrame = f
        if perchKind(for: f, on: scr) != perchKind
            || (resized && (pos.x < f.minX + 40 * scale || pos.x > f.maxX - 40 * scale)) {
            if !beginPerch(peekWindow) { leavePerch() }
            return
        }
        peekTop = perchKind == .bottom ? scr.frame.minY : f.maxY

        let head = renderer.headMetrics(pose)
        var show = head.show
        if perchKind == .menuBar { show = min(show, Double(scr.frame.maxY - peekTop) / s - 1) }
        if fileHover { show += perchKind == .menuBar ? 0 : 16 }            // rises to meet a file
        let leaving = perchWanted != peekWindow
        if pose.t < popUntil { show += 15 }
        perchNear = abs(Double(mouse.x - pos.x)) < 130 * s && abs(Double(mouse.y - peekTop)) < 130 * s
        if perchKind == .behind && !leaving && pose.t > perchShiftAt && emote == nil && !fileHover { duckUntil = pose.t + 1.4 }
        let down = leaving || pose.t < duckUntil
        let quick = down ? 9.0 : pose.t < popUntil + 0.3 ? 14 : 4
        approach(&peekDepth, down ? hidden : head.tip - show + sin(pose.t * 1.6) * 1.2, quick, dt)
        pos.y = peekTop - CGFloat(peekDepth) * scale

        // Watches the cursor wherever it goes; its head sinks once you've been gone a while.
        if drowsy {
            look = 0
            perchLookY = -1
        } else {
            look = clamp(Double(mouse.x - pos.x) / (260 * s), -1, 1)
            perchLookY = clamp(Double(mouse.y - peekTop) / (300 * s), -0.9, 0.5)
        }

        perchLookMoving = abs((look ?? 0) - pose.lookX) > 0.03 || abs(perchLookY - pose.lookY) > 0.03

        guard peekDepth > hidden - 5 else { return }
        if leaving {
            if perchWanted == 0 || !beginPerch(perchWanted) { leavePerch() }
        } else if perchKind == .behind && pose.t > perchShiftAt {
            if !beginPerch(peekWindow) { leavePerch() }                    // pops up somewhere else along the edge
            else { duckUntil = pose.t + 0.5 }
        }
    }

    // MARK: Portals

    func vanish(to d: Destination) {
        guard !isClone || isVisitor, mode != .vanish, mode != .appear else { return }
        destination = d
        afterWalk = nil
        if mode == .peek && peekWindow != 0 {
            perching = false
            // Already hidden behind a window: just slip away, no portal in mid-air.
            peekWindow = 0
            behindWindow = nil
            finishVanish()
            return
        }
        enter(.vanish)
    }

    private func reappear(at p: CGPoint) {
        place(at: p)
        surface = 0
        hover = 0
        vel = .zero
        ballistic = false
        pose.sway = 0
        swayVel = 0
        pose.rotation = 0
        behindWindow = nil
        pose.sink = 1
        enter(.appear)
    }

    private func finishVanish() {
        let d = destination
        destination = nil
        switch d {
        case .behindWindow(let id, let x, let top):
            place(at: CGPoint(x: x, y: top - 180 * scale))
            surface = 0
            hover = 0
            peekWindow = id
            peekTop = top
            peekDepth = 180
            surfaceFrame = world?.windows.frameOf(id) ?? .zero
            behindWindow = id
            pose.rotation = 0
            pose.sink = 0
            pose.portal = 0
            enter(.peek)
        case .perch(let id):
            if !beginPerch(id) {
                perchPause = pose.t + 6
                reappear(at: randomFloorSpot())
            }
        case .floor(let p):
            reappear(at: p)
        case .away:
            if isVisitor { finished = true; return }
            isAway = true
            pose.sink = 1
            pose.portal = 0
            enter(.idle, duration: .infinity)
            onAway?()
        case nil:
            reappear(at: pos)
        }
    }

    // MARK: Travelling

    /// Off through a portal with a delivery; nothing of Void shows until it comes home.
    func leaveThroughPortal() {
        guard !isAway, !isClone else { return }
        vanish(to: .away)
    }

    /// Back out of the portal where it left, saying how the delivery went.
    func comeHome(saying text: String? = nil) {
        guard isAway else { return }
        isAway = false
        pendingSay = text
        reappear(at: CGPoint(x: pos.x, y: surface == 0 ? floorBounds().floor : pos.y))
    }

    /// A visitor from another computer climbs out of a portal beside `host` (in its own skin and form, at the host's
    /// size), waits there with its delivery, and leaves through a portal when `leaveAsVisitor` is called.
    func arriveAsVisitor(beside host: Pet, saying text: String) {
        isVisitor = true
        master = host
        world = host.world
        scale = host.scale
        climbWindows = false
        lifetime = .infinity
        let b = host.floorBounds()
        let side: CGFloat = host.pos.x + 170 * host.scale > b.maxX ? -1 : 1
        visitHome = min(max(host.pos.x + side * 130 * host.scale, b.minX + 40 * host.scale), b.maxX - 40 * host.scale)
        place(at: CGPoint(x: visitHome, y: b.floor))
        pose.alpha = 1
        pose.facing = -side
        start(saying: text)
    }

    func leaveAsVisitor() {
        guard isVisitor, !finished else { return }
        vanish(to: .away)
    }

    // MARK: Clones

    private func requestClones() {
        guard !isClone, surface == 0, boundsOverride == nil else { enter(.idle); return }
        cloneRequest = Int.random(in: 2...3)
        remark("…")
        enter(.idle, duration: 17)
    }

    /// Called on a freshly made clone.
    func burstOut(from master: Pet, index: Int) {
        self.master = master
        world = master.world
        scale = master.scale * 0.55
        climbWindows = false
        place(at: master.pos)
        lifetime = Double.random(in: 9...14)
        pose.sink = 0
        pose.alpha = 0
        let dir: CGFloat = index % 2 == 0 ? 1 : -1
        vel = CGVector(dx: dir * CGFloat.random(in: 150...260) * master.scale, dy: CGFloat.random(in: 240...330) * master.scale)
        enter(.falling)
    }

    private func cloneNext(_ b: Bounds) {
        if lifetime <= 0 || master == nil {
            returning = true
            guard let m = master, m.surface == 0, m.mode != .vanish, m.mode != .appear,
                  abs(m.pos.y - pos.y) < 4 else { pop(); return }
            if abs(m.pos.x - pos.x) < 10 * scale { mergeIntoMaster(); return }
            walk(to: m.pos.x, b)
            return
        }
        if Double.random(in: 0...1) < 0.6 { walkSomewhere(b) } else { enter(.idle, duration: Double.random(in: 1...2.5)) }
    }

    private func pop() {
        finished = true
        master?.spawnPuff(at: toScreen(CGPoint(x: 0, y: 60)), size: 0.6)
        world?.sound.play(.pop, volume: 0.6)
    }

    func spawnPuff(at p: CGPoint, size: Double = 1) {
        let s = Double(scale) * size
        for _ in 0..<12 {
            let a = Double.random(in: 0..<(2 * .pi)), sp = Double.random(in: 20...70)
            particles.append(Particle(kind: .smoke, p: p, v: CGVector(dx: cos(a) * sp * s, dy: sin(a) * sp * s + 10 * s),
                                      r: Double.random(in: 2...4.5) * s, grow: 3 * s,
                                      life: Double.random(in: 0.5...0.9), alpha: 0.6))
        }
    }

    // MARK: Interactions

    func grab(at mouse: CGPoint) {
        guard mode != .vanish, mode != .appear, !(mode == .peek && peekWindow != 0 && !perching) else { return }
        boredom = 0
        if perching { perchPause = pose.t + 90 }
        pos.y += CGFloat(hover) * scale
        hover = 0
        surface = 0
        wallWindow = 0
        behindWindow = nil
        grabOffset = CGPoint(x: mouse.x - pos.x, y: mouse.y - pos.y)
        dragVel = .zero
        if Double.random(in: 0...1) < 0.6 { say("!") }
        enter(.dragged)
    }

    func release() {
        guard mode == .dragged else { return }
        let maxV = 1600 * scale
        vel = CGVector(dx: max(-maxV, min(maxV, dragVel.dx)), dy: max(-maxV, min(maxV, dragVel.dy)))
        if hypot(vel.dx, vel.dy) > 500 * scale { world?.sound.play(.flutter, volume: 0.7) }
        enter(.falling)
    }

    func poke() {
        boredom = 0
        if isVisitor { say(["for you", "…hi", "?"].randomElement()!); hop(); return }
        if isClone { pop(); return }
        onEvent?(.poke)
        switch mode {
        case .sleep: wake()
        case .focus: say("shh.")
        case .peek:
            if perching {
                say(["?", "…", "!", "hm?"].randomElement()!)
                if perchKind == .menuBar { duckUntil = pose.t + 1.6 } else { popUntil = pose.t + 0.32 }
                world?.sound.play(.flutter, volume: 0.35)
            } else if !peekRetreat { peekRetreat = true; say("!") }
        case .idle, .walk, .sit, .float, .dance:
            say(["?", "…", "!", "hm?"].randomElement()!)
            hop()
        default: break
        }
    }

    func doubleClick() {
        guard !isClone else { return }
        boredom = 0
        if perching {                              // slips along the edge instead of leaving
            perchShiftAt = 0
            duckUntil = pose.t + 0.8
            return
        }
        vanish(to: .floor(randomFloorSpot(anyScreen: true)))
    }

    func summon(to point: CGPoint) {
        let scr = Pet.screen(containing: point)
            ?? NSScreen.screens.first(where: { $0.frame.minX <= point.x && point.x < $0.frame.maxX })
            ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = scr.visibleFrame
        let x = min(max(point.x, vf.minX + 48 * scale), vf.maxX - 48 * scale)
        boredom = 0
        perchPause = pose.t + 90
        vanish(to: .floor(CGPoint(x: x, y: Pet.floorY(scr, scale: scale))))
    }

    func goToSleep(auto: Bool = false) {
        if perching && !auto {
            perchPause = pose.t + 900
            sleepOnArrival = true
            leavePerch()
            return
        }
        guard [.idle, .walk, .sit, .float, .dance].contains(mode) else { return }
        autoSlept = auto
        pos.y += CGFloat(hover) * scale
        hover = 0
        if surface == 0, pos.y > floorBounds().floor + 1 { vel = .zero; enter(.falling); return }
        enter(.sleep, duration: auto ? 7200 : 900)
    }

    /// `onItsOwn`: Void woke by itself (you came back), so what it says is a remark rather than a reply.
    func wake(saying text: String = "!", onItsOwn: Bool = false) {
        autoSlept = false
        if onItsOwn { remark(text) } else { say(text) }
        hop()
    }

    private func hop() {
        pos.y += CGFloat(hover) * scale
        hover = 0
        surface = 0
        vel = CGVector(dx: 0, dy: 300 * scale)
        ballistic = false
        enter(.falling)
    }

    func say(_ text: String, for seconds: Double = 2.2) {
        let short = text.count > 90 ? String(text.prefix(89)) + "…" : text
        emote = Emote(text: short, life: max(seconds, 1.2))
        onSay?(text)
    }

    /// Lets the app speak what Void says (when Voice is on).
    var onSay: ((String) -> Void)?

    // MARK: Talking

    /// You're typing to Void: it stays put and keeps watching instead of wandering off.
    private(set) var listening = false

    func listen(_ on: Bool) {
        listening = on
        if on && mode == .walk { enter(.idle, duration: 2) }
    }

    /// Waiting for its brain: a quiet "…" that the answer replaces.
    func thinkAloud() {
        emote = Emote(text: "…", life: Talk.waitAtMost + 2)
    }

    /// An answer to you: it appears a word at a time and stays long enough to read. The movement only happens when
    /// Void is free to move (not while it peeks, sleeps, climbs, keeps a focus session, or is being dragged).
    func reply(_ text: String, action: TalkAction) {
        guard !isClone else { return }
        let words = text.split(separator: " ").count
        let rate = 4.0
        let life = min(14, Double(words) / rate + 2.4 + Double(words) * 0.22)
        emote = Emote(text: text, life: life, reveal: words > 1 ? rate : 0)
        onSay?(text)
        boredom = 0
        guard [.idle, .walk, .sit, .float, .dance].contains(mode), !perching else { return }
        switch action {
        case .none: break
        case .hop: hop()
        case .sit: enter(.sit, duration: 12)
        case .dance: enter(.dance, duration: 6)
        case .float: enter(.float, duration: 8)
        case .vanish: break        // the app sends Void off once the words are read (see `wander`)
        }
    }

    /// Off through a portal to somewhere else on the floor.
    func wander() {
        guard !isClone, [.idle, .walk, .sit, .float, .dance].contains(mode), !perching else { return }
        vanish(to: .floor(randomFloorSpot()))
    }

    // MARK: Manners

    enum Chattiness: Int, CaseIterable {
        case quiet, normal, chatty
        var name: String { ["Quiet", "Normal", "Chatty"][rawValue] }
    }
    /// How much Void says on its own. Replies to you, reminders, focus and news aren't affected.
    var chattiness = Chattiness.normal
    /// Normal allows one remark in words this often (seconds); one-symbol reactions like "!" aren't counted.
    static let remarkGap = 180.0

    private struct HeldRemark { let text: String; let seconds: Double; let at: Double; let notice: Bool }
    private var heldRemark: HeldRemark?
    private var lastRemark = -1000.0
    /// Seconds, for remark timing (tests replace it).
    var clock: () -> Double = { CACurrentMediaTime() }

    /// Something Void says on its own, not in reply to you. It never talks over your typing: it waits until the keyboard
    /// has been still a moment and Void isn't already talking. Quiet skips remarks; Normal allows a worded one every few
    /// minutes. A notice (the disk is nearly full) is never skipped, only held.
    func remark(_ text: String, for seconds: Double = 2.2, notice: Bool = false) {
        guard !isClone else { return }
        let small = text.count <= 3
        if !notice {
            if chattiness == .quiet { return }
            if chattiness == .normal && !small && clock() - lastRemark < Self.remarkGap { return }
            if heldRemark?.notice == true { return }       // chatter doesn't push a waiting notice out
        }
        heldRemark = HeldRemark(text: text, seconds: seconds, at: clock(), notice: notice)
        sayHeldRemark()
    }

    /// Something is waiting for a pause in your typing.
    var holdingRemark: Bool { heldRemark != nil }

    /// Says the held remark once the keyboard is still. A reaction that waited too long no longer fits, so it's dropped.
    private func sayHeldRemark() {
        guard let r = heldRemark else { return }
        let waited = clock() - r.at
        if waited > (r.notice ? 600 : r.text.count <= 3 ? 6 : 20) { heldRemark = nil; return }
        guard !Activity.typing, !isTalking, mode != .vanish, mode != .appear else { return }
        heldRemark = nil
        if !r.notice && r.text.count > 3 { lastRemark = clock() }
        say(r.text, for: r.seconds)
    }

    /// Tests: what `update` does for a held remark, and an end to the current bubble.
    func tickRemarks() { sayHeldRemark() }
    func dropBubble() { emote = nil }
    func testSettle() { enter(.idle) }

    /// Glow, a burst of smoke and a chime as Void grows (or quietly, when you just pick a stage).
    func celebrateEvolution(named name: String, quiet: Bool, saying text: String? = nil) {
        glowLevel = 1
        let centre = toScreen(CGPoint(x: 0, y: 60))
        spawnPuff(at: centre, size: quiet ? 0.7 : 1.4)
        if !quiet {
            spawnPuff(at: toScreen(CGPoint(x: 0, y: 100)), size: 1)
            world?.sound.play(.chime)
            world?.sound.play(.whooshSoft, volume: 0.6)
            pose.squash = -0.18
            squashVel = 0
        }
        say(text ?? (quiet ? name : "\(name)!"), for: quiet ? 2.2 : 3.2)
    }

    /// A ring of stars and a chime for a new level.
    func celebrateLevel(saying text: String) {
        glowLevel = max(glowLevel, 0.8)
        let s = Double(scale)
        let a = renderer.emoteAnchor(pose)
        let c = toScreen(CGPoint(x: a.x - 12, y: a.y - 18))
        let colors = [rgb(1, 0.85, 0.35), rgb(1, 0.95, 0.72), withAlpha(style.portalRim, 1)]
        for k in 0..<10 {
            let ang = Double(k) / 10 * 2 * .pi + Double.random(in: -0.2...0.2)
            let sp = Double.random(in: 55...85) * s
            particles.append(Particle(kind: .floater, p: c, v: CGVector(dx: cos(ang) * sp, dy: sin(ang) * sp + 12 * s),
                                      r: Double.random(in: 9...13) * s, life: Double.random(in: 0.9...1.3), alpha: 1,
                                      text: "✦", color: colors[k % colors.count]))
        }
        world?.sound.play(.chime)
        pose.squash = -0.12
        squashVel = 0
        say(text, for: 3.4)
    }

    /// "+N" rising from the hood when Void earns XP; gains close together add up in one number.
    func showXP(_ n: Int) {
        guard n > 0, !isClone else { return }
        if let i = particles.lastIndex(where: { $0.kind == .floater && $0.amount > 0 && $0.age < 0.7 }) {
            particles[i].amount += n
            particles[i].text = "+\(particles[i].amount)"
            particles[i].age = min(particles[i].age, 0.25)
            return
        }
        let s = Double(scale)
        let a = renderer.emoteAnchor(pose)
        particles.append(Particle(kind: .floater, p: toScreen(CGPoint(x: a.x - 34, y: a.y - 6)),
                                  v: CGVector(dx: -5 * s, dy: 40 * s), r: 17 * s, life: 1.8, alpha: 1,
                                  text: "+\(n)", color: rgb(1, 0.84, 0.32), amount: n))
    }

    // MARK: Files

    func setFileHover(_ on: Bool, mode: DropMode = .keep) {
        if on && (!fileHover || mode != fileMode) { say(mode.question) }
        if !on && fileHover { emote = nil }
        fileHover = on
        fileMode = mode
    }

    /// File icons spiral from where they were dropped into the hood, then a gulp.
    func swallow(_ icons: [NSImage], from start: CGPoint, sound: SFX, message: String) {
        fileHover = false
        let mouth = toScreen(renderer.mouthPoint(pose))
        let d = Double(hypot(start.x - mouth.x, start.y - mouth.y))
        let a0 = atan2(Double(start.y - mouth.y), Double(start.x - mouth.x))
        for (i, img) in icons.enumerated() {
            particles.append(Particle(kind: .icon, p: mouth, r: 22 * Double(scale), life: 0.5 + 0.07 * Double(i),
                                      alpha: 1, ang: a0 + Double(i) * 0.5, rad: d + Double(i) * 8, rad0: d + Double(i) * 8,
                                      angVel: 6.5, image: img))
        }
        gulpAt = pose.t + 0.5 + 0.07 * Double(max(0, icons.count - 1))
        gulpSound = sound
        gulpMessage = message
        emote = nil
    }

    // MARK: Reactions

    private var calm: Bool { [.idle, .walk, .sit, .float].contains(mode) && !isClone }

    func react(to kind: AppKind) {
        guard calm, pose.t - lastReaction > 25, kind != .other else { return }
        lastReaction = pose.t
        switch kind {
        case .video:
            remark("🍿")
            watchUntil = pose.t + 30
            enter(.sit, duration: 30)
        case .code:
            remark("{ }")
            stickUntil = pose.t + 150
        case .design:
            remark("✎")
        case .music:
            remark("♪")
            enter(.dance, duration: 10)
        case .chat:
            remark(["who's that?", "…", "?"].randomElement()!)
        case .game:
            remark("!")
            hop()
        case .other:
            break
        }
    }

    func userAway() {
        if perching { drowsy = true }
        guard calm, surface == 0 else { return }
        goToSleep(auto: true)
    }

    func userReturned() {
        drowsy = false
        if mode == .sleep && autoSlept { wake(saying: "…hi", onItsOwn: true) }
    }

    func restless() {
        guard calm else { return }
        remark("rest?")
        fastPace = true
        walkSomewhere(bounds())
        fastPace = true
    }

    func setBattery(level: Double, onAC: Bool) {
        weary = onAC ? 0 : clamp((0.25 - level) / 0.15, 0, 1)
        if !onAC && level < 0.2 && !lowWarned && calm { lowWarned = true; remark("…low", for: 3, notice: true) }
        if onAC || level > 0.25 { lowWarned = false }
    }

    func pluggedIn() {
        glowLevel = 1
        if calm { remark("!"); hop() }
    }

    func startFocus() {
        guard !isClone else { return }
        if mode == .dragged || mode == .falling || mode == .vanish || mode == .appear { return }
        if perching { say("focus."); return }
        if mode == .peek { abortPeek(); return }
        pos.y += CGFloat(hover) * scale
        hover = 0
        say("focus.")
        enter(.focus, duration: .infinity)
    }

    /// Called by the controller when the timer ends — the chime and the break call happen
    /// whatever Void is doing at that moment.
    func endFocus(completed: Bool) {
        if completed {
            glowLevel = 1
            say("break!")
            world?.sound.play(.chime)
            if mode == .focus { hop() }
        } else if mode == .focus {
            enter(.idle)
        }
    }

    // MARK: Update

    func update(dt: Double, mouse: CGPoint, mouseOver: Bool) {
        let s = Double(scale)
        pose.t += dt
        modeTime += dt
        boredom += dt
        if heldRemark != nil { sayHeldRemark() }
        if isClone {
            lifetime -= dt
            approach(&pose.alpha, isVisitor ? 1 : 0.94, 6, dt)
        }
        let b = bounds()

        var windT = 0.0, billowT = 0.0, walkT = 0.0, dangleT = 0.0, crouchT = 0.0, lookYT = 0.0
        var breathRate = 1.7
        var wantsLook = true
        var lookOverride: Double?
        var bobExtra = 0.0
        var rotT = 0.0
        hoverTarget = 0

        if fileHover && mode == .walk { enter(.idle, duration: 2) }
        if perchWanted != 0 && canPerch && hasPerchSpot(perchWanted) { vanish(to: .perch(perchWanted)) }

        switch mode {
        case .appear:
            let t = modeTime
            pose.portal = t < 0.15 ? t / 0.15 : (t < 0.55 ? 1 : max(0, 1 - (t - 0.55) / 0.2))
            let k = clamp((t - 0.12) / 0.43, 0, 1)
            pose.sink = 1 - (1 - pow(1 - k, 2))
            billowT = 0.55 * pose.sink + 0.15
            if t < 0.45 { spawnSwirl(inward: false) }
            if t >= modeDuration {
                pose.portal = 0
                pose.sink = 0
                enter(.idle)
                if sleepOnArrival { sleepOnArrival = false; enter(.sleep, duration: 900) }
                if let text = pendingSay { say(text); pendingSay = nil }
            }

        case .vanish:
            let t = modeTime
            pose.portal = t < 0.12 ? t / 0.12 : (t < 0.6 ? 1 : max(0, 1 - (t - 0.6) / 0.2))
            let k = clamp((t - 0.1) / 0.45, 0, 1)
            pose.sink = k * k
            billowT = 0.65
            if t < 0.5 { spawnSwirl(inward: true) }
            if t >= modeDuration { finishVanish() }
            rotT = pose.rotation                       // on a wall the portal opens in the wall

        case .idle:
            // A focus session is running: go back on guard after any landing, poke or portal.
            if focusProgress != nil && !isClone && modeTime > 0.6 {
                enter(.focus, duration: .infinity)
            } else if modeTime >= modeDuration && !fileHover {
                pickNext(mouse: mouse, b: b)
            }

        case .walk:
            if isClone && returning, let m = master { targetX = m.pos.x }
            else if followCursor && !walkOffEdge && afterWalk == nil { targetX = clampX(mouse.x, b) }
            let dir: CGFloat = targetX >= pos.x ? 1 : -1
            pose.facing = Double(dir)
            let speed = (fastPace ? 78 : 34) * s * (1 - 0.4 * weary)
            let step = CGFloat(speed * dt)
            if abs(targetX - pos.x) <= step {
                pos.x = targetX
                if isClone && returning { mergeIntoMaster(); return }
                walkOffEdge = false
                if let next = afterWalk { afterWalk = nil; next() } else { enter(.idle, duration: followCursor ? 0.8 : nil) }
            } else {
                pos.x += dir * step
                // Blocked by the edge of the screen (e.g. the Dock floor ends): stop instead of treading air.
                if surface == 0 && (pos.x > b.maxX + 1 || pos.x < b.minX - 1) {
                    walkOffEdge = false
                    pos.x = clampX(pos.x, b)
                    if let next = afterWalk { afterWalk = nil; next() } else { enter(.idle) }
                }
            }
            pose.walkPhase += dt * (fastPace ? 11 : 7.5)
            walkT = 1
            windT = -Double(dir) * (fastPace ? 0.6 : 0.42)
            if modeTime > 25 { enter(.idle) }

        case .float:
            let up = modeTime < modeDuration
            hoverTarget = up ? floatHeight + sin(pose.t * 1.9) * 5 : 0
            var nx = pos.x + CGFloat(pose.facing * 16 * s * dt)
            if nx < b.minX || nx > b.maxX { pose.facing *= -1; nx = clampX(nx, b) }
            pos.x = nx
            billowT = 0.3
            windT = -pose.facing * 0.25
            dangleT = 1
            if !up && hover < 0.6 { hover = 0; enter(.idle, duration: 1.5) }

        case .sit:
            crouchT = 1
            if pose.t < watchUntil { lookYT = 0.3; wantsLook = false; lookOverride = 0 }
            if modeTime >= modeDuration { enter(.idle) }

        case .sleep:
            crouchT = 1
            breathRate = 0.9
            lookYT = -1
            wantsLook = false
            zClock -= dt
            if zClock <= 0 { spawnZ(); zClock = 1.5 }
            if modeTime >= modeDuration { wake() }

        case .dragged:
            let target = CGPoint(x: mouse.x - grabOffset.x, y: mouse.y - grabOffset.y)
            let inst = CGVector(dx: (target.x - pos.x) / CGFloat(dt), dy: (target.y - pos.y) / CGFloat(dt))
            let k = CGFloat(1 - exp(-dt * 12))
            dragVel.dx += (inst.dx - dragVel.dx) * k
            dragVel.dy += (inst.dy - dragVel.dy) * k
            pos = target
            windT = clamp(-Double(dragVel.dx) / (450 * s), -1, 1)
            billowT = clamp(-Double(dragVel.dy) / (650 * s), 0, 1)
            dangleT = 1
            walkT = 0.35
            pose.walkPhase += dt * 11

        case .falling:
            let prevY = pos.y
            let rise = vel.dy
            vel.dy -= CGFloat(1900 * s * dt)
            if !ballistic { vel.dx *= CGFloat(pow(0.35, dt)) }
            pos.x += vel.dx * CGFloat(dt)
            pos.y += (rise + vel.dy) / 2 * CGFloat(dt)      // the exact arc, so jumps land where they were aimed
            let fb = floorBounds()
            if pos.x < fb.minX { pos.x = fb.minX; vel.dx = abs(vel.dx) * 0.4; ballistic = false }
            if pos.x > fb.maxX { pos.x = fb.maxX; vel.dx = -abs(vel.dx) * 0.4; ballistic = false }
            billowT = clamp(-Double(vel.dy) / (900 * s), 0, 1)
            windT = clamp(-Double(vel.dx) / (450 * s), -1, 1)
            dangleT = vel.dy < 0 ? 1 : 0.4
            if vel.dy <= 0 {
                if let p = landingPlatform(prevY: prevY) {
                    land(y: p.y, on: p.id, frame: p.frame)
                } else if pos.y <= fb.floor {
                    land(y: fb.floor, on: 0, frame: .zero)
                }
            }

        case .prejump:
            crouchT = 0.5
            lookOverride = pose.facing * 0.7
            if modeTime >= modeDuration { launchJump() }

        case .peek:
            updatePeek(dt: dt, mouse: mouse, look: &lookOverride, walkT: &walkT, windT: &windT)
            if perching { lookYT = perchLookY } else if peekWindow != 0 { lookYT = 0.15 }

        case .focus:
            crouchT = 0.12
            lookYT = -0.35
            breathRate = 1.0
            wantsLook = false
            lookOverride = 0

        case .climb:
            guard let world, let f = world.windows.frameOf(wallWindow) else { fallFromWall(); break }
            pos.y += f.maxY - wallFrame.maxY          // ride along if the window moves
            wallFrame = f
            pos.x = wallSide > 0 ? f.minX : f.maxX
            rotT = Double(wallSide) * .pi / 2
            windT = -0.75 * Double(wallSide)          // the cloak hangs toward the floor
            wantsLook = false
            lookOverride = 0
            let speed = CGFloat(30 * s * dt)
            switch climbPhase {
            case .down, .up:
                let target = climbPhase == .up ? f.maxY : climbTargetY
                if abs(target - pos.y) <= speed {
                    pos.y = target
                    if climbPhase == .up {
                        mantle(f)
                    } else {
                        climbPhase = .pause
                        climbPause = Double.random(in: 2.5...5)
                    }
                } else {
                    pos.y += target > pos.y ? speed : -speed
                    pose.walkPhase += dt * 7
                    walkT = 1
                }
            case .pause:
                climbPause -= dt
                lookOverride = sin(pose.t * 0.8) * 0.6
                if climbPause <= 0 { climbPhase = .up }
            }

        case .hang:
            guard let world, let f = world.windows.frameOf(wallWindow) else { fallFromWall(); break }
            pos.x += f.minX - wallFrame.minX
            pos.y = f.maxY
            wallFrame = f
            if pos.x < f.minX + 10 * scale || pos.x > f.maxX - 10 * scale { fallFromWall(); break }
            rotT = .pi
            billowT = 1                                // upside down, the hem falls toward the hood
            windT = sin(pose.t * 1.3) * 0.3
            wantsLook = false
            lookOverride = sin(pose.t * 0.7) * 0.4
            if modeTime >= modeDuration {
                surface = wallWindow
                surfaceFrame = f
                enter(.idle, duration: 1.5)
            }

        case .dance:
            let beat = pose.t * .pi * 2
            bobExtra = abs(sin(beat)) * 4.5
            windT = sin(beat / 2) * 0.4
            lookOverride = sin(beat / 2) * 0.7
            wantsLook = false
            if modeTime >= modeDuration { enter(.idle) }
        }

        if overheated && calm {
            windT += sin(pose.t * 13) * 0.45
            steamClock -= dt
            if steamClock <= 0 {
                steamClock = 0.18
                let s = Double(scale)
                particles.append(Particle(kind: .steam, p: toScreen(CGPoint(x: Double.random(in: -14...14), y: renderer.geometry(pose).shoulderY + 30)),
                                          v: CGVector(dx: Double.random(in: -8...8) * s, dy: Double.random(in: 20...36) * s),
                                          r: Double.random(in: 1.5...2.8) * s, grow: 2.4 * s, life: Double.random(in: 0.9...1.4), alpha: 0.55))
            }
        }
        approach(&pose.staticNoise, offline ? 1 : 0, 3, dt)

        groundCheck(dt)

        // Where is the hood looking?
        var lookT = pose.lookX
        let headY = pos.y + CGFloat((hover + 105) * s)
        let dx = Double(mouse.x - pos.x), dy = Double(mouse.y - headY)
        let near = hypot(dx, dy) < 320 * s
        if let o = lookOverride {
            lookT = o
        } else if wantsLook && near {
            lookT = clamp(dx / (110 * s), -1, 1)
            lookYT = clamp(dy / (220 * s), -1, 0.7)
        } else if mode == .walk {
            lookT = pose.facing * 0.55
        } else if mode == .sleep {
            lookT = 0
        } else {
            lookClock -= dt
            if lookClock <= 0 {
                lookWander = Bool.random() ? 0 : Double.random(in: -0.8...0.8)
                lookClock = Double.random(in: 1.5...4)
            }
            lookT = lookWander
        }

        // Curious when you hover over it for a moment.
        if mouseOver && mode != .dragged && mode != .sleep && !fileHover {
            hoverClock += dt
            // Not while you type with the pointer parked on Void.
            if hoverClock > 1.6 { if !Activity.typing { say(["?", "…"].randomElement()!) }; hoverClock = -8 }
        } else {
            hoverClock = min(0, hoverClock + dt)
        }

        // The gulp after swallowing a file.
        if let g = gulpAt, pose.t >= g {
            gulpAt = nil
            pose.squash = -0.14
            squashVel = 0
            world?.sound.play(gulpSound)
            say(gulpMessage)
        }

        // Ease pose values toward their targets.
        approach(&pose.wind, windT, 4, dt)
        approach(&pose.rotation, rotT, 7, dt)
        if abs(pose.rotation - rotT) < 0.002 { pose.rotation = rotT }
        approach(&pose.crouch, crouchT, 3, dt)
        approach(&pose.billow, billowT, 5, dt)
        approach(&pose.lookX, lookT, 5, dt)
        approach(&pose.lookY, lookYT, 4, dt)
        approach(&pose.walkAmount, walkT, 6, dt)
        approach(&pose.dangle, dangleT, 5, dt)
        approach(&pose.mouth, fileHover ? 1 : 0, 8, dt)
        approach(&pose.weary, weary, 1, dt)
        approach(&hover, hoverTarget, mode == .float ? 1.6 : 4, dt)
        glowLevel *= exp(-dt * 1.6)
        pose.glow = glowLevel
        pose.breathPhase += dt * breathRate
        pose.bob = abs(sin(pose.walkPhase)) * 1.3 * pose.walkAmount + bobExtra
        pose.hover = hover

        // Cloak pendulum: lags behind horizontal acceleration.
        let vx = Double(pos.x - lastX) / dt
        let ax = (vx - lastVX) / dt
        lastX = pos.x
        lastVX = vx
        swayVel += (-55 * pose.sway - 6.5 * swayVel - clamp(ax / s, -6000, 6000) * 0.010) * dt
        pose.sway = clamp(pose.sway + swayVel * dt, -16, 16)

        // Landing squash spring.
        squashVel += (-240 * pose.squash - 15 * squashVel) * dt
        pose.squash += squashVel * dt

        // Wisps (or sparks) drifting off the hem.
        smokeClock -= dt
        if smokeClock <= 0 && pose.alpha > 0.5 && pose.sink < 0.5 {
            let busy = mode == .walk || mode == .dragged || mode == .falling || mode == .float
            smokeClock = busy ? 0.07 : 0.16
            spawnSmoke()
        }
        if trueForm && !isClone && pose.alpha > 0.5 && pose.sink < 0.5 {
            sparkleClock -= dt
            if sparkleClock <= 0 {
                sparkleClock = Double.random(in: 0.4...0.8)
                spawnSparkle()
            }
        }

        updateParticles(dt)
        if var e = emote {
            e.age += dt
            emote = e.age >= e.life ? nil : e
        }
    }

    private func mergeIntoMaster() {
        finished = true
        if let m = master {
            m.glowLevel = max(m.glowLevel, 0.5)
            m.spawnPuff(at: toScreen(CGPoint(x: 0, y: 50)), size: 0.5)
        }
        world?.sound.play(.pop, volume: 0.4)
    }

    // MARK: Particles

    private func spawnSparkle() {
        let s = Double(scale)
        let top = renderer.emoteAnchor(pose).y
        let at = CGPoint(x: Double.random(in: -46...46), y: Double.random(in: 18...max(30, Double(top) + 4)))
        particles.append(Particle(kind: .floater, p: toScreen(at),
                                  v: CGVector(dx: Double.random(in: -5...5) * s, dy: Double.random(in: 8...16) * s),
                                  r: Double.random(in: 7.5...11) * s, life: Double.random(in: 1.2...1.8), alpha: 0.9,
                                  text: Bool.random() ? "✦" : "✧", color: rgb(1, 0.9, 0.55)))
    }

    private func spawnSmoke() {
        guard let tip = renderer.hemTips.randomElement() else { return }
        let s = Double(scale)
        if let t = trail, let glyph = t.glyph {
            let busy = mode == .walk || mode == .dragged || mode == .falling || mode == .float
            if Double.random(in: 0...1) < (busy ? 0.4 : 0.15) {
                particles.append(Particle(kind: .glyph, p: toScreen(tip),
                                          v: CGVector(dx: (Double.random(in: -10...10) + pose.wind * 10) * s,
                                                      dy: Double.random(in: 10...24) * s),
                                          r: Double.random(in: 9...13) * s, life: Double.random(in: 1.3...2.0), alpha: 0.95,
                                          ang: Double.random(in: 0..<6.28), text: glyph, color: t.colors.randomElement()))
                return
            }
        }
        let motes = trail?.motes ?? style.motes
        switch motes {
        case .flakes:
            guard Double.random(in: 0...1) < 0.6 else { return }
            let at = CGPoint(x: Double.random(in: -38...38), y: Double.random(in: 20...125))
            particles.append(Particle(kind: .flake, p: toScreen(at),
                                      v: CGVector(dx: (Double.random(in: -5...5) + pose.wind * 12) * s,
                                                  dy: -Double.random(in: 8...16) * s),
                                      r: Double.random(in: 1.3...2.3) * s, life: Double.random(in: 1.8...2.8), alpha: 0.95,
                                      ang: Double.random(in: 0..<1.05), color: trail?.motes == .flakes ? trail?.colors.first : nil))
            return
        case .pixels:
            particles.append(Particle(kind: .pixel, p: toScreen(tip),
                                      v: CGVector(dx: (Double.random(in: -6...6) + pose.wind * 10) * s,
                                                  dy: Double.random(in: 8...22) * s),
                                      r: Double.random(in: 1.3...2.4) * s, life: Double.random(in: 0.7...1.3), alpha: 1,
                                      ang: Double(Int.random(in: 0..<3))))
            return
        case .fireflies:
            guard Double.random(in: 0...1) < 0.22 else { return }
            let at = CGPoint(x: Double.random(in: -50...50), y: Double.random(in: 8...110))
            particles.append(Particle(kind: .firefly, p: toScreen(at),
                                      v: CGVector(dx: Double.random(in: -8...8) * s, dy: Double.random(in: -4...10) * s),
                                      r: Double.random(in: 1.3...1.9) * s, life: Double.random(in: 2.5...4.0), alpha: 1,
                                      ang: Double.random(in: 0..<6.28)))
            return
        case .smoke, .sparks:
            break
        }
        if motes == .sparks && Bool.random() {
            particles.append(Particle(kind: .spark, p: toScreen(tip),
                                      v: CGVector(dx: (Double.random(in: -8...8) + pose.wind * 10) * s,
                                                  dy: Double.random(in: 18...38) * s),
                                      r: Double.random(in: 0.7...1.3) * s, life: Double.random(in: 0.7...1.3), alpha: 1))
            return
        }
        particles.append(Particle(kind: .smoke, p: toScreen(tip),
                                  v: CGVector(dx: (Double.random(in: -6...6) + pose.wind * 10) * s,
                                              dy: Double.random(in: 6...16) * s),
                                  r: Double.random(in: 1.0...2.2) * s, grow: 1.6 * s,
                                  life: Double.random(in: 1.0...1.8), alpha: style.smokeAlpha))
    }

    /// The whoosh: streaks circling the portal, spiralling in (vanish) or out (appear).
    private func spawnSwirl(inward: Bool) {
        let s = Double(scale)
        let centre = CGPoint(x: pos.x, y: pos.y)
        for _ in 0..<2 {
            particles.append(Particle(kind: .swirl, p: centre, r: Double.random(in: 1.0...2.2) * s,
                                      life: Double.random(in: 0.35...0.6), alpha: 0.85,
                                      ang: Double.random(in: 0..<(2 * .pi)),
                                      rad: (inward ? Double.random(in: 34...54) : Double.random(in: 4...12)) * s,
                                      angVel: Double.random(in: 7...11) * (Bool.random() ? 1 : 1),
                                      radVel: (inward ? -75 : 85) * s, lift: Double.random(in: 0...14) * s))
        }
    }

    private func spawnDust(_ n: Int) {
        let s = Double(scale)
        for i in 0..<n {
            let side: Double = i % 2 == 0 ? 1 : -1
            particles.append(Particle(kind: .dust, p: toScreen(CGPoint(x: side * Double.random(in: 10...30), y: 2)),
                                      v: CGVector(dx: side * Double.random(in: 25...70) * s, dy: Double.random(in: 5...25) * s),
                                      r: Double.random(in: 2...3.5) * s, grow: 4 * s,
                                      life: Double.random(in: 0.5...0.9), alpha: 0.35))
        }
    }

    private func spawnZ() {
        let s = Double(scale)
        let g = renderer.geometry(pose)
        particles.append(Particle(kind: .z, p: toScreen(CGPoint(x: 14, y: g.shoulderY + 30)),
                                  v: CGVector(dx: 9 * s, dy: 15 * s), r: 9 * s, grow: 3 * s, life: 2.6, alpha: 0.9))
    }

    private func updateParticles(_ dt: Double) {
        let s = Double(scale)
        for i in particles.indices {
            particles[i].age += dt
            switch particles[i].kind {
            case .smoke, .dust, .steam:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
                particles[i].r = max(0.3, particles[i].r + particles[i].grow * dt)
                let damp = CGFloat(pow(0.55, dt))
                particles[i].v.dx *= damp
                particles[i].v.dy = particles[i].v.dy * damp + CGFloat(4 * s * dt)
            case .spark:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt) + CGFloat(sin(particles[i].age * 9) * 0.3 * s)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
            case .z:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt) + CGFloat(sin(particles[i].age * 3) * 0.25 * s)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
                particles[i].r += particles[i].grow * dt
            case .swirl:
                particles[i].ang += particles[i].angVel * dt
                particles[i].rad = max(0, particles[i].rad + particles[i].radVel * dt)
                particles[i].lift += 26 * s * dt
            case .icon:
                particles[i].ang += particles[i].angVel * dt
                let k = min(1, particles[i].age / particles[i].life)
                particles[i].rad = particles[i].rad0 * (1 - k) * (1 - k * 0.15)
            case .flake:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt) + CGFloat(sin(particles[i].age * 2.2 + particles[i].ang * 6) * 0.35 * s)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
                particles[i].ang += dt * 1.4
            case .pixel:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
            case .glyph:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt) + CGFloat(sin(particles[i].age * 2.6 + particles[i].ang) * 0.3 * s)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
                particles[i].v.dx *= CGFloat(pow(0.6, dt))
                particles[i].v.dy *= CGFloat(pow(0.8, dt))
            case .floater:
                particles[i].p.x += particles[i].v.dx * CGFloat(dt)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
                particles[i].v.dx *= CGFloat(pow(0.2, dt))
                particles[i].v.dy *= CGFloat(pow(0.3, dt))
            case .firefly:
                let a = particles[i].age, ph = particles[i].ang
                particles[i].v.dx += CGFloat(sin(a * 1.7 + ph) * 14 * s * dt)
                particles[i].v.dy += CGFloat(cos(a * 1.3 + ph) * 14 * s * dt)
                particles[i].v.dx *= CGFloat(pow(0.6, dt))
                particles[i].v.dy *= CGFloat(pow(0.6, dt))
                particles[i].p.x += particles[i].v.dx * CGFloat(dt)
                particles[i].p.y += particles[i].v.dy * CGFloat(dt)
            }
        }
        particles.removeAll { $0.age >= $0.life }
        if particles.count > 400 { particles.removeFirst(particles.count - 400) }
    }

    // MARK: Drawing

    /// A symbol or a "+N", in its colour with a dark edge so it shows on any background.
    static func drawGlyph(_ pt: Particle, at c: CGPoint, alpha: Double) {
        guard let text = pt.text, alpha > 0.01 else { return }
        let size = CGFloat(pt.r)
        let number = pt.amount > 0
        var font = NSFont.systemFont(ofSize: size, weight: number ? .heavy : .bold)
        if number, let d = font.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { font = f }
        let fill = (pt.color.flatMap { NSColor(cgColor: $0) } ?? .white).withAlphaComponent(CGFloat(alpha))
        let str = NSAttributedString(string: text, attributes: [
            .font: font,
            .foregroundColor: fill,
            .strokeColor: NSColor(white: 0.06, alpha: CGFloat(alpha * (number ? 0.95 : 0.7))),
            .strokeWidth: number ? -5 : -3,
        ])
        let sz = str.size()
        str.draw(at: CGPoint(x: c.x - sz.width / 2, y: c.y - sz.height / 2))
    }

    static let fireflyGlow = makeGradient([(0, rgb(0.85, 1.0, 0.35, 0.85)), (1, rgb(0.6, 1.0, 0.2, 0))])

    /// Draws everything into a view whose bottom-left corner sits at `origin` on screen.
    func draw(in ctx: CGContext, origin o: CGPoint, canvas: CGRect = .null) -> Silhouette {
        let feet = CGPoint(x: pos.x - o.x, y: pos.y + CGFloat(hover) * scale - o.y)
        func v(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x - o.x, y: p.y - o.y) }
        let edge = clipY.map { $0 - o.y }
        ctx.saveGState()
        if let cut = bodyEdge { ctx.clip(to: CGRect(x: -1000, y: cut - o.y, width: 4000, height: 4000)) }
        pose.headOnly = bodyEdge != nil

        // Smoke and dust are batched into a few paths by opacity: one fill per bucket instead of one per puff.
        var puffs: [Int: CGMutablePath] = [:]
        for pt in particles where pt.kind == .smoke || pt.kind == .dust || pt.kind == .steam {
            let a = pt.alpha * (1 - pt.age / pt.life)
            let key = (pt.kind == .dust ? 100 : pt.kind == .steam ? 200 : 0) + min(9, Int(a * 10))
            let c = v(pt.p)
            let path = puffs[key] ?? CGMutablePath()
            path.addEllipse(in: CGRect(x: Double(c.x) - pt.r, y: Double(c.y) - pt.r, width: pt.r * 2, height: pt.r * 2))
            puffs[key] = path
        }
        for (key, path) in puffs {
            let a = CGFloat(key % 100) / 10 + 0.05
            ctx.setFillColor(key >= 200 ? gray(0.93, a) : key >= 100 ? gray(0.45, a) : withAlpha(style.smoke, a))
            ctx.addPath(path)
            ctx.fillPath()
        }

        for pt in particles {
            let fade = 1 - pt.age / pt.life
            switch pt.kind {
            case .smoke, .dust, .steam:
                break
            case .spark:
                let c = v(pt.p)
                let fl = 0.6 + 0.4 * sin(pt.age * 25)
                ctx.setFillColor(rgb(1.0, 0.62, 0.2, CGFloat(fade * fl)))
                ctx.fillEllipse(in: CGRect(x: Double(c.x) - pt.r, y: Double(c.y) - pt.r, width: pt.r * 2, height: pt.r * 2))
            case .swirl:
                let c = v(pt.p)
                let path = CGMutablePath()
                for j in 0...4 {
                    let a = pt.ang - Double(j) * 0.14
                    let q = CGPoint(x: Double(c.x) + cos(a) * pt.rad, y: Double(c.y) + sin(a) * pt.rad * 0.32 + pt.lift)
                    if j == 0 { path.move(to: q) } else { path.addLine(to: q) }
                }
                ctx.setLineCap(.round)
                ctx.addPath(path)
                ctx.setStrokeColor(withAlpha(style.portalRim, CGFloat(pt.alpha * fade)))
                ctx.setLineWidth(CGFloat(pt.r))
                ctx.strokePath()
            case .flake:
                // A tiny six-armed snowflake, with a faint dark edge so it shows on light backgrounds.
                let c = v(pt.p)
                let path = CGMutablePath()
                for k in 0..<3 {
                    let a = pt.ang + Double(k) * .pi / 3
                    path.move(to: CGPoint(x: Double(c.x) - cos(a) * pt.r, y: Double(c.y) - sin(a) * pt.r))
                    path.addLine(to: CGPoint(x: Double(c.x) + cos(a) * pt.r, y: Double(c.y) + sin(a) * pt.r))
                }
                let a = CGFloat(pt.alpha * min(1, fade * 2) * min(1, pt.age / 0.3))
                ctx.setLineCap(.round)
                ctx.addPath(path)
                ctx.setStrokeColor(rgb(0.2, 0.35, 0.55, a * 0.45))
                ctx.setLineWidth(CGFloat(1.5 * Double(scale)))
                ctx.strokePath()
                ctx.addPath(path)
                ctx.setStrokeColor(withAlpha(pt.color ?? style.smoke, a))
                ctx.setLineWidth(CGFloat(0.75 * Double(scale)))
                ctx.strokePath()
            case .pixel:
                let c = v(pt.p)
                let colors = [rgb(0.3, 1.0, 0.95), rgb(1.0, 0.25, 0.75), rgb(1, 1, 1)]
                let blink = sin(pt.age * 31 + pt.ang) > -0.4 ? 1.0 : 0.15
                ctx.setFillColor(withAlpha(colors[Int(pt.ang) % 3], CGFloat(fade * blink)))
                ctx.fill(CGRect(x: c.x.rounded(), y: c.y.rounded(), width: CGFloat(pt.r), height: CGFloat(pt.r)))
            case .firefly:
                let c = v(pt.p)
                let ease = min(1, pt.age / 0.5) * min(1, (pt.life - pt.age) / 0.6)
                let pulse = 0.25 + 0.75 * max(0, sin(pt.age * 2.4 + pt.ang))
                let a = CGFloat(ease * pulse)
                ctx.saveGState()
                ctx.setAlpha(a)
                ctx.drawRadialGradient(Pet.fireflyGlow, startCenter: c, startRadius: 0, endCenter: c,
                                       endRadius: CGFloat(pt.r * 3.2), options: [])
                ctx.restoreGState()
                ctx.setFillColor(rgb(1.0, 1.0, 0.75, a))
                ctx.fillEllipse(in: CGRect(x: Double(c.x) - pt.r * 0.45, y: Double(c.y) - pt.r * 0.45,
                                           width: pt.r * 0.9, height: pt.r * 0.9))
            case .glyph:
                Pet.drawGlyph(pt, at: v(pt.p), alpha: pt.alpha * min(1, (pt.life - pt.age) / 0.5) * min(1, pt.age / 0.2))
            default:
                break
            }
        }

        let sil = renderer.draw(in: ctx, pose: pose, feet: feet, scale: scale)

        for pt in particles {
            switch pt.kind {
            case .z:
                let fade = min(1, (pt.life - pt.age) / 0.6) * min(1, pt.age / 0.3)
                let font = NSFont(name: "Noteworthy-Bold", size: CGFloat(pt.r)) ?? NSFont.boldSystemFont(ofSize: CGFloat(pt.r))
                let str = NSAttributedString(string: "z", attributes: [
                    .font: font,
                    .foregroundColor: NSColor(white: 0.05, alpha: CGFloat(fade)),
                    .strokeColor: NSColor(white: 1, alpha: CGFloat(fade * 0.9)),
                    .strokeWidth: -4,
                ])
                str.draw(at: v(pt.p))
            case .icon:
                guard let img = pt.image else { continue }
                let k = min(1, pt.age / pt.life)
                let c = v(pt.p)
                let q = CGPoint(x: Double(c.x) + cos(pt.ang) * pt.rad, y: Double(c.y) + sin(pt.ang) * pt.rad * 0.6)
                let size = pt.r * (1 - 0.8 * k)
                img.draw(in: CGRect(x: Double(q.x) - size / 2, y: Double(q.y) - size / 2, width: size, height: size),
                         from: .zero, operation: .sourceOver, fraction: CGFloat(1 - 0.4 * k))
            case .floater:
                Pet.drawGlyph(pt, at: v(pt.p), alpha: pt.alpha * min(1, (pt.life - pt.age) / 0.45) * min(1, pt.age / 0.1))
            default:
                break
            }
        }

        ctx.restoreGState()

        if let fp = focusProgress {
            let a = renderer.emoteAnchor(pose)
            var c = inView(CGPoint(x: a.x - 12, y: a.y + 16), feet: feet)
            if let edge { c = CGPoint(x: feet.x - 34 * scale, y: edge + 14 * scale) }     // no room above: beside the hood
            let r = 7.5 * scale
            ctx.setLineCap(.round)
            ctx.setLineWidth(3.4 * scale)
            ctx.setStrokeColor(gray(0.05, 0.6))
            ctx.addArc(center: c, radius: r, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            ctx.strokePath()
            ctx.setLineWidth(2.2 * scale)
            ctx.setStrokeColor(gray(1, 0.55))
            ctx.addArc(center: c, radius: r, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
            ctx.strokePath()
            ctx.setStrokeColor(withAlpha(style.portalRim, 1))
            ctx.addArc(center: c, radius: r, startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * CGFloat(fp), clockwise: true)
            ctx.strokePath()
        }

        if let e = emote {
            var anchor = inView(renderer.emoteAnchor(pose), feet: feet)
            if pose.rotation > 2 { anchor = inView(CGPoint(x: 0, y: -8), feet: feet) }   // hanging: bubble by the feet
            if let edge { anchor = CGPoint(x: feet.x + 8 * scale, y: edge - 4 * scale) } // over the menu bar: hangs below
            else { anchor.y += CGFloat(e.age * 4) * scale }
            let t = min(1, e.age / 0.18)
            let pop = CGFloat(1 + 2.2 * pow(t - 1, 3) + 1.2 * pow(t - 1, 2))   // ease-out-back
            let alpha = CGFloat(min(1, (e.life - e.age) / 0.35))
            var room = canvas
            if !canvas.isNull, let scr = Pet.screen(containing: CGPoint(x: pos.x, y: max(pos.y, 0) + 40)) {
                room = canvas.intersection(scr.frame.offsetBy(dx: -o.x, dy: -o.y))
                if room.isNull { room = canvas }
            }
            drawBubble(ctx, text: e.text, anchor: anchor, scale: scale, alpha: alpha, pop: max(0.01, pop), within: room,
                       below: edge != nil, tint: bubbleTint, shown: e.shown)
        }
        return sil
    }
}
