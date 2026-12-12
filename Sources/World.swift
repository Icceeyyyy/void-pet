import Cocoa
import IOKit.ps

/// Shared services every Void (and its clones) can use.
final class World {
    let windows = WindowTracker()
    let sound = SoundBank()
}

// MARK: - Windows

struct WinInfo {
    let id: CGWindowID
    let frame: CGRect      // AppKit coordinates (origin bottom-left of the primary screen)
    let owner: String
    let pid: pid_t
}

/// A window top edge Void can stand on.
struct Platform {
    var id: CGWindowID
    var frame: CGRect
    var y: CGFloat
    var minX: CGFloat
    var maxX: CGFloat
}

/// Reads other apps' window positions from the window server. Bounds need no permission.
final class WindowTracker {
    private(set) var windows: [WinInfo] = []   // front to back
    /// Ordinary windows front to back, Void's own included (it joins them while peeking).
    private(set) var stack: [Int] = []
    private var last = -1.0
    private let ownPID = ProcessInfo.processInfo.processIdentifier

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    /// Window-server bounds use a top-left origin; flip them into AppKit coordinates.
    static func cocoaRect(_ b: CGRect) -> CGRect {
        CGRect(x: b.minX, y: primaryHeight - b.maxY, width: b.width, height: b.height)
    }

    func refresh(now: Double, force: Bool = false, every: Double = 0.25) {
        guard force || now - last >= every else { return }
        last = now
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return }
        var out: [WinInfo] = []
        stack = raw.filter { ($0[kCGWindowLayer as String] as? Int) == 0 }.compactMap { $0[kCGWindowNumber as String] as? Int }
        for w in raw {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                  let num = w[kCGWindowNumber as String] as? Int,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bd) else { continue }
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1
            guard alpha > 0.05, rect.width >= 140, rect.height >= 90 else { continue }
            out.append(WinInfo(id: CGWindowID(num), frame: Self.cocoaRect(rect),
                               owner: w[kCGWindowOwnerName as String] as? String ?? "", pid: pid))
        }
        windows = out
    }

    private var bundleIDs: [pid_t: String] = [:]
    private var bundleIDsAt = Date.distantPast

    /// The app that owns a window. Going from window to app is the reliable direction: macOS reports process
    /// number -1 for some running apps (Discord, Steam…), so their windows can't be found by the app's number.
    func bundleID(of pid: pid_t) -> String? {
        if Date().timeIntervalSince(bundleIDsAt) > 120 { bundleIDs = [:]; bundleIDsAt = Date() }
        if let id = bundleIDs[pid] { return id }
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        if let id { bundleIDs[pid] = id }
        return id
    }

    /// The front window of an app, if it's big enough to peek over.
    func frontWindow(of app: String, minSize: CGSize) -> WinInfo? {
        guard let i = windows.firstIndex(where: { bundleID(of: $0.pid) == app && $0.frame.width >= minSize.width && $0.frame.height >= minSize.height })
        else { return nil }
        let main = windows[i]
        // Some browsers keep their toolbar in a separate strip on top: that strip is then the real top edge.
        return windows[..<i].first {
            $0.pid == main.pid && $0.frame.width >= main.frame.width * 0.8 && $0.frame.maxY > main.frame.maxY + 4
                && $0.frame.minY <= main.frame.maxY + 4
        } ?? main
    }

    func info(_ id: CGWindowID) -> WinInfo? { windows.first { $0.id == id } }

    /// Live frame of a single window (a cheap query); nil once it is closed, minimised or hidden.
    func frameOf(_ id: CGWindowID) -> CGRect? {
        guard let raw = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]],
              let w = raw.first,
              (w[kCGWindowIsOnscreen as String] as? Bool) == true,
              let bd = w[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bd) else { return nil }
        return Self.cocoaRect(rect)
    }

    /// Is point `p` hidden under some window that sits in front of window `id`?
    func covered(_ p: CGPoint, inFrontOf id: CGWindowID) -> Bool {
        for w in windows {
            if w.id == id { return false }
            if w.frame.contains(p) { return true }
        }
        return false
    }

    /// Window tops that have room above them for Void to stand.
    func platforms(scale: CGFloat) -> [Platform] {
        windows.compactMap { w -> Platform? in
            let top = w.frame.maxY
            guard let scr = NSScreen.screens.first(where: { $0.frame.contains(CGPoint(x: w.frame.midX, y: top - 2)) })
            else { return nil }
            guard top + 125 * scale <= scr.visibleFrame.maxY, top > scr.visibleFrame.minY + 60 * scale else { return nil }
            let minX = max(w.frame.minX, scr.frame.minX) + 18 * scale
            let maxX = min(w.frame.maxX, scr.frame.maxX) - 18 * scale
            guard maxX - minX > 40 * scale else { return nil }
            return Platform(id: w.id, frame: w.frame, y: top, minX: minX, maxX: maxX)
        }
    }

    /// Is our window directly under `target` in the stack? nil if either isn't in it.
    func isTucked(_ ours: Int, under target: CGWindowID) -> Bool? {
        guard let t = stack.firstIndex(of: Int(target)), let o = stack.firstIndex(of: ours) else { return nil }
        return o == t + 1
    }

    /// Is the window numbered `ours` ordered behind `target`? nil if either isn't on screen.
    static func isOrdered(_ ours: Int, behind target: CGWindowID) -> Bool? {
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        var iT: Int?, iO: Int?
        for (i, w) in raw.enumerated() {
            let n = w[kCGWindowNumber as String] as? Int
            if n == Int(target) { iT = i }
            if n == ours { iO = i }
        }
        guard let a = iT, let b = iO else { return nil }
        return b > a
    }
}

