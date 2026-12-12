import Cocoa
import CoreMediaIO
import CoreAudio
import EventKit
import Network
import IOKit.pwr_mgt

// MARK: - Shy mode

/// Decides when Void should get out of the way: video calls, presentations, and full-screen video and games.
/// Uses device "in use" flags only — Void never opens the camera or microphone itself.
/// Screen sharing can't be detected reliably, so it isn't covered (the hide shortcut is for that).
enum Shy {
    static let callApps: Set<String> = ["us.zoom.xos", "com.apple.FaceTime", "com.microsoft.teams", "com.microsoft.teams2",
                                        "com.cisco.webexmeetingsapp", "Cisco-Systems.Spark", "com.skype.skype"]
    static let presentationApps: Set<String> = ["com.apple.iWork.Keynote", "com.microsoft.Powerpoint"]

    static func cameraInUse() -> Bool {
        var addr = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
                                             mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                             mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
        var size: UInt32 = 0
        let system = CMIOObjectID(kCMIOObjectSystemObject)
        guard CMIOObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == 0, size > 0 else { return false }
        var devices = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(system, &addr, 0, nil, size, &used, &devices) == 0 else { return false }
        for d in devices {
            var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeWildcard),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementWildcard))
            var running: UInt32 = 0
            var got: UInt32 = 0
            if CMIOObjectGetPropertyData(d, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &got, &running) == 0, running != 0 {
                return true
            }
        }
        return false
    }

    static func micInUse() -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr, dev != 0
        else { return false }
        var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }

    static func callAppRunning() -> Bool {
        NSWorkspace.shared.runningApplications.contains { callApps.contains($0.bundleIdentifier ?? "") }
    }

    /// Keynote or PowerPoint in front with a window covering a whole screen (slideshow mode).
    static func presenting() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication, presentationApps.contains(front.bundleIdentifier ?? "")
        else { return false }
        // The whole screen, as before: Keynote or PowerPoint merely in full screen (stopping under the notch) is editing.
        return coversAScreen(front, wholeOnly: true)
    }

    /// Why Void should hide right now, if it should.
    static func reason() -> String? {
        if cameraInUse() { return "camera" }
        if micInUse() && callAppRunning() { return "call" }
        if presenting() { return "presenting" }
        return nil
    }

    // MARK: Full screen

    /// The app you're using fills a whole screen with a video ("video") or a game ("game"); nil otherwise.
    /// Other full-screen apps don't count: Void still peeks up over those.
    static func fullScreenPlay(_ app: NSRunningApplication? = NSWorkspace.shared.frontmostApplication) -> String? {
        guard let front = app, !front.isTerminated,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              coversAScreen(front) else { return nil }
        let kind = AppKind.of(front)
        if kind == .game { return "game" }
        if kind == .video || keepsDisplayAwake(front) { return "video" }
        return nil
    }

    /// The app fills a whole screen: native full screen, a slideshow, a borderless game.
    static func coversAScreen(_ app: NSRunningApplication, wholeOnly: Bool = false) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let own = ProcessInfo.processInfo.processIdentifier
        // Going from window to app is the reliable direction (some apps report no process number).
        var known: [Int32: Bool] = [:]
        func isApp(_ pid: Int32) -> Bool {
            if let k = known[pid] { return k }
            let k = pid == app.processIdentifier
                || (app.bundleIdentifier != nil && NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == app.bundleIdentifier)
            known[pid] = k
            return k
        }
        let wins = list.compactMap { w -> Win? in
            guard let r = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  let pid = w[kCGWindowOwnerPID as String] as? Int32 else { return nil }
            return Win(rect: r, layer: w[kCGWindowLayer as String] as? Int ?? 0, mine: isApp(pid), own: pid == own)
        }
        let screens = NSScreen.screens.map { Screen(frame: cgFrame($0, top: top), safeTop: $0.safeAreaInsets.top) }
        return covers(wins, screens: screens, wholeOnly: wholeOnly)
    }

    /// A window as the full-screen check sees it: window-server coordinates (origin top left of the main screen),
    /// whether it belongs to the app being checked, and whether it's one of Void's own.
    struct Win { var rect: CGRect; var layer = 0; var mine = false; var own = false }
    /// A screen in window-server coordinates, and how far down its camera notch reaches (0 without one).
    struct Screen { var frame: CGRect; var safeTop: CGFloat = 0 }

    static func covers(_ wins: [Win], screens: [Screen], wholeOnly: Bool = false) -> Bool {
        for s in screens {
            guard let fit = fills(s, span(of: wins.filter(\.mine).map(\.rect), on: s.frame)) else { continue }
            if fit == .whole { return true }
            if wholeOnly { continue }
            // Starting below the menu bar, it could just be maximised (with the Dock hidden, a maximised window is
            // exactly as big as a full-screen one). A full-screen Space shows nothing else on that screen, though.
            let others = wins.contains { o in
                !o.mine && !o.own && o.layer == 0 && o.rect.width >= 50 && o.rect.height >= 50 && o.rect.intersects(s.frame)
            }
            if !others { return true }
        }
        return false
    }

    /// The app's full-width windows on screen `f`, joined into one block up from the bottom edge. A browser in full
    /// screen with its toolbar showing (Chrome and others) draws the tabs and toolbar as separate windows above the page,
    /// so it's only all of them together that fill the screen.
    static func span(of rects: [CGRect], on f: CGRect) -> CGRect? {
        let near = { (a: CGFloat, b: CGFloat) in abs(a - b) < 2 }
        let rows = rects.filter { near($0.minX, f.minX) && near($0.width, f.width) && $0.minY >= f.minY - 2 && $0.maxY <= f.maxY + 2 }
        guard let bottom = rows.filter({ near($0.maxY, f.maxY) }).min(by: { $0.minY < $1.minY }) else { return nil }
        var minY = bottom.minY
        var grew = true
        while grew {
            grew = false
            for r in rows where r.minY < minY && r.maxY >= minY - 2 { minY = r.minY; grew = true }
        }
        return CGRect(x: f.minX, y: minY, width: f.width, height: bottom.maxY - minY)
    }

    enum Fit { case whole, belowTop }

    static func cgFrame(_ s: NSScreen, top: CGFloat) -> CGRect {
        CGRect(x: s.frame.minX, y: top - s.frame.maxY, width: s.frame.width, height: s.frame.height)
    }

    /// Does `r` fill screen `s`? Full width and down to the bottom edge, with its top at the screen's top (.whole) or
    /// just under the menu bar (.belowTop), where full-screen apps stop on a screen with a camera notch (on a
    /// notched MacBook the window starts 33 points down).
    static func fills(_ s: Screen, _ r: CGRect?) -> Fit? {
        guard let r else { return nil }
        let f = s.frame
        let near = { (a: CGFloat, b: CGFloat) in abs(a - b) < 2 }
        guard near(r.minX, f.minX), near(r.width, f.width), near(r.maxY, f.maxY), r.minY >= f.minY - 2 else { return nil }
        if r.minY <= f.minY + 2 { return .whole }
        return r.minY <= f.minY + max(s.safeTop, 24) + 3 ? .belowTop : nil
    }

    /// One display-sleep hold, as the power manager lists it.
    struct Hold { let pid: Int32; let process: String; let name: String }

    /// Everything keeping the display awake right now (videos playing, mostly; also tools like caffeinate).
    static func displayHolds() -> [Hold] {
        var out: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&out) == kIOReturnSuccess,
              let all = out?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return [] }
        var holds: [Hold] = []
        for (pid, list) in all {
            for a in list {
                let type = a["AssertType"] as? String ?? ""
                guard type == "PreventUserIdleDisplaySleep" || type == "NoDisplaySleepAssertion" else { continue }
                holds.append(Hold(pid: pid.int32Value, process: a["Process Name"] as? String ?? "", name: a["AssertName"] as? String ?? ""))
            }
        }
        return holds
    }

    /// Is the app (or one of its helpers) keeping the display awake? That's what a playing video does.
    static func keepsDisplayAwake(_ app: NSRunningApplication) -> Bool {
        isPlaying(app: app.localizedName ?? "", pid: app.processIdentifier, webKit: usesWebKitProcesses(app), holds: displayHolds())
    }

    /// Browsers built on WebKit play media in WebKit's shared processes rather than their own.
    static func usesWebKitProcesses(_ app: NSRunningApplication) -> Bool {
        let id = (app.bundleIdentifier ?? "").lowercased()
        return ["safari", "kagi", "duckduckgo"].contains { id.contains($0) }
    }

    /// Browsers hold the display from a helper (for example "Google Chrome Helper"); Safari and other
    /// WebKit browsers from WebKit's own processes, which only hold it for media. A WebKit hold only counts when
    /// the app in front is such a browser: otherwise a tab playing elsewhere would hide Void over full-screen Xcode.
    static func isPlaying(app name: String, pid: Int32, webKit: Bool = false, holds: [Hold]) -> Bool {
        let app = name.lowercased()
        return holds.contains { h in
            let p = h.process.lowercased()
            return h.pid == pid || (!app.isEmpty && (p == app || p.hasPrefix(app + " "))) || (webKit && h.process.contains("WebKit"))
        }
    }
}