// MARK: - Battery

enum Battery {
    struct State { var level: Double; var onAC: Bool }

    /// nil on Macs without a battery.
    static func read() -> State? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d["Type"] as? String) == "InternalBattery",
                  let cur = d["Current Capacity"] as? Int,
                  let mx = d["Max Capacity"] as? Int, mx > 0 else { continue }
            return State(level: Double(cur) / Double(mx), onAC: (d["Power Source State"] as? String) == "AC Power")
        }
        return nil
    }
}

// MARK: - Activity

enum Activity {
    /// Seconds since the last keyboard / mouse input (no permission needed).
    static func idleSeconds() -> Double {
        let kinds: [CGEventType] = [.mouseMoved, .keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel, .flagsChanged]
        return kinds.map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 0
    }

    /// A key was pressed in the last couple of seconds: Void keeps what it wants to say for a pause.
    static var typing: Bool {
        let now = CACurrentMediaTime()
        if now - typingCheckedAt > 0.3 {
            typingCheckedAt = now
            typingNow = now < fakeTypingUntil
                || (!ignoreRealKeys && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) < typingPause)
        }
        return typingNow
    }
    /// How long the keyboard has to be still before Void speaks up.
    static let typingPause = 2.5
    /// Tests: act as if you were typing until then.
    static var fakeTypingUntil = 0.0 { didSet { typingCheckedAt = -1 } }
    /// Self-tests: ignore the real keyboard.
    static var ignoreRealKeys = false
    private static var typingCheckedAt = -1.0
    private static var typingNow = false
}

// MARK: - What app are you using?

enum AppKind {
    case video, code, design, music, chat, game, other

    static func of(_ app: NSRunningApplication) -> AppKind {
        let id = (app.bundleIdentifier ?? "").lowercased()
        let name = (app.localizedName ?? "").lowercased()
        func has(_ words: [String]) -> Bool { words.contains { id.contains($0) || name.contains($0) } }
        // Plex by its bundle id or exact name: "plex" is also inside "Perplexity".
        if has(["iina", "vlc", "quicktime", "com.apple.tv", "prime video", "netflix", "infuse", "tv.plex"]) || name == "plex" { return .video }
        if has(["xcode", "vscode", "visual studio", "cursor", "terminal", "iterm", "warp", "antigravity",
                "jetbrains", "sublime", "zed"]) { return .code }
        if has(["figma", "photoshop", "illustrator", "aftereffects", "after effects", "premiere", "cinema 4d",
                "cinema4d", "lightroom", "adobe xd", "sketch", "affinity", "blender"]) { return .design }
        if has(["com.apple.music", "spotify", "garageband"]) { return .music }
        if has(["whatsapp", "discord", "telegram", "mobilesms", "messages", "slack", "signal"]) { return .chat }
        if has(["steam", "among us", "com.apple.chess"]) || isGame(app) { return .game }
        return .other
    }

    private static var gameCache: [String: Bool] = [:]

    /// Games say so in their Info.plist (public.app-category.games, …-action-games, and so on).
    static func isGame(_ app: NSRunningApplication) -> Bool {
        let key = app.bundleIdentifier ?? app.bundleURL?.path ?? ""
        if let known = gameCache[key] { return known }
        let category = app.bundleURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String } ?? ""
        let game = category.lowercased().contains("games")
        if !key.isEmpty { gameCache[key] = game }
        return game
    }
}