// MARK: - Meetings

/// Warns a few minutes before calendar events. Opt-in: asks for Calendar access when switched on.
final class Meetings {
    private let store = EKEventStore()
    private var warned: Set<String> = []

    static var authorized: Bool {
        let s = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return s == .fullAccess }
        return s == .authorized
    }

    func requestAccess(_ done: @escaping (Bool) -> Void) {
        let finish: (Bool) -> Void = { ok in DispatchQueue.main.async { done(ok) } }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { ok, _ in finish(ok) }
        } else {
            store.requestAccess(to: .event) { ok, _ in finish(ok) }
        }
    }

    /// The next event starting in about five minutes that hasn't been announced yet.
    func dueSoon(now: Date = Date()) -> EKEvent? {
        guard Meetings.authorized else { return nil }
        let pred = store.predicateForEvents(withStart: now.addingTimeInterval(3 * 60), end: now.addingTimeInterval(6 * 60), calendars: nil)
        let events = store.events(matching: pred).filter { ev in
            guard !ev.isAllDay, let start = ev.startDate else { return false }
            let lead = start.timeIntervalSince(now)
            return lead > 3.5 * 60 && lead <= 5.5 * 60 && ev.status != .canceled
        }
        for ev in events.sorted(by: { $0.startDate < $1.startDate }) {
            let key = (ev.eventIdentifier ?? ev.title ?? "") + "\(ev.startDate.timeIntervalSince1970)"
            if !warned.contains(key) {
                warned.insert(key)
                return ev
            }
        }
        return nil
    }
}

// MARK: - Mac health

final class Health {
    private var prev: host_cpu_load_info?
    private(set) var online = true
    var onNetworkChange: ((Bool) -> Void)?
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            DispatchQueue.main.async {
                guard let self, ok != self.online else { return }
                self.online = ok
                self.onNetworkChange?(ok)
            }
        }
        monitor.start(queue: DispatchQueue(label: "void.network"))
    }

    /// Fraction of all CPU cores in use since the last call (0…1).
    func cpuUsage() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        defer { prev = info }
        guard let p = prev else { return nil }
        let user = Double(info.cpu_ticks.0 &- p.cpu_ticks.0), sys = Double(info.cpu_ticks.1 &- p.cpu_ticks.1)
        let idle = Double(info.cpu_ticks.2 &- p.cpu_ticks.2), nice = Double(info.cpu_ticks.3 &- p.cpu_ticks.3)
        let total = user + sys + idle + nice
        return total > 0 ? (user + sys + nice) / total : nil
    }

    /// Free space on the startup disk, as a fraction and in bytes.
    func disk() -> (fraction: Double, free: Int64)? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity, total > 0 else { return nil }
        return (Double(free) / Double(total), free)
    }
}

// MARK: - Screenshots

/// Catches new screenshots in the folder macOS saves them to (Desktop unless you changed it).
/// Opt-in. Only screenshots taken after it's switched on are touched; they're recognised by the
/// marker macOS attaches to every screenshot file, not by their name.
final class ScreenshotCatcher {
    var onCatch: ((URL) -> Void)?
    private var source: DispatchSourceFileSystemObject?
    private var since = Date()
    private var seen: Set<String> = []

    static var folder: URL {
        let raw = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        let path = (raw.map { ($0 as NSString).expandingTildeInPath }) ?? (NSHomeDirectory() + "/Desktop")
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    var isRunning: Bool { source != nil }

    @discardableResult
    func start() -> Bool {
        stop()
        since = Date()
        seen = []
        let fd = open(ScreenshotCatcher.folder.path, O_EVTONLY)
        guard fd >= 0 else { return false }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename], queue: .main)
        src.setEventHandler { [weak self] in
            // macOS writes the file a moment after the thumbnail appears; look again shortly.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { self?.scan() }
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
        return true
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scan() {
        let folder = ScreenshotCatcher.folder
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey],
                                                                       options: [.skipsHiddenFiles]) else { return }
        for f in files where !seen.contains(f.path) {
            guard let created = try? f.resourceValues(forKeys: [.creationDateKey]).creationDate, created >= since,
                  ScreenshotCatcher.isScreenshot(f) else { continue }
            seen.insert(f.path)
            onCatch?(f)
        }
    }

    static func isScreenshot(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }
}
