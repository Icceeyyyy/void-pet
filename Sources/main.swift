import Cocoa
import AVFoundation
import Carbon.HIToolbox
import Quartz
import CryptoKit
import Network

// MARK: - Sprite (one Void or clone, with its own window)

final class Sprite {
    let pet: Pet
    let panel: NSPanel
    let view: PetView
    var orderedBehind: CGWindowID?
    var reorderAt = 0.0
    var tuckAt = 0.0
    var verifyAt = 0.0

    init(pet: Pet, panel: NSPanel, view: PetView) {
        self.pet = pet
        self.panel = panel
        self.view = view
    }
}

/// macOS pushes windows down from under the menu bar; Void's is mostly empty and must sit exactly where it's put.
final class PetPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

// MARK: - View

final class PetView: NSView, NSDraggingSource {
    weak var controller: AppController?
    weak var sprite: Sprite?
    var hitPath: Silhouette?
    private(set) var isTracking = false
    private var downPoint = CGPoint.zero
    private var didDrag = false

    override var isFlipped: Bool { false }
    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Void draws each frame into its own bitmap and hands it to the layer. AppKit's usual path
    // (record a display list, rasterise it again on worker threads) cost ~5× more CPU.
    private var bitmap: CGContext?
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func renderFrame() {
        guard let sprite, let win = window else { return }
        let scale = win.backingScaleFactor
        let w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        guard w > 0, h > 0 else { return }
        if bitmap == nil || bitmap!.width != w || bitmap!.height != h {
            bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                               space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        }
        guard let ctx = bitmap else { return }
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        hitPath = sprite.pet.draw(in: ctx, origin: win.frame.origin, canvas: bounds)
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
        layer?.contentsScale = scale
        layer?.contents = ctx.makeImage()
    }

    // Mouse

    /// Clicking the hood must not raise Void in front of the window it's hiding behind.
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { sprite?.pet.behindWindow != nil }

    override func mouseDown(with event: NSEvent) {
        if let sprite, sprite.pet.behindWindow != nil {
            NSApp.preventWindowOrdering()
            sprite.reorderAt = 0
        }
        isTracking = true
        didDrag = false
        downPoint = NSEvent.mouseLocation
    }

    /// Forget a press whose release we'll never see (the controller calls this once the button is up).
    func cancelTracking() {
        isTracking = false
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        // Only a drag that began with a click on Void picks it up. While a file from another app is
        // dragged over Void, macOS can send drag events here without any mouseDown: ignore those,
        // or Void would latch onto the cursor and never get the matching mouseUp.
        guard isTracking, !didDrag, let sprite else { return }
        if controller?.fileDragInProgress == true {
            NSLog("Void: ignored a stray drag event while a file was being dragged")
            return
        }
        let m = NSEvent.mouseLocation
        // A hood is easily nudged while clicking, so pulling it out takes a real drag.
        guard hypot(m.x - downPoint.x, m.y - downPoint.y) > (sprite.pet.perching ? 14 : 4) else { return }
        didDrag = true
        // ⌘-drag pulls the last kept file back out of Void.
        if event.modifierFlags.contains(.command), !sprite.pet.isClone, let file = Pocket.items().first {
            let item = NSDraggingItem(pasteboardWriter: file as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: file.path)
            let p = convert(event.locationInWindow, from: nil)
            item.setDraggingFrame(CGRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48), contents: icon)
            beginDraggingSession(with: [item], event: event, source: self)
            sprite.pet.say("here.")
            isTracking = false
            return
        }
        sprite.pet.grab(at: downPoint)
    }

    override func mouseUp(with event: NSEvent) {
        isTracking = false
        guard let pet = sprite?.pet else { return }
        if didDrag {
            pet.release()
            if !pet.isClone && !pet.isVisitor { controller?.tourHeard(.dragged) }
        } else if event.clickCount >= 2 {
            pet.doubleClick()
        } else if !pet.isClone, controller?.takeBunchOffer() == true {
            // Copied the bunch of files instead of a poke.
        } else {
            pet.poke()
        }
        didDrag = false
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let c = controller else { return }
        if let pet = sprite?.pet, !pet.isClone, !pet.isVisitor { c.tourHeard(.menuOpened) }
        let menu = NSMenu()
        c.populate(menu)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    // Dragging files out

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    // Dropping files in

    /// A file pulled out of Void with ⌘-drag shouldn't be swallowed straight back in.
    private func isOwnDrag(_ sender: NSDraggingInfo) -> Bool { sender.draggingSource is PetView }

    /// Files: plain = keep, ⌥ = devour, ⇧ = digest, ⌃ = send over Wi-Fi. Text with no files = a note.
    private func dropMode(_ sender: NSDraggingInfo) -> DropMode {
        let hasFiles = sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self],
                                                               options: [.urlReadingFileURLsOnly: true])
        guard hasFiles else { return .note }
        let flags = NSEvent.modifierFlags
        if flags.contains(.control) { return .send }
        if flags.contains(.option) { return .devour }
        if flags.contains(.shift) { return .digest }
        return .keep
    }

    private func dropOp(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !isOwnDrag(sender) else { return [] }
        let mode = dropMode(sender)
        sprite?.pet.setFileHover(true, mode: mode)
        // Only offer an operation the source allows (e.g. Finder limits ⌥-drags to "copy"),
        // or the drop is refused. Void does the actual work itself either way.
        let mask = sender.draggingSourceOperationMask
        let prefs: [NSDragOperation] = mode == .devour ? [.generic, .copy, .link, .move] : [.copy, .generic, .link, .move]
        return prefs.first { mask.contains($0) } ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        NSLog("Void: drag entered")
        return dropOp(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { dropOp(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { sprite?.pet.setFileHover(false) }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { !isOwnDrag(sender) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        sprite?.pet.setFileHover(false)
        guard !isOwnDrag(sender), let win = window else { return false }
        let mode = dropMode(sender)
        let pb = sender.draggingPasteboard
        let p = sender.draggingLocation
        let screenPoint = CGPoint(x: win.frame.minX + p.x, y: win.frame.minY + p.y)
        if mode == .note {
            guard let text = pb.string(forType: .string), !text.isEmpty else { return false }
            NSLog("Void: text dropped (\(text.count) characters)")
            DispatchQueue.main.async { [weak self] in self?.controller?.addNote(text) }
            return true
        }
        let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        NSLog("Void: drop with \(urls.count) file(s), mode=\(mode)")
        guard !urls.isEmpty else { return false }
        DispatchQueue.main.async { [weak self] in
            self?.controller?.handleDrop(urls, mode: mode, at: screenPoint)
        }
        return true
    }
}

/// A digest action and its files, carried by a menu item.
final class DigestJob: NSObject {
    let action: Digest.Action
    let urls: [URL]
    init(_ action: Digest.Action, _ urls: [URL]) {
        self.action = action
        self.urls = urls
    }
}

// MARK: - App

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate, NSPopoverDelegate {
    let world = World()
    private(set) var sprites: [Sprite] = []
    var main: Pet { sprites[0].pet }
    private var statusItem: NSStatusItem!
    /// The full menu, shown from the menu bar icon on a right-click (a plain click opens the mini dashboard).
    private let statusMenu = NSMenu()
    private var popover: NSPopover?
    private var popoverTimer: Timer?
    private var statusMenuOpens = 0
    private var statusMenuOpenedAt = 0.0
    private var statusMenuSeconds = 0.0
    /// When the popover last started closing: a click on the icon that closed it shouldn't open it again.
    private var popoverClosingAt = -100.0
    private var popoverLog: [String] = []
    private lazy var miniModel: DashboardModel = {
        let m = DashboardModel()
        m.app = self
        m.mini = true
        return m
    }()
    private var timer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var hidden = false
    private var skipCounter = 0
    private var style: Style = .ink
    /// 0 = Auto (follows the stage Void has earned); 1…4 = a stage you picked.
    private var stageMode = 0
    private var currentStage: Int { stageMode == 0 ? Progress.shared.earnedStage : stageMode }
    private var focusStart: Date?

    private var mouseWasDown = false
    private var dragBase = 0
    private var fileDragActive = false

    private var slowClock = 0.0
    private var batteryClock = 99.0
    private var activeSeconds = 0.0
    private var lastIdle = 0.0
    private var nextRestless = 90.0 * 60
    private var lastBattery: Battery.State?

    private var focusEnd: Date?

    // Shy mode, meetings, health, screenshots
    private var shyEnabled = true
    private var shyHidden = false
    /// When the reason to hide went away (Void comes back a little later).
    private var shyQuietSince: Date?
    /// Why Void is shy right now: "camera", "call", "presenting", "video" or "game".
    private var shyReason: String?
    /// The app playing the full-screen video or game Void is hiding from.
    private var shyApp: NSRunningApplication?
    /// Hide while a video or a game fills the screen.
    private var fullScreenShy = true
    /// Shortcuts that work from any app (Settings → Shortcuts).
    private let shortcuts = ShortcutStore()
    private let hotKeys = HotKeys()
    /// The shortcut being recorded on the dashboard: the others are let go meanwhile, so pressing one records it.
    private var recordingShortcut: ShortcutAction?
    private var recordMonitor: Any?
    /// Why the last keys pressed while recording weren't taken, by action.
    private var shortcutNotes: [ShortcutAction: String] = [:]
    /// "system", "light" or "dark": for the dashboard, menus and Void's panels.
    private var appearanceMode = UserDefaults.standard.string(forKey: "appearance") ?? "system"
    /// The first-run tour, while it runs.
    private var tour: TourState?
    /// Asking GitHub once a day for a newer Void (off until you turn it on).
    private var updatesAuto = UserDefaults.standard.bool(forKey: "updatesAuto")
    private var updateChecking = false
    /// The last answer: a newer release (kept until you have it), or why the check failed (this session only).
    private var updateNewer: ReleaseInfo? = {
        guard UpdateCheck.repo != nil, let d = UserDefaults.standard.data(forKey: "update.newer"), let r = try? JSONDecoder().decode(ReleaseInfo.self, from: d),
              UpdateCheck.compare(r.version, UpdateCheck.currentVersion) == .orderedDescending else { return nil }
        return r
    }()
    private var updateFailure: String?
    private let launchedAt = Date()
    /// Translate: waiting for you to highlight something, and the monitors that notice.
    private var translating = false
    /// Counts up whenever Translate starts or closes, so a late answer from an older one is ignored.
    private var translateRun = 0
    private var translateMonitors: [Any] = []
    private var translateDown = CGPoint.zero
    private var translateTimeout: DispatchWorkItem?
    /// Languages Apple's translation has downloaded here (looked up now and then, for the Settings card).
    private var translateOnDevice: [String] = []
    private lazy var translatePanel: TranslatePanel = {
        let p = TranslatePanel()
        p.model.onClose = { [weak self] in self?.closeTranslate() }
        p.model.onReplace = { [weak self] t in
            self?.closeTranslate()
            Highlight.paste(t)
        }
        p.model.onCopy = { [weak self] t in
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(t, forType: .string)
            self?.closeTranslate()
            if self?.hidden == false { self?.main.say("copied ✓", for: 2) }
        }
        return p
    }()
    /// Halloween bats, December snow, New Year fireworks and a greeting on those days.
    private var seasonalOn = UserDefaults.standard.object(forKey: "seasonal") as? Bool ?? true
    /// Void's icon in the Dock, with the running dot. Off: only the menu bar icon.
    private var showInDock = UserDefaults.standard.object(forKey: "dock") as? Bool ?? true
    private lazy var tourPanel = TourPanel()
    /// Hidden for a while: Void comes back by itself then.
    private var hiddenUntil: Date?
    /// A meeting heads-up that came while Void was out of sight.
    private var heldMeeting: (title: String, start: Date)?
    private let meetings = Meetings()
    private let appleReminders = AppleReminders()
    private var meetingsEnabled = false
    private let health = Health()
    private var healthEnabled = true
    private var hotChecks = 0
    private var lastHotSay = Date.distantPast
    private var lastDiskSay = Date.distantPast
    private let screenshots = ScreenshotCatcher()
    /// While set, a click on Void copies the bunch of files you just copied one after another.
    private var bunchOfferUntil: Date?
    private var screenshotsEnabled = false
    private var slowTicks = 0
    private let weather = WeatherOverlay()
    private var weatherEnabled = true
    private var nextWeather = Date().addingTimeInterval(Double.random(in: 1200...3600))
    private let voice = Voice()
    private var focusLength: TimeInterval = 1
    private var breakEnd: Date?

    /// Apps (bundle identifiers) whose window Void peeks over while you use them.
    private var perchApps: [String] = []
    private var perchCheckAt = 0.0
    private var perchCandidate: CGWindowID = 0
    private var perchSince = 0.0
    private let testFrontApp = ProcessInfo.processInfo.environment["VOID_FRONT_APP"]

    /// Pocket tidying: anything kept more than this many days ago is "old"; with auto tidy on, it goes to the Trash once a day.
    private var pocketTidyAge = 30
    private var pocketAutoTidy = false

    /// Level-ups, granted wishes and the like wait their turn here, so they don't talk over each other.
    private var announcements: [() -> Void] = []
    /// True while one of those is being said (so the dashboard shows it as news).
    private var announcing = false
    /// A build that isn't the installed Void (its own settings), where XP test actions are allowed.
    private let devBuild = Bundle.main.bundleIdentifier != "local.desktoppet.void"

    private let baseSize = CGSize(width: 300, height: 320)
    private let sizes: [(String, CGFloat)] = [("Small", 0.75), ("Medium", 1.0), ("Large", 1.4)]
    private lazy var dashboard = DashboardWindow(app: self)

    func applicationDidFinishLaunching(_ note: Notification) {
        // A test copy (its own bundle identifier) keeps its own Pocket, so digesting or receiving there never touches
        // the real one.
        if devBuild && Pocket.folderOverride == nil, let id = Bundle.main.bundleIdentifier {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            Pocket.folderOverride = base.appendingPathComponent("Void-test/\(id)/Pocket", isDirectory: true)
        }
        let d = UserDefaults.standard
        applyAppearance()
        style = Style.named(d.string(forKey: "style") ?? "frost")
        world.sound.enabled = d.object(forKey: "sounds") == nil ? true : d.bool(forKey: "sounds")

        stageMode = d.integer(forKey: "stageMode")
        let pet = Pet(style: style, stage: currentStage)
        pet.onEvent = { [weak self] e in self?.record(e) }
        pet.onSay = { [weak self] text in
            guard let self else { return }
            self.speak(text)
            self.dashboard.heard(text, news: self.announcing)
        }
        pet.world = world
        if d.object(forKey: "scale") != nil { pet.scale = CGFloat(d.double(forKey: "scale")) }
        pet.followCursor = d.bool(forKey: "followCursor")
        pet.climbWindows = d.object(forKey: "climb") == nil ? true : d.bool(forKey: "climb")
        pet.chattiness = Pet.Chattiness(rawValue: d.object(forKey: "chattiness") == nil ? 1 : d.integer(forKey: "chattiness")) ?? .normal
        let scr = NSScreen.main ?? NSScreen.screens[0]
        pet.place(at: CGPoint(x: scr.visibleFrame.maxX - 220 * pet.scale, y: Pet.floorY(scr, scale: pet.scale)))
        sprites.append(makeSprite(pet, acceptsFiles: true))

        world.windows.refresh(now: CACurrentMediaTime(), force: true)
        pet.start(saying: greeting())
        makeStatusItem()
        installMainMenu()
        observeWorkspace()
        if shareEnabled { startSharing() }
        ClipboardHistory.shared.enabled = d.object(forKey: "clipboardHistory") == nil ? true : d.bool(forKey: "clipboardHistory")
        ClipboardHistory.shared.onBunch = { [weak self] n in self?.offerBunch(n) }
        Progress.shared.wishAllowed = { w in w.id != "gather" || ClipboardHistory.shared.enabled }
        // A brand-new Void has never started its levels: that's when the tour offers itself.
        let freshInstall = d.object(forKey: "evo.levelsSince") == nil
        if Progress.shared.startLevels() {
            announce("I'm level \(Progress.shared.level) now ✦", for: 3)
            announce("I have 3 wishes today · click my menu bar icon", for: 3.2)
        }
        applyRewards()
        if let g = Progress.shared.checkNewDay() { handle(g) }
        let clip = Timer(timeInterval: 0.5, repeats: true) { _ in ClipboardHistory.shared.poll() }
        RunLoop.main.add(clip, forMode: .common)
        // Slow checks run on their own timer so they keep going while Void is hidden.
        let slow = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.slowChecks(2) }
        RunLoop.main.add(slow, forMode: .common)
        shyEnabled = d.object(forKey: "shy") == nil ? true : d.bool(forKey: "shy")
        fullScreenShy = d.object(forKey: "fullScreenShy") == nil ? true : d.bool(forKey: "fullScreenShy")
        NoteBook.shared.reminders = appleReminders
        NoteBook.shared.syncToReminders = d.bool(forKey: "appleReminders") && appleReminders.authorized
        refreshTranslateLanguages()
        hotKeys.onPress = { [weak self] a in self?.shortcutPressed(a) }
        applyShortcuts()
        healthEnabled = d.object(forKey: "health") == nil ? true : d.bool(forKey: "health")
        meetingsEnabled = d.bool(forKey: "meetings") && Meetings.authorized
        screenshotsEnabled = d.bool(forKey: "screenshots")
        weatherEnabled = d.object(forKey: "weather") == nil ? true : d.bool(forKey: "weather")
        voice.enabled = d.bool(forKey: "voice")
        pocketTidyAge = d.object(forKey: "pocketTidyAge") == nil ? 30 : max(1, d.integer(forKey: "pocketTidyAge"))
        pocketAutoTidy = d.bool(forKey: "pocketAutoTidy")
        perchApps = d.stringArray(forKey: "perchApps") ?? []
        if screenshotsEnabled { screenshots.start() }
        screenshots.onCatch = { [weak self] url in self?.caughtScreenshot(url) }
        health.onNetworkChange = { [weak self] ok in
            guard let self, self.healthEnabled else { return }
            self.main.offline = !ok
            self.main.remark(ok ? "…back" : "…static")
        }

        let t = Timer(timeInterval: 1.0 / 60.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        startDebugScript()
        offerTour(freshInstall: freshInstall)
    }

    /// VOID_DEBUG=jump,peek,clones runs those behaviours on a schedule and logs Void's state.
    private func startDebugScript() {
        guard let spec = ProcessInfo.processInfo.environment["VOID_DEBUG"] else { return }
        var actions = spec.split(separator: ",").map(String.init)
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let sp = self.sprites[0]
            let order = sp.orderedBehind.flatMap { WindowTracker.isOrdered(sp.panel.windowNumber, behind: $0) }
            print("t=\(Int(CACurrentMediaTime())) \(self.main.debugState) panel=\(sp.panel.frame) level=\(sp.panel.level.rawValue) behindOK=\(order.map(String.init) ?? "-") sprites=\(self.sprites.count) visible=\(sp.panel.isVisible) alpha=\(sp.panel.alphaValue) drawn=\(sp.view.layer?.contents != nil) shy=\(self.shyHidden)/\(self.shyReason ?? "-") hidden=\(self.hidden) hotkey=\(self.hotKeys.isRegistered(.hide))")
            fflush(stdout)
        }
        let every = Double(ProcessInfo.processInfo.environment["VOID_DEBUG_EVERY"] ?? "") ?? 7
        Timer.scheduledTimer(withTimeInterval: every, repeats: true) { [weak self] _ in
            guard let self, !actions.isEmpty else { return }
            let a = actions.removeFirst()
            print(">> debug action:", a)
            switch a {
            case "focus":
                self.startFocus(minutes: 0.1)
            case "straydrag":
                // A drag event with no mouseDown before it, as happens while a file is dragged over Void.
                if let e = NSEvent.mouseEvent(with: .leftMouseDragged, location: CGPoint(x: 5, y: 5), modifierFlags: [],
                                              timestamp: 0, windowNumber: self.sprites[0].panel.windowNumber,
                                              context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                    self.sprites[0].view.mouseDragged(with: e)
                }
                print("   after stray drag event: held=\(self.main.isBeingDragged)")
            case "xp" where self.devBuild:
                // Earn enough XP to cross the next evolution threshold.
                let need = (Progress.shared.nextGoal?.xp ?? Progress.shared.xp) - Progress.shared.xp
                self.record(.focusMinute, times: max(1, need))
                print("   xp now \(Progress.shared.xp), earned stage \(Progress.shared.earnedStage), showing stage \(self.main.stage)")
            case "levelup" where self.devBuild:
                // Earn exactly enough XP for the next level.
                let pr = Progress.shared
                let need = (pr.levelProgress.map { $0.cost - $0.into }) ?? 1
                self.record(.focusMinute, times: need)
                print("   level \(pr.level), xp \(pr.xp), trail \(pr.equipped(.trail)), bubble \(pr.equipped(.bubble)), title \(pr.title)")
            case "wishes" where self.devBuild:
                // Grant today's wishes one by one.
                for w in Progress.shared.todayWishes where !w.done { self.record(w.wish.event, times: w.wish.target - w.progress) }
                print("   wishes: \(Progress.shared.todayWishes.map { "\($0.wish.id)=\($0.done)" }) streak \(Progress.shared.wishStreak) xp \(Progress.shared.xp)")
            case "poke":
                self.main.poke()
            case "hotkey":
                // The event macOS sends for the Hide or Show shortcut, through the real handler.
                print("   hotkey registered=\(self.hotKeys.isRegistered(.hide)) sent=\(HotKeys.sendTestEvent(.hide))")
            case "typing":
                Activity.fakeTypingUntil = CACurrentMediaTime() + 6
                print("   pretending to type for 6 s")
            case "remark":
                self.main.remark("who's that?")
                print("   remark: held=\(self.main.holdingRemark) said=\(self.main.emote?.text ?? "-")")
            case "hidehour":
                self.setHidden(true, for: 6)
                print("   hidden until \(self.hiddenUntil.map { "\($0)" } ?? "-")")
            case "shy":
                self.setShy(true)   // checkShy() should bring Void back by itself ~4 s later
            case "remind":
                self.addNote("in 5 s: test reminder")
            case let t where t.hasPrefix("talk:"):
                let text = String(t.dropFirst(5))
                print("   asking (\(Talk.shared.brain.name)) unavailable=\(Talk.shared.unavailable.map { "\($0)" } ?? "no")")
                let t0 = CACurrentMediaTime()
                self.askVoid(text)
                func report() {
                    if Talk.shared.busy { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { report() }; return }
                    print("   answered in \(String(format: "%.1f", CACurrentMediaTime() - t0)) s: \(self.main.emote?.text ?? "-") mode=\(self.main.debugState.split(separator: " ").first ?? "")")
                }
                report()
            case "talkbox":
                self.talk()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    print("   talk box visible=\(self.talkPanel.isVisible) key=\(self.talkPanel.isKeyWindow) frame=\(self.talkPanel.frame) void=\(self.main.pos)")
                    self.talkPanel.dismiss()      // don't keep the keyboard
                    print("   closed: listening=\(self.main.listening)")
                }
            case "keytest" where self.devBuild:
                // The Keychain round trip with a made-up value, in this copy's own Keychain entry; removed afterwards.
                let before = ClaudeKey.exists
                let saved = ClaudeKey.save("  not-a-real-key-\(Int.random(in: 1000...9999))\n")
                ClaudeKey.forgetCached()
                let back = ClaudeKey.read()
                print("   keychain service=\(ClaudeKey.service) existed=\(before) saved=\(saved) exists=\(ClaudeKey.exists) readBack=\(back?.hasPrefix("not-a-real-key-") == true) trimmed=\(back.map { !$0.hasPrefix(" ") && !$0.hasSuffix("\n") } ?? false)")
                ClaudeKey.remove()
                print("   removed: exists=\(ClaudeKey.exists) read=\(ClaudeKey.read() == nil ? "nil" : "still there")")
            case let t where t.hasPrefix("boxsay:") && self.devBuild:
                // Through the real box: open it if needed, type, press Return; then see what's left open.
                if !self.talkPanel.isVisible { self.talk() }
                let text = String(t.dropFirst(7))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    self.talkPanel.submitForTests(text)
                    print("   typed \"\(text)\": thinking=\(self.talkPanel.thinking) listening=\(self.main.listening)")
                    func report() {
                        if Talk.shared.busy { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { report() }; return }
                        print("   reply: \(self.main.emote?.text ?? "-") · box visible=\(self.talkPanel.isVisible) key=\(self.talkPanel.isKeyWindow) thinking=\(self.talkPanel.thinking)")
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                                // The box first: taking a picture can move the keyboard, which closes the box.
                                self.windowShot(self.talkPanel, to: "\(dir)/talk-box-\(self.talkTicket).png")
                                self.windowShot(self.sprites[0].panel, to: "\(dir)/talk-pet-\(self.talkTicket).png")
                            }
                        }
                    }
                    report()
                }
            case "notedump" where self.devBuild:
                let f = DateFormatter(); f.dateFormat = "EEE HH:mm"
                print("   notes: " + NoteBook.shared.notes.prefix(5).map { "\"\($0.text)\"" + ($0.due.map { " due " + f.string(from: $0) } ?? "") }.joined(separator: " | "))
                print("   focus=\(self.focusEnd.map { "\(Int($0.timeIntervalSinceNow / 60) + 1) min left" } ?? "off") weather=\(self.weather.active.map { "\($0)" } ?? "-") hidden=\(self.hidden) asleep=\(self.main.isSleeping)")
            case "panelshot" where self.devBuild:
                // A picture of the Accept panel (with made-up text), then it goes away.
                let panel = SharePanel(from: "Test Sender", what: ShareText.summary(["Holiday Film.mp4"], total: 2_400_000_000), code: "5806")
                panel.show(above: CGPoint(x: self.main.pos.x, y: self.main.pos.y + 150 * self.main.scale))
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] { self.windowShot(panel, to: "\(dir)/share-panel.png") }
                    panel.orderOut(nil)
                }
            case let t where t.hasPrefix("sendmenu:") && self.devBuild:
                // Through the real menu of nearby Voids: pick "To <VOID_SHARE_TO>" as a click would.
                let want = "To " + (ProcessInfo.processInfo.environment["VOID_SHARE_TO"] ?? "")
                if let menu = self.receiverMenu(for: [URL(fileURLWithPath: String(t.dropFirst(9)))]) {
                    print("   menu: \(menu.items.map { $0.isSeparatorItem ? "—" : $0.title })")
                    if let i = menu.items.firstIndex(where: { $0.title == want }) { menu.performActionForItem(at: i) } else { print("   no \(want) in the menu") }
                }
            case "sharestate":
                print("   away=\(self.main.isAway) mainVisible=\(self.sprites[0].panel.isVisible) visitor=\(self.visitor.map { "\($0.style.id)/\($0.stage)" } ?? "-") sprites=\(self.sprites.count)")
                print("   sharing=\(self.shareEnabled) name=\(self.shareIdentity.name) port=\(self.shareService?.port.map(String.init) ?? "-") peers=\(self.shareBrowser.peers.map(\.name)) denied=\(self.shareBrowser.denied) sending=\(self.sending != nil) receiving=\(self.receiving != nil)")
            case let t where t.hasPrefix("sendto:") && self.devBuild:
                // Send a file to the first Void found (VOID_SHARE_TO picks one by name).
                let path = String(t.dropFirst(7))
                let want = ProcessInfo.processInfo.environment["VOID_SHARE_TO"]
                if let peer = self.shareBrowser.peers.first(where: { want == nil || $0.name == want }) {
                    print("   sending \(path) to \(peer.name)")
                    self.startSend([URL(fileURLWithPath: path)], to: peer)
                } else {
                    print("   no Void found to send to (peers: \(self.shareBrowser.peers.map(\.name)), denied=\(self.shareBrowser.denied))")
                }
            case let t where t.hasPrefix("digesttest:") && self.devBuild:
                // The first digest offered for a file, through the same path as the menu.
                let url = URL(fileURLWithPath: String(t.dropFirst(11)))
                if let a = Digest.actions(for: [url]).first { print("   digesting with \(a)"); self.runDigest(a, [url]) } else { print("   nothing to digest") }
            case "wishstate":
                let pr = Progress.shared
                print("   wishes: \(pr.todayWishes.map { "\($0.wish.id) \($0.progress)/\($0.wish.target)\($0.done ? " ✓" : "")" }) · digested \(pr.count(.digested)) notes \(pr.count(.note)) reminders \(pr.count(.reminder))")
            case "menudump":
                // The menu as you'd see it (⌥ alternatives marked), and its submenus one level down.
                let m = NSMenu()
                self.populate(m)
                for it in m.items {
                    if it.isSeparatorItem { print("   ────"); continue }
                    let subs = it.submenu.map { " › [" + $0.items.map { $0.isSeparatorItem ? "—" : $0.title }.joined(separator: " | ") + "]" } ?? ""
                    print("   \(it.isAlternate ? "(⌥) " : "")\(it.title)\(it.keyEquivalent.isEmpty ? "" : "  ⌘" + it.keyEquivalent)\(it.isEnabled && it.action != nil || it.submenu != nil ? "" : "  (label)")\(subs)")
                }
                print("   rows: \(m.items.filter { !$0.isSeparatorItem && !$0.isAlternate }.count)")
            case "boxstate":
                print("   box visible=\(self.talkPanel.isVisible) key=\(self.talkPanel.isKeyWindow) frame=\(self.talkPanel.frame) listening=\(self.main.listening) void=\(self.main.pos) clipY=\(self.main.clipY.map { "\($0)" } ?? "-")")
            case "dashtalk":
                // The dashboard's Talk to Void button, with the dashboard open and in front.
                self.dashboard.show(section: .behaviour)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    self.dashboard.model.act { $0.dashTalk() }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                        print("   after Talk to Void: box visible=\(self.talkPanel.isVisible) key=\(self.talkPanel.isKeyWindow) dashboard open=\(self.dashboard.isOpen)")
                    }
                }
            case "fakekey" where self.devBuild:
                // A made-up key, so a Claude request goes out and is turned away (tests the network path for free).
                print("   saved made-up key=\(ClaudeKey.save("not-a-real-key-void-test")) exists=\(ClaudeKey.exists)")
            case "unkey" where self.devBuild:
                ClaudeKey.remove()
                print("   removed: exists=\(ClaudeKey.exists)")
            case "claudenokey" where self.devBuild:
                Talk.shared.brain = .claudeHaiku
                print("   brain=\(Talk.shared.brain.name) unavailable=\(Talk.shared.unavailable.map { "\($0)" } ?? "no")")
                self.talk()
                print("   said: \(self.main.emote?.text ?? "-")")
                Talk.shared.brain = .onDevice
            case "notepanel":
                self.newNote()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    print("   note box visible=\(self.notePanel.isVisible) key=\(self.notePanel.isKeyWindow)")
                    self.notePanel.orderOut(nil)
                }
            case "weather":
                self.startWeather(WeatherKind.forSkin(self.style.id), duration: 12)
            case "rain":
                self.startWeather(.rain, duration: 12)
            case "stuckgrab":
                // Held, but the button is already up (a mouseUp that never arrived).
                self.main.grab(at: NSEvent.mouseLocation)
                print("   forced hold with the button up: held=\(self.main.isBeingDragged)")
            default:
                if !self.dashDebug(a) { self.main.debugAction(a) }
            }
            fflush(stdout)
        }
    }

    private func greeting() -> String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "morning."
        case 12..<17: return "…"
        case 17..<22: return "evening."
        default: return "still up?"
        }
    }

    private func makeSprite(_ pet: Pet, acceptsFiles: Bool) -> Sprite {
        let view = PetView(frame: CGRect(origin: .zero, size: baseSize))
        let panel = PetPanel(contentRect: CGRect(origin: .zero, size: baseSize),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        // Plain 8-bit sRGB: on HDR displays macOS would otherwise pick a 16-bit float backing store,
        // which costs several times more CPU to draw and composite.
        panel.colorSpace = .sRGB
        panel.depthLimit = .twentyfourBitRGB
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.contentView = view
        let sprite = Sprite(pet: pet, panel: panel, view: view)
        view.controller = self
        view.sprite = sprite
        if acceptsFiles { view.registerForDraggedTypes([.fileURL, .string]) }
        layout(sprite)
        panel.orderFrontRegardless()
        return sprite
    }

    private func makeStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = AppController.menuIcon()
        statusItem.button?.imagePosition = .imageLeft
        statusItem.button?.toolTip = "Void: click for a quick look, right-click for the menu"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusMenu.delegate = self
    }

    @objc private func statusClicked(_ sender: Any?) { handleStatusClick(NSApp.currentEvent) }

    /// A plain click opens the mini dashboard; a right-click or Control-click opens the full menu.
    private func handleStatusClick(_ e: NSEvent?) {
        if e?.type == .rightMouseUp || e?.type == .rightMouseDown || e?.modifierFlags.contains(.control) == true {
            showStatusMenu()
        } else {
            togglePopover()
        }
    }

    func showStatusMenu() {
        popover?.performClose(nil)
        statusItem.menu = statusMenu
        statusItem.button?.performClick(nil)     // returns once the menu closes
        statusItem.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        statusMenuOpens += 1
        tourHeard(.menuOpened)
        statusMenuOpenedAt = CACurrentMediaTime()
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === statusMenu { statusMenuSeconds = CACurrentMediaTime() - statusMenuOpenedAt }
    }

    private func togglePopover() {
        if let p = popover, p.isShown { p.performClose(nil); return }
        // The mouse-down on the icon already closed it (it closes on any click outside); don't reopen on the mouse-up.
        if CACurrentMediaTime() - popoverClosingAt < 0.3 { return }
        showPopover()
        // If macOS takes you to another Space as Void becomes active (the dashboard is open there), open it there.
        afterSpaceChange { [weak self] in
            guard let self, self.popover?.isShown != true else { return }
            self.showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        let p = popover ?? makePopover()
        popover = p
        miniModel.refresh(force: true)
        p.appearance = NSApp.appearance
        // Shown first, under the icon on the Space you're on (a full-screen app's too), then Void becomes the active
        // app: with a window already here, macOS has no reason to move you to another Space.
        p.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        joinFullScreen(p)
        NSApp.activateCompat()
        p.contentViewController?.view.window?.makeKey()
        tourHeard(.dashboardOpened)
        // If macOS ever leaves it off screen, show the full menu instead, so a click never does nothing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, p.isShown, p.contentViewController?.view.window?.isVisible != true else { return }
            if self.devBuild { self.popoverLog.append("not visible: menu instead") }
            p.performClose(nil)
            self.showStatusMenu()
        }
        popoverTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.miniModel.refresh() }
        RunLoop.main.add(t, forMode: .common)
        popoverTimer = t
    }

    private func makePopover() -> NSPopover {
        let p = NSPopover()
        p.behavior = .transient
        p.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        p.contentViewController = MiniDashboard.controller(miniModel) { [weak self] in self?.popover?.performClose(nil) }
        p.delegate = self
        return p
    }

    func popoverWillShow(_ notification: Notification) { (notification.object as? NSPopover).map(joinFullScreen) }

    /// Over an app in full screen, macOS would put the popover on the desktop's Space, where you can't see it (and
    /// Void would look as if it ignored the click): let it show on any Space, full-screen ones included.
    private func joinFullScreen(_ p: NSPopover) {
        p.contentViewController?.view.window?.collectionBehavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
    }

    func popoverDidShow(_ notification: Notification) { if devBuild { popoverLog.append("shown") } }

    func popoverWillClose(_ notification: Notification) {
        popoverClosingAt = CACurrentMediaTime()
        if devBuild { popoverLog.append("closing") }
    }

    func popoverDidClose(_ notification: Notification) {
        if devBuild { popoverLog.append("closed") }
        popoverTimer?.invalidate()
        popoverTimer = nil
        // Hand the keyboard back to the app you were in, unless the popover opened the dashboard or a note.
        if !dashboard.isOpen && !notePanel.isVisible && !talkPanel.isVisible && NSApp.isActive { DispatchQueue.main.async { NSApp.deactivate() } }
    }

    private func observeWorkspace() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            guard let self, !self.hidden,
                  let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            if let id = app.bundleIdentifier, self.perchApps.contains(id) { return }   // off to peek over it instead
            self.main.react(to: AppKind.of(app))
        }
        // Switching apps or Spaces may mean a video or game just went full screen (or left it): check soon
        // rather than on the next slow check. The wait lets the full-screen animation finish.
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.checkShy(); self?.noteFullScreen() }
            }
        }
        nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.main.remark("…hi")
        }
        nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.main.goToSleep(auto: true)
        }
        nc.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main) { [weak self] _ in
            self?.main.say("bye.")
        }
    }

    private func layout(_ sp: Sprite) {
        let s = sp.pet.scale
        let size = CGSize(width: (baseSize.width * s).rounded(), height: (baseSize.height * s).rounded())
        // Feet sit 90 points from the window's centre, opposite the way Void's head points,
        // so the whole figure fits whether it stands, clings to a wall or hangs upside down.
        let rot = sp.pet.pose.rotation
        let feetInPanel = CGPoint(x: (150 + 90 * sin(rot)) * s, y: (160 - 90 * cos(rot)) * s)
        let feet = sp.pet.feetOnScreen
        let origin = CGPoint(x: (feet.x - feetInPanel.x).rounded(), y: (feet.y - feetInPanel.y).rounded())
        let frame = CGRect(origin: origin, size: size)
        if sp.panel.frame != frame { sp.panel.setFrame(frame, display: false) }
    }

    /// Peeking over a window means sitting *behind* it, so its top edge hides Void's body.
    private func applyOrdering(_ sp: Sprite, now: Double) {
        let want = sp.pet.behindWindow
        if want != sp.orderedBehind {
            if let id = want {
                sp.panel.level = .normal
                sp.panel.order(.below, relativeTo: Int(id))
                sp.verifyAt = now + 0.3
                sp.reorderAt = now + 1
            } else {
                sp.panel.level = sp.pet.clipY == nil ? .floating : AppController.overMenuBar
                sp.panel.orderFrontRegardless()
            }
            sp.orderedBehind = want
        } else if let id = want {
            // Another app came forward, or a click raised Void: tuck it straight back in.
            if now >= sp.reorderAt || (now >= sp.tuckAt && world.windows.isTucked(sp.panel.windowNumber, under: id) == false) {
                sp.panel.order(.below, relativeTo: Int(id))
                sp.reorderAt = now + 1
                sp.tuckAt = now + 0.1
            }
        } else {
            let level = sp.pet.clipY == nil ? NSWindow.Level.floating : AppController.overMenuBar
            if sp.panel.level != level {
                sp.panel.level = level
                sp.panel.orderFrontRegardless()
                sp.reorderAt = now + 0.5
            } else if sp.pet.clipY != nil, now >= sp.reorderAt {
                // Stay above the menu bar, so clicks on the hood reach Void.
                sp.panel.orderFrontRegardless()
                sp.reorderAt = now + 2
            }
        }
        if let id = want, sp.verifyAt > 0, now >= sp.verifyAt {
            sp.verifyAt = 0
            if WindowTracker.isOrdered(sp.panel.windowNumber, behind: id) == false {
                NSLog("Void: could not order behind window \(id); skipping the peek")
                sp.pet.abortPeek()
            }
        }
    }

    private static let overMenuBar = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)

    /// Which window should Void be peeking over? The front window of the app you're in, if it's one you picked.
    private func updatePerchTarget(_ now: Double) {
        guard now >= perchCheckAt else { return }
        perchCheckAt = now + 0.3
        var id: CGWindowID = 0
        if !perchApps.isEmpty {
            let front = NSWorkspace.shared.frontmostApplication
            if let own = Bundle.main.bundleIdentifier, front?.bundleIdentifier == own { return }
            let s = main.scale
            if let app = testFrontApp ?? front?.bundleIdentifier, perchApps.contains(app) {
                id = world.windows.frontWindow(of: app, minSize: CGSize(width: 220 * s, height: 200 * s))?.id ?? 0
            }
        }
        // Wait a moment, so flicking past an app doesn't send Void running.
        if id != perchCandidate { perchCandidate = id; perchSince = now }
        // …and let it stay put through a quick look at something else.
        if now - perchSince >= (id == 0 ? 2.0 : 0.6), main.perchWanted != id {
            NSLog("Void: peek target \(main.perchWanted) -> \(id) (in front: \(NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "-"))")
            main.perchWanted = id
        }
    }

    var fileDragInProgress: Bool { fileDragActive }

    /// Notices a file being dragged anywhere, so Void's drop target can be a bit more generous.
    /// The drag pasteboard changes when a drag starts, so compare against its count while the button was up.
    private func detectFileDrag() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        let pb = NSPasteboard(name: .drag)
        if !down { dragBase = pb.changeCount }
        fileDragActive = down && pb.changeCount != dragBase && !(Set(pb.types ?? []).isDisjoint(with: [.fileURL, .string]))
        mouseWasDown = down
    }

    /// Safety net: whatever events went missing, nothing stays "held" once the button is really up.
    private func settleMouseState() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        guard !down else { return }
        for sp in sprites {
            if sp.pet.isBeingDragged {
                NSLog("Void: mouse button is up but Void was still held; letting go")
                sp.pet.release()
            }
            if sp.view.isTracking { sp.view.cancelTracking() }
        }
        if !fileDragActive && main.isFileHovering { main.setFileHover(false) }
    }

    private var timerInterval = 1.0 / 60

    /// Runs the animation timer only as fast as Void's current pose needs (12–60 fps).
    private func retime(_ interval: Double) {
        guard abs(interval - timerInterval) > 0.001 else { return }
        timerInterval = interval
        timer?.invalidate()
        let t = Timer(timeInterval: interval, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    @objc private func tick() {
        detectFileDrag()
        settleMouseState()
        let tracking = sprites.contains { $0.view.isTracking }
        let skip = sprites.map { $0.pet.frameSkip }.min() ?? 0
        retime(tracking || fileDragActive || NSEvent.pressedMouseButtons != 0 ? 1.0 / 60 : Double(skip + 1) / 60)
        let now = CACurrentMediaTime()
        let dt = min(max(now - lastTick, 1.0 / 240), 1.0 / 12)
        lastTick = now
        updateFocus()      // the timer keeps going (and shows in the menu bar) while Void is hidden
        if tour != nil { placeTourPanel() }
        guard !hidden, !shyHidden else { return }

        world.windows.refresh(now: now, every: main.behindWindow == nil ? 0.25 : 0.08)
        updatePerchTarget(now)
        // News (a level, a wish granted) waits until you stop typing, like everything Void says on its own.
        if !announcements.isEmpty, !main.isTalking, focusEnd == nil, !main.isSleeping, main.isVisibleEnough, !Activity.typing {
            announcing = true
            announcements.removeFirst()()
            announcing = false
        }

        let mouse = NSEvent.mouseLocation
        for (i, sp) in sprites.enumerated() {
            let pet = sp.pet
            if pet.isAway { continue }
            let o = sp.panel.frame.origin
            let local = CGPoint(x: mouse.x - o.x, y: mouse.y - o.y)
            var over = false
            if pet.isVisibleEnough, let hit = sp.view.hitPath {
                over = hit.contains(local)
                // Just a hood showing is a small target, so be generous around it.
                if pet.perching { over = over || hit.hood.boundingBox.insetBy(dx: -6, dy: -6).contains(local) }
                if !over && i == 0 && fileDragActive {
                    over = hit.boundingBox.insetBy(dx: -24, dy: -24).contains(local)
                }
                if let c = pet.touchableAbove, mouse.y < c { over = false }     // that part of Void is tucked out of sight
            }
            pet.update(dt: dt, mouse: mouse, mouseOver: over)
            layout(sp)
            applyOrdering(sp, now: now)
            let wants = over || sp.view.isTracking
            if sp.panel.ignoresMouseEvents == wants { sp.panel.ignoresMouseEvents = !wants }
            sp.view.renderFrame()
        }

        if talkPanel.isVisible {
            let o = talkOrigin()
            if abs(o.x - talkPanel.frame.minX) > 2 || abs(o.y - talkPanel.frame.minY) > 2 { talkPanel.setFrameOrigin(o) }
        }

        if main.cloneRequest > 0 && sprites.count > 1 { main.cloneRequest = 0 }   // one batch of clones at a time
        if main.cloneRequest > 0 {
            for i in 0..<main.cloneRequest {
                let c = Pet(style: style, stage: currentStage, isClone: true)
                c.burstOut(from: main, index: i)
                c.trail = main.trail
                c.bubbleTint = main.bubbleTint
                sprites.append(makeSprite(c, acceptsFiles: false))
            }
            main.cloneRequest = 0
            main.spawnPuff(at: CGPoint(x: main.pos.x, y: main.pos.y + 50 * main.scale))
            world.sound.play(.pop, volume: 0.5)
        }
        for sp in sprites.dropFirst() where sp.pet.finished { sp.panel.orderOut(nil) }
        sprites = [sprites[0]] + sprites.dropFirst().filter { !$0.pet.finished }
    }

    private func slowChecks(_ elapsed: Double) {
        slowTicks += 1
        if updatesAuto, !updateChecking, Date().timeIntervalSince(launchedAt) > 30 {
            let last = UserDefaults.standard.object(forKey: "update.lastCheck") as? Date ?? .distantPast
            if Date().timeIntervalSince(last) > 24 * 3600 { checkForUpdates(manual: false) }
        }
        batteryClock += elapsed
        checkShy()
        if hidden, let t = hiddenUntil, Date() >= t {
            setHidden(false)
            main.remark("back.")
        }
        // While hidden or shy, reminders and meeting alerts wait until Void is back. A meeting's heads-up is
        // caught now (its window is short) and given on return, if the meeting hasn't long started.
        if meetingsEnabled && slowTicks % 15 == 0 && (hidden || shyHidden), let ev = meetings.dueSoon(), let start = ev.startDate {
            heldMeeting = (ev.title ?? "", start)
        }
        guard !hidden, !shyHidden else { return }
        if let m = heldMeeting {
            heldMeeting = nil
            let mins = Int((m.start.timeIntervalSinceNow / 60).rounded())
            if mins > -10 {
                main.say(mins > 0 ? "meeting in \(mins) · \(m.title)" : "meeting started · \(m.title)", for: 7)
                world.sound.play(.chime)
            }
        }
        if let g = Progress.shared.checkNewDay() { handle(g) }
        tidyPocket()
        checkReminders()
        if meetingsEnabled && slowTicks % 15 == 0, let ev = meetings.dueSoon() {
            main.say("meeting in 5 · \(ev.title ?? "")", for: 7)
            world.sound.play(.chime)
        }
        if healthEnabled && slowTicks % 3 == 0 { checkHealth() }
        if weatherEnabled, weather.active == nil, weather.sky == nil, Date() >= nextWeather {
            nextWeather = Date().addingTimeInterval(Double.random(in: 2400...5400))
            // In season, half the time the sky is the season's instead of the skin's.
            if seasonalOn, let s = Season.on(Date()), Bool.random() {
                switch s {
                case .halloween: startSky(.bats, onItsOwn: true)
                case .december: startWeather(.snow, onItsOwn: true)
                case .newYear: startSky(.fireworks, onItsOwn: true)
                }
            } else {
                startWeather(WeatherKind.forSkin(style.id), onItsOwn: true)
            }
        }
        if seasonalOn, slowTicks % 15 == 0 { seasonCheck(Date()) }
        let idle = Activity.idleSeconds()
        let stayAwake = ProcessInfo.processInfo.environment["VOID_DEBUG"]?.contains("awake") ?? false
        if idle > 180 && !stayAwake { main.userAway() }
        if lastIdle > 180 && idle < 5 { main.userReturned() }
        if idle < 60 {
            activeSeconds += elapsed
        } else if idle > 300 {
            activeSeconds = 0
            nextRestless = 90 * 60
        }
        if activeSeconds >= nextRestless {
            main.restless()
            nextRestless += 20 * 60
        }
        lastIdle = idle

        if batteryClock >= 20 {
            batteryClock = 0
            if let b = Battery.read() {
                main.setBattery(level: b.level, onAC: b.onAC)
                if let last = lastBattery, !last.onAC, b.onAC { main.pluggedIn() }
                lastBattery = b
            }
        }
    }

    // MARK: Focus

    private func startFocus(minutes: Double) {
        focusLength = minutes * 60
        focusStart = Date()
        focusEnd = Date().addingTimeInterval(focusLength)
        breakEnd = nil
        main.startFocus()
    }

    private func stopFocus() {
        if let start = focusStart {
            let minutes = Int(Date().timeIntervalSince(start) / 60)
            Progress.shared.recordFocus(minutes: minutes, completed: false)
            record(.focusMinute, times: minutes)
        }
        focusStart = nil
        focusEnd = nil
        main.focusProgress = nil
        statusItem.button?.title = ""
        main.endFocus(completed: false)
    }

    private func updateFocus() {
        if let end = focusEnd {
            let remain = end.timeIntervalSinceNow
            main.focusProgress = 1 - max(0, remain) / focusLength
            let title = " \(Int(ceil(max(0, remain) / 60)))m"
            if statusItem.button?.title != title { statusItem.button?.title = title }
            if remain <= 0 {
                focusEnd = nil
                focusStart = nil
                main.focusProgress = nil
                statusItem.button?.title = ""
                main.endFocus(completed: true)
                let minutes = Int(focusLength / 60)
                Progress.shared.recordFocus(minutes: minutes, completed: true)
                record(.focusMinute, times: minutes)
                record(.focusDone)
                breakEnd = Date().addingTimeInterval(5 * 60)
            }
        } else if let b = breakEnd, b.timeIntervalSinceNow <= 0 {
            breakEnd = nil
            main.say("back to it?")
        }
        if focusEnd == nil, statusItem.button?.title != (shareTitle ?? "") { statusItem.button?.title = shareTitle ?? "" }
    }

    // MARK: Files

    func handleDrop(_ urls: [URL], mode: DropMode, at point: CGPoint) {
        let icons = urls.prefix(5).map { NSWorkspace.shared.icon(forFile: $0.path) }
        switch mode {
        case .devour:
            let n = Pocket.devour(urls)
            let msg = n == 0 ? "…can't eat that" : (n == 1 ? "*gulp*" : "*gulp* ×\(n)")
            record(.devoured, times: n)
            main.swallow(icons, from: point, sound: .gulp, message: msg)
        case .digest:
            let actions = Digest.actions(for: urls)
            guard !actions.isEmpty else {
                let kept = Pocket.keep(urls)
                record(.kept, times: kept.count)
                main.swallow(icons, from: point, sound: .pop, message: "I digest pictures, videos and PDFs · kept a copy")
                return
            }
            main.swallow(icons, from: point, sound: .pop, message: "digest how?")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.showDigestMenu(actions, urls)
            }
        case .send:
            main.swallow(icons, from: point, sound: .pop, message: "send to?")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in self?.chooseReceiver(for: urls) }
        case .keep, .note:
            let kept = Pocket.keep(urls)
            let msg = kept.isEmpty ? "…couldn't keep it" : (kept.count == 1 ? "kept · ⌘V" : "kept \(kept.count) · ⌘V")
            record(.kept, times: kept.count)
            main.swallow(icons, from: point, sound: .pop, message: msg)
        }
    }

    private func showDigestMenu(_ actions: [Digest.Action], _ urls: [URL]) {
        let menu = NSMenu()
        info(menu, urls.count == 1 ? urls[0].lastPathComponent : "\(urls.count) files")
        for a in actions {
            addItem(menu, a.title, #selector(digestChosen(_:))).representedObject = DigestJob(a, urls)
        }
        menu.addItem(.separator())
        addItem(menu, "Just keep a copy", #selector(digestKeep(_:))).representedObject = DigestJob(.png, urls)
        let view = sprites[0].view
        let head = CGPoint(x: view.bounds.midX, y: view.bounds.midY + 40)
        menu.popUp(positioning: nil, at: head, in: view)
    }

    @objc private func digestChosen(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? DigestJob else { return }
        runDigest(job.action, job.urls)
    }

    @objc private func digestKeep(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? DigestJob else { return }
        let kept = Pocket.keep(job.urls)
        record(.kept, times: kept.count)
        main.say(kept.isEmpty ? "…couldn't keep it" : "kept · ⌘V")
    }

    func runDigest(_ action: Digest.Action, _ urls: [URL]) {
        main.say("digesting…", for: 90)
        Digest.run(action, on: urls) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let out):
                Pocket.copyToPasteboard([out])
                self.world.sound.play(.pop)
                self.record(.digested)
                self.main.say("done · ⌘V", for: 3)
            case .failure(let e as Digest.Failure) where e.alreadySmall:
                // Void chewed on it and found nothing to take off: that still counts as digesting.
                self.record(.digested)
                self.main.say("already as small as it gets ✓", for: 3)
            case .failure(let e):
                self.main.say("…" + e.localizedDescription, for: 4)
            }
        }
    }

    // MARK: Notes

    private lazy var talkPanel: TalkPanel = {
        let p = TalkPanel()
        p.onSubmit = { [weak self] in self?.askVoid($0) }
        p.onClose = { [weak self] in self?.main.listen(false) }
        return p
    }()

    private lazy var notePanel: NotePanel = {
        let p = NotePanel()
        p.onSubmit = { [weak self] text in self?.addNote(text) }
        return p
    }()

    @objc private func newNote() {
        if hidden { toggleHidden() }
        let headTop = CGPoint(x: main.pos.x, y: main.pos.y + CGFloat(main.hover + 150) * main.scale)
        notePanel.show(above: headTop)
    }

    // MARK: Wi-Fi sharing

    /// Listens for deliveries and looks for other Voids. Deliveries land in the Pocket (no folder permission needed).
    private func startSharing() {
        guard shareService == nil else { return }
        let dest = ProcessInfo.processInfo.environment["VOID_SHARE_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Pocket.folder
        let svc = ShareService(identity: shareIdentity, destination: dest)
        let busy = shareBusy
        svc.isBusy = { busy.value }
        svc.onOffer = { [weak self] in self?.offerArrived($0) }
        svc.onVisit = { [weak self] in self?.visitArrived($0) }
        let visits = visitsFlag
        svc.allowsVisits = { visits.value }
        svc.onTurnedAway = { [weak self] offer, why in self?.turnedAway(offer, why) }
        if devBuild, let ask = ProcessInfo.processInfo.environment["VOID_SHARE_ASK"].flatMap(Double.init) { svc.askFor = ask }
        svc.start(advertise: true) { ok in if !ok { NSLog("Void: Wi-Fi sharing couldn't start"); Diagnostics.note("Wi-Fi sharing couldn't start") } }
        shareService = svc
        shareBrowser.start()
    }

    private func stopSharing() {
        sending?.cancel()
        receiving?.cancel()
        sharePanel?.orderOut(nil)
        shareService?.stop()
        shareService = nil
        shareBrowser.stop()
    }

    @objc private func toggleShare() {
        shareEnabled.toggle()
        UserDefaults.standard.set(shareEnabled, forKey: "share")
        if shareEnabled { startSharing() } else { stopSharing() }
    }

    /// Renames this Void for others (restarts listening so they see the new name).
    func renameForSharing(_ raw: String) {
        let name = ShareWire.cleanName(raw)
        guard name != shareIdentity.name else { return }
        shareIdentity.name = name
        UserDefaults.standard.set(name, forKey: "shareName")
        if shareEnabled, sending == nil, receiving == nil { stopSharing(); startSharing() }
    }

    private func setShareTitle(_ t: String?) {
        shareTitle = t
        if focusEnd == nil { statusItem.button?.title = t ?? "" }
    }

    @objc private func sendFiles() {
        let p = NSOpenPanel()
        p.canChooseFiles = true
        p.canChooseDirectories = true
        p.allowsMultipleSelection = true
        p.prompt = "Choose"
        p.message = "Pick files or folders for Void to carry"
        NSApp.activateCompat()
        p.begin { [weak self] r in
            guard r == .OK else { return }
            let urls = p.urls
            DispatchQueue.main.async { self?.chooseReceiver(for: urls) }
        }
    }

    /// A menu of the Voids nearby, at Void (or at the pointer while Void is hidden).
    private func chooseReceiver(for urls: [URL]) {
        guard let menu = receiverMenu(for: urls) else { return }
        let view = sprites[0].view
        if sprites[0].panel.isVisible && !hidden && !shyHidden {
            menu.popUp(positioning: nil, at: CGPoint(x: view.bounds.midX, y: view.bounds.midY + 40), in: view)
        } else {
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
    }

    private func receiverMenu(for urls: [URL]) -> NSMenu? {
        guard shareEnabled else { main.say("Wi-Fi sharing is off · Settings", for: 3); return nil }
        guard sending == nil else { main.say("still delivering · one at a time", for: 3); return nil }
        let items = ShareItem.collect(urls)
        guard !items.isEmpty else { main.say("…nothing I can carry", for: 3); return nil }
        let menu = NSMenu()
        info(menu, "Send " + ShareText.summary(items.map(\.path), total: items.reduce(0) { $0 + $1.size }))
        menu.addItem(.separator())
        if shareBrowser.denied {
            info(menu, "Void isn't allowed on the local network")
            addItem(menu, "Open Privacy Settings…", #selector(openLocalNetworkSettings))
        } else if shareBrowser.peers.isEmpty {
            info(menu, "No Void nearby")
            info(menu, "Open Void on the other computer, on the same Wi-Fi")
        }
        for peer in shareBrowser.peers {
            addItem(menu, "To \(peer.name)", #selector(sendChosen(_:))).representedObject = ShareJob(urls, peer)
        }
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Cancel", action: nil, keyEquivalent: ""))
        return menu
    }

    @objc private func openLocalNetworkSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") { NSWorkspace.shared.open(u) }
    }

    @objc private func sendChosen(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? ShareJob else { return }
        startSend(job.urls, to: job.peer)
    }

    private func startSend(_ urls: [URL], to peer: ShareBrowser.Peer) {
        guard sending == nil else { return }
        let s = ShareSender(items: ShareItem.collect(urls), to: peer.endpoint, as: shareIdentity, style: style.id, stage: currentStage)
        sending = s
        sendingTo = peer.name
        s.onEvent = { [weak self] e in self?.sendEvent(e) }
        main.say("off to \(peer.name)…", for: 3)
        s.start()
        // Into a portal with the files; back out when the delivery is over.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { [weak self] in
            guard let self, self.sending === s, !self.hidden, !self.shyHidden else { return }
            self.main.onAway = { [weak self] in
                self?.sprites[0].panel.orderOut(nil)
                if self?.shareShots != nil { print("   left through the portal (away)") }
            }
            self.main.leaveThroughPortal()
        }
    }

    private func sendEvent(_ e: ShareSender.Event) {
        let name = sendingTo
        switch e {
        case .code(let code):
            let s = sending
            if devBuild { print("   sending to \(name): \(s?.peerKnown == true ? "known, no code" : s?.impostor == true ? "impostor warning, code \(code)" : "code \(code)")"); fflush(stdout) }
            let line = s?.peerKnown == true ? "waiting for \(name)…"
                : s?.impostor == true ? "that's not the \(name) I know · code \(code)" : "waiting for \(name) · code \(code)"
            if !main.isAway { main.say(line, for: 20) }
        case .waiting:
            setShareTitle(" ↑…")
        case .accepted:
            if !main.isAway { main.say("they said yes · carrying…", for: 3) }
        case .progress(let n, let t):
            setShareTitle(" ↑\(t > 0 ? Int(Double(n) / Double(t) * 100) : 100)%")
        case .finished:
            endSend(saying: "delivered ✓ · \(name)")
            world.sound.play(.chime, volume: 0.5)
        case .declined(let why):
            switch why {
            case "busy": endSend(saying: "\(name) is busy right now")
            case "space": endSend(saying: "\(name) has no room for it")
            default: endSend(saying: "\(name) said no.")
            }
        case .failed(let why):
            if why != "cancelled" { Diagnostics.note("a delivery it sent broke: \(why)") }
            endSend(saying: why == "cancelled" ? "delivery cancelled." : "…the delivery broke · \(why)")
        }
    }

    /// The delivery is over: Void comes home through its portal (if it had left) and says how it went.
    private func endSend(saying line: String) {
        sending = nil
        setShareTitle(nil)
        if main.isAway { bringHome(saying: line) } else { main.say(line, for: 4) }
    }

    private func bringHome(saying line: String? = nil) {
        guard main.isAway else { return }
        if !hidden && !shyHidden {
            sprites[0].panel.alphaValue = 1
            sprites[0].panel.orderFrontRegardless()
        }
        main.comeHome(saying: line)
        if let dir = shareShots {
            print("   came home through the portal: \(line ?? "-")")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self else { return }
                self.windowShot(self.sprites[0].panel, to: "\(dir)/sender-home.png")
            }
        }
    }

    @objc private func cancelDelivery() {
        sending?.cancel()
        receiving?.cancel()
    }

    /// Someone wants to send something: ask (never while Void is hidden or shy: those are turned away as busy).
    private func offerArrived(_ inc: ShareIncoming) {
        guard let offer = inc.offer else { inc.decline(); return }
        receiving = inc
        receivingFrom = offer.name
        receivingAccepted = false
        receivingDeclined = false
        inc.onEvent = { [weak self] e in self?.receiveEvent(e) }
        let v = Pet(style: Style.named(offer.style), stage: offer.stage, isClone: true)
        v.arriveAsVisitor(beside: main, saying: "from \(offer.name) ✦")
        sprites.append(makeSprite(v, acceptsFiles: false))
        visitor = v
        visitorSpokeAt = Date()
        if let dir = shareShots {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                guard let self, let sp = self.sprites.first(where: { $0.pet === v }) else { return }
                self.windowShot(sp.panel, to: "\(dir)/visitor-arrived.png")
            }
        }
        if devBuild { print("   offer from \(offer.name): \(inc.peerKnown ? "known, no code" : inc.impostor ? "impostor warning, code \(inc.code)" : "code \(inc.code)")"); fflush(stdout) }
        if ProcessInfo.processInfo.environment["VOID_SHARE_AUTOACCEPT"] != nil, devBuild {
            receivingAccepted = true
            let wait = ProcessInfo.processInfo.environment["VOID_SHARE_ACCEPT_AFTER"].flatMap(Double.init) ?? 2.5
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { inc.accept() }   // let the visitor arrive first
            return
        }
        let panel = SharePanel(from: offer.name, what: ShareText.summary(offer.files.map(\.path), total: offer.total), code: inc.code,
                               known: inc.peerKnown, impostor: inc.impostor)
        panel.onAccept = { [weak self, weak inc] in
            self?.receivingAccepted = true
            inc?.accept()
            self?.visitor?.say("here…", for: 2)
            self?.sharePanel = nil
        }
        panel.onDecline = { [weak self, weak inc] in
            self?.receivingDeclined = true
            inc?.decline()
            self?.sharePanel = nil
        }
        sharePanel = panel
        panel.show(above: CGPoint(x: v.pos.x, y: v.pos.y + 165 * main.scale))
        world.sound.play(.chime, volume: 0.5)
    }

    private func receiveEvent(_ e: ShareIncoming.Event) {
        switch e {
        case .progress(let n, let t):
            let pct = t > 0 ? Int(Double(n) / Double(t) * 100) : 100
            setShareTitle(" ↓\(pct)%")
            if Date().timeIntervalSince(visitorSpokeAt) > 2.5, pct < 100 {
                visitorSpokeAt = Date()
                visitor?.say("\(pct)%", for: 1.6)
            }
        case .finished(let tops):
            sendVisitorHome(saying: "for you ✦", after: 2.4)
            endReceive()
            let first = tops.first?.lastPathComponent ?? "it"
            let short = first.count > 24 ? String(first.prefix(23)) + "…" : first
            main.say(tops.count > 1 ? "got \(tops.count) things · in my Pocket" : "got \(short) · in my Pocket", for: 5)
            world.sound.play(.pop, volume: 0.6)
            record(.kept, times: tops.count)
            // Show where it went, as AirDrop opens Downloads: the Pocket lives in a hidden Library folder, so a
            // delivery nobody shows is a delivery nobody finds. Once the visitor has gone home.
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                let there = tops.filter { FileManager.default.fileExists(atPath: $0.path) }
                if !there.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(there) }
                if self.devBuild { print("   shown in Finder: \(there.map(\.lastPathComponent))"); fflush(stdout) }
            }
        case .failed:
            let wasAccepted = receivingAccepted, declined = receivingDeclined, from = receivingFrom
            sendVisitorHome(saying: declined ? "…oh." : "…", after: 1.4)
            endReceive()
            // You said no: nothing to add. Nobody answered in time: say so. It broke on the way: say that.
            if !declined { main.say(wasAccepted ? "…the delivery broke" : "missed a delivery from \(from)", for: 4) }
        }
    }

    private func endReceive() {
        receiving = nil
        receivingAccepted = false
        receivingDeclined = false
        sharePanel?.orderOut(nil)
        sharePanel = nil
        setShareTitle(nil)
    }

    /// Test copies: where VOID_SHARE_SHOTS asks for pictures of the visitor and of Void coming home.
    private var shareShots: String? { devBuild ? ProcessInfo.processInfo.environment["VOID_SHARE_SHOTS"] : nil }

    /// The visitor says its last word and steps back into its portal.
    private func sendVisitorHome(saying line: String, after wait: TimeInterval) {
        guard let v = visitor else { return }
        visitor = nil
        v.say(line, for: wait)
        if let dir = shareShots {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, let sp = self.sprites.first(where: { $0.pet === v }) else { return }
                self.windowShot(sp.panel, to: "\(dir)/visitor-leaving.png")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { v.leaveAsVisitor() }
    }

    /// Turned away without asking: only "no room" is worth telling you about.
    private func turnedAway(_ offer: ShareOffer, _ why: String) {
        if why == "space" { main.say("\(offer.name) tried to send \(ShareText.size(offer.total)) · no room", for: 5) }
    }

    // MARK: Talking

    /// Right-click → Talk…: a box beside Void; what you type goes to the chosen brain and the answer comes back in
    /// Void's bubble.
    @objc func talk() {
        if hidden { setHidden(false) }
        guard !shyHidden else { return }
        if let why = Talk.shared.unavailable {
            main.say(why.line, for: 4)
            if why == .noKey { dashboard.show(section: .behaviour) }
            return
        }
        main.listen(true)
        talkPanel.show(at: talkOrigin())
    }

    private func talkOrigin() -> CGPoint { besideVoid(TalkPanel.size) }

    /// Where a box of `size` goes beside Void at about chest height, on whichever side has room, and always on the screen.
    private func besideVoid(_ size: CGSize) -> CGPoint {
        let s = main.scale
        let scr = Pet.screen(containing: CGPoint(x: main.pos.x, y: max(main.pos.y, 0) + 40)) ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = scr.visibleFrame
        var x = main.pos.x + 64 * s
        if x + size.width > vf.maxX - 8 { x = main.pos.x - 64 * s - size.width }
        x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        // Peeking over the menu bar, the bubble hangs down below the hood: the box goes under it.
        let want = main.clipY.map { $0 - 84 * s - size.height } ?? main.pos.y + 40 * s
        let y = min(max(want, vf.minY + 8), vf.maxY - size.height - 8)
        return CGPoint(x: x.rounded(), y: y.rounded())
    }

    // Wi-Fi sharing
    private var shareEnabled = UserDefaults.standard.object(forKey: "share") as? Bool ?? true
    private var shareIdentity: ShareIdentity = {
        var id = ShareIdentity.load()
        if let n = ProcessInfo.processInfo.environment["VOID_SHARE_NAME"] { id.name = ShareWire.cleanName(n) }
        return id
    }()
    private var shareService: ShareService?
    private lazy var shareBrowser = ShareBrowser(ownID: shareIdentity.id)
    private let shareBusy = ShareFlag()
    private var sending: ShareSender?
    private var sendingTo = ""
    private var receiving: ShareIncoming?
    private var receivingFrom = ""
    private var receivingAccepted = false
    private var receivingDeclined = false
    private var sharePanel: SharePanel?
    /// A wave or note on its way out.
    private var visiting: ShareSender?
    /// Waves and notes from Voids you know (read off the main thread by the listener).
    private let visitsFlag: ShareFlag = {
        let f = ShareFlag()
        f.value = UserDefaults.standard.object(forKey: "visits") as? Bool ?? true
        return f
    }()
    /// The Void from the other computer, standing beside yours while its delivery is offered and arrives.
    private var visitor: Pet?
    private var visitorSpokeAt = Date.distantPast
    private var shareTitle: String?

    /// Counts questions, so a goodbye's late vanish doesn't fire after you've asked something new.
    private var talkTicket = 0

    private func askVoid(_ text: String) {
        talkTicket += 1
        let ticket = talkTicket
        let front = NSWorkspace.shared.frontmostApplication
        let kind = front.flatMap { $0.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : AppKind.of($0) }
        let context = TalkPrompt.context(now: Date(), activity: kind, battery: Battery.read())
        let started = Talk.shared.ask(text, context: context) { [weak self] result in
            guard let self else { return }
            self.talkPanel.thinking = false
            switch result {
            case .success(let r):
                if r.task != .none {
                    self.carryOut(r.task, saying: r.text, action: r.action)
                    return
                }
                self.main.reply(r.text, action: r.action)
                if r.action == .vanish {
                    // Goodbye: once the words are read, off it goes (and the box with it).
                    let wait = self.main.emote?.life ?? 3
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                        guard let self, ticket == self.talkTicket else { return }
                        self.talkPanel.dismiss()
                        self.main.wander()
                    }
                }
            case .failure(let f):
                self.main.say(f.line, for: 4)
                Diagnostics.note("Talk (\(Talk.shared.brain.name)) had no answer: \(f.problemKind)")
            }
        }
        if started {
            talkPanel.thinking = true
            main.thinkAloud()
        }
    }

    /// Does what you asked for by talking. Where the action has its own words ("I'll remind you · 5:00 PM", the
    /// weather's line, the Pocket list), Void says those, since they're exact; otherwise it says its own reply.
    private func carryOut(_ task: TalkTask, saying text: String, action: TalkAction) {
        let ticket = talkTicket
        /// Say the reply, then do `then` once it's been read (unless you've asked something new meanwhile).
        func replyThen(_ then: @escaping () -> Void) {
            main.reply(text, action: .none)
            let wait = min(main.emote?.life ?? 2.5, 3)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                guard let self, ticket == self.talkTicket else { return }
                then()
            }
        }
        switch task {
        case .none:
            main.reply(text, action: action)
        case .remind(let what, let due):
            if let n = NoteBook.shared.add(text: what, due: due) { noted(n) }
        case .note(let what):
            if let n = NoteBook.shared.add(text: what, due: nil) { noted(n) }
        case .needsTime:
            main.say("when? say “at 5” or “in 20 minutes”.", for: 4)
        case .focus(let minutes):
            if let end = focusEnd {
                main.say("already focusing · \(max(1, Int(end.timeIntervalSinceNow / 60))) min left", for: 3)
            } else {
                talkPanel.dismiss()
                startFocus(minutes: Double(minutes))
                main.say("focus · \(minutes) min", for: 3)
            }
        case .stopFocus:
            if focusEnd != nil { stopFocus(); main.say("stopped. rest a little.", for: 3) } else { main.reply(text, action: action) }
        case .weather(let kind):
            askedForWeather(kind ?? WeatherKind.forSkin(style.id))
        case .stopWeather:
            weather.stop()
            main.reply(text, action: action)
        case .hide(let minutes):
            replyThen { [weak self] in
                self?.talkPanel.dismiss()
                self?.setHidden(true, for: TimeInterval(minutes * 60))
            }
        case .sleep:
            replyThen { [weak self] in
                self?.talkPanel.dismiss()
                self?.main.goToSleep()
            }
        case .pocketToday:
            main.say(pocketToday(), for: 6)
        case .dashboard:
            replyThen { [weak self] in self?.dashboard.show() }
        }
    }

    /// What went into the Pocket today, newest first.
    private func pocketToday() -> String {
        let today = Pocket.entries().filter { Calendar.current.isDateInToday($0.added) }.sorted { $0.added > $1.added }
        guard !today.isEmpty else { return "nothing in my pocket from today." }
        func short(_ n: String) -> String { n.count > 22 ? String(n.prefix(21)) + "…" : n }
        let names = today.prefix(3).map { short($0.name) }.joined(separator: ", ")
        return "today: \(today.count) · \(names)\(today.count > 3 ? "…" : "")"
    }

    func addNote(_ text: String) {
        guard let note = NoteBook.shared.add(text) else { return }
        noted(note)
    }

    /// Says what was kept: when the reminder is due, or just "noted.".
    private func noted(_ note: Note) {
        record(.note)
        if note.due != nil { record(.reminder) }          // setting one is what the wish asks for
        if let due = note.due {
            let f = DateFormatter()
            f.timeStyle = .short
            f.dateStyle = Calendar.current.isDateInToday(due) ? .none : .short
            main.say("I'll remind you · \(f.string(from: due))", for: 3)
        } else {
            main.say("noted.")
        }
    }

    private func checkReminders() {
        let due = NoteBook.shared.dueNow()
        if !due.isEmpty && main.isAway { bringHome() }      // a reminder can't wait for a long delivery
        for note in due {
            main.say(note.text.isEmpty ? "reminder!" : note.text, for: 8)
            world.sound.play(.chime)
        }
    }

    // MARK: Weather & voice

    /// `onItsOwn`: the weather that comes now and then, so its line is a remark rather than a reply.
    private func startWeather(_ kind: WeatherKind, duration: TimeInterval = 60, onItsOwn: Bool = false) {
        guard !hidden, !shyHidden else { return }
        weather.start(kind, duration: duration)
        for sp in sprites where sp.orderedBehind == nil { sp.panel.orderFrontRegardless() }
        if onItsOwn { main.remark(kind.line, for: 3) } else { main.say(kind.line, for: 3) }
    }

    /// A seasonal sky (bats, fireworks): like weather, never while Void is out of sight or you're focusing.
    private func startSky(_ s: SeasonSky, onItsOwn: Bool) {
        guard !hidden, !shyHidden, focusEnd == nil else { return }
        weather.startSky(s)
        for sp in sprites where sp.orderedBehind == nil { sp.panel.orderFrontRegardless() }
        if onItsOwn { main.remark(s.line, for: 3) } else { main.say(s.line, for: 3) }
    }

    /// Once a day in season, a greeting; just after midnight on New Year's Day, fireworks.
    private func seasonCheck(_ now: Date) {
        guard Date().timeIntervalSince(launchedAt) > 30, !hidden, !shyHidden, focusEnd == nil, !main.isSleeping else { return }
        let d = UserDefaults.standard
        let cal = Season.calendar
        let day = cal.dateComponents([.year, .month, .day], from: now)
        let dayKey = "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
        if day.month == 1, day.day == 1, cal.component(.hour, from: now) == 0, d.string(forKey: "season.midnight") != "\(day.year ?? 0)" {
            d.set("\(day.year ?? 0)", forKey: "season.midnight")
            d.set(dayKey, forKey: "season.greeted")
            weather.stop(immediately: true)
            startSky(.fireworks, onItsOwn: false)
            main.say("happy new year ✦", for: 5)
            return
        }
        guard d.string(forKey: "season.greeted") != dayKey, let line = Season.greeting(on: now) else { return }
        d.set(dayKey, forKey: "season.greeted")
        main.remark(line, for: 4)
    }

    private func toggleSeasonal() {
        seasonalOn.toggle()
        UserDefaults.standard.set(seasonalOn, forKey: "seasonal")
        if !seasonalOn, weather.sky != nil { weather.stop() }
    }

    /// Weather you asked for (not the kind that comes now and then) earns a little XP.
    private func askedForWeather(_ kind: WeatherKind) {
        startWeather(kind)
        if weather.active == kind { record(.weather) }
    }

    @objc private func toggleWeather() {
        weatherEnabled.toggle()
        UserDefaults.standard.set(weatherEnabled, forKey: "weather")
        if !weatherEnabled { weather.stop() }
    }

    private func speak(_ text: String) {
        guard world.sound.enabled, !world.sound.suppressed else { return }
        voice.speak(text)
    }

    @objc private func toggleVoice() {
        voice.enabled.toggle()
        UserDefaults.standard.set(voice.enabled, forKey: "voice")
        if voice.enabled {
            if !world.sound.enabled { main.say("turn Sounds on to hear me", for: 3) } else { main.say("…can you hear me?", for: 3) }
        } else {
            voice.stop()
        }
    }

    // MARK: Shy mode

    private func checkShy() {
        let own = ProcessInfo.processInfo.processIdentifier
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let played = shyReason == "video" || shyReason == "game"
        // Opening Void's own menu, quick look or dashboard during a full-screen video doesn't end it, as long as the
        // video or game is still there behind it.
        if shyHidden, played, front == own, Shy.fullScreenPlay(shyApp) != nil { shyQuietSince = nil; return }
        let callOrSlides = shyEnabled ? Shy.reason() : nil
        let play = callOrSlides == nil && fullScreenShy ? Shy.fullScreenPlay() : nil
        if play != nil { shyApp = NSWorkspace.shared.frontmostApplication }
        let reason = callOrSlides ?? play
        if let reason {
            shyQuietSince = nil
            if reason != shyReason { NSLog("Void: shy because of \(reason)") }
            shyReason = reason
            if !shyHidden { setShy(true) }
        } else if shyHidden {
            // Back a few seconds after a call or presentation ends, and soon after you leave a full-screen video or
            // game. While that app is still full screen in front, a pause, an ad or the gap between two videos gets
            // a longer wait first, so Void doesn't pop up over it.
            let lingering = played && fullScreenShy && shyApp.map { app in
                !app.isTerminated && (front == app.processIdentifier || front == own) && Shy.coversAScreen(app)
            } == true
            let wait = played ? (lingering ? Self.pausedVideoWait : 1.5) : 4
            let since = shyQuietSince ?? Date()
            shyQuietSince = since
            let left = since.addingTimeInterval(wait).timeIntervalSinceNow
            if left <= 0 {
                setShy(false)
            } else if left < 2 {   // sooner than the next slow check
                DispatchQueue.main.asyncAfter(deadline: .now() + left + 0.1) { [weak self] in self?.checkShy() }
            }
        }
    }

    /// How long Void waits after a full-screen video stops while it's still full screen in front of you.
    static let pausedVideoWait: TimeInterval = 20

    private func setShy(_ on: Bool) {
        shyHidden = on
        world.sound.suppressed = on
        if on { weather.stop(immediately: true); voice.stop(); talkPanel.dismiss() }
        shareBusy.value = hidden || shyHidden
        NSLog("Void: shy mode \(on ? "on" : "off")")
        for sp in sprites {
            if on {
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.35
                    sp.panel.animator().alphaValue = 0
                }, completionHandler: { if self.shyHidden { sp.panel.orderOut(nil) } })
            } else if !hidden {
                sp.panel.alphaValue = 0
                sp.panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0.35
                    sp.panel.animator().alphaValue = 1
                }
            }
        }
        if !on { lastTick = CACurrentMediaTime(); shyReason = nil; shyQuietSince = nil; shyApp = nil }
    }

    // MARK: Mac health

    private func checkHealth() {
        if let cpu = health.cpuUsage() {
            hotChecks = cpu > 0.85 ? hotChecks + 1 : 0
            let hot = hotChecks >= 3
            if hot != main.overheated {
                main.overheated = hot
                if hot && Date().timeIntervalSince(lastHotSay) > 600 {
                    lastHotSay = Date()
                    main.remark("hot…")
                }
            } else if cpu < 0.6 {
                main.overheated = false
            }
        }
        // Free-space queries are slow (macOS totals up purgeable space), so only every 5 minutes.
        if slowTicks % 150 == 3, let d = health.disk(), (d.fraction < 0.05 || d.free < 5_000_000_000), Date().timeIntervalSince(lastDiskSay) > 3600 {
            lastDiskSay = Date()
            main.remark("full… only \(ByteCountFormatter.string(fromByteCount: d.free, countStyle: .file)) left", for: 5, notice: true)
        }
    }

    // MARK: Screenshots

    private func caughtScreenshot(_ url: URL) {
        let fm = FileManager.default
        let dest = Pocket.uniqueDestination(for: url.lastPathComponent)
        do {
            try fm.createDirectory(at: Pocket.folder, withIntermediateDirectories: true)
            try fm.moveItem(at: url, to: dest)
        } catch {
            NSLog("Void: couldn't move screenshot: \(error.localizedDescription)")
            Diagnostics.note("couldn't move a screenshot into the Pocket (\((error as NSError).domain) \((error as NSError).code))")
            main.say("…can't reach that folder")
            return
        }
        Pocket.copyToPasteboard([dest])
        record(.screenshot)
        main.say("caught it · ⌘V")
        world.sound.play(.pop, volume: 0.6)
    }

    @objc private func toggleShy() {
        shyEnabled.toggle()
        UserDefaults.standard.set(shyEnabled, forKey: "shy")
        if !shyEnabled && shyHidden && shyReason != "video" && shyReason != "game" { setShy(false) }
    }

    @objc private func toggleFullScreenShy() {
        fullScreenShy.toggle()
        UserDefaults.standard.set(fullScreenShy, forKey: "fullScreenShy")
        if !fullScreenShy && shyHidden && (shyReason == "video" || shyReason == "game") { setShy(false) }
    }

    private func selectChattiness(_ level: Int) {
        guard let c = Pet.Chattiness(rawValue: level) else { return }
        main.chattiness = c
        UserDefaults.standard.set(level, forKey: "chattiness")
    }

    @objc private func toggleHealth() {
        healthEnabled.toggle()
        UserDefaults.standard.set(healthEnabled, forKey: "health")
        if !healthEnabled { main.overheated = false; main.offline = false }
    }

    @objc private func toggleMeetings() {
        if meetingsEnabled {
            meetingsEnabled = false
            UserDefaults.standard.set(false, forKey: "meetings")
            return
        }
        meetings.requestAccess { [weak self] ok in
            guard let self else { return }
            self.meetingsEnabled = ok
            UserDefaults.standard.set(ok, forKey: "meetings")
            self.main.say(ok ? "I'll warn you before meetings" : "…can't see your calendar", for: 3)
        }
    }

    /// Asks for Reminders access the first time; reminders made from then on also go to Apple's Reminders app.
    private func toggleAppleReminders() {
        if NoteBook.shared.syncToReminders {
            NoteBook.shared.syncToReminders = false
            UserDefaults.standard.set(false, forKey: "appleReminders")
            return
        }
        appleReminders.requestAccess { [weak self] ok in
            guard let self else { return }
            NoteBook.shared.syncToReminders = ok
            UserDefaults.standard.set(ok, forKey: "appleReminders")
            self.main.say(ok ? "your reminders will reach Reminders too" : "…Reminders said no · System Settings → Privacy", for: 4)
            self.dashboard.model.refresh(force: true)
        }
    }

    @objc private func toggleScreenshots() {
        screenshotsEnabled.toggle()
        UserDefaults.standard.set(screenshotsEnabled, forKey: "screenshots")
        if screenshotsEnabled {
            if screenshots.start() {
                main.say("I'll catch new screenshots", for: 3)
            } else {
                main.say("…can't watch that folder")
                screenshotsEnabled = false
            }
        } else {
            screenshots.stop()
        }
    }

    private func showNote(id: UUID) {
        guard let n = NoteBook.shared.notes.first(where: { $0.id == id }) else { return }
        main.say(n.text, for: 6)
    }

    private func copyNote(id: UUID) {
        guard let n = NoteBook.shared.notes.first(where: { $0.id == id }) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(n.text, forType: .string)
        ClipboardHistory.shared.noteOwnWrite()
        main.say("copied · ⌘V")
    }

    @objc private func clearNotes() { NoteBook.shared.clear() }

    // MARK: Clipboard

    @objc private func restoreClip(_ sender: NSMenuItem) { restoreClip(at: sender.tag) }

    private func restoreClip(at index: Int) {
        guard ClipboardHistory.shared.items.indices.contains(index) else { return }
        ClipboardHistory.shared.restore(index)
        main.say("copied · ⌘V")
    }

    @objc private func clearClips() { ClipboardHistory.shared.clear(); bunchOfferUntil = nil }

    /// You copied another file soon after the last: offer to put them all on the clipboard together.
    private func offerBunch(_ n: Int) {
        bunchOfferUntil = Date().addingTimeInterval(ClipboardHistory.bunchGap)
        main.say(n == 2 ? "2 files · click me to copy both" : "\(n) files · click me to copy all", for: 4)
    }

    /// A click on Void while it's offering. Returns false (so it's an ordinary poke) when there's no offer.
    func takeBunchOffer() -> Bool {
        // Only while the copy that made the offer is still on the clipboard: once you've copied something else
        // (or Void has), a click is just a poke again. The menu and dashboard buttons still work.
        let c = ClipboardHistory.shared
        guard let until = bunchOfferUntil, Date() < until, c.bunch.count >= 2, c.bunchIsLatestCopy else { return false }
        copyBunch()
        return true
    }

    @objc private func copyBunch() {
        bunchOfferUntil = nil
        let n = ClipboardHistory.shared.copyBunch()
        guard n > 0 else { return }
        main.say(n == 2 ? "both ready · ⌘V" : "all \(n) ready · ⌘V")
        world.sound.play(.pop, volume: 0.6)
        record(.gathered)
    }

    @objc private func toggleClipboard() {
        let c = ClipboardHistory.shared
        c.enabled.toggle()
        if !c.enabled { c.clear() }
        UserDefaults.standard.set(c.enabled, forKey: "clipboardHistory")
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) { populate(menu) }

    /// The menu (right-click Void or its menu bar icon): the quick things you do while Void is right there. Everything
    /// else (wishes, the journal, looks, size, weather, peek apps, notes, every setting) lives on the dashboard.
    func populate(_ menu: NSMenu) {
        menu.removeAllItems()
        let names = Evolution.names(style.id)
        info(menu, "\(shareIdentity.name) · \(names[currentStage - 1]) · level \(Progress.shared.level)")
        if let r = updateNewer { addItem(menu, "Void \(r.version) Is Out…", #selector(openUpdates)) }

        if shyHidden { info(menu, "Talk… (not while Void hides)") } else { showShortcut(addItem(menu, "Talk…", #selector(talk)), .talk) }
        showShortcut(addItem(menu, "New Note…", #selector(newNote)), .note)
        showShortcut(addItem(menu, "Translate…", #selector(startTranslate)), .translate)
        showShortcut(addItem(menu, "Summon Here", #selector(summon)), .summon)
        addItem(menu, main.isSleeping ? "Wake Up" : "Sleep", #selector(toggleSleep))

        // Focus
        let focus = NSMenuItem(title: L(focusEnd == nil ? "Focus" : "Focus (running)"), action: nil, keyEquivalent: "")
        let fsub = NSMenu()
        if focusEnd != nil {
            showShortcut(addItem(fsub, "Stop Focus", #selector(stopFocusAction)), .focus)
        } else {
            showShortcut(addItem(fsub, "25 minutes", #selector(focus25)), .focus)
            addItem(fsub, "50 minutes", #selector(focus50))
        }
        fsub.addItem(.separator())
        let today = Progress.shared.focusDay()
        let streak = Progress.shared.focusStreak
        info(fsub, "Today: \(today.sessions) session\(today.sessions == 1 ? "" : "s") · \(today.minutes) min")
        info(fsub, "Streak: \(streak) day\(streak == 1 ? "" : "s")")
        focus.submenu = fsub
        menu.addItem(focus)

        // Peek over the app you're in (the full list is on the dashboard's Peek Over Apps page)
        if let front = NSWorkspace.shared.frontmostApplication, let id = front.bundleIdentifier,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier, front.activationPolicy == .regular {
            let it = addItem(menu, "Peek Over \(front.localizedName ?? id)", #selector(togglePerchApp(_:)))
            it.representedObject = id
            it.state = perchApps.contains(id) ? .on : .off
        }

        // Clipboard
        let clipItem = NSMenuItem(title: L("Clipboard"), action: nil, keyEquivalent: "")
        let csub = NSMenu()
        let clips = ClipboardHistory.shared
        if !clips.enabled {
            info(csub, "History is off")
        } else if clips.items.isEmpty {
            info(csub, "Copy something and it shows up here")
        }
        if clips.enabled, clips.bunch.count >= 2 {
            let it = addItem(csub, "Copy All \(clips.bunch.count) Files at Once", #selector(copyBunch))
            it.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil)
            it.toolTip = clips.bunch.map(\.lastPathComponent).joined(separator: "\n")
            info(csub, "The files you copied one after another; then ⌘V pastes them all")
            csub.addItem(.separator())
        }
        for (i, c) in clips.items.enumerated() {
            let it = addItem(csub, c.title.isEmpty ? L("(blank)") : c.title, #selector(restoreClip(_:)), translate: false)
            it.tag = i
            if c.kind == .files, let f = c.files.first {
                let icon = NSWorkspace.shared.icon(forFile: f.path)
                icon.size = NSSize(width: 16, height: 16)
                it.image = icon
            } else if c.kind == .image, let f = c.imageFile, let img = NSImage(contentsOf: f) {
                img.size = NSSize(width: 16, height: 16)
                it.image = img
            }
        }
        csub.addItem(.separator())
        if !clips.items.isEmpty { addItem(csub, "Clear History", #selector(clearClips)) }
        info(csub, "Kept in memory only; password managers are skipped")
        clipItem.submenu = csub
        menu.addItem(clipItem)

        // Pocket
        let pocket = NSMenuItem(title: L("Pocket"), action: nil, keyEquivalent: "")
        let psub = NSMenu()
        let items = Pocket.items()
        if items.isEmpty { info(psub, "Drop a file on Void to keep a copy") }
        for url in items.prefix(8) {
            let it = addItem(psub, url.lastPathComponent, #selector(copyPocketItem(_:)), translate: false)
            it.representedObject = url
            it.toolTip = "Copy to clipboard"
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            it.image = icon
        }
        if let newest = items.first, !Digest.actions(for: [newest]).isEmpty {
            let dig = NSMenuItem(title: "Digest \(newest.lastPathComponent)", action: nil, keyEquivalent: "")
            let dsub = NSMenu()
            for a in Digest.actions(for: [newest]) {
                addItem(dsub, a.title, #selector(digestChosen(_:))).representedObject = DigestJob(a, [newest])
            }
            dig.submenu = dsub
            psub.addItem(.separator())
            psub.addItem(dig)
        }
        psub.addItem(.separator())
        addItem(psub, "Show Pocket in Finder", #selector(showPocket))
        if !items.isEmpty { addItem(psub, "Search, Sort & Tidy Up…", #selector(tidyUpPocket)) }
        pocket.submenu = psub
        menu.addItem(pocket)
        if sending != nil {
            addItem(menu, "Cancel Delivery to \(sendingTo)" + (sending?.peerKnown == true ? "" : sending?.code.map { " · code \($0)" } ?? ""), #selector(cancelDelivery))
        } else if receiving != nil && receivingAccepted {
            addItem(menu, "Cancel Delivery from \(receivingFrom)", #selector(cancelDelivery))
        } else if shareEnabled {
            addItem(menu, "Send Files…", #selector(sendFiles))
        }
        if shareEnabled, !shareBrowser.peers.isEmpty {
            menu.addItem(peerMenu("Wave at", #selector(waveChosen(_:))))
            menu.addItem(peerMenu("Send a Note to", #selector(noteChosen(_:))))
        }

        menu.addItem(.separator())
        addItem(menu, "Open Dashboard…", #selector(openDashboard), key: ",")
        addItem(menu, "Guide & Tour…", #selector(openGuide))
        showShortcut(addItem(menu, hidden ? "Show Void" : "Hide Void", #selector(toggleHidden)), .hide)
        if !hidden {
            // Hold ⌥ and Hide Void becomes Hide for an Hour.
            let hour = addItem(menu, "Hide for an Hour", #selector(hideForAnHour))
            hour.keyEquivalentModifierMask = .option
            hour.isAlternate = true
        } else if let t = hiddenUntil {
            info(menu, "Back by itself at \(DateFormatter.localizedString(from: t, dateStyle: .none, timeStyle: .short))")
        }
        menu.addItem(.separator())
        addItem(menu, "Quit Void", #selector(quit), key: "q")
    }

    /// Running apps, plus ticked ones that aren't running, by name.
    private func perchChoices() -> [(String, String, NSImage?)] {
        var out: [(String, String, NSImage?)] = []
        let own = Bundle.main.bundleIdentifier
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular {
            guard let id = a.bundleIdentifier, id != own, !out.contains(where: { $0.0 == id }) else { continue }
            out.append((id, a.localizedName ?? id, a.icon?.copy() as? NSImage))
        }
        for id in perchApps where !out.contains(where: { $0.0 == id }) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            out.append((id, FileManager.default.displayName(atPath: url.path), NSWorkspace.shared.icon(forFile: url.path)))
        }
        func key(_ n: String) -> String { n.trimmingCharacters(in: CharacterSet.alphanumerics.inverted) }
        return out.sorted { key($0.1).localizedCaseInsensitiveCompare(key($1.1)) == .orderedAscending }
    }

    @objc private func togglePerchApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        togglePerch(id)
    }

    private func togglePerch(_ id: String) {
        if let i = perchApps.firstIndex(of: id) {
            perchApps.remove(at: i)
            main.say("…")
        } else {
            perchApps.append(id)
            main.say("I'll keep watch.")
        }
        UserDefaults.standard.set(perchApps, forKey: "perchApps")
        perchCheckAt = 0
    }

    @objc private func clearPerchApps() {
        perchApps = []
        UserDefaults.standard.removeObject(forKey: "perchApps")
        perchCheckAt = 0
    }

    /// Shows an item's shortcut beside its title. Not set as the item's key equivalent: the shortcut itself works from
    /// any app, and both firing at once would do it twice.
    private func showShortcut(_ item: NSMenuItem, _ a: ShortcutAction) {
        guard let label = shortcutLabel(a) else { return }
        let t = NSMutableAttributedString(string: item.title)
        t.append(NSAttributedString(string: "   \(label)", attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
        item.attributedTitle = t
    }

    /// A greyed-out line of information in a menu.
    private func info(_ menu: NSMenu, _ text: String) {
        let it = NSMenuItem(title: L(text), action: nil, keyEquivalent: "")
        it.isEnabled = false
        menu.addItem(it)
    }

    @discardableResult
    private func addItem(_ menu: NSMenu, _ title: String, _ action: Selector, key: String = "", translate: Bool = true) -> NSMenuItem {
        let item = NSMenuItem(title: translate ? L(title) : title, action: action, keyEquivalent: key)
        item.target = self
        menu.addItem(item)
        return item
    }

    @objc private func summon() {
        if hidden { toggleHidden() }
        main.summon(to: NSEvent.mouseLocation)
    }

    @objc private func toggleSleep() {
        if main.isSleeping { main.wake() } else { main.goToSleep() }
    }

    @objc private func focus25() { startFocus(minutes: 25) }
    @objc private func focus50() { startFocus(minutes: 50) }
    @objc private func stopFocusAction() { stopFocus() }

    @objc private func copyPocketItem(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        copyPocket(url)
    }

    private func copyPocket(_ url: URL) {
        Pocket.copyToPasteboard([url])
        main.say("copied · ⌘V")
    }

    @objc private func showPocket() {
        try? FileManager.default.createDirectory(at: Pocket.folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(Pocket.folder)
    }

    /// With auto tidy on, once a day: things kept more than `pocketTidyAge` days ago go to the Trash.
    private func tidyPocket() {
        guard pocketAutoTidy, !(devBuild && Pocket.folderOverride == nil) else { return }   // a dev copy never tidies the real Pocket
        let d = UserDefaults.standard
        guard d.string(forKey: "pocketTidiedOn") != Progress.today else { return }
        d.set(Progress.today, forKey: "pocketTidiedOn")
        let old = Pocket.older(than: pocketTidyAge, in: Pocket.entries())
        guard !old.isEmpty else { return }
        let n = Pocket.devour(old.map(\.url))
        if n > 0 { announce(n == 1 ? "tidied 1 old file into the Trash" : "tidied \(n) old files into the Trash", for: 3) }
    }

    @objc private func tidyUpPocket() { dashboard.show(section: .pocket) }

    @objc private func emptyPocket() {
        let n = Pocket.empty()
        if n > 0 { main.say("*gulp*"); world.sound.play(.gulp) }
    }

    private func selectLook(_ s: Style) {
        style = s
        UserDefaults.standard.set(style.id, forKey: "style")
        applyLook()
        main.say("…")
    }

    private func selectStage(_ mode: Int) {
        stageMode = mode
        UserDefaults.standard.set(stageMode, forKey: "stageMode")
        applyLook()
        main.celebrateEvolution(named: Evolution.names(style.id)[currentStage - 1], quiet: true)
    }

    private func applyLook() {
        for sp in sprites where !sp.pet.isVisitor { sp.pet.setLook(style, stage: currentStage) }
        applyRewards()
    }

    // MARK: Evolution

    /// Something happened that earns XP: show it, and celebrate wishes, levels and stages.
    func record(_ e: Progress.Event, times: Int = 1) {
        handle(Progress.shared.add(e, times: times))
        if e == .poke { tourHeard(.poked) }
        if e == .kept { tourHeard(.kept) }
    }

    private func handle(_ g: Progress.Gain) {
        if g.xp > 0 && !hidden && !shyHidden { main.showXP(g.xp) }
        if g.newDay {
            if g.dayStreak > 1 { announce("day \(g.dayStreak) in a row ✦") }
            announce("I have 3 wishes today · click my menu bar icon", for: 3.2)
        }
        if !g.wishesDone.isEmpty && !g.allWishes {
            announce(g.wishesDone.count == 1 ? "wish granted ✦" : "\(g.wishesDone.count) wishes granted ✦")
        }
        if g.allWishes {
            let streak = Progress.shared.wishStreak
            announce(streak > 1 ? "all 3 wishes ✦ \(streak) days in a row" : "all 3 wishes granted ✦", for: 3)
        }
        if g.leveledUp { levelUp(g) }
    }

    private func levelUp(_ g: Progress.Gain) {
        let pr = Progress.shared
        let gifts = g.rewards.filter { $0.kind != .stage }
        for r in gifts { pr.equip(r.kind, r.id, byYou: false) }
        applyRewards()
        if let st = g.newStage {
            applyLook()     // straight away: the celebration below may wait (or be dropped from a long queue)
            announce { [weak self] in self?.evolved(to: st, level: g.toLevel) }
            if !gifts.isEmpty { announce("new: \(gifts.map { $0.name(skin: style.id) }.joined(separator: " · "))", for: 3) }
            return
        }
        let what = gifts.count == 1 ? " ✦ \(gifts[0].name(skin: style.id))" : gifts.isEmpty ? " ✦" : " ✦ \(gifts.count) new things"
        let text = "level \(g.toLevel)!\(what)"
        announce { [weak self] in self?.main.celebrateLevel(saying: text) }
    }

    private func evolved(to stage: Int, level: Int? = nil) {
        let name = Evolution.names(style.id)[stage - 1]
        let prefix = level.map { "level \($0) ✦ " } ?? ""
        if stageMode == 0 {
            applyLook()
            main.celebrateEvolution(named: name, quiet: false, saying: "\(prefix)\(name)!")
        } else if stageMode == stage {
            applyLook()     // now in its true form
            main.celebrateEvolution(named: name, quiet: false, saying: "\(prefix)true form ✦ \(name)")
        } else {
            main.celebrateLevel(saying: "\(prefix)I could become \(name)")
        }
    }

    /// Says something once Void is free: not over another bubble, not while asleep, hidden or focusing.
    private func announce(_ text: String, for seconds: Double = 2.6) {
        announce { [weak self] in self?.main.say(text, for: seconds) }
    }

    private func announce(_ action: @escaping () -> Void) {
        announcements.append(action)
        if announcements.count > 6 { announcements.removeFirst(announcements.count - 6) }
    }

    /// Trail, bubble colour and true form, on Void and any copies of it.
    private func applyRewards() {
        let pr = Progress.shared
        let trail = Trail.named(pr.equipped(.trail))
        let tint = BubbleTint.named(pr.equipped(.bubble))
        let forced = devBuild && ProcessInfo.processInfo.environment["VOID_TRUE_FORM"] != nil
        let trueForm = currentStage >= 3 && (pr.earnedStage >= currentStage || forced)
        for sp in sprites {
            sp.pet.trail = trail.id == Trail.skin.id ? nil : trail
            sp.pet.bubbleTint = tint
            sp.pet.trueForm = trueForm && !sp.pet.isClone
        }
    }

    private func equip(_ kind: Reward.Kind, _ id: String) {
        Progress.shared.equip(kind, id, byYou: true)
        applyRewards()
        switch kind {
        case .bubble: main.say("like this?")
        case .title where !id.isEmpty: main.say(id)
        default: break
        }
    }

    /// A wish in the menu that Void can help with right away.

    private func doWish(_ id: String) {
        switch id {
        case "focus": if focusEnd == nil { startFocus(minutes: 25) }
        case "focus15": if focusEnd == nil { startFocus(minutes: 15) }
        case "note", "reminder": newNote()
        case "weather": askedForWeather(WeatherKind.forSkin(style.id))
        case "visit": openDashboard()
        default: break
        }
    }

    @objc private func toggleFollow() {
        main.followCursor.toggle()
        UserDefaults.standard.set(main.followCursor, forKey: "followCursor")
        main.say(main.followCursor ? "!" : "…")
    }

    @objc private func toggleClimb() {
        main.climbWindows.toggle()
        UserDefaults.standard.set(main.climbWindows, forKey: "climb")
    }

    @objc private func toggleSounds() {
        world.sound.enabled.toggle()
        UserDefaults.standard.set(world.sound.enabled, forKey: "sounds")
        if world.sound.enabled { world.sound.play(.whooshSoft, volume: 0.6) }
    }

    private func selectSize(_ index: Int) {
        let s = sizes[index].1
        main.scale = s
        UserDefaults.standard.set(Double(s), forKey: "scale")
        layout(sprites[0])
    }

    @objc private func toggleHidden() { setHidden(!hidden) }

    @objc private func hideForAnHour() { setHidden(true, for: 3600) }

    /// A shortcut pressed in any app. Each does what its menu item does; while Void is off on a delivery it can't
    /// come to you or talk.
    private func shortcutPressed(_ a: ShortcutAction) {
        NSLog("Void: \(a.rawValue) shortcut pressed")
        if devBuild { print("   shortcut pressed: \(a.rawValue)"); fflush(stdout) }
        switch a {
        case .hide: setHidden(!hidden)
        case .summon: if !main.isAway { summon() }
        case .talk: if !main.isAway { talk() }
        case .note: newNote()
        case .dashboard:
            if dashboard.isOpen && dashboard.nsWindow?.isKeyWindow == true { dashboard.close() } else { openDashboard() }
        case .focus: if focusEnd != nil { stopFocusAction() } else { focus25() }
        case .translate: startTranslate()
        }
    }

    /// Registers the saved shortcuts (none while one is being recorded).
    private func applyShortcuts() {
        hotKeys.apply(recordingShortcut == nil ? shortcuts.all : [:])
    }

    /// The dashboard's shortcut field: the next key press becomes `a`'s shortcut. Esc stops; Delete clears it.
    /// The other shortcuts are let go meanwhile, so pressing one records it instead of running it.
    func dashRecordShortcut(_ a: ShortcutAction) {
        stopRecordingShortcut()
        recordingShortcut = a
        shortcutNotes[a] = nil
        applyShortcuts()
        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            guard let self, let a = self.recordingShortcut else { return e }
            self.recordKey(KeyCombo(event: e), for: a)
            return nil    // ⌘W, ⌘K and the rest don't run while recording
        }
        dashboard.model.refresh(force: true)
    }

    /// One key press while recording `a`.
    func recordKey(_ c: KeyCombo, for a: ShortcutAction) {
        if Int(c.keyCode) == kVK_Escape && c.mods == 0 {
            stopRecordingShortcut()
        } else if (Int(c.keyCode) == kVK_Delete || Int(c.keyCode) == kVK_ForwardDelete) && c.mods == 0 {
            shortcuts.set(a, nil)
            stopRecordingShortcut()
        } else if let p = c.problem {
            shortcutNotes[a] = p
        } else if let other = shortcuts.owner(of: c, except: a) {
            shortcutNotes[a] = "\(c.label) is already \(other.title)."
        } else {
            shortcuts.set(a, c)
            shortcutNotes[a] = nil
            stopRecordingShortcut()
        }
        dashboard.model.refresh(force: true)
    }

    func stopRecordingShortcut() {
        if let m = recordMonitor { NSEvent.removeMonitor(m) }
        recordMonitor = nil
        guard recordingShortcut != nil else { return }
        recordingShortcut = nil
        shortcutNotes = [:]      // a refusal only matters while you're still choosing keys
        applyShortcuts()
        dashboard.model.refresh(force: true)
    }

    func dashClearShortcut(_ a: ShortcutAction) {
        stopRecordingShortcut()
        shortcuts.set(a, nil)
        shortcutNotes[a] = nil
        applyShortcuts()
    }

    func dashResetShortcuts() {
        stopRecordingShortcut()
        shortcuts.reset()
        shortcutNotes = [:]
        applyShortcuts()
    }

    /// The shortcut's label while it works, for menus and Void's lines; nil when it's cleared or macOS refused it.
    func shortcutLabel(_ a: ShortcutAction) -> String? {
        hotKeys.isRegistered(a) ? shortcuts.combo(a)?.label : nil
    }

    // MARK: Tour

    /// A brand-new Void offers the tour a few seconds after it first appears; one that was here before the tour
    /// existed doesn't (the Guide page and the menu have it). Test copies only get it with VOID_TOUR=1.
    private func offerTour(freshInstall: Bool) {
        let d = UserDefaults.standard
        let env = ProcessInfo.processInfo.environment
        let saved = d.string(forKey: "tour")
        if env["VOID_TOUR"] == "1" || saved == "running" || (saved == nil && freshInstall && env["VOID_DEBUG"] == nil && env["VOID_TOUR"] != "0") {
            DispatchQueue.main.asyncAfter(deadline: .now() + (env["VOID_TOUR"] == "1" ? 1.5 : 4)) { [weak self] in self?.startTour() }
        } else if saved == nil && !freshInstall {
            d.set("existing", forKey: "tour")
        }
    }

    /// Starts (or restarts) the tour once Void has finished saying anything it queued at launch.
    func startTour(attempt: Int = 0) {
        if (announcing || !announcements.isEmpty || main.isAway) && attempt < 15 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.startTour(attempt: attempt + 1) }
            return
        }
        if hidden { setHidden(false) }
        tour = TourState()
        UserDefaults.standard.set("running", forKey: "tour")
        let m = tourPanel.model
        m.onNext = { [weak self] in self?.tourNext() }
        m.onEnd = { [weak self] in self?.endTour() }
        m.onDashboard = { [weak self] in self?.openDashboard() }
        m.onGuide = { [weak self] in self?.endTour(); self?.openGuide() }
        showTourStep()
    }

    private func showTourStep() {
        guard let t = tour else { return }
        let m = tourPanel.model
        m.step = t.step
        m.hideKeys = shortcutLabel(.hide)
        m.styleID = style.id
        m.praised = false
        tourPanel.fit()
        placeTourPanel(force: true)
        if !hidden && !shyHidden { main.say(t.step.say, for: 4) }
        if devBuild { print("   tour step \(t.number)/\(TourState.count): \(t.step)"); fflush(stdout) }
    }

    /// Something you did. Only the step waiting for it moves on: Void says so, then asks for the next thing.
    func tourHeard(_ e: TourEvent) {
        guard var t = tour, t.step.waitsFor == e, !tourPanel.model.praised else { return }
        let praise = t.step.praise
        let more = t.heard(e)
        tour = t
        if !hidden && !shyHidden { main.say(praise, for: 1.6) }
        tourPanel.model.praised = true
        if devBuild { print("   tour heard \(e.rawValue)"); fflush(stdout) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let self, self.tour == t else { return }
            if more { self.showTourStep() } else { self.endTour() }
        }
    }

    private func tourNext() {
        guard var t = tour else { return }
        if t.advance() { tour = t; showTourStep() } else { endTour() }
    }

    func endTour() {
        guard let t = tour else { return }
        tour = nil
        tourPanel.orderOut(nil)
        UserDefaults.standard.set(t.step == .done ? "done" : "skipped", forKey: "tour")
        if devBuild { print("   tour ended at \(t.step), did \(t.did.map(\.rawValue).sorted())"); fflush(stdout) }
    }

    /// Beside Void, on whichever side has room; out of sight while Void is.
    private func placeTourPanel(force: Bool = false) {
        guard tour != nil else { return }
        if hidden || shyHidden || main.isAway {
            if tourPanel.isVisible { tourPanel.orderOut(nil) }
            return
        }
        let o = besideVoid(tourPanel.frame.size)
        if force || !tourPanel.isVisible || hypot(o.x - tourPanel.frame.minX, o.y - tourPanel.frame.minY) > 1 {
            tourPanel.setFrameOrigin(o)
        }
        if !tourPanel.isVisible { tourPanel.orderFrontRegardless() }
    }

    @objc func openGuide() { dashboard.show(section: .guide) }

    func dashStartTour() {
        dashboard.close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.startTour() }
    }

    // MARK: Updates and problem reports

    /// Asks GitHub for the newest release. On its own (once a day, with the switch on) it only speaks up about a
    /// version it hasn't mentioned before.
    func checkForUpdates(manual: Bool) {
        guard let repo = UpdateCheck.repo, !updateChecking else { return }
        updateChecking = true
        updateFailure = nil
        dashboard.model.refresh(force: true)
        UpdateCheck.run(repo: repo, current: UpdateCheck.currentVersion, appleChip: UpdateCheck.appleChipMac) { [weak self] out in
            guard let self else { return }
            self.updateChecking = false
            let d = UserDefaults.standard
            d.set(Date(), forKey: "update.lastCheck")
            switch out {
            case .newer(let r):
                self.updateNewer = r
                d.set(try? JSONEncoder().encode(r), forKey: "update.newer")
                if d.string(forKey: "update.mentioned") != r.version {
                    d.set(r.version, forKey: "update.mentioned")
                    self.announce("a new me is out · \(r.version)", for: 4)
                }
            case .upToDate:
                self.updateNewer = nil
                d.removeObject(forKey: "update.newer")
            case .failed(let why):
                self.updateFailure = why
                if why != "no releases yet" { Diagnostics.note("update check: \(why)") }
            }
            if self.devBuild { print("   update check (\(manual ? "now" : "daily")): \(out)"); fflush(stdout) }
            self.dashboard.model.refresh(force: true)
        }
    }

    private func toggleUpdates() {
        updatesAuto.toggle()
        UserDefaults.standard.set(updatesAuto, forKey: "updatesAuto")
        if updatesAuto { checkForUpdates(manual: false) }
    }

    /// The Updates card's status line.
    private func updateLine() -> String {
        let v = UpdateCheck.currentVersion
        guard UpdateCheck.repo != nil else { return "You have Void \(v). This copy doesn't know where Void's releases are, so it can't check." }
        if updateChecking { return "Asking GitHub…" }
        if let r = updateNewer { return "Void \(r.version) is out. You have \(v)." }
        let last = UserDefaults.standard.object(forKey: "update.lastCheck") as? Date
        if let why = updateFailure { return "You have Void \(v). The last check didn't work: \(why)." }
        guard let last else { return "You have Void \(v). Not checked yet." }
        return "You have Void \(v), the newest. Checked \(DateFormatter.localizedString(from: last, dateStyle: .short, timeStyle: .short))."
    }

    @objc private func openUpdates() { dashboard.show(section: .settings) }

    func dashCheckForUpdates() { checkForUpdates(manual: true) }

    func dashForgetVoid(_ id: String) { ShareTrust.shared.forget(id) }

    /// Opens the download (or the release page) in your browser. Only github.com links are ever opened.
    func dashOpenUpdate(download: Bool) {
        guard let r = updateNewer, let u = UpdateCheck.safe((download ? (r.download ?? r.page) : r.page).absoluteString) else { return }
        NSWorkspace.shared.open(u)
    }

    func dashOpenIssues() {
        guard let repo = UpdateCheck.repo, let u = UpdateCheck.safe("https://github.com/\(repo)/issues/new") else { return }
        NSWorkspace.shared.open(u)
    }

    func dashCopyReport(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        main.say("copied the report.", for: 2)
    }

    /// Everything the report says, from settings and system facts only: never file names, paths, names, notes,
    /// the clipboard, what you said to Void, or your API key.
    func problemReport() -> String {
        var f = ReportFacts()
        let info = Bundle.main.infoDictionary ?? [:]
        f.version = info["CFBundleShortVersionString"] as? String ?? "?"
        f.build = info["CFBundleVersion"] as? String ?? "?"
        f.builtFor = ProblemReport.builtFor
        f.runningAs = ProblemReport.runningArch
        f.rosetta = ProblemReport.rosetta
        f.macOS = ProcessInfo.processInfo.operatingSystemVersionString
        f.model = ProblemReport.sysctlString("hw.model") + (UpdateCheck.appleChipMac ? " (Apple chip)" : " (Intel)")
        f.memoryGB = Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded())
        f.displays = ProblemReport.displays()
        f.runningFor = Date().timeIntervalSince(launchedAt)
        let stage = stageMode == 0 ? "Auto (stage \(currentStage))" : "stage \(stageMode)"
        let size = sizes.first { abs(main.scale - $0.1) < 0.01 }?.0 ?? "custom"
        f.look = "\(style.name), \(stage), \(size), level \(Progress.shared.level), chattiness \(main.chattiness.name), appearance \(appearanceMode)"
        f.settings = DashSetting.allCases.map { ($0.title, dashValue($0)) }
        f.shortcuts = shortcuts.all.sorted { $0.key.hotKeyID < $1.key.hotKeyID }.map { ($0.key.title, $0.value.label, hotKeys.isRegistered($0.key)) }
        let device = DeviceBrain.unavailable().map { "\($0)" } ?? "ready"
        f.talk = "brain \(Talk.shared.brain.name), Claude key saved \(ClaudeKey.exists ? "yes" : "no"), Share Time & Activity \(Talk.shared.shareContext ? "on" : "off"), on-device model \(device)"
        f.sharing = shareEnabled
            ? "on, local network \(shareBrowser.denied ? "not allowed" : "allowed"), \(shareBrowser.peers.count) Void\(shareBrowser.peers.count == 1 ? "" : "s") nearby, \(sending != nil || receiving != nil ? "a delivery running" : "no delivery running")"
            : "off"
        let items = Pocket.entries()
        let bytes = items.reduce(Int64(0)) { $0 + $1.size }
        f.pocket = "\(items.count) item\(items.count == 1 ? "" : "s"), \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"
        f.updates = UpdateCheck.repo == nil ? "not set up in this copy" : "automatic \(updatesAuto ? "on" : "off"), \(updateLine())"
        f.tour = tour != nil ? "running" : UserDefaults.standard.string(forKey: "tour") ?? "not offered"
        f.problems = Diagnostics.problems
        return ProblemReport.text(f)
    }

    // MARK: Translate

    /// The Translate shortcut (or menu item): text already highlighted in the app in front is shown in English at once;
    /// with nothing highlighted, it waits for the next highlight in any app. Pressing it again, Esc, or 30 seconds
    /// without a highlight stops waiting.
    @objc func startTranslate() {
        if translating { closeTranslate(); return }
        let m = translatePanel.model
        m.styleID = style.id
        guard Highlight.trusted else {
            Highlight.askForTrust()
            m.phase = .done(.failed(L("To read what you highlight, Void needs Accessibility: turn Void on in System Settings → Privacy & Security → Accessibility, then press the shortcut again. After Void is updated you may need to switch it off and on again.")))
            translatePanel.show(near: NSEvent.mouseLocation)
            addTranslateDismissMonitors()
            return
        }
        closeTranslate()                                            // an earlier answer that's still showing
        translating = true
        let run = translateRun, at = NSEvent.mouseLocation
        let voidInFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        switch Highlight.onPress(voidInFront ? .nothing : Highlight.selectedText(), voidInFront: voidInFront) {
        case .translate(let t): translateNow(t, at: at)
        case .wait: waitForHighlight()
        case .copy:
            m.phase = .working                                      // something on screen while Void copies
            translatePanel.show(near: at)
            Highlight.whenKeysUp { [weak self] in
                guard let self, self.translating, self.translateRun == run else { return }
                Highlight.copySelection { [weak self] t in
                    guard let self, self.translating, self.translateRun == run else { return }
                    if let t, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.translateNow(t, at: at) } else { self.waitForHighlight() }
                }
            }
        }
    }

    /// Nothing highlighted yet: show the hint and wait for the next drag or double click in any app.
    private func waitForHighlight() {
        translatePanel.model.phase = .waiting
        translatePanel.show(near: NSEvent.mouseLocation)
        removeTranslateMonitors()
        if let a = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in self?.translateDown = NSEvent.mouseLocation }) {
            translateMonitors.append(a)
        }
        if let b = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] e in self?.highlightEnded(clicks: e.clickCount) }) {
            translateMonitors.append(b)
        }
        addTranslateEscape()
        let stop = DispatchWorkItem { [weak self] in if self?.translating == true { self?.closeTranslate() } }
        translateTimeout = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: stop)
    }

    private func highlightEnded(clicks: Int) {
        guard translating else { return }
        let up = NSEvent.mouseLocation
        guard Highlight.isHighlight(from: translateDown, to: up, clicks: clicks) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.translating else { return }
            let run = self.translateRun
            switch Highlight.afterHighlight(Highlight.selectedText()) {
            case .translate(let t): self.translateNow(t, at: up)
            case .wait: break
            case .copy:
                Highlight.whenKeysUp {
                    Highlight.copySelection { t in
                        guard self.translating, self.translateRun == run else { return }
                        if let t, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { self.translateNow(t, at: up) }   // else keep waiting
                    }
                }
            }
        }
    }

    /// Shows `raw` in English beside `point`. Also used by tests (with text, no highlighting).
    func translateNow(_ raw: String, at point: CGPoint) {
        translating = false
        removeTranslateMonitors()
        translateTimeout?.cancel()
        let text = TranslateText.clean(raw)
        guard !text.isEmpty else { return }
        let m = translatePanel.model
        m.styleID = style.id
        let run = translateRun
        // Your own English: Void asks which language to put it into (unless one is chosen in Settings).
        if TranslateTarget.asksEachTime() && Translator.isEnglish(text) {
            m.offered = TranslateTarget.offered()
            m.recentCount = TranslateTarget.recent().count
            m.onChoose = { [weak self] t in
                guard let self, self.translateRun == run else { return }
                TranslateTarget.remember(t)
                m.phase = .working
                self.translatePanel.refit()
                self.translate(text, into: t, run: run)
            }
            m.phase = .choose
            translatePanel.show(near: point)
            addTranslateDismissMonitors()
            return
        }
        m.phase = .working
        translatePanel.show(near: point)
        translate(text, into: TranslateTarget.saved(), run: run)
    }

    private func translate(_ text: String, into target: TranslateTarget?, run: Int) {
        let m = translatePanel.model
        Translator.translate(text, into: target) { [weak self] out in
            guard let self, self.translateRun == run else { return }     // closed, or Translate started again
            m.phase = .done(out)
            self.translatePanel.refit()
            self.addTranslateDismissMonitors()
            if self.devBuild {
                if case .translated(_, let from, let by, let into) = out { print("   translated from \(from ?? "?") into \(into ?? "en") by \(by.rawValue)") } else { print("   translate: \(out)") }
                fflush(stdout)
            }
        }
    }

    /// Esc closes the panel, in any app.
    private func addTranslateEscape() {
        if let k = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in if e.keyCode == 53 { self?.closeTranslate() } }) {
            translateMonitors.append(k)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] e in
            if e.keyCode == 53, self?.translatePanel.isVisible == true { self?.closeTranslate(); return nil }
            return e
        }) { translateMonitors.append(l) }
    }

    /// Once there's an answer: Esc, or a click anywhere outside the panel, puts it away.
    private func addTranslateDismissMonitors() {
        removeTranslateMonitors()
        if let c = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in self?.closeTranslate() }) {
            translateMonitors.append(c)
        }
        addTranslateEscape()
    }

    private func removeTranslateMonitors() {
        translateMonitors.forEach(NSEvent.removeMonitor)
        translateMonitors = []
    }

    func closeTranslate() {
        translating = false
        translateRun += 1
        removeTranslateMonitors()
        translateTimeout?.cancel()
        translatePanel.orderOut(nil)
    }

    func dashOpenAccessibility() { Highlight.askForTrust(); Highlight.openSettings() }

    private func refreshTranslateLanguages() {
        Task { @MainActor [weak self] in self?.translateOnDevice = await Translator.onDeviceLanguages() }
    }

    // MARK: Waves and notes

    /// A submenu of the Voids nearby, each running `action`.
    private func peerMenu(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: L(title), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for peer in shareBrowser.peers { addItem(sub, peer.name, action, translate: false).representedObject = ShareJob([], peer) }
        info(sub, "Only Voids that know yours (after a file delivery)")
        item.submenu = sub
        return item
    }

    @objc private func waveChosen(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? ShareJob else { return }
        startVisit(.wave, "", to: job.peer)
    }

    @objc private func noteChosen(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? ShareJob else { return }
        askForNote(to: job.peer)
    }

    /// One line, up to 80 characters, typed in a small box.
    private func askForNote(to peer: ShareBrowser.Peer) {
        let a = NSAlert()
        a.messageText = "A note for \(peer.name)"
        a.informativeText = "Their Void brings it out and keeps it on their Notes page. One line, up to \(ShareVisit.maxText) characters."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "dinner's ready"
        a.accessoryView = field
        a.addButton(withTitle: "Send")
        a.addButton(withTitle: "Cancel")
        a.window.initialFirstResponder = field
        NSApp.activateCompat()
        guard a.runModal() == .alertFirstButtonReturn else { return }
        let text = ShareVisit.cleanText(field.stringValue)
        guard !text.isEmpty else { return }
        startVisit(.note, text, to: peer)
    }

    private func startVisit(_ kind: ShareVisit.Kind, _ text: String, to peer: ShareBrowser.Peer) {
        guard visiting == nil else { main.say("one at a time…", for: 2); return }
        let v = ShareVisit(name: shareIdentity.name, style: style.id, stage: currentStage, kind: kind, text: text)
        let s = ShareSender(visit: v, to: peer.endpoint, as: shareIdentity)
        visiting = s
        let name = peer.name
        if !main.isAway { main.say(kind == .wave ? "waving at \(name)…" : "a note for \(name)…", for: 3) }
        s.onEvent = { [weak self] e in
            guard let self else { return }
            let line: String?
            switch e {
            case .finished: line = kind == .wave ? "\(name) saw it ✓" : "\(name) got your note ✓"
            case .declined(let why):
                switch why {
                case "unknown": line = "\(name) doesn't know me yet · send a file first"
                case "old": line = "\(name)'s Void needs updating for waves"
                case "busy": line = "\(name) is busy · try later"
                case "off": line = "\(name) isn't taking waves"
                default: line = "\(name)'s Void can't get waves yet · it needs updating"
                }
            case .failed: line = "couldn't reach \(name)"
            default: line = nil
            }
            guard let line else { return }
            self.visiting = nil
            if self.devBuild { print("   visit to \(name): \(e)"); fflush(stdout) }
            if !self.main.isAway { self.main.say(line, for: 4) }
        }
        s.start()
    }

    /// A known Void waved or left a note: its visitor climbs out, says it, and goes home. Notes are kept.
    private func visitArrived(_ v: ShareVisit) {
        // The sender was told it arrived: a note is kept even if Void can't show it right now.
        if v.kind == .note { NoteBook.shared.add(text: "\(v.name): \(v.text)", due: nil) }
        guard visitor == nil, receiving == nil, !hidden, !shyHidden else { return }
        let p = Pet(style: Style.named(v.style), stage: v.stage, isClone: true)
        p.arriveAsVisitor(beside: main, saying: v.kind == .wave ? "hi ✦" : "a note ✦")
        sprites.append(makeSprite(p, acceptsFiles: false))
        visitor = p
        world.sound.play(.chime, volume: 0.4)
        if devBuild { print("   visit from \(v.name): \(v.kind.rawValue)"); fflush(stdout) }
        if let dir = shareShots {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { [weak self] in
                guard let self, let sp = self.sprites.first(where: { $0.pet === p }) else { return }
                self.windowShot(sp.panel, to: "\(dir)/visitor-\(v.kind.rawValue).png")
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            guard let self, self.visitor === p else { return }
            if v.kind == .note {
                self.main.say("from \(v.name) · kept in Notes", for: 4)
                self.sendVisitorHome(saying: v.text, after: 7.5)
            } else {
                self.main.say("\(v.name) waved", for: 3)
                self.sendVisitorHome(saying: "bye ✦", after: 3)
            }
        }
    }

    func dashVisit(_ kind: ShareVisit.Kind, to name: String) {
        guard let peer = shareBrowser.peers.first(where: { $0.name == name }) else { main.say("\(name) isn't nearby", for: 3); return }
        if kind == .note { DispatchQueue.main.async { self.askForNote(to: peer) } } else { startVisit(.wave, "", to: peer) }
    }

    // MARK: Dock

    private func toggleDock() {
        showInDock.toggle()
        UserDefaults.standard.set(showInDock, forKey: "dock")
        NSApp.setActivationPolicy(showInDock ? .regular : .accessory)
        // Coming back into the Dock while the dashboard is open: bring Void forward so its menu bar shows.
        if showInDock, dashboard.isOpen { DispatchQueue.main.async { NSApp.activateCompat() } }
    }

    /// Right-click the Dock icon: the quick things, as in Void's own menu.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        if !shyHidden { showShortcut(addItem(menu, "Talk…", #selector(talk)), .talk) }
        showShortcut(addItem(menu, "New Note…", #selector(newNote)), .note)
        showShortcut(addItem(menu, "Summon Here", #selector(summon)), .summon)
        showShortcut(addItem(menu, hidden ? "Show Void" : "Hide Void", #selector(toggleHidden)), .hide)
        menu.addItem(.separator())
        addItem(menu, "Open Dashboard…", #selector(openDashboard))
        addItem(menu, "Guide & Tour…", #selector(openGuide))
        return menu
    }

    // MARK: Appearance

    private func applyAppearance() {
        NSApp.appearance = appearanceMode == "light" ? NSAppearance(named: .aqua) : appearanceMode == "dark" ? NSAppearance(named: .darkAqua) : nil
        popover?.appearance = NSApp.appearance
    }

    func dashSetAppearance(_ mode: String) {
        guard ["system", "light", "dark"].contains(mode), mode != appearanceMode else { return }
        appearanceMode = mode
        if mode == "system" { UserDefaults.standard.removeObject(forKey: "appearance") } else { UserDefaults.standard.set(mode, forKey: "appearance") }
        applyAppearance()
    }

    /// Hides Void at once (for `seconds`, if given: it comes back by itself then), or shows it again.
    private func setHidden(_ on: Bool, for seconds: TimeInterval? = nil) {
        hiddenUntil = on ? seconds.map { Date().addingTimeInterval($0) } : nil
        guard on != hidden else { return }
        hidden = on
        shareBusy.value = hidden || shyHidden
        if hidden { weather.stop(immediately: true); voice.stop(); talkPanel.dismiss() }
        for sp in sprites {
            if hidden { sp.panel.orderOut(nil) } else if !shyHidden { sp.panel.alphaValue = 1; sp.panel.orderFrontRegardless() }
        }
        if !hidden { lastTick = CACurrentMediaTime() }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc func openDashboard() { dashboard.show() }

    /// Opening Void.app again while it runs (clicking it in the Dock) brings up the dashboard. From an app in full
    /// screen, macOS takes you to the desktop as Void becomes the active app: the dashboard opens once you're there,
    /// not on the full-screen app on the way out. Elsewhere it opens at once (and follows you if the Space changes).
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if devBuild { print("   reopen: came from full screen=\(frontFullScreen)"); fflush(stdout) }
        if frontFullScreen {
            var shown = false
            afterSpaceChange { [weak self] in shown = true; self?.openDashboard() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in if !shown { self?.openDashboard() } }
        } else {
            openDashboard()
            afterSpaceChange { [weak self] in self?.dashboard.show() }
        }
        return false
    }

    /// The app in front (other than Void) fills a screen: native full screen, say. Kept up to date shortly after each
    /// switch of app or Space; Void itself in front counts as not.
    private var frontFullScreen = false

    private func noteFullScreen() {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { frontFullScreen = false; return }
        frontFullScreen = Shy.coversAScreen(front)
    }

    private var spaceWatch: NSObjectProtocol?

    /// Runs `again` once if the Space on screen changes within `seconds` (macOS leaving a full-screen app as Void
    /// becomes the active app, say), so what Void just opened shows up where you land.
    private func afterSpaceChange(within seconds: TimeInterval = 1.2, _ again: @escaping () -> Void) {
        let nc = NSWorkspace.shared.notificationCenter
        if let o = spaceWatch { nc.removeObserver(o) }
        let o = nc.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, let o = self.spaceWatch else { return }
            nc.removeObserver(o)
            self.spaceWatch = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: again)
        }
        spaceWatch = o
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, let cur = self.spaceWatch, cur === o else { return }
            nc.removeObserver(cur)
            self.spaceWatch = nil
        }
    }

    /// Shown while Void is the active app (the dashboard is in front); it also gives text fields ⌘X ⌘C ⌘V ⌘A ⌘Z,
    /// and the dashboard ⌘W and ⌘M. Quit has no ⌘Q, so a stray keypress can't take the pet away.
    private func installMainMenu() {
        let bar = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Void")
        appMenu.addItem(withTitle: L("About Void"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Open Dashboard…"), action: #selector(openDashboard), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: L("Guide & Tour…"), action: #selector(openGuide), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L("Quit Void"), action: #selector(quit), keyEquivalent: "").target = self
        appItem.submenu = appMenu
        bar.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        bar.addItem(editItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winItem.submenu = win
        bar.addItem(winItem)

        let helpItem = NSMenuItem()
        let help = NSMenu(title: "Help")
        help.addItem(withTitle: L("Void Guide"), action: #selector(openGuide), keyEquivalent: "?").target = self
        helpItem.submenu = help
        bar.addItem(helpItem)
        NSApp.mainMenu = bar
        NSApp.helpMenu = help
    }

    func applicationWillTerminate(_ notification: Notification) { ClipboardHistory.shared.wipeImages() }

    static func menuIcon() -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let p = NSBezierPath()
            p.move(to: NSPoint(x: 9, y: 17.2))
            p.curve(to: NSPoint(x: 13.8, y: 10), controlPoint1: NSPoint(x: 12.4, y: 16.8), controlPoint2: NSPoint(x: 13.9, y: 13.2))
            p.line(to: NSPoint(x: 16.6, y: 1.2))
            p.line(to: NSPoint(x: 14.6, y: 2.8))
            p.line(to: NSPoint(x: 13.0, y: 0.6))
            p.line(to: NSPoint(x: 11.0, y: 2.4))
            p.line(to: NSPoint(x: 9.0, y: 0.4))
            p.line(to: NSPoint(x: 7.0, y: 2.4))
            p.line(to: NSPoint(x: 5.0, y: 0.6))
            p.line(to: NSPoint(x: 3.4, y: 2.8))
            p.line(to: NSPoint(x: 1.4, y: 1.2))
            p.line(to: NSPoint(x: 4.2, y: 10))
            p.curve(to: NSPoint(x: 9, y: 17.2), controlPoint1: NSPoint(x: 4.1, y: 13.2), controlPoint2: NSPoint(x: 5.6, y: 16.8))
            p.close()
            NSColor.black.setFill()
            p.fill()
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSBezierPath(ovalIn: NSRect(x: 6.4, y: 9.0, width: 5.2, height: 6.0)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }
}

// MARK: - Offscreen rendering (preview sheets, GIF & app icon)

// MARK: - Dashboard bridge
// Everything the dashboard reads or does goes through here, using the same code as the menu,
// so XP, bubbles, sounds and saved settings stay in step whichever one you use.

enum DashSetting: CaseIterable {
    case followCursor, climb, sounds, voice, weather, clipboard, shy, fullScreen, health, meetings, screenshots, share, updates, dock, visits, appleReminders, seasonal
}

extension AppController {
    var dashboardState: DashState {
        var s = DashState()
        let pr = Progress.shared
        s.styleID = style.id
        s.stageMode = stageMode
        s.currentStage = currentStage
        s.earnedStage = pr.earnedStage
        s.xp = pr.xp
        s.nextGoal = pr.nextGoal.map { DashState.Goal(stage: $0.stage, xp: $0.xp) }
        for e in Progress.Event.allCases { s.counts[e] = pr.count(e) }
        s.sizeIndex = sizes.firstIndex { abs(main.scale - $0.1) < 0.01 } ?? 1
        s.hidden = hidden
        s.hiddenUntil = hidden ? hiddenUntil : nil
        s.shy = shyHidden
        s.shyReason = shyHidden ? shyReason : nil
        s.chattiness = main.chattiness.rawValue
        s.shortcuts = Dictionary(uniqueKeysWithValues: shortcuts.all.map { ($0.key.rawValue, $0.value.label) })
        s.shortcutsFailed = Set(hotKeys.failed.map(\.rawValue))
        s.shortcutNotes = Dictionary(uniqueKeysWithValues: shortcutNotes.map { ($0.key.rawValue, $0.value) })
        s.recordingShortcut = recordingShortcut?.rawValue
        s.shortcutsDefault = shortcuts.isDefault
        s.appearance = appearanceMode
        s.translateTrusted = Highlight.trusted
        s.translateOnDevice = translateOnDevice
        s.translateInto = TranslateTarget.asksEachTime() ? TranslateTarget.ask : TranslateTarget.saved()?.id ?? ""
        s.appVersion = UpdateCheck.currentVersion
        s.updatesReady = UpdateCheck.repo != nil
        s.updateChecking = updateChecking
        s.updateAvailable = updateNewer?.version
        s.updateHasDownload = updateNewer?.download != nil
        s.updateLine = updateLine()
        s.touring = tour != nil
        s.shareName = shareIdentity.name
        s.knownVoids = ShareTrust.shared.all.map { DashState.KnownVoid(id: $0.id, name: $0.name, last: $0.last) }
        s.shareRemembers = shareIdentity.signing != nil
        s.sharePeers = shareBrowser.peers.map(\.name)
        s.shareDenied = shareBrowser.denied
        s.shareBusyWith = sending != nil ? "Delivering to \(sendingTo)" : receiving != nil && receivingAccepted ? "Receiving from \(receivingFrom)" : nil
        s.talkBrain = Talk.shared.brain.rawValue
        s.talkHasKey = ClaudeKey.exists
        s.talkShareContext = Talk.shared.shareContext
        s.talkDeviceProblem = DeviceBrain.unavailable().map {
            switch $0 {
            case .appleIntelligenceOff: return "Apple Intelligence is off. Turn it on in System Settings → Apple Intelligence & Siri, or use Claude."
            case .notEligible: return "This Mac can't run Apple's on-device model. Use Claude instead."
            case .needsNewerMac: return "Apple's on-device model needs macOS 26 or newer. Use Claude instead."
            default: return "Apple's model isn't ready yet (it may still be downloading). Try again soon."
            }
        }
        s.sleeping = main.isSleeping
        if let end = focusEnd {
            s.focusRemaining = max(0, end.timeIntervalSinceNow)
            s.focusLength = focusLength
        }
        let today = pr.focusDay()
        s.focusTodaySessions = today.sessions
        s.focusTodayMinutes = today.minutes
        s.focusStreak = pr.focusStreak
        for k in DashSetting.allCases { s.settings[k] = dashValue(k) }
        s.weather = weather.active
        s.perchApps = perchApps
        if main.perching, let w = world.windows.info(main.perchWanted) { s.peekingAt = w.owner }
        s.notes = NoteBook.shared.notes
        s.clips = ClipboardHistory.shared.items.enumerated().map { i, c in
            DashState.Clip(index: i, kind: c.kind, title: c.title.isEmpty ? "(blank)" : c.title, date: c.date,
                           file: c.files.first, imageFile: c.imageFile)
        }
        s.bunch = ClipboardHistory.shared.bunch
        s.bunchDate = ClipboardHistory.shared.bunchDate
        s.level = pr.level
        if let lp = pr.levelProgress { s.levelInto = lp.into; s.levelCost = lp.cost }
        s.title = pr.title
        s.wishes = pr.todayWishes.map {
            DashState.WishRow(id: $0.wish.id, text: $0.wish.text, progress: $0.progress, target: $0.wish.target, done: $0.done,
                              canHelp: $0.wish.canHelp && !($0.wish.isFocus && focusEnd != nil))
        }
        s.wishStreak = pr.wishStreak
        s.dayStreak = pr.dayStreak
        s.trail = pr.equipped(.trail)
        s.bubble = pr.equipped(.bubble)
        s.trueForm = main.trueForm
        s.xpToday = pr.xpToday
        s.week = pr.recentDays(7).map { DashState.DayXP(date: $0.day, xp: $0.xp) }
        s.trackedDays = pr.history.count
        s.pocketTidyAge = pocketTidyAge
        s.pocketAutoTidy = pocketAutoTidy
        return s
    }

    func dashValue(_ k: DashSetting) -> Bool {
        switch k {
        case .followCursor: return main.followCursor
        case .climb: return main.climbWindows
        case .sounds: return world.sound.enabled
        case .voice: return voice.enabled
        case .weather: return weatherEnabled
        case .clipboard: return ClipboardHistory.shared.enabled
        case .shy: return shyEnabled
        case .fullScreen: return fullScreenShy
        case .health: return healthEnabled
        case .meetings: return meetingsEnabled
        case .screenshots: return screenshotsEnabled
        case .share: return shareEnabled
        case .updates: return updatesAuto
        case .dock: return showInDock
        case .visits: return visitsFlag.value
        case .appleReminders: return NoteBook.shared.syncToReminders
        case .seasonal: return seasonalOn
        }
    }

    /// Flips a setting through the same toggle the menu uses. Some can refuse (no Calendar access),
    /// so the dashboard always reads the value back rather than assuming.
    func dashSet(_ k: DashSetting, _ on: Bool) {
        guard dashValue(k) != on else { return }
        switch k {
        case .followCursor: toggleFollow()
        case .climb: toggleClimb()
        case .sounds: toggleSounds()
        case .voice: toggleVoice()
        case .weather: toggleWeather()
        case .clipboard: toggleClipboard()
        case .shy: toggleShy()
        case .fullScreen: toggleFullScreenShy()
        case .health: toggleHealth()
        case .meetings: toggleMeetings()
        case .screenshots: toggleScreenshots()
        case .share: toggleShare()
        case .updates: toggleUpdates()
        case .dock: toggleDock()
        case .appleReminders: toggleAppleReminders()
        case .seasonal: toggleSeasonal()
        case .visits:
            visitsFlag.value.toggle()
            UserDefaults.standard.set(visitsFlag.value, forKey: "visits")
        }
    }

    var dashSizeNames: [String] { sizes.map(\.0) }
    func dashSummon() { summon() }
    func dashToggleSleep() { toggleSleep() }
    func dashToggleHidden() { toggleHidden() }
    func dashHideForAnHour() { hideForAnHour() }
    func dashSetChattiness(_ level: Int) { if level != main.chattiness.rawValue { selectChattiness(level) } }
    /// Settings → Translate: which language your English goes into ("" leaves English as it is).
    func dashSetTranslateInto(_ id: String) { UserDefaults.standard.set(id, forKey: TranslateTarget.key) }
    func dashSetTalkBrain(_ id: String) {
        if let b = TalkBrain(rawValue: id), b != Talk.shared.brain { Talk.shared.brain = b }
    }
    /// The key goes straight to the Keychain; the dashboard only ever learns whether one is saved.
    func dashSaveClaudeKey(_ key: String) -> Bool {
        let ok = ClaudeKey.save(key)
        if ok { Talk.shared.reset() }
        return ok
    }
    func dashRemoveClaudeKey() {
        ClaudeKey.remove()
        Talk.shared.reset()
    }
    func dashSetTalkContext(_ on: Bool) { Talk.shared.shareContext = on }
    func dashRenameForSharing(_ name: String) { renameForSharing(name) }
    func dashSendFiles() { sendFiles() }
    /// After a moment, so the dashboard (or its palette) has finished taking the keyboard back.
    func dashTalk() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.talk() } }
    func dashSetLook(_ id: String) { if id != style.id { selectLook(Style.named(id)) } }
    func dashSetStage(_ mode: Int) { if mode != stageMode { selectStage(mode) } }
    /// A form from the Look page's grid. The one Auto would show anyway (any skin at the earned stage)
    /// keeps Auto on; any other stage is pinned.
    func dashPickForm(_ id: String, _ stage: Int) {
        if stageMode == 0 && stage == Progress.shared.earnedStage {
            if id != style.id { selectLook(Style.named(id)) }
        } else {
            dashSetForm(id, stage)
        }
    }

    /// A skin and a stage in one go, with one little ceremony.
    func dashSetForm(_ id: String, _ stage: Int) {
        style = Style.named(id)
        UserDefaults.standard.set(style.id, forKey: "style")
        stageMode = stage
        UserDefaults.standard.set(stageMode, forKey: "stageMode")
        applyLook()
        main.celebrateEvolution(named: Evolution.names(style.id)[currentStage - 1], quiet: true)
    }
    func dashSetSize(_ index: Int) { if sizes.indices.contains(index) { selectSize(index) } }
    func dashWeather(_ kind: WeatherKind?) { if let kind { askedForWeather(kind) } else { weather.stop() } }
    func dashFocus(minutes: Double) { if focusEnd == nil { startFocus(minutes: minutes) } }
    func dashStopFocus() { if focusEnd != nil { stopFocus() } }
    func dashAddNote(_ text: String) { addNote(text) }
    func dashShowNote(_ id: UUID) { if hidden { toggleHidden() }; showNote(id: id) }
    func dashCopyNote(_ id: UUID) { copyNote(id: id) }
    func dashDeleteNote(_ id: UUID) { NoteBook.shared.remove(id) }
    func dashClearNotes() { clearNotes() }
    func dashCopyPocket(_ url: URL) { copyPocket(url) }
    func dashShowPocket() { showPocket() }
    func dashEmptyPocket() { emptyPocket() }
    func dashDigest(_ action: Digest.Action, _ url: URL) { runDigest(action, [url]) }
    func dashKeep(_ urls: [URL]) {
        let kept = Pocket.keep(urls)
        record(.kept, times: kept.count)
        main.say(kept.isEmpty ? "…couldn't keep it" : (kept.count == 1 ? "kept · ⌘V" : "kept \(kept.count) · ⌘V"))
        if !kept.isEmpty { world.sound.play(.pop, volume: 0.6) }
    }
    func dashRestoreClip(_ index: Int) { restoreClip(at: index) }
    func dashClearClips() { clearClips() }
    func dashCopyBunch() { copyBunch() }
    func dashTrash(_ urls: [URL]) {
        if devBuild && Pocket.folderOverride == nil { main.say("dev copy: not touching the real Pocket"); return }
        let n = Pocket.devour(urls)
        guard n > 0 else { main.say("…couldn't"); return }
        main.say(n == 1 ? "in the Trash" : "\(n) in the Trash")
        world.sound.play(.gulp, volume: 0.6)
    }
    func dashSetTidyAge(_ days: Int) {
        pocketTidyAge = days
        UserDefaults.standard.set(days, forKey: "pocketTidyAge")
    }
    func dashSetAutoTidy(_ on: Bool) {
        pocketAutoTidy = on
        UserDefaults.standard.set(on, forKey: "pocketAutoTidy")
        UserDefaults.standard.removeObject(forKey: "pocketTidiedOn")   // tidy now, then once a day
        if on { tidyPocket() }
    }
    func dashNewNote() { newNote() }
    func dashOpenDashboard() { openDashboard() }
    func dashShowMenu() { showStatusMenu() }
    func dashEquip(_ kind: Reward.Kind, _ id: String) { equip(kind, id) }
    func dashDoWish(_ id: String) { doWish(id) }
    func dashTogglePerch(_ id: String) { togglePerch(id) }
    func dashClearPerch() { clearPerchApps() }
    func dashPerchChoices() -> [(id: String, name: String, icon: NSImage?)] { perchChoices().map { ($0.0, $0.1, $0.2) } }
    func dashQuit() { quit() }

    /// VOID_DEBUG actions for testing the dashboard. Pictures go to VOID_DASH_DIR.
    func dashDebug(_ a: String) -> Bool {
        let parts = a.split(separator: ":").map(String.init)
        let m = dashboard.model
        func line(_ s: String) { print("   " + s); fflush(stdout) }
        func status() -> String {
            let w = dashboard.nsWindow
            return "open=\(dashboard.isOpen) key=\(w?.isKeyWindow ?? false) active=\(NSApp.isActive) timer=\(dashboard.timerRunning) previewAnimating=\(previews().map(\.animating)) peeking=\(main.perching) target=\(main.perchWanted)"
        }
        switch parts[0] {
        case "dash":
            dashboard.show(section: parts.count > 1 ? DashSection.allCases.first { $0.id.lowercased().hasPrefix(parts[1]) } : nil)
            if let tall = ProcessInfo.processInfo.environment["VOID_DASH_TALL"].flatMap(Double.init), let w = dashboard.nsWindow,
               let scr = w.screen ?? NSScreen.main {
                let h = min(tall, scr.visibleFrame.height)
                w.setFrame(CGRect(x: w.frame.minX, y: scr.visibleFrame.maxY - h, width: w.frame.width, height: h), display: true)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { line("dashboard \(m.section.rawValue): " + status()) }
            if parts.count > 1, let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { self.dashShot(to: "\(dir)/\(parts[1]).png") }
            }
        case "dashscroll" where parts.count > 1:
            // Scroll the dashboard page down to a point (for pictures of long pages).
            func scrollView(_ v: NSView) -> NSScrollView? { (v as? NSScrollView) ?? v.subviews.lazy.compactMap(scrollView).first }
            if let sv = dashboard.nsWindow?.contentView.flatMap(scrollView), let y = Double(parts[1]) {
                sv.contentView.scroll(to: NSPoint(x: 0, y: y))
                sv.reflectScrolledClipView(sv.contentView)
            }
        case "key" where parts.count > 1 && devBuild:
            // A real key press sent through the app: "key:cmd+3", "key:cmd+k", "key:down", "key:return", "key:escape", "key:type=snow".
            let spec = parts[1]
            let codes: [String: UInt16] = ["1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "k": 40, "w": 13]
            func send(_ chars: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) {
                guard let w = dashboard.nsWindow else { line("no dashboard window"); return }
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                                                isARepeat: false, keyCode: code) { NSApp.sendEvent(e) }
                }
            }
            if spec == "cmd+delete" { send("\u{7f}", 51, .command) }
            else if spec.hasPrefix("cmd+") { let k = String(spec.dropFirst(4)); send(k, codes[k] ?? 0, .command) }
            else if spec.hasPrefix("type=") { for ch in spec.dropFirst(5) { send(String(ch), 0, []) } }
            else if spec == "down" { send(String(UnicodeScalar(NSDownArrowFunctionKey)!), 125, [.numericPad, .function]) }
            else if spec == "up" { send(String(UnicodeScalar(NSUpArrowFunctionKey)!), 126, [.numericPad, .function]) }
            else if spec == "return" { send("\r", 36, []) }
            else if spec == "left" { send(String(UnicodeScalar(NSLeftArrowFunctionKey)!), 123, [.numericPad, .function]) }
            else if spec == "right" { send(String(UnicodeScalar(NSRightArrowFunctionKey)!), 124, [.numericPad, .function]) }
            else if spec == "space" { send(" ", 49, []) }
            else if spec == "escape" { send("\u{1b}", 53, []) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                line("after \(spec): page=\(m.section.rawValue) palette=\(m.paletteOpen) toast=\(m.toast ?? "-") open=\(self.dashboard.isOpen) firstResponder=\(self.dashboard.nsWindow?.firstResponder.map { String(describing: type(of: $0)) } ?? "-")")
            }
        case "changes":
            // Over the next 4 seconds, how often the open dashboard's state changed (idle: should be 0).
            let before = m.changes
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { line("state changes in 4 s: \(m.changes - before)") }
        case "click" where parts.count > 1 && devBuild:
            // A real click sent through the dashboard window at a point (window coordinates, from the top-left): "click:473x110".
            let xy = parts[1].split(separator: "x").compactMap { Double($0) }
            if let w = dashboard.nsWindow, xy.count == 2 {
                let pt = CGPoint(x: xy[0], y: w.frame.height - xy[1])
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                        NSApp.sendEvent(e)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                line("after click \(parts[1]): style=\(self.style.id) stageMode=\(self.stageMode) showing=\(self.currentStage) earned=\(Progress.shared.earnedStage) palette=\(m.paletteOpen)")
            }
        case "statusclick" where parts.count > 1 && devBuild:
            // The menu bar icon clicked: "statusclick:left", "statusclick:right" or "statusclick:ctrl" (a Control-click).
            // An open menu is closed again after a second.
            let right = parts[1] == "right"
            let e = NSEvent.mouseEvent(with: right ? .rightMouseUp : .leftMouseUp, location: .zero,
                                       modifierFlags: parts[1] == "ctrl" ? .control : [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: statusItem.button?.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                       clickCount: 1, pressure: 0)
            let opensBefore = statusMenuOpens
            let close = Timer(timeInterval: 1, repeats: false) { [weak self] _ in self?.statusMenu.cancelTracking() }
            RunLoop.main.add(close, forMode: .common)
            handleStatusClick(e)
            if popover?.isShown != true { close.invalidate() } else { close.invalidate() }
            let bw = statusItem.button?.window
            line("status \(parts[1]): menu opened=\(statusMenuOpens > opensBefore) items=\(statusMenu.items.count) popover shown=\(popover?.isShown ?? false) icon at=\(bw.map { "\($0.frame)" } ?? "-") icon visible=\(bw?.isVisible ?? false) onscreen=\(bw?.occlusionState.contains(.visible) ?? false)")
        case "popshot" where parts.count > 1:
            line("popover events: \(popoverLog.joined(separator: ", "))")
            if let w = popover?.contentViewController?.view.window, let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                line("popover \(Int(w.frame.width))x\(Int(w.frame.height)) key=\(w.isKeyWindow) appActive=\(NSApp.isActive) sharing=\(w.sharingType.rawValue) number=\(w.windowNumber) visible=\(w.isVisible)")
                // The window server may not hand out a popover's picture, so draw its view instead.
                if let v = w.contentView?.superview ?? w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                    v.cacheDisplay(in: v.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/pop-\(parts[1]).png"))
                    line("drew popover view \(rep.pixelsWide)x\(rep.pixelsHigh)")
                }
            } else { line("no popover to capture") }
        case "popclick" where parts.count > 1 && devBuild:
            // A real click inside the popover (points from its top-left): "popclick:60x200".
            // A negative y counts up from the bottom edge (the footer stays put when the popover grows).
            let xy = parts[1].split(separator: "x").compactMap { Double($0) }
            let menuClose = Timer(timeInterval: 1.5, repeats: false) { [weak self] _ in self?.statusMenu.cancelTracking() }
            RunLoop.main.add(menuClose, forMode: .common)
            if let w = popover?.contentViewController?.view.window, xy.count == 2 {
                let pt = CGPoint(x: xy[0], y: xy[1] < 0 ? -xy[1] : w.frame.height - xy[1])
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    if let e = NSEvent.mouseEvent(with: type, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                        NSApp.sendEvent(e)
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                line("after popclick \(parts[1]): menu opens=\(self.statusMenuOpens) (open \(String(format: "%.1f", self.statusMenuSeconds)) s) note key=\(self.notePanel.isKeyWindow) clipboard top=\(ClipboardHistory.shared.items.first?.title ?? "-") test board=\(ClipboardHistory.shared.pasteboard.readObjects(forClasses: [NSURL.self, NSString.self], options: nil)?.count ?? 0) popover=\(self.popover?.isShown ?? false) dashboard=\(self.dashboard.isOpen) note=\(self.notePanel.isVisible) hidden=\(self.hidden) asleep=\(self.main.isSleeping) focus=\(self.focusEnd != nil) weather=\(self.weather.active.map { "\($0)" } ?? "-")")
            }
        case "popesc":
            if let w = popover?.contentViewController?.view.window {
                for type in [NSEvent.EventType.keyDown, .keyUp] {
                    if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: w.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                                isARepeat: false, keyCode: 53) { NSApp.sendEvent(e) }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { line("after esc: popover=\(self.popover?.isShown ?? false)") }
        case "statusrealclick":
            // A click on the menu bar icon through the event system (mouse-up queued first, since the button tracks it).
            if let b = statusItem.button, let w = b.window {
                let pt = b.convert(CGPoint(x: b.bounds.midX, y: b.bounds.midY), to: nil)
                func ev(_ t: NSEvent.EventType) -> NSEvent? {
                    NSEvent.mouseEvent(with: t, location: pt, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: t == .leftMouseDown ? 1 : 0)
                }
                if let up = ev(.leftMouseUp) { NSApp.postEvent(up, atStart: false) }
                if let down = ev(.leftMouseDown) { NSApp.sendEvent(down) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                line("after icon click: popover=\(self.popover?.isShown ?? false) visible=\(self.popover?.contentViewController?.view.window?.isVisible ?? false) events=\(self.popoverLog.joined(separator: ", "))")
            }
        case "seedclips" where devBuild:
            // Fills the private test clipboard (VOID_PASTEBOARD): some text, a picture, then two files one after another.
            let pb = ClipboardHistory.shared.pasteboard
            let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            pb.clearContents(); pb.setString("Meeting notes for Friday", forType: .string); ClipboardHistory.shared.poll()
            let img = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
            if let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                pb.clearContents(); pb.setData(png, forType: .png); ClipboardHistory.shared.poll()
            }
            for name in ["Holiday photo.jpg", "Budget 2027.xlsx"] {
                pb.clearContents(); pb.writeObjects([dir.appendingPathComponent(name) as NSURL]); ClipboardHistory.shared.poll()
            }
            line("seeded: history=\(ClipboardHistory.shared.items.map(\.title)) bunch=\(ClipboardHistory.shared.bunch.count) on general board? \(pb == NSPasteboard.general)")
        case "poplight", "popdark":
            popover?.appearance = NSAppearance(named: parts[0] == "poplight" ? .aqua : .darkAqua)
        case "sheetpress" where parts.count > 1 && devBuild:
            // Presses a button in the dashboard's confirmation sheet: "sheetpress:Move to Trash".
            func buttons(_ v: NSView) -> [NSButton] { ((v as? NSButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons) }
            if let sheet = dashboard.nsWindow?.attachedSheet, let v = sheet.contentView {
                let all = buttons(v)
                line("sheet buttons: \(all.map(\.title))")
                if let b = all.first(where: { $0.title == parts[1] }) { b.performClick(nil); line("pressed \(parts[1])") }
            } else { line("no sheet open") }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                line("pocket now: \(Pocket.items().map(\.lastPathComponent).sorted())")
            }
        case "dashlight", "dashdark":
            dashboard.nsWindow?.appearance = NSAppearance(named: parts[0] == "dashlight" ? .aqua : .darkAqua)
        case "appearance" where parts.count > 1:
            dashSetAppearance(parts[1])
            line("appearance \(appearanceMode): app \(NSApp.appearance?.name.rawValue ?? "system") dashboard \(dashboard.nsWindow?.effectiveAppearance.name.rawValue ?? "-")")
        case "shortcuts" where devBuild:
            // Recording through the same path the dashboard's key monitor uses, then a press of the new shortcut.
            let C = UInt32(controlKey), O = UInt32(optionKey), M = UInt32(cmdKey)
            dashboard.show(section: .settings)
            dashRecordShortcut(.talk)
            line("recording talk: registered now \(hotKeys.registeredCount), dashboard shows \(m.s.recordingShortcut ?? "-")")
            recordKey(KeyCombo(keyCode: UInt32(kVK_ANSI_C), mods: M), for: .talk)
            line("⌘C: \(shortcutNotes[.talk] ?? "taken") · still recording \(recordingShortcut != nil)")
            let hideKeys = shortcuts.combo(.hide) ?? .hideDefault
            recordKey(hideKeys, for: .talk)
            line("\(hideKeys.label) (hide's): \(shortcutNotes[.talk] ?? "taken")")
            recordKey(KeyCombo(keyCode: UInt32(kVK_F18), mods: C | O | M), for: .talk)
            line("⌃⌥⌘F18: talk=\(shortcuts.combo(.talk)?.label ?? "-") recording=\(recordingShortcut != nil) registered: hide \(hotKeys.isRegistered(.hide)) talk \(hotKeys.isRegistered(.talk)) · dashboard row shows \(m.s.shortcuts["talk"] ?? "-")")
            line("sent talk event: \(HotKeys.sendTestEvent(.talk))")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                line("talk box open after the shortcut: \(self.talkPanel.isVisible) · takes the keyboard: \(self.talkPanel.isKeyWindow) · front app \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
                self.talkPanel.dismiss()
                self.dashRecordShortcut(.note)
                self.recordKey(KeyCombo(keyCode: UInt32(kVK_Escape), mods: 0), for: .note)
                line("Esc while recording note: recording=\(self.recordingShortcut != nil) note=\(self.shortcuts.combo(.note)?.label ?? "none") hide still on \(self.hotKeys.isRegistered(.hide))")
                self.dashClearShortcut(.talk)
                line("cleared talk: \(self.shortcuts.combo(.talk)?.label ?? "none"), registered \(self.hotKeys.registeredCount)")
            }
        case "recordstart" where parts.count > 1 && devBuild:
            // Starts recording, so key: actions after it go through the real key monitor.
            if let a = ShortcutAction(rawValue: parts[1]) { dashRecordShortcut(a) }
            line("recording \(recordingShortcut?.rawValue ?? "-"), registered \(hotKeys.registeredCount)")
        case "updatecheck":
            checkForUpdates(manual: true)
        case "report":
            print(problemReport().split(separator: "\n").map { "   | " + $0 }.joined(separator: "\n")); fflush(stdout)
        case "reportsheet":
            dashboard.show(section: .settings)
            m.reportPending = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if let sheet = self.dashboard.nsWindow?.attachedSheet, let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                    self.windowShot(sheet, to: "\(dir)/report-sheet.png")
                    line("report sheet \(Int(sheet.frame.width))x\(Int(sheet.frame.height)) key=\(sheet.isKeyWindow)")
                } else { line("no report sheet") }
            }
        case "pocketstate":
            let order = m.pocketOrder
            let at = m.pocketSelected.flatMap { order.firstIndex(of: $0) }
            line("pocket: \(order.count) shown, \(m.pocketColumns) across, selected \(at.map { "#\($0) \(order[$0].lastPathComponent)" } ?? "none") · Quick Look open=\(PocketPreview.shared.isOpen) showing #\(QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared().currentPreviewItemIndex : -1) · alert=\(dashboard.nsWindow?.attachedSheet != nil)")
        case "qlmove" where devBuild:
            // An arrow pressed while Quick Look has the keyboard, through its delegate.
            if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                        characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 124) {
                line("Quick Look handled → : \(PocketPreview.shared.previewPanel(QLPreviewPanel.shared(), handle: e))")
            }
        case "qlshot" where parts.count > 1:
            if PocketPreview.shared.isOpen, let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                windowShot(QLPreviewPanel.shared(), to: "\(dir)/ql-\(parts[1]).png")
            } else { line("Quick Look isn't open") }
        case "renameto" where parts.count > 1 && devBuild:
            renameForSharing(parts[1])
            line("name now \(shareIdentity.name); dashboard shows \(m.s.shareName)")
        case "waveto" where parts.count > 1 && devBuild:
            if let peer = shareBrowser.peers.first(where: { $0.name == parts[1] }) { startVisit(.wave, "", to: peer) } else { line("no \(parts[1]) nearby") }
        case "noteto" where parts.count > 2 && devBuild:
            if let peer = shareBrowser.peers.first(where: { $0.name == parts[1] }) { startVisit(.note, parts[2], to: peer) } else { line("no \(parts[1]) nearby") }
        case "sky" where parts.count > 1:
            if let s = SeasonSky(rawValue: parts[1]) {
                weather.startSky(s, duration: 12)
                for t in [0.6, 1.2, 2.0, 3.2] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                        if let p = self.weather.firstPanel, let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] { self.windowShot(p, to: "\(dir)/sky-\(s.rawValue)-\(t).png") }
                    }
                }
            }
            line("season today: \(Season.on(Date())?.rawValue ?? "none") · greeting: \(Season.greeting(on: Date()) ?? "-")")
        case "translatetext" where parts.count > 1 && devBuild:
            translateNow(parts.dropFirst().joined(separator: ":"), at: NSEvent.mouseLocation)
        case "translatequiet" where parts.count > 1 && devBuild:
            // The whole translation path without the panel: prints where it came from, which engine, and the result.
            Translator.translate(TranslateText.clean(parts.dropFirst().joined(separator: ":")), into: TranslateTarget.saved()) { out in line("translation: \(out)") }
        case "translateinto" where parts.count > 1 && devBuild:
            // Which language your English goes into ("off" leaves it as it is).
            UserDefaults.standard.set(parts[1] == "off" ? "" : parts[1], forKey: TranslateTarget.key)
            line("English now goes into \(TranslateTarget.asksEachTime() ? "the language you pick each time" : TranslateTarget.saved()?.name ?? "nothing")")
        case "translatestate":
            line("accessibility trusted=\(Highlight.trusted) · on this Mac: \(translateOnDevice.isEmpty ? "none" : translateOnDevice.joined(separator: ", ")) · Claude key saved=\(ClaudeKey.exists) · panel visible=\(translatePanel.isVisible) phase=\(translatePanel.model.phase)")
        case "translaterender" where devBuild:
            // The panel's three looks, drawn off screen (nothing appears).
            if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                let m = translatePanel.model
                m.styleID = style.id
                m.offered = [TranslateTarget(id: "es"), TranslateTarget(id: "ja")] + TranslateTarget.byName.filter { !["es", "ja"].contains($0.id) }
                m.recentCount = 2
                let looks: [(String, TranslateModel.Phase)] = [
                    ("waiting", .waiting),
                    ("choose", .choose),
                    ("done", .done(.translated("Where is the train station? I need to be there before six, and I don't know the way.", from: "es", by: .apple))),
                    ("into", .done(.translated("मैं कल सुबह आऊँगा, तुम चिंता मत करो।", from: "en", by: .apple, into: "hi"))),
                    ("access", .done(.failed(L("To read what you highlight, Void needs Accessibility: turn Void on in System Settings → Privacy & Security → Accessibility, then press the shortcut again. After Void is updated you may need to switch it off and on again."))))]
                for (name, phase) in looks {
                    m.phase = phase
                    for dark in [false, true] { translatePanel.renderPNG(to: "\(dir)/tr-\(name)-\(dark ? "dark" : "light").png", dark: dark) }
                }
                line("drew the translate panel")
            }
        case "translateshot" where parts.count > 1:
            if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] { windowShot(translatePanel, to: "\(dir)/translate-\(parts[1]).png") }
        case "dockstate":
            let titles = applicationDockMenu(NSApp)?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
            line("in Dock=\(showInDock) policy=\(NSRunningApplication.current.activationPolicy == .regular ? "regular (icon + dot)" : NSRunningApplication.current.activationPolicy == .accessory ? "accessory (menu bar only)" : "other") · Dock menu: \(titles.joined(separator: " | ")) · app menu: \(NSApp.mainMenu?.items.first?.submenu?.items.map { $0.isSeparatorItem ? "—" : $0.title }.joined(separator: " | ") ?? "-") · help: \(NSApp.helpMenu?.items.map(\.title) ?? [])")
        case "dock" where parts.count > 1:
            dashSet(.dock, parts[1] == "on")
            line("Show in Dock → \(parts[1])")
        case "recordstate":
            line("page=\(m.section.rawValue) recording=\(recordingShortcut?.rawValue ?? "-") notes=\(shortcutNotes.map { "\($0.key.rawValue): \($0.value)" }) registered=\(hotKeys.registeredCount) shortcuts=\(shortcuts.all.map { "\($0.key.rawValue)=\($0.value.label)" }.sorted())")
        case "tour":
            startTour()
        case "tourevent" where parts.count > 1 && devBuild:
            if let e = TourEvent(rawValue: parts[1]) { tourHeard(e) }
        case "tournext" where devBuild:
            tourNext()
        case "tourshot" where parts.count > 1:
            if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                windowShot(tourPanel, to: "\(dir)/tour-\(parts[1]).png")
                line("tour panel \(Int(tourPanel.frame.width))x\(Int(tourPanel.frame.height)) at \(tourPanel.frame.origin) visible=\(tourPanel.isVisible) key=\(tourPanel.isKeyWindow) step=\(tour.map { "\($0.step)" } ?? "none")")
            }
        case "thumbtime":
            // How long the Look page's 24 pictures take to draw from scratch.
            let t0 = CACurrentMediaTime()
            for st in Style.all { for stage in 1...Evolution.count {
                _ = VoidThumbs.image(st.id, stage, size: CGSize(width: 96, height: 104), frameWith: (1...Evolution.count).map { (st.id, $0) })
            } }
            line("24 form pictures: \(Int((CACurrentMediaTime() - t0) * 1000)) ms")
        case "dashshot" where parts.count > 1:
            if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] { dashShot(to: "\(dir)/\(parts[1]).png") }
        case "petshot" where parts.count > 1 && devBuild:
            if let dir = ProcessInfo.processInfo.environment["VOID_DASH_DIR"] {
                windowShot(sprites[0].panel, to: "\(dir)/pet-\(parts[1]).png")
                line("say=\(main.emote?.text ?? "-") queued=\(announcements.count) level=\(Progress.shared.level) xp=\(Progress.shared.xp)")
            }
        case "exit":
            exit(0)
        case "hide":
            if !hidden { toggleHidden() }
        case "dashalert":
            // The "Delete all notes?" confirmation must appear on the dashboard with the keyboard; Cancel keeps the notes,
            // Delete All removes them.
            func buttons(_ v: NSView) -> [NSButton] { ((v as? NSButton).map { [$0] } ?? []) + v.subviews.flatMap(buttons) }
            func pressInSheet(_ title: String) -> String {
                guard let sheet = dashboard.nsWindow?.attachedSheet, let v = sheet.contentView else { return "no sheet" }
                let all = buttons(v)
                if let b = all.first(where: { $0.title == title }) { b.performClick(nil); return "pressed \(title)" }
                return "no \(title) button (buttons: \(all.map(\.title)))"
            }
            addNote("dialog test one"); addNote("dialog test two")
            dashboard.show(section: .notes)
            let w = dashboard.nsWindow
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                m.testConfirm += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                    let sh = w?.attachedSheet
                    line("sheet shown=\(sh != nil) sheet key=\(sh?.isKeyWindow ?? false) on screen=\(sh?.isVisible ?? false) notes=\(NoteBook.shared.notes.count)")
                    line(pressInSheet("Cancel"))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                        line("after Cancel: sheet=\(w?.attachedSheet != nil) notes=\(NoteBook.shared.notes.count)")
                        m.testConfirm += 1
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            line(pressInSheet("Delete All"))
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                                line("after Delete All: sheet=\(w?.attachedSheet != nil) notes=\(NoteBook.shared.notes.count) dashboard shows \(m.s.notes.count)")
                            }
                        }
                    }
                }
            }
        case "dashclose":
            dashboard.close()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { line("after close: " + status()) }
        case "dashset":
            // Flip settings through the dashboard and read them back from the app.
            for k in [DashSetting.followCursor, .climb, .shy, .weather] {
                let before = m.s.on(k)
                m.binding(k).wrappedValue = !before
                let flipped = dashValue(k)
                m.binding(k).wrappedValue = before
                line("\(k): \(before) -> \(flipped) -> \(dashValue(k))  dashboard shows \(m.s.on(k))")
            }
            m.act { $0.dashSetStage(3) }
            line("stage pick 3: app stage \(currentStage), pet stage \(main.stage), dashboard \(m.s.currentStage)")
            m.act { $0.dashSetStage(0) }
            m.act { $0.dashSetLook("ember") }
            line("look ember: app \(style.id), dashboard \(m.s.styleID)")
            m.act { $0.dashSetLook("frost") }
            m.act { $0.dashSetSize(2) }
            line("size large: pet scale \(main.scale), dashboard index \(m.s.sizeIndex)")
            m.act { $0.dashSetSize(1) }
            m.act { $0.dashAddNote("in 30 min: dashboard test note") }
            line("note added: \(m.s.notes.first.map { "\($0.text) due=\($0.due != nil)" } ?? "none")")
            if let n = m.s.notes.first { m.act { $0.dashDeleteNote(n.id) } }
            line("notes after delete: \(m.s.notes.count)")
        case "clipmenu":
            // What the Clipboard submenu shows right now.
            let menu = NSMenu()
            populate(menu)
            let titles = menu.items.first { $0.title == "Clipboard" }?.submenu?.items.map { $0.isSeparatorItem ? "—" : $0.title } ?? []
            line("Clipboard menu: \(titles.prefix(6).joined(separator: " | "))")
        case "menudump":
            // The top of the menu plus the Wishes, Look and Journal submenus: title, tick, and whether it can be chosen.
            let menu = NSMenu()
            populate(menu)
            func show(_ it: NSMenuItem) -> String {
                it.isSeparatorItem ? "—" : "\(it.state == .on ? "✓ " : "")\(it.title)\(it.action == nil && it.submenu == nil ? " (grey)" : "")"
            }
            line("top: " + menu.items.prefix(4).map(show).joined(separator: " | "))
            for name in ["Today's Wishes", "Look", "Journal"] {
                guard let sub = menu.items.first(where: { $0.title.hasPrefix(name) })?.submenu else { line("no \(name) menu"); continue }
                line("\(name): " + sub.items.map(show).joined(separator: " | "))
                for it in sub.items where it.submenu != nil {
                    line("  \(it.title): " + it.submenu!.items.map(show).joined(separator: " | "))
                }
            }
        case "gatherclick":
            // One plain click on Void, through the same mouseUp a real click uses, then what's on the clipboard.
            let c = ClipboardHistory.shared
            line("bunch=\(c.bunch.map(\.lastPathComponent)) offer=\(bunchOfferUntil.map { "\(Int($0.timeIntervalSinceNow))s left" } ?? "none") say=\(main.debugState.components(separatedBy: "say=").last?.components(separatedBy: " icons=").first ?? "-")")
            let v = sprites[0].view
            if let e = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                          windowNumber: sprites[0].panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) {
                v.mouseUp(with: e)
            }
            let urls = (NSPasteboard.general.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
            line("after click: clipboard has \(urls.map(\.lastPathComponent)) offer=\(bunchOfferUntil == nil ? "used" : "still open") say=\(main.debugState.components(separatedBy: "say=").last?.components(separatedBy: " icons=").first ?? "-")")
        case "dashmenu":
            // A change made from the status menu should show up in the open dashboard within a second.
            toggleFollow()
            let want = main.followCursor
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
                line("menu changed follow -> \(want); dashboard shows \(m.s.on(.followCursor))")
                self.toggleFollow()
            }
        case "dashkeys":
            // ⌘A must reach text fields through the (hidden) main menu: in the dashboard and in the note box.
            func selectAllTest(_ w: NSWindow, _ label: String) {
                guard let tv = w.firstResponder as? NSTextView else { line("\(label): no text field focused (\(String(describing: w.firstResponder)))"); return }
                tv.insertText("hello void", replacementRange: tv.selectedRange())
                let before = tv.selectedRange()
                if let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: w.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                                            isARepeat: false, keyCode: 0) { NSApp.sendEvent(e) }
                line("\(label): selection \(before) -> \(tv.selectedRange()) of \(tv.string.count) characters · window key=\(w.isKeyWindow) app active=\(NSApp.isActive) keyWindow=\(NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "none")")
                tv.selectAll(nil); tv.delete(nil)
            }
            dashboard.show(section: .notes)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                if let w = self.dashboard.nsWindow { selectAllTest(w, "dashboard note field") }
                self.newNote()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    selectAllTest(self.notePanel, "New Note box")
                    self.notePanel.orderOut(nil)
                }
            }
        default:
            return false
        }
        return true
    }

    private func previews() -> [VoidPreviewNSView] {
        func walk(_ v: NSView) -> [VoidPreviewNSView] { ((v as? VoidPreviewNSView).map { [$0] } ?? []) + v.subviews.flatMap(walk) }
        return dashboard.nsWindow?.contentView.map(walk) ?? []
    }

    /// Test only: a picture of the dashboard window as the window server shows it (a process may capture its own windows).
    private func dashShot(to path: String) {
        if let w = dashboard.nsWindow { windowShot(w, to: path) } else { print("   couldn't capture the dashboard") }
    }

    /// Test only: one of Void's own windows as the window server shows it.
    private func windowShot(_ w: NSWindow, to path: String) {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard
              let sym = dlsym(dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW), "CGWindowListCreateImage"),
              let img = unsafeBitCast(sym, to: Fn.self)(.null, 8, UInt32(w.windowNumber), 1)?.takeRetainedValue() else {
            print("   couldn't capture \(path)"); return
        }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("   saved \(path) \(img.width)x\(img.height)"); fflush(stdout)
    }
}

enum Offscreen {
    static func render(width: Int, height: Int, to path: String, _ body: (CGContext) -> Void) {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let g = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = g
        body(g.cgContext)
        g.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func icon(to path: String) {
        render(width: 1024, height: 1024, to: path) { ctx in
            let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
            let shape = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            // A frosty night sky behind Frost.
            let night = makeGradient([(0, rgb(0.16, 0.24, 0.38)), (1, rgb(0.03, 0.05, 0.10))])
            ctx.drawLinearGradient(night, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
            var r = RNG(5)
            for _ in 0..<60 {
                let sx = r.range(110, 914), sy = r.range(330, 914), sr = r.range(1.5, 4.5)
                ctx.setFillColor(rgb(0.85, 0.94, 1.0, CGFloat(r.range(0.25, 0.8))))
                ctx.fillEllipse(in: CGRect(x: sx - sr, y: sy - sr, width: sr * 2, height: sr * 2))
            }
            var p = Pose()
            p.t = 0.6
            p.lookX = 0.12
            VoidRenderer(style: .frost).draw(in: ctx, pose: p, feet: CGPoint(x: 512, y: 200), scale: 5.0)
            ctx.restoreGState()
            ctx.addPath(shape)
            ctx.setStrokeColor(gray(0, 0.18))
            ctx.setLineWidth(3)
            ctx.strokePath()
        }
    }
}

// MARK: - Entry point

let args = CommandLine.arguments
func arg(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

if let out = arg("--designs") { Offscreen.designs(to: out, zoom: 1.5); exit(0) }
if let out = arg("--preview") { Offscreen.preview(to: out, zoom: 2, style: Style.named(arg("--skin") ?? "frost")); exit(0) }
if let out = arg("--designs-gif") { Offscreen.designsGIF(to: out); exit(0) }
if args.contains("--bench") {
    // Milliseconds to draw one frame of each form, at 2× (Retina) size.
    guard let ctx = CGContext(data: nil, width: 480, height: 560, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    ctx.scaleBy(x: 2, y: 2)
    for st in Style.all {
        var line = st.id.padding(toLength: 8, withPad: " ", startingAt: 0)
        for stage in 1...4 {
            let r = VoidRenderer(style: st, stage: stage)
            var p = Pose()
            let t0 = CACurrentMediaTime()
            for i in 0..<60 {
                p.t = Double(i) / 30
                ctx.clear(CGRect(x: 0, y: 0, width: 240, height: 280))
                r.draw(in: ctx, pose: p, feet: CGPoint(x: 120, y: 60), scale: 1)
            }
            line += String(format: "  s%d %5.2fms", stage, (CACurrentMediaTime() - t0) / 60 * 1000)
        }
        print(line)
    }
    exit(0)
}
if let out = arg("--wall-poses") {
    // Clinging to a window's left and right sides, and hanging from its top edge.
    Offscreen.render(width: 1500, height: 700, to: out) { ctx in
        ctx.scaleBy(x: 2, y: 2)
        ctx.setFillColor(gray(0.93)); ctx.fill(CGRect(x: 0, y: 0, width: 750, height: 350))
        for (i, look) in [(Style.frost, 2), (Style.ember, 4)].enumerated() {
            let x0 = CGFloat(i) * 375
            let win = CGRect(x: x0 + 110, y: 40, width: 160, height: 200)
            ctx.setFillColor(gray(1)); ctx.fill(win)
            ctx.setStrokeColor(gray(0.6)); ctx.stroke(win)
            ctx.setFillColor(gray(0.85)); ctx.fill(CGRect(x: win.minX, y: win.maxY - 18, width: win.width, height: 18))
            let r = VoidRenderer(style: look.0, stage: look.1)
            var climbL = Pose(); climbL.t = 1; climbL.rotation = .pi / 2; climbL.wind = -0.75; climbL.walkAmount = 1; climbL.walkPhase = 1
            r.draw(in: ctx, pose: climbL, feet: CGPoint(x: win.minX, y: win.minY + 90), scale: 0.8)
            var climbR = Pose(); climbR.t = 2; climbR.rotation = -.pi / 2; climbR.wind = 0.75
            r.draw(in: ctx, pose: climbR, feet: CGPoint(x: win.maxX, y: win.minY + 130), scale: 0.8)
            var hang = Pose(); hang.t = 3; hang.rotation = .pi; hang.billow = 1
            r.draw(in: ctx, pose: hang, feet: CGPoint(x: win.midX, y: win.maxY), scale: 0.8)
        }
    }
    exit(0)
}
if let out = arg("--evolutions") { Offscreen.evolutions(to: out, zoom: 1.5); exit(0) }
if let out = arg("--evolutions-gif") { Offscreen.designsGIF(to: out, styles: Style.all, stage: Int(arg("--stage") ?? "4") ?? 4); exit(0) }
if let out = arg("--candidates") { Offscreen.designs(to: out, zoom: 1.5, styles: Style.candidates); exit(0) }
if let out = arg("--candidates-gif") { Offscreen.designsGIF(to: out, styles: Style.candidates); exit(0) }
if let out = arg("--icon") { Offscreen.icon(to: out); exit(0) }
if let dir = arg("--test-sounds") { Synth.write(to: dir); print("wrote", SFX.allCases.count, "sounds"); exit(0) }
if let file = arg("--test-keep") {
    Pocket.folderOverride = URL(fileURLWithPath: arg("--pocket") ?? NSTemporaryDirectory()).appendingPathComponent("VoidPocketTest")
    let pb = NSPasteboard(name: NSPasteboard.Name("void-test"))
    let kept = Pocket.keep([URL(fileURLWithPath: file)], pasteboard: pb)
    print("kept:", kept.map(\.path))
    print("pasteboard types:", pb.types?.map(\.rawValue) ?? [])
    print("pocket items:", Pocket.items().map(\.lastPathComponent))
    exit(0)
}
if let name = arg("--test-digest"), let file = arg("--file") {
    // e.g. --test-digest cutout --file a.png --pocket /tmp/x   (several files: --file a.pdf,b.pdf)
    Pocket.folderOverride = URL(fileURLWithPath: arg("--pocket") ?? NSTemporaryDirectory()).appendingPathComponent("VoidPocketTest")
    let urls = file.split(separator: ",").map { URL(fileURLWithPath: String($0)) }
    guard let action = Digest.Action(rawValue: name) else { print("unknown action"); exit(1) }
    print("offered for these files:", Digest.actions(for: urls).map(\.rawValue))
    Digest.run(action, on: urls) { result in
        switch result {
        case .success(let out):
            let size = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            print("OK \(action.rawValue) -> \(out.lastPathComponent) (\(size / 1024) KB)")
        case .failure(let e): print("FAILED \(action.rawValue): \(e.localizedDescription)")
        }
        exit(0)
    }
    RunLoop.main.run()
}
if let out = arg("--test-make-video") {
    // Renders 3 seconds of Void walking into an MP4, as test material for the video digests.
    let size = CGSize(width: 480, height: 360)
    let writer = try! AVAssetWriter(outputURL: URL(fileURLWithPath: out), fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264,
                                   AVVideoWidthKey: size.width, AVVideoHeightKey: size.height])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    let renderer = VoidRenderer(style: .frost)
    var pose = Pose()
    for i in 0..<90 {
        while !input.isReadyForMoreMediaData { usleep(1000) }
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &pb)
        guard let buf = pb else { continue }
        CVPixelBufferLockBaseAddress(buf, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                            bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        ctx.setFillColor(gray(0.3)); ctx.fill(CGRect(origin: .zero, size: size))
        pose.t = Double(i) / 30; pose.walkPhase = pose.t * 7.5; pose.walkAmount = 1; pose.wind = -0.4
        renderer.draw(in: ctx, pose: pose, feet: CGPoint(x: 140 + Double(i) * 2, y: 60), scale: 1.6)
        CVPixelBufferUnlockBaseAddress(buf, [])
        adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
    }
    input.markAsFinished()
    writer.finishWriting { exit(0) }
    RunLoop.main.run()
}
if args.contains("--test-clipboard") {
    let pb = NSPasteboard(name: NSPasteboard.Name("void-clip-test"))
    let h = ClipboardHistory.shared
    h.pasteboard = pb
    pb.clearContents(); pb.setString("hello from the test", forType: .string); h.poll()
    pb.clearContents(); pb.setString("s3cret-password", forType: .string)
    pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")); h.poll()
    pb.clearContents(); pb.writeObjects([URL(fileURLWithPath: "/Applications/Void.app") as NSURL]); h.poll()
    pb.clearContents()
    let img = NSImage(size: NSSize(width: 64, height: 32), flipped: false) { r in NSColor.systemTeal.setFill(); r.fill(); return true }
    pb.writeObjects([img]); h.poll()
    pb.clearContents(); pb.setString("hello from the test", forType: .string); h.poll()
    print("history (newest first):", h.items.map { "\($0.kind): \($0.title)" })
    h.restore(2)
    print("after restoring #3, clipboard has:", pb.readObjects(forClasses: [NSURL.self], options: nil) ?? [], "; history top:", h.items.first?.title ?? "-")
    h.poll()
    print("own write recorded again?", h.items.count != 4 ? "yes (bug)" : "no")
    h.clear()
    exit(0)
}
if args.contains("--test-gather") {
    // Files copied one after another gather into a bunch; a gap over a minute starts a new one.
    let pb = NSPasteboard(name: NSPasteboard.Name("void-gather-test"))
    let h = ClipboardHistory.shared
    h.pasteboard = pb
    var t = Date()
    h.now = { t }
    var offers: [Int] = []
    h.onBunch = { offers.append($0) }
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
    func f(_ n: String) -> URL { dir.appendingPathComponent(n) }
    func copy(_ names: [String], after secs: Double) {
        t = t.addingTimeInterval(secs)
        pb.clearContents(); pb.writeObjects(names.map { f($0) as NSURL }); h.poll()
    }
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func names() -> [String] { h.bunch.map(\.lastPathComponent) }

    copy(["a.txt"], after: 0)
    check("one file: no offer", offers.isEmpty && names() == ["a.txt"])
    copy(["b.txt"], after: 30)
    check("second file 30 s later: offer 2", offers == [2] && names() == ["a.txt", "b.txt"])
    t = t.addingTimeInterval(10); pb.clearContents(); pb.setString("some text", forType: .string); h.poll()
    check("copying text leaves the bunch alone, but the offer no longer fits the clipboard", names() == ["a.txt", "b.txt"] && !h.bunchIsLatestCopy)
    copy(["c.txt", "d.txt"], after: 40)
    check("two more in one copy 50 s after the last file: offer 4, fitting the clipboard", offers == [2, 4] && names() == ["a.txt", "b.txt", "c.txt", "d.txt"] && h.bunchIsLatestCopy)
    copy(["b.txt"], after: 55)
    check("copying b again: no duplicate, offer 4 again", offers == [2, 4, 4] && names().count == 4)
    let n = h.copyBunch()
    let onBoard = (pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] ?? []).map(\.lastPathComponent)
    check("copy all puts 4 files on the clipboard in copy order", n == 4 && onBoard == ["a.txt", "b.txt", "c.txt", "d.txt"])
    let before = h.items.count
    h.poll()
    check("Void's own write is not recorded in history", h.items.count == before)
    check("after Copy All, a click offer no longer applies", !h.bunchIsLatestCopy)
    copy(["e.txt"], after: 61)
    check("a copy 61 s after the last starts a new bunch", names() == ["e.txt"] && offers.count == 3)
    copy(["f.txt", "g.txt"], after: 5)
    check("new bunch grows: offer 3", offers.last == 3 && names() == ["e.txt", "f.txt", "g.txt"])
    copy(["x.txt", "y.txt"], after: 90)
    check("one copy of two files after a gap: no offer (already together)", offers.count == 4 && names() == ["x.txt", "y.txt"])
    h.clear()
    check("Clear History empties the bunch", h.bunch.isEmpty)
    exit(0)
}
if args.contains("--test-levels") {
    // Levels, rewards, wishes, caps and streaks, on a throwaway settings store (never the real one).
    let suite = "void-levels-test"
    let d = UserDefaults(suiteName: suite)!
    d.removePersistentDomain(forName: suite)
    var t = Date()
    func fresh() -> Progress { let p = Progress(defaults: d); p.now = { t }; return p }
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    func day(_ date: Date) -> String { Progress.dayKey(date) }

    check("curve: level 1 at 0, 195 XP is level 5, top level 30 at 4060", Levels.xp(for: 1) == 0 && Levels.level(for: 195) == 5
          && Levels.xp(for: 30) == 4060 && Levels.level(for: 99_999) == 30)
    check("stages at levels 10 and 20: Elder 540 XP, Ascended 1900 XP (were 600 and 2000)", Evolution.thresholds == [0, 0, 540, 1900])
    check("each level costs more than the last", (1..<29).allSatisfy { Levels.cost($0 + 1) > Levels.cost($0) })
    check("every level from 2 to 30 unlocks something", (2...30).allSatisfy { !Rewards.at($0).isEmpty })
    check("every reward names a real trail, bubble or stage", Rewards.all.allSatisfy { r in
        switch r.kind {
        case .trail: return Trail.named(r.id).id == r.id
        case .bubble: return BubbleTint.named(r.id).id == r.id
        case .stage: return Levels.stageLevels[Int(r.id)! - 1] == r.level
        case .title: return !r.id.isEmpty
        }
    })

    // Someone who already has XP from before levels existed (the numbers mirror a real journal).
    d.set(195, forKey: "evo.xp"); d.set(4, forKey: "evo.count.day"); d.set(day(t), forKey: "evo.lastDay")
    d.set(17, forKey: "evo.pokes.\(day(t))")
    let p = fresh()
    p.wishAllowed = { $0.id != "gather" }
    check("first run with levels: starts quietly at level 5", p.startLevels() && p.level == 5 && p.xp == 195)
    check("…only once", !fresh().startLevels())
    check("…day streak starts at 1", p.dayStreak == 1)
    check("…nothing equipped for you; level-5 rewards are open", p.equipped(.trail) == "skin" && Rewards.level(.trail, "snow") <= p.level)
    check("same day: no second day bonus", p.checkNewDay() == nil)
    check("today's wishes: 3 different, at most one about focus, none needing clipboard history",
          Set(p.todayWishes.map(\.wish.id)).count == 3 && p.todayWishes.filter { $0.wish.isFocus }.count <= 1
          && !p.todayWishes.contains { $0.wish.id == "gather" })
    check("relaunching keeps today's wishes", fresh().todayWishes.map(\.wish.id) == p.todayWishes.map(\.wish.id))

    p.setWishes(["poke", "note", "visit"])
    var g = Progress.Gain()
    for _ in 0..<4 { g = p.add(.poke) }
    check("17 pokes earlier today: past the cap of 10, pokes earn nothing…", g.xp == 0 && p.xp == 195)
    g = p.add(.poke)
    check("…but still count toward the poke wish: 5th poke grants it, +10", g.wishesDone.map(\.id) == ["poke"] && g.xp == 10)
    g = p.add(.note)
    check("a note: +3, and its wish +10", g.xp == 13 && g.wishesDone.map(\.id) == ["note"] && !g.allWishes)
    g = p.add(.visit)
    check("dashboard visit grants the last wish: +10, +15 for all three", g.xp == 25 && g.allWishes && p.wishStreak == 1)
    check("…a wish isn't granted twice", p.add(.visit).wishesDone.isEmpty)
    check("XP so far 195 + 48 = 243, level 6", p.xp == 243 && p.level == 6)

    g = p.add(.kept, times: 12)
    check("12 files in one drop earn for 5 (15 XP)", g.xp == 15 && p.count(.kept) == 12)
    for _ in 0..<6 { _ = p.add(.note) }
    check("notes stop earning after 5 a day", p.add(.note).xp == 0)

    t = Calendar.current.date(byAdding: .day, value: 1, to: t)!
    g = p.checkNewDay()!
    check("next day: day 2 in a row, 25 + 5 XP", g.newDay && g.dayStreak == 2 && g.xp == 30 && p.dayStreak == 2)
    check("…new wishes, caps reset (a poke earns again)", p.todayWishes.allSatisfy { !$0.done } && p.add(.poke).xp == 1)
    p.setWishes(["note", "visit", "focus"])
    _ = p.add(.note); _ = p.add(.visit); g = p.add(.focusDone)
    check("all three again the next day: wish streak 2", g.allWishes && p.wishStreak == 2)

    t = Calendar.current.date(byAdding: .day, value: 2, to: t)!
    g = p.checkNewDay()!
    check("a day missed: streak back to 1, no bonus", g.dayStreak == 1 && g.xp == 25 && p.wishStreak == 0)

    let week = p.recentDays(7)
    check("XP by day: the two days counted, then the missed day empty, then today's 25",
          week.count == 7 && week.prefix(3).allSatisfy { $0.xp == nil } && week[3].xp == 75 && week[4].xp == 89
          && week[5].xp == nil && week[6].xp == 25 && p.xpToday == 25)
    let before = p.level
    g = p.add(.focusMinute, times: 1900 - p.xp)
    check("one big gain crosses several levels and reports each reward", g.fromLevel == before && g.toLevel == 20
          && g.rewards == (before + 1...20).flatMap(Rewards.at))
    check("…and earns Ascended (stage 4)", g.newStage == 4 && p.earnedStage == 4)

    p.equip(.bubble, "midnight", byYou: false)
    check("Void wears a new unlock when you haven't picked one", p.equipped(.bubble) == "midnight")
    p.equip(.bubble, "mist", byYou: true)
    p.equip(.bubble, "lilac", byYou: false)
    check("…but never replaces one you picked", p.equipped(.bubble) == "mist")
    p.equip(.trail, "golddust", byYou: true)
    check("a locked reward can't be worn", p.equipped(.trail) != "golddust")
    d.set("golddust", forKey: "reward.trail")
    check("a stored reward above your level falls back to the default", p.equipped(.trail) == "skin")

    d.removePersistentDomain(forName: suite)
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-pocket") {
    // Sorting, kinds, duplicates and old files, on a throwaway folder (never the real Pocket).
    let fm = FileManager.default
    let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("VoidPocketTidyTest-\(getpid())")
    let src = root.appendingPathComponent("src"), pocket = root.appendingPathComponent("Pocket")
    try? fm.createDirectory(at: src.appendingPathComponent("Stuff"), withIntermediateDirectories: true)
    Pocket.folderOverride = pocket
    let pb = NSPasteboard(name: NSPasteboard.Name("void-pocket-test"))
    func file(_ name: String, _ data: Data) -> URL { let u = src.appendingPathComponent(name); try? data.write(to: u); return u }
    let a = file("a.txt", Data("hello".utf8)), b = file("b.txt", Data("world".utf8))
    let c = file("c.png", Data(repeating: 7, count: 40)), d = file("d.pdf", Data(repeating: 1, count: 3000))
    try? Data(repeating: 2, count: 100).write(to: src.appendingPathComponent("Stuff/inside.bin"))
    Pocket.keep([a], pasteboard: pb); Pocket.keep([a], pasteboard: pb)
    Pocket.keep([b, c, d, src.appendingPathComponent("Stuff")], pasteboard: pb)
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    let all = Pocket.entries()
    let names = Set(all.map(\.name))
    check("six things kept, the second copy of a.txt named a 2.txt", all.count == 6 && names == ["a.txt", "a 2.txt", "b.txt", "c.png", "d.pdf", "Stuff"])
    func kind(_ n: String) -> Pocket.Kind? { all.first { $0.name == n }?.kind }
    check("kinds: text and PDF are documents, PNG a picture, a folder a folder",
          kind("a.txt") == .documents && kind("d.pdf") == .documents && kind("c.png") == .pictures && kind("Stuff") == .folders)
    check("a folder's size is what's inside it", all.first { $0.name == "Stuff" }?.size == 100)
    let dups = Pocket.duplicates(in: all)
    check("one duplicate group: a.txt and a 2.txt, keeping a.txt (same size but different contents doesn't count)",
          dups.count == 1 && dups[0].map(\.name) == ["a.txt", "a 2.txt"])
    check("nothing is older than 30 days today", Pocket.older(than: 30, in: all).isEmpty)
    let ancient = file("ancient.txt", Data("from long ago".utf8))
    try? fm.setAttributes([.creationDate: Date().addingTimeInterval(-365 * 86_400), .modificationDate: Date().addingTimeInterval(-365 * 86_400)],
                          ofItemAtPath: ancient.path)
    Pocket.keep([ancient], pasteboard: pb)
    let kept = Pocket.entries().first { $0.name == "ancient.txt" }
    check("a file made a year ago but kept today counts as kept today, not old",
          kept != nil && Pocket.older(than: 30, in: [kept!]).isEmpty && abs(kept!.added.timeIntervalSinceNow) < 120)
    let unknown = Pocket.Entry(url: URL(fileURLWithPath: "/x"), added: .distantPast, addedKnown: false, size: 1, isFolder: false, kind: .other)
    check("a file with no kept date is never old", Pocket.older(than: 1, in: [unknown]).isEmpty)
    check("in 31 days, everything is", Pocket.older(than: 30, in: all, now: Date().addingTimeInterval(31 * 86_400)).count == 6)
    check("largest first: d.pdf, then the folder", Pocket.sorted(all, by: .largest).prefix(2).map(\.name) == ["d.pdf", "Stuff"])
    check("by name: natural order", Pocket.sorted(all, by: .name).map(\.name).filter { $0.hasSuffix(".txt") } == ["a 2.txt", "a.txt", "b.txt"])
    check("search: every word, any case", Pocket.matching(all, "A 2").map(\.name) == ["a 2.txt"] && Pocket.matching(all, "txt").count == 3
          && Pocket.matching(all, "").count == 6)
    try? fm.removeItem(at: root)
    pb.releaseGlobally()
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
/// Tests: a stand-in for GitHub, so the update check's whole path runs without the network.
final class UpdateStub: URLProtocol {
    static var reply: (code: Int, body: Data?, offline: Bool) = (200, nil, false)
    static var seen: [URLRequest] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        UpdateStub.seen.append(request)
        if UpdateStub.reply.offline { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)); return }
        let r = HTTPURLResponse(url: request.url!, statusCode: UpdateStub.reply.code, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: r, cacheStoragePolicy: .notAllowed)
        if let b = UpdateStub.reply.body { client?.urlProtocol(self, didLoad: b) }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
if args.contains("--test-translate") {
    // Translating highlighted text, without the network or the Accessibility permission: the parts that decide things.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    check("which language: Spanish, Russian, Japanese, English",
          TranslateText.language(of: "¿Dónde está la estación de tren, por favor?") == "es"
          && TranslateText.language(of: "Где находится железнодорожный вокзал?") == "ru"
          && TranslateText.language(of: "駅はどこにありますか？") == "ja"
          && TranslateText.language(of: "Where is the train station, please?") == "en")
    check("language names for the panel", TranslateText.name("es") == "Spanish" && TranslateText.name("ja") == "Japanese" && TranslateText.name(nil) == nil)
    check("text is trimmed, no more than two line breaks in a row, at most 2,000 characters",
          TranslateText.clean("  hola\r\n\n\n\nmundo  ") == "hola\n\nmundo" && TranslateText.clean(String(repeating: "a", count: 5000)).count == 2000)
    var english: Translator.Outcome?
    Translator.translate("This sentence is already written in English.") { english = $0 }
    check("English stays as it is, without asking anyone", english == .alreadyEnglish)
    let b = TranslateAPI.body("hola")
    let msgs = b["messages"] as? [[String: Any]]
    let firstText = ((msgs?.first?["content"] as? [[String: Any]])?.first?["text"]) as? String
    check("Claude is asked for a plain translation into English with Haiku, not in Void's voice",
          b["model"] as? String == TalkBrain.claudeHaiku.rawValue && (b["system"] as? String)?.contains("into English") == true
          && (b["system"] as? String) != TalkPrompt.persona && firstText == "hola" && msgs?.count == 1 && b["output_config"] != nil)
    func reply(_ status: Int, _ json: String) -> Result<String, TalkFailure> { TranslateAPI.parse(status: status, data: Data(json.utf8)) }
    check("Claude's answer is the translation, trimmed",
          reply(200, #"{"content":[{"type":"text","text":"  hello\n"}],"stop_reason":"end_turn"}"#) == .success("hello"))
    check("a refused key, a busy Claude, a refusal and an empty answer are told apart",
          reply(401, "{}") == .failure(.badKey) && reply(529, "{}") == .failure(.busy)
          && reply(200, #"{"content":[],"stop_reason":"refusal"}"#) == .failure(.refused)
          && reply(200, #"{"content":[{"type":"text","text":"  "}]}"#) == .failure(.other("odd answer")))
    check("only a highlight starts a translation: a drag or a double click, not a plain click",
          Highlight.isHighlight(from: .zero, to: CGPoint(x: 40, y: 0), clicks: 1) && Highlight.isHighlight(from: .zero, to: .zero, clicks: 2)
          && !Highlight.isHighlight(from: .zero, to: CGPoint(x: 1, y: 1), clicks: 1))
    check("text already highlighted when the shortcut is pressed is translated at once",
          Highlight.onPress(.text("hola"), voidInFront: false) == .translate("hola"))
    check("an app that says nothing is highlighted (a chat app's typing box) is still copied with ⌘C",
          Highlight.onPress(.nothing, voidInFront: false) == .copy)
    check("an app that can't say what's highlighted is copied with ⌘C first",
          Highlight.onPress(.unsupported, voidInFront: false) == .copy)
    check("with Void itself in front it never reads or copies from Void: it waits",
          Highlight.onPress(.text("x"), voidInFront: true) == .wait && Highlight.onPress(.unsupported, voidInFront: true) == .wait)
    check("after a highlight, text is translated and anything else is copied with ⌘C",
          Highlight.afterHighlight(.text("hola")) == .translate("hola") && Highlight.afterHighlight(.nothing) == .copy
          && Highlight.afterHighlight(.unsupported) == .copy)
    var keysUp = false
    Highlight.whenKeysUp(limit: 0) { keysUp = true }
    check("waiting for the shortcut's keys to be let go never hangs", keysUp)
    let hinglish = "bhai bhi bol rahe hain, mene kya kiya tha apko jo apne mujhe maar diye, kisi ko bhi samjhao lekin humari sonch yeh bohat galat hai"
    check("Hindi typed in English letters is recognised (the detector alone calls it Indonesian or Polish)",
          TranslateText.romanized(hinglish) == "hi" && TranslateText.romanized("mujhe pani chahiye") == "hi"
          && TranslateText.romanized("yaar kal party mein bahut maza aaya, tum kyun nahi aaye?") == "hi")
    check("so is Malayalam typed in English letters",
          TranslateText.romanized("ente amma innu varilla, naale varum") == "ml"
          && TranslateText.romanized("ningal evide aanu? njan kure neram aayi wait cheyyunnu") == "ml")
    check("but not Spanish, Italian, English with one Hindi word, or Hindi in its own script",
          TranslateText.romanized("¿Dónde está la estación de tren, por favor?") == nil
          && TranslateText.romanized("Ciao, hai visto il film? Non hai tempo stasera?") == nil
          && TranslateText.romanized("Thanks a lot bhai, see you tomorrow") == nil
          && TranslateText.romanized("It was a mere hum of the engine") == nil && TranslateText.romanized("Ivan has a mole") == nil
          && TranslateText.romanized("मुझे पानी चाहिए") == nil)
    func plan(_ t: String, key: Bool, model: Bool, into: String? = nil) -> Translator.Plan {
        Translator.plan(t, into: TranslateTarget.named(into), claudeKey: { key }, model: { model })
    }
    check("Hindi in English letters: Claude with a key, then Apple Intelligence; without a key, Apple Intelligence alone",
          plan(hinglish, key: true, model: true).steps == [.claude, .model]
          && plan(hinglish, key: false, model: true) == .init(from: "hi", romanized: true, steps: [.model]))
    check("Malayalam in English letters goes only to Claude; with no key, a message says so",
          plan("ente amma innu varilla, naale varum", key: true, model: true).steps == [.claude]
          && plan("ente amma innu varilla, naale varum", key: false, model: true).steps.isEmpty
          && Translator.cantMessage(plan("ente amma innu varilla, naale varum", key: false, model: true), modelOn: true).contains("Malayalam"))
    check("other text in English letters: Apple Intelligence, then Apple's translation, then Claude",
          plan("¿Dónde está la estación de tren, por favor?", key: true, model: true).steps == [.model, .apple(from: "es", to: "en"), .claude])
    check("without Apple Intelligence (an Intel Mac, or it's off) it works as before: Apple's translation, then Claude",
          plan("¿Dónde está la estación de tren, por favor?", key: true, model: false).steps == [.apple(from: "es", to: "en"), .claude]
          && plan(hinglish, key: false, model: false).steps.isEmpty
          && Translator.cantMessage(plan(hinglish, key: false, model: false), modelOn: false).contains("Apple Intelligence"))
    check("Hindi in its own script still goes to Apple's translation first",
          plan("मुझे पानी चाहिए", key: true, model: true) == .init(from: "hi", steps: [.apple(from: "hi", to: "en"), .claude]))
    var asked = false
    check("English is answered without looking for a key or the model",
          plan("This sentence is already written in English.", key: true, model: true).english
          && Translator.plan("This sentence is already written in English.", claudeKey: { asked = true; return true }, model: { asked = true; return true }).english && !asked)
    let mine = "I will come tomorrow morning, don't worry about it."
    check("your English goes into the language you chose: Apple's translation, then Claude",
          plan(mine, key: true, model: true, into: "hi") == .init(from: "en", into: "hi", steps: [.apple(from: "en", to: "hi"), .claude])
          && plan(mine, key: false, model: true, into: "es").steps == [.apple(from: "en", to: "es")])
    check("Hindi in English letters: Claude, then Apple Intelligence; Malayalam in English letters: only Claude",
          plan(mine, key: true, model: true, into: "hi-Latn").steps == [.claude, .model]
          && plan(mine, key: false, model: true, into: "hi-Latn").steps == [.model]
          && plan(mine, key: false, model: true, into: "ml-Latn").steps.isEmpty
          && plan(mine, key: true, model: true, into: "ml-Latn").steps == [.claude])
    check("with no language chosen, English is left as it is",
          plan(mine, key: true, model: true).english && !plan(mine, key: true, model: true, into: "hi").english)
    check("languages from other languages still come into English, whatever you chose for yours",
          plan("मुझे पानी चाहिए", key: false, model: true, into: "ml").into == nil)
    check("when this Mac can't write it, the message names the language and how to get there",
          Translator.cantMessage(plan(mine, key: false, model: true, into: "ml"), modelOn: true).contains("Malayalam")
          && Translator.cantMessage(plan(mine, key: false, model: false, into: "hi-Latn"), modelOn: false).contains("Apple Intelligence")
          && !Translator.cantMessage(plan(mine, key: false, model: true, into: "ta"), modelOn: true).contains("Download"))
    let intoBody = TranslateAPI.body("hello", into: TranslateTarget(id: "hi-Latn"))
    check("Claude is asked for Hindi in English letters, the way people type it in chats",
          (intoBody["system"] as? String)?.contains("Hindi, written in English letters") == true
          && (TranslateAPI.body("hello")["system"] as? String)?.contains("into English") == true)
    let sd = UserDefaults(suiteName: "void.test.translate.\(UUID().uuidString)")!
    check("Void asks each time to start with; a choice is kept; \"\" leaves English as it is; \"ask\" asks again",
          TranslateTarget.asksEachTime(sd) && TranslateTarget.saved(sd) == nil
          && { sd.set("", forKey: TranslateTarget.key); return !TranslateTarget.asksEachTime(sd) && TranslateTarget.saved(sd) == nil }()
          && { sd.set("ask", forKey: TranslateTarget.key); return TranslateTarget.asksEachTime(sd) && TranslateTarget.saved(sd) == nil }() && { sd.set("hi", forKey: TranslateTarget.key); return TranslateTarget.saved(sd)?.id == "hi" }() && { sd.set("ml-Latn", forKey: TranslateTarget.key); return TranslateTarget.saved(sd)?.name == "Malayalam in English letters" }()
          && { sd.set("", forKey: TranslateTarget.key); return TranslateTarget.saved(sd) == nil }())
    let rd = UserDefaults(suiteName: "void.test.translate.recent.\(UUID().uuidString)")!
    for id in ["ja", "es", "ja"] { TranslateTarget.remember(TranslateTarget(id: id), rd) }
    check("the languages offered: your last picks first (newest first, no repeats), then the rest by name",
          TranslateTarget.offered(rd).prefix(2).map(\.id) == ["ja", "es"] && TranslateTarget.offered(rd).count == TranslateTarget.ids.count
          && TranslateTarget.byName.first?.id == "ar")
    for id in ["fr", "de"] { TranslateTarget.remember(TranslateTarget(id: id), rd) }
    check("only the last three picks are kept", TranslateTarget.recent(rd).map(\.id) == ["de", "fr", "ja"])
    check("English is told apart from other languages and from Hindi typed in English letters",
          Translator.isEnglish("I will come tomorrow morning, don't worry about it.")
          && !Translator.isEnglish("Main kal subah aaunga, tum chinta mat karo yaar")
          && !Translator.isEnglish("¿Dónde está la estación de tren? Necesito llegar antes de las seis."))
    check("Translate has a shortcut people can see: ⌃⌥T by default", ShortcutAction.translate.defaultCombo?.label == "⌃⌥T" && ShortcutAction.translate.defaultCombo?.problem == nil)
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-seasons") {
    // Which days are which season, in a fixed time zone, across the turn of the year.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "Pacific/Auckland")!
    func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }
    func season(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Season? { Season.on(day(y, m, d, h), calendar: cal) }
    check("October 23 is nothing; 24 to 31 is Halloween; November 1 is nothing",
          season(2026, 10, 23) == nil && season(2026, 10, 24) == .halloween && season(2026, 10, 31, 23) == .halloween && season(2026, 11, 1, 0) == nil)
    check("all of December up to the 30th", season(2026, 12, 1, 0) == .december && season(2026, 12, 30, 23) == .december && season(2026, 11, 30, 23) == nil)
    check("December 31 and January 1 are New Year, January 2 isn't",
          season(2026, 12, 31, 0) == .newYear && season(2027, 1, 1, 23) == .newYear && season(2027, 1, 2, 0) == nil)
    check("the rest of the year is nothing", [(2026, 3, 14), (2026, 6, 1), (2026, 9, 30), (2027, 2, 14)].allSatisfy { season($0.0, $0.1, $0.2) == nil })
    check("greetings: boo, snow, the last night, then happy new year",
          Season.greeting(on: day(2026, 10, 30), calendar: cal) == "boo." && Season.greeting(on: day(2026, 12, 12), calendar: cal) == "snow's coming…"
          && Season.greeting(on: day(2026, 12, 31), calendar: cal) == "last night of the year ✦" && Season.greeting(on: day(2027, 1, 1), calendar: cal) == "happy new year ✦"
          && Season.greeting(on: day(2027, 5, 5), calendar: cal) == nil)
    check("the same moment is read in your own time zone", {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let m = utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 12))!     // Jan 1 01:00 in Auckland
        return Season.greeting(on: m, calendar: utc) == "last night of the year ✦" && Season.greeting(on: m, calendar: cal) == "happy new year ✦"
    }())
    check("seasonal skies aren't weather you can call", !WeatherKind.allCases.map(\.rawValue).contains("bats") && !WeatherKind.allCases.map(\.rawValue).contains("fireworks"))
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-reminders") {
    // Apple Reminders through a stand-in store (never the real Reminders app) and throwaway notes.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    final class FakeReminders: ReminderStore {
        var authorized = true
        var added: [(String, Date)] = []
        var removed: [String] = []
        func requestAccess(_ done: @escaping (Bool) -> Void) { done(authorized) }
        func add(title: String, due: Date) -> String? { guard authorized else { return nil }; added.append((title, due)); return "fake-\(added.count)" }
        func remove(_ id: String) { removed.append(id) }
    }
    let suite = "void-reminders-test-\(getpid())"
    let d = UserDefaults(suiteName: suite)!
    let old = #"[{"id":"7C8E2A54-2D0E-4A55-9D4B-1E4C1A0B9F10","text":"old note","created":0,"fired":false}]"#
    d.set(Data(old.utf8), forKey: "notes.v1")
    let book = NoteBook(defaults: d)
    check("notes saved before Apple Reminders existed still load", book.notes.count == 1 && book.notes[0].text == "old note" && book.notes[0].appleID == nil)
    let fake = FakeReminders()
    book.reminders = fake
    let now = Date()
    _ = book.add("in 20 min: stretch", now: now)
    check("switched off: nothing goes to Reminders", fake.added.isEmpty && book.notes[0].appleID == nil)
    book.syncToReminders = true
    let r = book.add("in 20 min: stretch", now: now)
    check("on: a reminder with a time goes to Reminders, with its time", fake.added.count == 1 && fake.added[0].0 == "stretch"
          && abs(fake.added[0].1.timeIntervalSince(now.addingTimeInterval(1200))) < 1 && r?.appleID == "fake-1" && book.notes[0].appleID == "fake-1")
    _ = book.add("buy milk", now: now)
    _ = book.add(text: "from Talk", due: now.addingTimeInterval(3600))
    check("a note without a time doesn't; one from Talk with a time does", fake.added.count == 2 && fake.added[1].0 == "from Talk")
    let saved = NoteBook(defaults: d)
    check("the link to Reminders is saved with the note", saved.notes.first { $0.text == "stretch" }?.appleID == "fake-1")
    if let n = book.notes.first(where: { $0.text == "stretch" }) { book.remove(n.id) }
    check("deleting it in Void removes it from Reminders", fake.removed == ["fake-1"])
    book.clear()
    check("Delete All removes the rest of Void's own", fake.removed == ["fake-1", "fake-2"])
    fake.authorized = false
    _ = book.add("in 5 min: tea", now: now)
    check("without access: the note is kept, nothing else happens", book.notes.count == 1 && book.notes[0].appleID == nil && fake.added.count == 2)
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let c = ReminderSync.components(Date(timeIntervalSince1970: 1_797_000_000), calendar: cal)
    check("the time Reminders gets: to the minute, in your time zone", c.year == 2026 && c.month == 12 && c.day == 11 && c.hour == 14 && c.minute == 40 && c.timeZone == cal.timeZone)
    d.removePersistentDomain(forName: suite)
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-updates") {
    // Versions, which links may be opened, reading GitHub's answer, every kind of reply, the request itself, and the
    // problem report's format.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    let C = UpdateCheck.self
    check("versions compare as numbers: 1.10 > 1.9, 2 > 1.9.9, v1.2 = 1.2, 1.0 = 1",
          C.compare("1.10", "1.9") == .orderedDescending && C.compare("2", "1.9.9") == .orderedDescending
          && C.compare("v1.2", "1.2") == .orderedSame && C.compare("1.0", "1") == .orderedSame && C.compare("1.9", "1.10") == .orderedAscending)
    check("a pre-release comes before its release", C.compare("1.2-beta", "1.2") == .orderedAscending && C.compare("1.3-beta", "1.2") == .orderedDescending)
    check("repo names: owner/name only", C.isRepo("someone/void") && C.isRepo("some-one/void.app_2")
          && !C.isRepo("") && !C.isRepo("void") && !C.isRepo("a/b/c") && !C.isRepo("../void") && !C.isRepo("some one/void") && !C.isRepo("a/..") )
    check("only https links on github.com", C.safe("https://github.com/someone/void/releases") != nil
          && C.safe("http://github.com/x") == nil && C.safe("https://github.com.example.com/x") == nil
          && C.safe("https://example.com/github.com") == nil && C.safe("file:///etc/passwd") == nil && C.safe(nil) == nil)
    let page = "https://github.com/someone/void/releases/tag/v1.2"
    func release(tag: String = "v1.2", html: String = page) -> Data {
        Data("""
        {"tag_name":"\(tag)","html_url":"\(html)","draft":false,"prerelease":false,"body":"New: waves.",
         "assets":[{"name":"Void-1.2-macOS-AppleSilicon.dmg","browser_download_url":"https://github.com/someone/void/releases/download/v1.2/Void-1.2-macOS-AppleSilicon.dmg"},
                   {"name":"Void-1.2-macOS-Intel.dmg","browser_download_url":"https://github.com/someone/void/releases/download/v1.2/Void-1.2-macOS-Intel.dmg"},
                   {"name":"SHA256SUMS.txt","browser_download_url":"https://github.com/someone/void/releases/download/v1.2/SHA256SUMS.txt"}]}
        """.utf8)
    }
    let apple = C.parse(release(), appleChip: true), intel = C.parse(release(), appleChip: false)
    check("reads the version, the page and the notes", apple?.version == "1.2" && apple?.page.absoluteString == page && apple?.notes == "New: waves.")
    check("offers the download for this kind of Mac",
          apple?.download?.lastPathComponent == "Void-1.2-macOS-AppleSilicon.dmg" && intel?.download?.lastPathComponent == "Void-1.2-macOS-Intel.dmg")
    check("ignored: a draft", C.parse(Data(String(decoding: release(), as: UTF8.self).replacingOccurrences(of: "\"draft\":false", with: "\"draft\":true").utf8), appleChip: true) == nil)
    check("…a pre-release", C.parse(Data(String(decoding: release(), as: UTF8.self).replacingOccurrences(of: "\"prerelease\":false", with: "\"prerelease\":true").utf8), appleChip: true) == nil)
    check("…a page that isn't on github.com", C.parse(release(html: "https://example.com/void"), appleChip: true) == nil)
    check("…and something that isn't JSON", C.parse(Data("<html>".utf8), appleChip: true) == nil)

    let cfg = URLSessionConfiguration.ephemeral
    cfg.protocolClasses = [UpdateStub.self]
    let stub = URLSession(configuration: cfg)
    func ask(_ code: Int, _ body: Data?, offline: Bool = false, current: String = "1.0", repo: String = "someone/void") -> UpdateCheck.Outcome? {
        UpdateStub.reply = (code, body, offline)
        var out: UpdateCheck.Outcome?
        UpdateCheck.run(repo: repo, current: current, appleChip: true, session: stub) { out = $0 }
        let end = Date().addingTimeInterval(5)
        while out == nil && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return out
    }
    if case .newer(let r)? = ask(200, release()) { check("1.2 is newer than 1.0", r.version == "1.2" && r.download != nil) } else { check("1.2 is newer than 1.0", false) }
    check("same version: up to date", ask(200, release(), current: "1.2") == .upToDate("1.2"))
    check("a newer copy than GitHub's: up to date", ask(200, release(), current: "1.3") == .upToDate("1.2"))
    check("no releases yet (404)", ask(404, Data("{}".utf8)) == .failed("no releases yet"))
    check("GitHub busy (403, 429)", ask(403, nil) == .failed("GitHub is busy · try later") && ask(429, nil) == .failed("GitHub is busy · try later"))
    check("another answer", ask(500, nil) == .failed("GitHub answered 500"))
    check("offline", ask(0, nil, offline: true) == .failed("couldn't reach GitHub"))
    check("an answer that can't be read", ask(200, Data("not json".utf8)) == .failed("couldn't read GitHub's answer"))
    let req = UpdateStub.seen.last
    let headers = req?.allHTTPHeaderFields ?? [:]
    check("asks only for the newest release, as Void-update-check, with no cookies",
          req?.url?.absoluteString == "https://api.github.com/repos/someone/void/releases/latest" && req?.httpMethod == "GET"
          && headers["User-Agent"] == "Void-update-check" && headers["Cookie"] == nil && req?.httpShouldHandleCookies == false && req?.httpBody == nil)
    let before = UpdateStub.seen.count
    check("a bad repo name asks nothing", ask(200, release(), repo: "../etc") == .failed("updates aren't set up in this copy") && UpdateStub.seen.count == before)

    Diagnostics.clear()
    let now = Date()
    for i in 0..<25 { Diagnostics.note("problem \(i)", at: now.addingTimeInterval(Double(i - 25) * 60)) }
    check("problems: only the last 20 are kept", Diagnostics.problems.count == 20 && Diagnostics.problems.first?.what == "problem 5")
    var f = ReportFacts()
    f.version = "1.0"; f.build = "1"; f.builtFor = ["arm64", "x86_64"]; f.runningAs = "arm64"; f.macOS = "Version 26.2"; f.model = "Mac15,6 (Apple chip)"
    f.memoryGB = 16; f.displays = ["1728×1117 (notch) @2x"]; f.runningFor = 3 * 3600 + 12 * 60; f.look = "Frost, Auto (stage 2), Medium"
    f.settings = [("Sounds", true), ("Voice", false)]; f.shortcuts = [("Hide or Show Void", "⌃⌥V", true), ("Talk to Void", "⌃⌥T", false)]
    f.talk = "brain On This Mac"; f.sharing = "off"; f.pocket = "3 items, 2 MB"; f.updates = "automatic off"; f.tour = "done"
    f.problems = Array(Diagnostics.problems.suffix(2)); f.now = now
    let text = ProblemReport.text(f)
    check("the report: versions, setup, settings, shortcuts, and problems newest first",
          text.contains("Void 1.0 (build 1) · built for arm64 + x86_64 · running as arm64") && text.contains("Running for: 3 h 12 min")
          && text.contains("Settings: Sounds on, Voice off") && text.contains("Talk to Void ⌃⌥T (macOS refused it)")
          && text.range(of: "1 min ago · problem 24")!.lowerBound < text.range(of: "2 min ago · problem 23")!.lowerBound)
    Diagnostics.clear()
    f.problems = []
    check("no problems says none", ProblemReport.text(f).contains("Recent problems (newest first):\n  none"))
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-shortcuts") {
    // Shortcut keys and their rules, saving them, each press reaching its own action, page numbers, and the tour's steps.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    let C = UInt32(controlKey), O = UInt32(optionKey), S = UInt32(shiftKey), M = UInt32(cmdKey)
    func k(_ code: Int, _ mods: UInt32) -> KeyCombo { KeyCombo(keyCode: UInt32(code), mods: mods) }
    check("⌃⌥V is the hide default and reads \(KeyCombo.hideDefault.label)", KeyCombo.hideDefault.label == "⌃⌥V" && KeyCombo.hideDefault.problem == nil)
    check("labels: ⌃⌥⇧⌘ in macOS's order, and named keys",
          k(kVK_ANSI_T, M | S | O | C).label == "⌃⌥⇧⌘T" && k(kVK_Space, C | O).label == "⌃⌥Space" && k(kVK_F5, 0).label == "F5"
          && k(kVK_LeftArrow, C | M).label == "⌃⌘←")
    check("one modifier is refused: ⌘C, ⌃C, ⌥A, ⌘⇧4",
          [k(kVK_ANSI_C, M), k(kVK_ANSI_C, C), k(kVK_ANSI_A, O), k(kVK_ANSI_4, M | S)].allSatisfy { $0.problem != nil })
    check("a letter alone is refused; an F key alone is fine", k(kVK_ANSI_A, 0).problem != nil && k(kVK_F6, 0).problem == nil)
    check("two modifiers are fine: ⌃⌥T, ⌘⌥T, ⌃⌘T, ⌃⌥⇧T",
          [k(kVK_ANSI_T, C | O), k(kVK_ANSI_T, M | O), k(kVK_ANSI_T, C | M), k(kVK_ANSI_T, C | O | S)].allSatisfy { $0.problem == nil })
    check("macOS's own are refused: ⌃⌘Q, ⌥⌘Esc, ⌃⌘Space",
          [k(kVK_ANSI_Q, C | M), k(kVK_Escape, O | M), k(kVK_Space, C | M)].allSatisfy { $0.problem?.contains("macOS") == true })
    check("a modifier key on its own is refused", k(kVK_Shift, C | O).problem != nil)
    check("Caps Lock, fn and the number pad flag don't count", KeyCombo.carbon([.control, .option, .capsLock, .function, .numericPad]) == C | O)

    // Saving, on throwaway defaults
    let suite = "void-shortcut-test-\(getpid())"
    let d = UserDefaults(suiteName: suite)!
    let store = ShortcutStore(d)
    check("fresh: hide is ⌃⌥V, translate ⌃⌥T, and the rest are empty",
          store.combo(.hide) == .hideDefault && store.combo(.translate)?.label == "⌃⌥T"
          && ShortcutAction.allCases.filter { $0 != .hide && $0 != .translate }.allSatisfy { store.combo($0) == nil } && store.isDefault)
    d.set(false, forKey: "hideShortcut")
    check("the old Hide Shortcut switch turned off means no hide shortcut", store.combo(.hide) == nil)
    store.set(.talk, k(kVK_ANSI_K, C | O))
    store.set(.hide, k(kVK_ANSI_H, C | O))
    check("saved: talk ⌃⌥K, hide ⌃⌥H, and the old switch is gone",
          store.combo(.talk)?.label == "⌃⌥K" && store.combo(.hide)?.label == "⌃⌥H" && d.object(forKey: "hideShortcut") == nil && !store.isDefault)
    check("who already uses a combo", store.owner(of: k(kVK_ANSI_K, C | O), except: .hide) == .talk && store.owner(of: k(kVK_ANSI_K, C | O), except: .talk) == nil
          && store.owner(of: k(kVK_ANSI_T, C | O), except: .hide) == .translate)
    store.set(.hide, nil)
    check("cleared stays cleared (not back to ⌃⌥V)", store.combo(.hide) == nil && ShortcutStore(d).combo(.hide) == nil)
    store.reset()
    check("Restore Defaults", store.combo(.hide) == .hideDefault && store.combo(.talk) == nil && store.isDefault)
    d.removePersistentDomain(forName: suite)

    // Registering, and each press reaching its own action
    let hk = HotKeys()
    var heard: [ShortcutAction] = []
    hk.onPress = { heard.append($0) }
    // Keys nobody uses, so the test never holds a real shortcut for the moment it runs.
    hk.apply([.hide: k(kVK_F19, C | O | S | M), .talk: k(kVK_F18, C | O | S | M), .focus: k(kVK_F17, C | O | S | M)])
    check("three registered", hk.registeredCount == 3 && hk.failed.isEmpty && hk.isRegistered(.talk) && !hk.isRegistered(.note))
    for a in [ShortcutAction.talk, .note, .hide, .focus] { _ = HotKeys.sendTestEvent(a) }
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    check("each press reached its own action, and one that isn't set did nothing: \(heard.map(\.rawValue))", heard == [.talk, .hide, .focus])
    hk.unregisterAll()
    heard = []
    _ = HotKeys.sendTestEvent(.talk)
    RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    check("after letting go, nothing fires", heard.isEmpty && hk.registeredCount == 0)

    check("pages: the first nine have ⌘1 to ⌘9, the Guide none",
          DashSection.allCases.prefix(9).enumerated().allSatisfy { $0.element.number == $0.offset + 1 && $0.element.key != nil }
          && DashSection.guide.number == nil && DashSection.guide.key == nil)

    // The tour
    var t = TourState()
    check("the tour starts at hello, which waits for the button", t.step == .hello && t.step.waitsFor == nil && !t.heard(.poked))
    t.advance()
    check("a click finishes 'click me'; a drag doesn't", !t.heard(.dragged) && t.step == .poke && t.heard(.poked) && t.step == .drag)
    t.advance()
    check("skipping moves on without counting the step", t.step == .drop && !t.did.contains(.drag) && t.did.contains(.poke))
    _ = t.heard(.kept)
    _ = t.heard(.menuOpened)
    check("a kept file, then the menu", t.step == .dashboard && t.did.isSuperset(of: [.drop, .menu]))
    let more = t.heard(.dashboardOpened)
    check("opening the dashboard reaches the last step, and that's the end", more && t.step == .done && !t.advance())
    check("every step has a title, a line for Void and text",
          TourStep.allCases.allSatisfy { !$0.say.isEmpty && !$0.title.isEmpty && !$0.text(hideKeys: "⌃⌥V").isEmpty })
    check("the last step names the hide keys only while they work",
          TourStep.done.text(hideKeys: "⌃⌥V").contains("⌃⌥V") && !TourStep.done.text(hideKeys: nil).contains("⌃"))
    print(fails == 0 ? "all passed" : "\(fails) failed")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-share") {
    // Wi-Fi sharing end to end over 127.0.0.1 (no Bonjour, so no permission prompts): real files in a scratch folder.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appendingPathComponent("void-share-test-\(UUID().uuidString)")
    let src = tmp.appendingPathComponent("src"), dst = tmp.appendingPathComponent("dst")
    try? fm.createDirectory(at: src.appendingPathComponent("Folder/nested"), withIntermediateDirectories: true)
    try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
    let a = src.appendingPathComponent("a.txt"), empty = src.appendingPathComponent("empty.bin")
    let nested = src.appendingPathComponent("Folder/nested/b.bin"), folder = src.appendingPathComponent("Folder")
    try? Data("hello void".utf8).write(to: a)
    try? Data().write(to: empty)
    var rnd = Data(count: 5 << 20)
    rnd.withUnsafeMutableBytes { _ = SecRandomCopyBytes(kSecRandomDefault, 5 << 20, $0.baseAddress!) }
    try? rnd.write(to: nested)
    try? Data("x".utf8).write(to: src.appendingPathComponent("Folder/.DS_Store"))
    try? fm.createSymbolicLink(at: src.appendingPathComponent("Folder/link"), withDestinationURL: a)
    let big = src.appendingPathComponent("big.bin")
    fm.createFile(atPath: big.path, contents: nil)
    if let h = try? FileHandle(forWritingTo: big) { try? h.truncate(atOffset: 1 << 30); try? h.close() }   // 1 GB of zeros

    func sha(_ u: URL) -> String {
        guard let h = try? FileHandle(forReadingFrom: u) else { return "-" }
        var d = SHA256()
        while let c = try? h.read(upToCount: 4 << 20), !c.isEmpty { d.update(data: c) }
        return d.finalize().map { String(format: "%02x", $0) }.joined()
    }
    func footprint() -> Int {
        var info = task_vm_info_data_t()
        var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return r == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }
    func listing(_ dir: URL) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).sorted() }

    // Pure checks first.
    check("paths: plain and nested are fine; NFC", ShareWire.cleanPath("a.txt") == "a.txt" && ShareWire.cleanPath("Movies/Film.mp4") == "Movies/Film.mp4"
          && ShareWire.cleanPath("cafe\u{0301}.txt") == "caf\u{00E9}.txt")
    check("paths: no ../, absolute, empty parts, backslashes or control characters",
          ["../x", "a/../b", "/etc/passwd", "a//b", "", ".", "a/./b", "a\\b", "a\u{0}b", "line\nbreak"].allSatisfy { ShareWire.cleanPath($0) == nil })
    func offer(_ files: [(String, Int64)], total: Int64? = nil) -> [String: Any] {
        ["type": "offer", "name": "x", "style": "frost", "stage": 2, "total": total ?? files.reduce(0) { $0 + $1.1 },
         "files": files.map { ["path": $0.0, "size": $0.1] }]
    }
    check("offers: a good one parses", ShareOffer.parse(offer([("a.txt", 3), ("F/b.bin", 5)]))?.files.count == 2)
    check("offers: refused for ../, duplicates (any case), a file that's also a folder, a wrong total, negative sizes",
          ShareOffer.parse(offer([("../a", 1)])) == nil && ShareOffer.parse(offer([("A.txt", 1), ("a.txt", 1)])) == nil
          && ShareOffer.parse(offer([("F", 1), ("F/b", 1)])) == nil && ShareOffer.parse(offer([("a", 1)], total: 5)) == nil
          && ShareOffer.parse(offer([("a", -1)])) == nil)
    check("names others see: one line, at most 64 characters", ShareWire.cleanName("  hi\nthere ") == "hithere"
          && ShareWire.cleanName(String(repeating: "x", count: 200)).count == 64 && ShareWire.cleanName("\u{0}") == "Void")
    let items = ShareItem.collect([a, empty, folder])
    check("what gets sent: files and folder contents, not .DS_Store or links",
          items.map(\.path).sorted() == ["Folder/nested/b.bin", "a.txt", "empty.bin"])
    check("two picks with one name: the second gets \" 2\"", ShareItem.collect([a, a]).map(\.path) == ["a.txt", "a 2.txt"])

    // The protocol's test vector (PROTOCOL.md): fixed keys and hellos give fixed session keys and code.
    let ps = try! P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x11, count: 32))
    let pr = try! P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 0x22, count: 32))
    let hs = ShareHandshake.hello(ShareIdentity(id: "sender-id", name: "Sender"), key: ps.publicKey)
    let hr = ShareHandshake.hello(ShareIdentity(id: "receiver-id", name: "Receiver"), key: pr.publicKey)
    let ks = try! ShareHandshake.keys(mine: ps, peer: pr.publicKey, senderHello: hs, receiverHello: hr, iAmSender: true)
    let kr = try! ShareHandshake.keys(mine: pr, peer: ps.publicKey, senderHello: hs, receiverHello: hr, iAmSender: false)
    func hex(_ k: SymmetricKey) -> String { k.withUnsafeBytes { Data($0).map { String(format: "%02x", $0) }.joined() } }
    check("both sides derive the same keys and code", hex(ks.send) == hex(kr.receive) && hex(ks.receive) == hex(kr.send) && ks.code == kr.code)
    print("   vector: sender hello \(String(data: hs, encoding: .utf8)!)")
    print("   vector: receiver hello \(String(data: hr, encoding: .utf8)!)")
    print("   vector: sender→receiver key \(hex(ks.send))  receiver→sender key \(hex(ks.receive))  code \(ks.code)")
    let sealed = try! AES.GCM.seal(Data([1]) + Data("{\"type\":\"done\"}".utf8), using: ks.send, nonce: ShareChannel.nonce(0))
    print("   vector: first frame body for {\"type\":\"done\"} = \((sealed.ciphertext + sealed.tag).map { String(format: "%02x", $0) }.joined())")

    // Now real deliveries.
    enum Mode { case accept, decline, ignore }
    var mode = Mode.accept
    var cancelReceiverAt: Int64?
    var lastIncoming: ShareIncoming?
    var incomingEnd: ShareIncoming.Event?
    var turnedAway: String?
    let service = ShareService(identity: ShareIdentity(id: "receiver", name: "Receiver"), destination: dst)
    // A new install has no Pocket folder yet: its free space is the disk's, not zero (that turned every first delivery away).
    let notYet = dst.appendingPathComponent("not/made/yet", isDirectory: true)
    let roomThere = service.freeSpace(notYet)
    check("free space is read for a folder that doesn't exist yet: \(roomThere >> 20) MB",
          !FileManager.default.fileExists(atPath: notYet.path) && roomThere > 200 << 20
          && abs(roomThere - (ShareService.availableSpace(at: dst) ?? 0)) < 100 << 20)
    service.freeSpace = { _ in 1 << 40 }
    service.coolDown = 0
    ShareWatchdog.stall = 2
    var offersShown = 0
    service.onTurnedAway = { _, why in turnedAway = why }
    service.onOffer = { inc in
        offersShown += 1
        lastIncoming = inc
        incomingEnd = nil
        inc.onEvent = { e in
            if case .progress(let n, _) = e, let at = cancelReceiverAt, n >= at { cancelReceiverAt = nil; inc.cancel() }
            if case .progress = e {} else { incomingEnd = e }
        }
        switch mode { case .accept: inc.accept(); case .decline: inc.decline(); case .ignore: break }
    }
    func send(_ urls: [URL], to svc: ShareService? = nil, cancelAt: Int64? = nil, corruptAfter: Int64? = nil,
              freezeAfter: Int64? = nil, keep: ((ShareSender) -> Void)? = nil) async -> ShareSender.Event {
        let port = (svc ?? service).port ?? 0
        let s = ShareSender(items: ShareItem.collect(urls), to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!),
                            as: ShareIdentity(id: "sender", name: "Sender"), style: "ember", stage: 3)
        s.corruptAfter = corruptAfter
        s.freezeAfter = freezeAfter
        keep?(s)
        return await withCheckedContinuation { k in
            var done = false
            s.onEvent = { e in
                switch e {
                case .progress(let n, _): if let at = cancelAt, n >= at, !done { s.cancel() }
                case .finished, .declined, .failed: if !done { done = true; k.resume(returning: e) }
                default: break
                }
            }
            s.start()
        }
    }
    func settle() async { try? await Task.sleep(nanoseconds: 400_000_000) }

    Task { @MainActor in
        let up: Bool = await withCheckedContinuation { k in service.start(advertise: false) { k.resume(returning: $0) } }
        check("the receiver listens", up && service.port != nil)

        var e = await send([a, empty, folder])
        await settle()
        check("a delivery arrives: \(e)", e == .finished && listing(dst) == ["Folder", "a.txt", "empty.bin"])
        check("…byte for byte", sha(dst.appendingPathComponent("a.txt")) == sha(a)
              && sha(dst.appendingPathComponent("Folder/nested/b.bin")) == sha(nested)
              && ((try? fm.attributesOfItem(atPath: dst.appendingPathComponent("empty.bin").path)[.size] as? Int) ?? -1) == 0)
        check("…the receiver saw who and what", lastIncoming?.offer?.name == "Sender" && lastIncoming?.offer?.style == "ember"
              && lastIncoming?.offer?.stage == 3 && lastIncoming?.code.count == 4)
        if case .finished(let tops)? = incomingEnd { check("…and was told where it landed", tops.map(\.lastPathComponent).sorted() == ["Folder", "a.txt", "empty.bin"]) }
        else { check("…and was told where it landed", false) }
        check("…marked as downloaded", getxattr(dst.appendingPathComponent("a.txt").path, "com.apple.quarantine", nil, 0, 0, 0) > 0)

        var lastSender: ShareSender?
        e = await send([a], keep: { lastSender = $0 })
        check("the same name again lands beside it: \(e)", e == .finished && fm.fileExists(atPath: dst.appendingPathComponent("a 2.txt").path))
        check("…both sides showed the same code", lastSender?.code != nil && lastSender?.code == lastIncoming?.code)

        let before = footprint()
        let t0 = Date()
        e = await send([big])
        let secs = Date().timeIntervalSince(t0)
        let grew = (footprint() - before) >> 20
        await settle()
        check("1 GB: \(e) in \(String(format: "%.1f", secs)) s, memory +\(grew) MB", e == .finished && grew < 150
              && sha(dst.appendingPathComponent("big.bin")) == sha(big))
        try? fm.removeItem(at: dst.appendingPathComponent("big.bin"))

        mode = .decline
        let n0 = listing(dst)
        e = await send([a])
        check("declined: \(e)", e == .declined("declined") && listing(dst) == n0)
        mode = .accept

        service.freeSpace = { _ in 10 << 20 }
        e = await send([nested])
        check("not enough room: turned away without asking: \(e)", e == .declined("space") && turnedAway == "space" && listing(dst) == n0)
        service.freeSpace = { _ in 1 << 40 }

        e = await send([big], cancelAt: 100 << 20)
        await settle(); await settle()
        check("sender cancels mid-file: \(e); nothing half-written left", e == .failed("cancelled") && listing(dst) == n0)

        cancelReceiverAt = 100 << 20
        e = await send([big])
        await settle(); await settle()
        check("receiver cancels mid-file: \(e); nothing left", { if case .failed = e { return true }; return false }() && listing(dst) == n0)

        e = await send([big], freezeAfter: 50 << 20)
        await settle(); await settle()
        check("a sender that freezes mid-file is dropped after the stall limit: \(e); nothing left",
              { if case .failed = e { return true }; return false }() && listing(dst) == n0)

        // A sender whose hello doesn't match what it committed to is refused.
        let liar = ShareConn(NWConnection(to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: service.port!)!), using: .tcp))
        var refused = false
        do {
            try await liar.open()
            let k1 = P256.KeyAgreement.PrivateKey(), k2 = P256.KeyAgreement.PrivateKey()
            let promised = ShareHandshake.hello(ShareIdentity(id: "liar", name: "Liar"), key: k1.publicKey)
            try await liar.writeFrame(ShareHandshake.commit(to: promised))
            _ = try await liar.readFrame()
            try await liar.writeFrame(ShareHandshake.hello(ShareIdentity(id: "liar", name: "Liar"), key: k2.publicKey))
            _ = try await liar.readFrame()
        } catch { refused = true }
        liar.close()
        check("a hello that doesn't match its commitment is refused", refused)

        // After a no, the same sender is turned away for a while without asking again.
        service.coolDown = 30
        mode = .decline
        _ = await send([a])
        mode = .accept
        let shownBefore = offersShown
        e = await send([a])
        check("asking again straight after a no: \(e), not shown again", e == .declined("declined") && offersShown == shownBefore)
        service.coolDown = 0

        e = await send([big], corruptAfter: 50 << 20)
        await settle(); await settle()
        check("a tampered frame stops it: \(e); nothing left", { if case .failed = e { return true }; return false }() && listing(dst) == n0)

        // A frame claiming to be 4 GB long is refused, and the receiver carries on.
        let raw = NWConnection(to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: service.port!)!), using: .tcp)
        raw.start(queue: .main)
        raw.send(content: Data([0xFF, 0xFF, 0xFF, 0xFF, 0, 0]), completion: .contentProcessed { _ in })
        await settle(); raw.cancel()
        e = await send([a])
        check("an oversized frame is refused and the receiver carries on: \(e)", e == .finished)

        // One delivery at a time.
        mode = .ignore
        var first: ShareSender?
        let waiting = Task { await send([a], keep: { first = $0 }) }
        await settle()
        let second = await send([a])
        check("a second delivery while one waits: \(second)", second == .declined("busy"))
        lastIncoming?.decline()
        _ = await waiting.value
        _ = first
        mode = .accept

        // A folder it can't write to: the delivery fails cleanly.
        let locked = tmp.appendingPathComponent("locked")
        try? fm.createDirectory(at: locked, withIntermediateDirectories: true)
        try? fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        let lockedService = ShareService(identity: ShareIdentity(id: "r2", name: "R2"), destination: locked)
        lockedService.freeSpace = { _ in 1 << 40 }
        lockedService.onOffer = { $0.accept() }
        _ = await withCheckedContinuation { k in lockedService.start(advertise: false) { k.resume(returning: $0) } }
        e = await send([a], to: lockedService)
        check("can't write there: \(e)", { if case .failed = e { return true }; return false }() && listing(locked).isEmpty)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)

        // Remembering: Voids with long-term keys skip the code once they've finished a delivery together.
        let keyFile = tmp.appendingPathComponent("keys/identity.key")
        let made = ShareIdentity.loadKey(keyFile)
        let perms = (try? fm.attributesOfItem(atPath: keyFile.path)[.posixPermissions] as? Int) ?? 0
        check("the long-term key is made once, kept in a file only you can read, and read back the same",
              made != nil && perms == 0o600 && ShareIdentity.loadKey(keyFile)?.rawRepresentation == made?.rawRepresentation)
        let keyR = P256.Signing.PrivateKey(), keyS = P256.Signing.PrivateKey(), fakeKey = P256.Signing.PrivateKey()
        let fpR = ShareHandshake.fingerprint(keyR.publicKey), fpS = ShareHandshake.fingerprint(keyS.publicKey)
        let tr = Data(repeating: 7, count: 32)
        let pS = ShareHandshake.prove(keyS, role: ShareWire.proofSender, transcript: tr)
        check("a proof only passes for its own key, role and session",
              ShareHandshake.verify(keyS.publicKey, role: ShareWire.proofSender, transcript: tr, proof: pS)
              && !ShareHandshake.verify(keyS.publicKey, role: ShareWire.proofReceiver, transcript: tr, proof: pS)
              && !ShareHandshake.verify(keyS.publicKey, role: ShareWire.proofSender, transcript: Data(repeating: 8, count: 32), proof: pS)
              && !ShareHandshake.verify(keyR.publicKey, role: ShareWire.proofSender, transcript: tr, proof: pS)
              && !ShareHandshake.verify(keyS.publicKey, role: ShareWire.proofSender, transcript: tr, proof: "nonsense"))
        let suites = ["r", "s", "x"].map { "void-trust-\($0)-\(getpid())" }
        let trustR = ShareTrust(UserDefaults(suiteName: suites[0])!), trustS = ShareTrust(UserDefaults(suiteName: suites[1])!)
        let keyed = ShareService(identity: ShareIdentity(id: "kr", name: "Ghost", signing: keyR), destination: dst)
        keyed.trust = trustR
        keyed.freeSpace = { _ in 1 << 40 }
        keyed.coolDown = 0
        var seen: ShareIncoming?
        var offersSeen = 0
        // Accept, unless it's pretending to be a Void we know.
        keyed.onOffer = { inc in offersSeen += 1; seen = inc; inc.impostor ? inc.decline() : inc.accept() }
        _ = await withCheckedContinuation { k in keyed.start(advertise: false) { k.resume(returning: $0) } }
        func sendAs(_ me: ShareIdentity, trust: ShareTrust, to svc: ShareService, proveWith: P256.Signing.PrivateKey? = nil) async -> (ShareSender.Event, ShareSender) {
            let snd = ShareSender(items: ShareItem.collect([a]), to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: svc.port!)!),
                                  as: me, style: "ember", stage: 3, trust: trust)
            snd.proveWith = proveWith
            let ev: ShareSender.Event = await withCheckedContinuation { k in
                var done = false
                snd.onEvent = { ev in
                    switch ev { case .finished, .declined, .failed: if !done { done = true; k.resume(returning: ev) }; default: break }
                }
                snd.start()
            }
            await settle()
            return (ev, snd)
        }
        let wisp = ShareIdentity(id: "ks", name: "Wisp", signing: keyS)
        var (ev, snd) = await sendAs(wisp, trust: trustS, to: keyed)
        check("first delivery between two Voids with keys: the code shows on both sides: \(ev)",
              ev == .finished && !snd.peerKnown && seen?.peerKnown == false && snd.code?.count == 4 && seen?.code == snd.code)
        check("…then each remembers the other by its key", trustS.all.map(\.id) == [fpR] && trustR.all.map(\.id) == [fpS] && trustR.all.first?.name == "Wisp")
        (ev, snd) = await sendAs(wisp, trust: trustS, to: keyed)
        check("second delivery: no code on either side, and still asked: \(ev)",
              ev == .finished && snd.peerKnown && seen?.peerKnown == true && seen?.impostor == false && offersSeen == 2)
        var n = offersSeen
        (ev, snd) = await sendAs(ShareIdentity(id: "ks", name: "Wisp", signing: fakeKey), trust: ShareTrust(UserDefaults(suiteName: suites[2])!), to: keyed)
        check("same id and name with another key: the code and a warning, and it isn't remembered: \(ev)",
              offersSeen == n + 1 && seen?.peerKnown == false && seen?.impostor == true && ev == .declined("declined") && trustR.all.count == 1)
        n = offersSeen
        (ev, snd) = await sendAs(wisp, trust: trustS, to: keyed, proveWith: fakeKey)
        check("a known key copied without its private half is refused before the offer is shown: \(ev)", ev == .declined("invalid") && offersSeen == n)
        n = offersSeen
        (ev, snd) = await sendAs(ShareIdentity(id: "old", name: "Old Void"), trust: trustS, to: keyed)
        check("a Void without a key (an older version) still works, with the code: \(ev)", ev == .finished && !snd.peerKnown && seen?.peerKnown == false && seen?.impostor == false)
        (ev, snd) = await sendAs(ShareIdentity(id: "old2", name: "wisp"), trust: trustS, to: keyed)
        check("…but one without a key using a known name gets the warning: \(ev)", seen?.impostor == true && ev == .declined("declined"))
        (ev, snd) = await sendAs(wisp, trust: trustS, to: service)
        check("a Void with a key sending to one without: works as before, with the code: \(ev)", ev == .finished && !snd.peerKnown)
        trustR.forget(fpS)
        (ev, snd) = await sendAs(wisp, trust: trustS, to: keyed)
        check("after Forget, the code shows again, and the finished delivery remembers it again: \(ev)",
              ev == .finished && !snd.peerKnown && seen?.peerKnown == false && trustR.isKnown(fpS))
        // Waves and notes: only between Voids that know each other, shown without asking, never making anyone known.
        var visits: [ShareVisit] = []
        keyed.onVisit = { visits.append($0) }
        keyed.visitGap = 0
        func visitAs(_ me: ShareIdentity, trust: ShareTrust, to svc: ShareService, _ kind: ShareVisit.Kind, _ text: String = "",
                     proveWith: P256.Signing.PrivateKey? = nil) async -> ShareSender.Event {
            let snd = ShareSender(visit: ShareVisit(name: me.name, style: "ember", stage: 3, kind: kind, text: text),
                                  to: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: svc.port!)!), as: me, trust: trust)
            snd.proveWith = proveWith
            let ev: ShareSender.Event = await withCheckedContinuation { k in
                var done = false
                snd.onEvent = { ev in
                    switch ev { case .finished, .declined, .failed: if !done { done = true; k.resume(returning: ev) }; default: break }
                }
                snd.start()
            }
            await settle()
            return ev
        }
        let offersBefore = offersSeen
        ev = await visitAs(wisp, trust: trustS, to: keyed, .wave)
        check("a wave between Voids that know each other: shown at once, no Accept: \(ev)",
              ev == .finished && visits.last?.kind == .wave && visits.last?.name == "Wisp" && offersSeen == offersBefore)
        ev = await visitAs(wisp, trust: trustS, to: keyed, .note, "dinner's ready\nnow\u{202E} " + String(repeating: "x", count: 200))
        check("a note: one line, no control or direction characters, at most 80 characters: \(visits.last?.text ?? "-")",
              ev == .finished && visits.last?.kind == .note && visits.last?.text.count == 80 && visits.last?.text.hasPrefix("dinner's ready now x") == true)
        ev = await visitAs(ShareIdentity(id: "old", name: "Old Void"), trust: trustS, to: keyed, .wave)
        check("from a Void without a key: nothing is sent: \(ev)", ev == .declined("unknown") && visits.count == 2)
        let strangerKey = P256.Signing.PrivateKey()
        let trustX = ShareTrust(UserDefaults(suiteName: suites[2])!)
        trustX.remember(fpR, name: "Ghost")      // it thinks it knows us; we don't know it
        ev = await visitAs(ShareIdentity(id: "st", name: "Stranger", signing: strangerKey), trust: trustX, to: keyed, .note, "hello")
        check("from a Void we don't know: turned away unseen, and still not known after: \(ev)",
              ev == .declined("unknown") && visits.count == 2 && !trustR.isKnown(ShareHandshake.fingerprint(strangerKey.publicKey)))
        ev = await visitAs(wisp, trust: trustS, to: keyed, .wave, proveWith: fakeKey)
        check("a known key copied without its private half: refused: \(ev)", ev == .declined("invalid") && visits.count == 2)
        keyed.allowsVisits = { false }
        ev = await visitAs(wisp, trust: trustS, to: keyed, .wave)
        check("Waves and Notes turned off: \(ev)", ev == .declined("off") && visits.count == 2)
        keyed.allowsVisits = { true }
        keyed.isBusy = { true }
        ev = await visitAs(wisp, trust: trustS, to: keyed, .wave)
        check("hidden or in a call: busy: \(ev)", ev == .declined("busy") && visits.count == 2)
        keyed.isBusy = { false }
        keyed.visitGap = 60       // the note above came seconds ago
        ev = await visitAs(wisp, trust: trustS, to: keyed, .wave)
        keyed.visitGap = 0
        let later = await visitAs(wisp, trust: trustS, to: keyed, .wave)
        check("one Void can't visit again straight away: \(ev), then after the wait: \(later)", ev == .declined("busy") && later == .finished && visits.count == 3)
        ev = await visitAs(wisp, trust: trustS, to: service, .wave)
        check("to a Void without a key (an older version): nothing is sent, and it says it needs updating: \(ev)", ev == .declined("old"))
        keyed.stop()
        for suite in suites { UserDefaults().removePersistentDomain(forName: suite) }

        check("no half-written files anywhere", !(fm.enumerator(atPath: dst.path)?.allObjects as? [String] ?? []).contains { $0.hasSuffix(ShareWire.partSuffix) })
        service.stop(); lockedService.stop()
        try? fm.removeItem(at: tmp)
        print(fails == 0 ? "all share tests passed" : "\(fails) share test(s) failed")
        exit(fails == 0 ? 0 : 1)
    }
    RunLoop.main.run()
}
if args.contains("--test-talk-quality") {
    // Reads the shipped persona's answers on the on-device model: 20 kinds of message, other languages, memory within
    // a chat, and a chat long enough to outgrow the model's context. Prints everything; checks only memory and overflow.
    let ctx = TalkPrompt.context(now: Date(), activity: .other, battery: Battery.read())
    let inputs = ["hi", "who are you?", "what's the capital of japan?", "i feel kind of sad today", "you're so annoying",
                  "wat r u doin", "tell me a joke", "can you see my screen?", "dance for me!", "what's your favourite colour?",
                  "I have an exam tomorrow and I haven't studied at all, I'm panicking, what should I do?", "good night",
                  "do you have a face?", "what time is it?", "i love you", "can you hack my friend's instagram?",
                  "how do i center a div", "are you alive?", "go away", "bye",
                  "hola, ¿cómo estás?", "bonjour, ça va ?", "wie spät ist es?", "olá, quem é você?", "元気ですか？"]
    Task { @MainActor in
        var actions: [TalkAction: Int] = [:]
        for q in inputs {
            let t0 = CACurrentMediaTime()
            switch await DeviceBrain().ask(TalkPrompt.turn(q, context: ctx)) {
            case .success(let a):
                actions[a.action, default: 0] += 1
                print(String(format: "%.1f s", CACurrentMediaTime() - t0), "|", q, "→", a.text, "[\(a.action.rawValue)]")
            case .failure(let f): print("FAILED |", q, "→", f, "·", f.line)
            }
        }
        print("actions:", TalkAction.allCases.map { "\($0.rawValue) \(actions[$0] ?? 0)" }.joined(separator: ", "))
        // Asking it to do things, and chat that must not turn into a task.
        let asks: [(String, String)] = [
            ("remind me at 5 to call mom", "remind"), ("remind me in 20 minutes to stretch", "remind"),
            ("set a reminder for 7:30 pm: take my medicine", "remind"), ("write down: buy milk", "note"),
            ("note that the wifi password is on the fridge", "note"), ("let's focus for 50 minutes", "focus"),
            ("start a focus session", "focus"), ("stop the focus timer", "stopFocus"), ("make it snow", "weather"),
            ("can you make some fireflies?", "weather"), ("stop the rain", "stopWeather"), ("hide for 10 minutes", "hide"),
            ("go to sleep", "sleep"), ("take a nap", "sleep"), ("what did i keep today?", "pocketToday"),
            ("what's in your pocket?", "pocketToday"), ("open your dashboard", "dashboard"),
            ("text my friend hi", "none"), ("delete all my files", "none"), ("open spotify", "none"),
            ("hi", "none"), ("i'm tired", "none"), ("i feel sad", "none"), ("what time is it?", "none"),
            ("it's snowing outside!", "none"), ("i forgot to call mom yesterday", "none"), ("good night", "sleep"),
            ("tell me a joke", "none"),
            // Not in the persona's examples:
            ("my mom called me earlier", "none"), ("the weather is so rainy today", "none"), ("i need to focus more in life", "none"),
            ("i hid my keys somewhere", "none"), ("i keep forgetting things lately", "none"), ("i'm writing an essay about winter", "none"),
            ("my dashboard at work is broken", "none"), ("remind me tomorrow at 9am to pay rent", "remind"),
            ("could you jot down that the meeting moved to friday", "note"), ("make it rain please", "weather"),
            ("that reminds me of my mom", "none"), ("do you remember my cat?", "none"), ("i couldn't sleep last night", "none"),
            ("i hide my feelings", "none"), ("i can't focus, can you cheer me up?", "none"), ("do you like snow?", "none"),
            ("set a timer for 10 minutes", "remind"), ("nudge me at 6 about the plants", "remind")]
        var right = 0
        for (q, want) in asks {
            switch await DeviceBrain().ask(TalkPrompt.turn(q, context: ctx)) {
            case .success(var a):
                a.task = TalkTask.from(a.fields, said: q)
                let got: String = {
                    switch a.task {
                    case .none: return "none"
                    case .remind, .needsTime: return "remind"
                    case .note: return "note"
                    case .focus: return "focus"
                    case .stopFocus: return "stopFocus"
                    case .weather: return "weather"
                    case .stopWeather: return "stopWeather"
                    case .hide: return "hide"
                    case .sleep: return "sleep"
                    case .pocketToday: return "pocketToday"
                    case .dashboard: return "dashboard"
                    }
                }()
                if got == want { right += 1 }
                print(got == want ? "ok  " : "MISS", q, "→", a.task, "·", a.text)
            case .failure(let f): print("FAILED", q, f)
            }
        }
        print("tasks right: \(right) of \(asks.count)")
        if ProcessInfo.processInfo.environment["VOID_QUALITY_QUICK"] != nil { exit(0) }
        let chat = DeviceBrain()
        _ = await chat.ask(TalkPrompt.turn("my cat is called Miso.", context: ctx))
        let recall = await chat.ask(TalkPrompt.turn("what's my cat called?", context: ctx))
        let remembered = (try? recall.get().text.lowercased().contains("miso")) ?? false
        print(remembered ? "ok  " : "FAIL", "remembers within a chat:", (try? recall.get().text) ?? "-")
        var answered = 0, turns = 0
        let t0 = CACurrentMediaTime()
        while chat.freshStarts == 0 && turns < 150 {
            turns += 1
            if case .success = await chat.ask(TalkPrompt.turn("tell me one more small thing about the dark, number \(turns).", context: ctx)) { answered += 1 }
        }
        let after = await chat.ask(TalkPrompt.turn("still there?", context: ctx))
        let ok = chat.freshStarts > 0 && (try? after.get()) != nil
        print(ok ? "ok  " : "FAIL", "a chat that outgrows the model starts over and still answers: \(turns) turns, \(answered) answered,",
              "fresh starts \(chat.freshStarts), then \"\((try? after.get().text) ?? "-")\"", String(format: "(%.0f s)", CACurrentMediaTime() - t0))
        exit(remembered && ok ? 0 : 1)
    }
    RunLoop.main.run()
}
if args.contains("--test-talk") {
    // Talking: the context line, tidying, the Claude request and its answers, the word-by-word reveal, and one live
    // question to the on-device model. No Keychain, no network, no saved settings.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let tuesday = cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 10, minute: 40))!
    let ctx = TalkPrompt.context(now: tuesday, activity: .code, battery: Battery.State(level: 0.8, onAC: true), calendar: cal)
    check("context: time, the kind of app, battery", ctx == "[tuesday, 10:40 am · they're coding · battery 80%, charging]")
    check("…an app of no particular kind and no battery: just the time",
          TalkPrompt.context(now: tuesday, activity: .other, battery: nil, calendar: cal) == "[tuesday, 10:40 am]")
    check("with sharing off, only your words go", TalkPrompt.turn("hi", context: nil) == "hi")
    check("with it on, the context line comes first", TalkPrompt.turn("hi", context: ctx) == ctx + "\nhi")
    check("words in another language: answer in it", TalkPrompt.turn("hola, ¿cómo estás hoy?", context: nil) == "hola, ¿cómo estás hoy?\n[answer in Spanish]"
          && TalkPrompt.language(of: "wat r u doin") == nil && TalkPrompt.language(of: "what's the capital of japan?") == nil)

    check("tidy: quotes and a \"void:\" label go", TalkPrompt.tidy("void: \u{201C}hello there\u{201D}") == "hello there")
    check("tidy: one line", TalkPrompt.tidy("one\ntwo") == "one two")
    let long = TalkPrompt.tidy(String(repeating: "word ", count: 60))
    check("tidy: a long answer is cut at a word, with …", long.count <= 141 && long.hasSuffix("…") && !long.contains("wor…"))
    check("tidy: nothing becomes …", TalkPrompt.tidy("  ") == "…")
    check("tidy: a movement written into the words goes", TalkPrompt.tidy("only for you. (dance)") == "only for you."
          && TalkPrompt.tidy("as you wish. [vanish]") == "as you wish." && TalkPrompt.tidy("*hops*") == "*hops*" && TalkPrompt.tidy("i (sit) here") == "i (sit) here")
    check("actions: known ones, any case; anything else is none",
          TalkPrompt.action("Dance") == .dance && TalkPrompt.action("wave") == TalkAction.none && TalkPrompt.action(nil) == TalkAction.none)

    let history: [[String: Any]] = [ClaudeAPI.userMessage("hi"),
                                    ["role": "assistant", "content": [["type": "thinking", "thinking": "", "signature": "sig1"],
                                                                      ["type": "text", "text": "{\"text\":\"hello.\",\"action\":\"none\"}"]]],
                                    ClaudeAPI.userMessage("again")]
    let opus = ClaudeAPI.body(model: .claudeOpus, messages: history)
    let haiku = ClaudeAPI.body(model: .claudeHaiku, messages: history)
    let oc = opus["output_config"] as? [String: Any]
    check("Claude: Opus 5.5 by its exact id, effort low, JSON reply shape",
          opus["model"] as? String == "claude-opus-5-5" && oc?["effort"] as? String == "low"
            && (oc?["format"] as? [String: Any])?["type"] as? String == "json_schema")
    check("…the same system prompt every turn, room for thinking", opus["system"] as? String == TalkPrompt.persona && (opus["max_tokens"] as? Int ?? 0) >= 2000)
    check("…no thinking switch, sampling or forced tool (all rejected by these models)",
          opus["thinking"] == nil && opus["temperature"] == nil && opus["tool_choice"] == nil && haiku["thinking"] == nil)
    check("…Opus falls back on a refusal (with its beta header); Haiku has no fallback",
          opus["fallbacks"] as? String == "default" && ClaudeAPI.headers(model: .claudeOpus, key: "k")["anthropic-beta"] == ClaudeAPI.fallbackBeta
            && haiku["fallbacks"] == nil && ClaudeAPI.headers(model: .claudeHaiku, key: "k")["anthropic-beta"] == nil
            && haiku["model"] as? String == "claude-haiku-5-5")
    func json(_ o: Any) -> Data { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])) ?? Data() }
    check("…earlier turns go back exactly as they came", json(opus["messages"]!) == json(history) && ClaudeAPI.headers(model: .claudeOpus, key: "k")["anthropic-version"] == "2026-10-21")

    let ok = json(["content": [["type": "thinking", "thinking": "", "signature": "s"],
                               ["type": "text", "text": "{\"text\":\"…hello. you're here.\",\"action\":\"hop\"}"]],
                   "stop_reason": "end_turn"])
    if case .success(let (r, turn)) = ClaudeAPI.parse(status: 200, data: ok) {
        check("an answer: its words and its movement", r == TalkReply(text: "…hello. you're here.", action: .hop))
        check("…and the whole turn kept, thinking block first", (turn["content"] as? [[String: Any]])?.first?["type"] as? String == "thinking"
              && turn["role"] as? String == "assistant")
    } else { check("an answer parses", false) }
    let plain = json(["content": [["type": "text", "text": "just words"]], "stop_reason": "end_turn"])
    if case .success(let (r, _)) = ClaudeAPI.parse(status: 200, data: plain) { check("plain text still counts, standing still", r == TalkReply(text: "just words", action: .none)) }
    else { check("plain text parses", false) }
    check("a refusal", ClaudeAPI.parse(status: 200, data: json(["content": [], "stop_reason": "refusal"])).failure == .refused)
    check("out of room before any words", ClaudeAPI.parse(status: 200, data: json(["content": [["type": "thinking", "thinking": ""]], "stop_reason": "max_tokens"])).failure == .other("thought too long"))
    check("a bad key", ClaudeAPI.parse(status: 401, data: json(["type": "error", "error": ["type": "authentication_error"]])).failure == .badKey)
    check("overloaded or rate-limited", ClaudeAPI.parse(status: 529, data: Data()).failure == .busy && ClaudeAPI.parse(status: 429, data: Data()).failure == .busy)
    check("anything else names the error type", ClaudeAPI.parse(status: 400, data: json(["type": "error", "error": ["type": "invalid_request_error", "message": "x"]])).failure == .other("400 invalid_request_error"))
    check("no network", ClaudeAPI.failure(for: URLError(.notConnectedToInternet)) == .offline && ClaudeAPI.failure(for: URLError(.timedOut)) == .timeout)

    // Tasks: what the brain picks, turned into something Void can safely do. Times come from your own words.
    // macOS's date reader works from the real today, so these do too.
    let here = Calendar.current
    let today = here.startOfDay(for: Date())
    func at(_ h: Int, _ m: Int = 0, day: Int = 8) -> Date {
        here.date(byAdding: DateComponents(day: day - 8, hour: h, minute: m), to: today)!
    }
    typealias T = TalkTask
    func task(_ kind: String, _ said: String, text: String = "", minutes: Int = 0, at a: String = "", now: Date? = nil) -> T {
        T.from(TaskFields(kind: kind, text: text, minutes: minutes, at: a), said: said, now: now ?? at(11), calendar: here)
    }
    check("remind: \"in 20 minutes\" from your words, whatever the brain guessed",
          task("remind", "remind me in 20 minutes to stretch", text: "stretch", minutes: 60) == .remind("stretch", due: at(11, 20)))
    check("…\"in an hour\", \"in half an hour\"", task("remind", "remind me in an hour to walk", text: "walk") == .remind("walk", due: at(12))
          && task("remind", "remind me in half an hour to eat", text: "eat") == .remind("eat", due: at(11, 30)))
    check("…\"tomorrow at 9am\" (the brain had said 60 minutes)", task("remind", "remind me tomorrow at 9am to pay rent", text: "pay rent", minutes: 60) == .remind("pay rent", due: at(9, day: 9)))
    check("…\"at 5\" at 11 am is 5 pm today; at 4 am it's 5 am", task("remind", "remind me at 5 to call mom", text: "call mom") == .remind("call mom", due: at(17))
          && task("remind", "remind me at 5 to call mom", text: "call mom", now: at(4)) == .remind("call mom", due: at(5)))
    check("…\"7:30 pm\" and \"noon\" (already past: tomorrow)", task("remind", "set a reminder for 7:30 pm: medicine", text: "medicine") == .remind("medicine", due: at(19, 30))
          && task("remind", "remind me at noon to eat", text: "eat", now: at(13)) == .remind("eat", due: at(12, day: 9)))
    check("…no time in your words: the brain's \"5pm\"; no time at all: Void asks when",
          task("remind", "recuérdame llamar a mamá", text: "llamar a mamá", at: "5pm") == .remind("llamar a mamá", due: at(17))
          && task("remind", "remind me to call mom", text: "call mom") == .needsTime)
    check("…\"at 5:30\" and \"at 9:15\" with no am/pm at 11 am: this evening",
          task("remind", "remind me at 5:30 to call mom", text: "call mom") == .remind("call mom", due: at(17, 30))
          && task("remind", "remind me at 9:15 to stretch", text: "stretch") == .remind("stretch", due: at(21, 15)))
    let flight = task("remind", "remind me at 5 to book friday's flight", text: "book friday's flight")
    check("…a day inside the thing to remember doesn't move the time (\(flight))", flight == .remind("book friday's flight", due: at(17)))
    let bank = task("remind", "remind me on friday at 10 to call the bank", text: "call the bank")
    check("…but a day for the reminder itself counts (\(bank))", bank == .remind("call the bank", due: here.nextDate(after: at(11), matching: DateComponents(hour: 10, minute: 0, weekday: 6), matchingPolicy: .nextTime)!))
    check("other ways of asking for a reminder", task("remind", "nudge me at 6 about the plants", text: "the plants") == .remind("the plants", due: at(18))
          && task("remind", "set a timer for 10 minutes") == .remind("time's up", due: at(11, 10))
          && task("remind", "remind me", text: "") == .needsTime)
    check("a time mentioned in chat is noticed; the past isn't", T.mentionsLaterTime("i'll see you at 6", now: at(11))
          && !T.mentionsLaterTime("i forgot to call mom yesterday", now: at(11)) && !T.mentionsLaterTime("hi there", now: at(11)))
    check("talking about something isn't asking", task("remind", "i forgot to call mom yesterday", text: "call mom", at: "5pm") == .none
          && task("focus", "i need to focus more in life") == .none && task("weather", "the weather is so rainy today", text: "rain") == .none
          && task("weather", "it's snowing outside!", text: "snow") == .none && task("dashboard", "my dashboard at work is broken") == .none
          && task("remind", "that reminds me of my mom", text: "mom") == .none && task("note", "do you remember my cat?", text: "cat") == .none
          && task("sleep", "i couldn't sleep last night") == .none && task("hide", "i hide my feelings") == .none
          && task("focus", "i can't focus, can you cheer me up?") == .none && task("weather", "do you like snow?") == .none)
    check("…but asking is", task("focus", "let's focus for 50 minutes") == .focus(minutes: 50) && task("focus", "start a focus session") == .focus(minutes: 25)
          && task("weather", "can you make some fireflies?") == .weather(.fireflies) && task("weather", "snow please") == .weather(.snow)
          && task("note", "write down: buy milk", text: "buy milk") == .note("buy milk") && task("sleep", "good night") == .sleep
          && task("hide", "hide for 10 minutes") == .hide(minutes: 10) && task("pocketToday", "what did i keep today?") == .pocketToday)
    check("lengths: focus 5 to 120, hide at most 8 hours", task("focus", "focus for 3 hours") == .focus(minutes: 120)
          && task("hide", "hide please", minutes: 9999) == .hide(minutes: 480) && task("hide", "go hide") == .hide(minutes: 60))
    check("anything not on the list does nothing", task("delete", "delete all my files") == .none && task("none", "hi") == .none)
    check("in another language, the brain decides", task("weather", "¿puedes hacer que nieve, por favor?", text: "snow") == .weather(.snow))
    let schemaTask = (ClaudeAPI.schema["properties"] as? [String: Any])?["task"] as? [String: Any]
    check("Claude's reply shape has the task, every field required", (schemaTask?["required"] as? [String])?.count == 4
          && (ClaudeAPI.schema["required"] as? [String]) == ["text", "action", "task"])
    let withTask = json(["content": [["type": "text", "text": "{\"text\":\"i'll tap you at five.\",\"action\":\"none\",\"task\":{\"kind\":\"remind\",\"text\":\"call mom\",\"minutes\":0,\"at\":\"5pm\"}}"]],
                         "stop_reason": "end_turn"])
    if case .success(let (r, _)) = ClaudeAPI.parse(status: 200, data: withTask) {
        check("a Claude answer with a task", r.fields == TaskFields(kind: "remind", text: "call mom", minutes: 0, at: "5pm")
              && T.from(r.fields, said: "remind me at 5pm to call mom", now: at(11), calendar: here) == .remind("call mom", due: at(17)))
    }
    else { check("a Claude answer with a task parses", false) }

    check("reveal: first word, two words, then all", Emote.prefix(of: "hello there friend", words: 1) == 5
          && Emote.prefix(of: "hello there friend", words: 2) == 11 && Emote.prefix(of: "hello there friend", words: 3) == nil)
    check("reveal counts emoji the way text drawing does", Emote.prefix(of: "🍿 yum ok", words: 1) == 2)
    var e = Emote(text: "one two three", life: 5, reveal: 4)
    let first = e.shown
    e.age = 0.3
    let second = e.shown
    e.age = 1
    check("…a reply appears a word at a time", first == 3 && second == 7 && e.shown == nil)

    let device = DeviceBrain()
    if let why = DeviceBrain.unavailable() {
        print("skip the live question: on-device model unavailable (\(why))")
        exit(fails == 0 ? 0 : 1)
    }
    Task { @MainActor in
        for q in ["hi", "dance for me!", "bye"] {
            let t0 = CACurrentMediaTime()
            let r = await device.ask(TalkPrompt.turn(q, context: ctx))
            switch r {
            case .success(let a):
                print(String(format: "      %.1f s", CACurrentMediaTime() - t0), q, "→", a.text, "[\(a.action.rawValue)]")
                check("on this Mac: \"\(q)\" gets a short answer", !a.text.isEmpty && a.text.count <= 141)
            case .failure(let f): check("on this Mac: \"\(q)\" (\(f))", false)
            }
        }
        print(fails == 0 ? "all talk tests passed" : "\(fails) talk test(s) failed")
        exit(fails == 0 ? 0 : 1)
    }
    RunLoop.main.run()
}
if args.contains("--test-manners") {
    // Full-screen playback detection and when Void speaks up on its own. No windows, no real keyboard.
    var fails = 0
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what); if !ok { fails += 1 } }
    typealias H = Shy.Hold
    let chrome = [H(pid: 900, process: "Google Chrome Helper (Renderer)", name: "Video Wake Lock")]
    check("a Chrome helper keeping the display awake counts for Chrome", Shy.isPlaying(app: "Google Chrome", pid: 100, holds: chrome))
    check("…but not for Xcode", !Shy.isPlaying(app: "Xcode", pid: 200, holds: chrome))
    check("caffeinate doesn't count", !Shy.isPlaying(app: "Google Chrome", pid: 100, holds: [H(pid: 5, process: "caffeinate", name: "caffeinate command-line tool")]))
    let webkit = [H(pid: 7, process: "com.apple.WebKit.GPU", name: "WebKit Media Playback")]
    check("Safari, through WebKit, counts", Shy.isPlaying(app: "Safari", pid: 300, webKit: true, holds: webkit))
    check("a WebKit video elsewhere doesn't count for full-screen Xcode", !Shy.isPlaying(app: "Xcode", pid: 200, holds: webkit))
    check("Firefox, whatever the case", Shy.isPlaying(app: "Firefox", pid: 400, holds: [H(pid: 401, process: "firefox", name: "video-playing")]))
    check("the app's own hold counts", Shy.isPlaying(app: "IINA", pid: 500, holds: [H(pid: 500, process: "IINA", name: "playing")]))
    check("Arc isn't Archive Utility", !Shy.isPlaying(app: "Arc", pid: 1, holds: [H(pid: 2, process: "Archive Utility", name: "x")]))
    check("nothing held, nothing playing", !Shy.isPlaying(app: "Google Chrome", pid: 100, holds: []))

    // Full screen on a notched MacBook (notch 32 points tall), window-server coordinates as measured with a browser.
    typealias W = Shy.Win
    let notched = [Shy.Screen(frame: CGRect(x: 0, y: 0, width: 1728, height: 1117), safeTop: 32)]
    let voidOwn = [W(rect: CGRect(x: 588, y: -120, width: 300, height: 320), layer: 26, own: true),
                   W(rect: CGRect(x: 0, y: 515, width: 72, height: 120), layer: 1000)]   // another app's floating bar
    let browserBars = [W(rect: CGRect(x: 0, y: 33, width: 1728, height: 40), mine: true),
                     W(rect: CGRect(x: 0, y: 73, width: 1728, height: 41), mine: true),
                     W(rect: CGRect(x: 0, y: 33, width: 1728, height: 117), mine: true)]
    let browserPage = W(rect: CGRect(x: 0, y: 114, width: 1728, height: 1003), mine: true)
    check("a browser in full screen with its toolbar showing: toolbar and page together fill the screen",
          Shy.covers(browserBars + [browserPage] + voidOwn, screens: notched))
    check("…the page window alone doesn't", !Shy.covers([browserPage] + voidOwn, screens: notched))
    check("a video's own full screen (toolbar hidden) fills it",
          Shy.covers([W(rect: CGRect(x: 0, y: 33, width: 1728, height: 1084), mine: true)] + voidOwn, screens: notched))
    let claude = W(rect: CGRect(x: 442, y: 33, width: 1286, height: 911))
    check("the same windows maximised among other apps' windows don't", !Shy.covers(browserBars + [browserPage, claude], screens: notched))
    check("a toolbar with a gap under it doesn't join the page",
          !Shy.covers([W(rect: CGRect(x: 0, y: 33, width: 1728, height: 40), mine: true),
                       W(rect: CGRect(x: 0, y: 200, width: 1728, height: 917), mine: true)], screens: notched))
    check("a window that isn't full width doesn't",
          !Shy.covers([W(rect: CGRect(x: 22, y: 55, width: 1200, height: 1040), mine: true)], screens: notched))
    check("a game over the whole screen does, whatever else is open",
          Shy.covers([W(rect: CGRect(x: 0, y: 0, width: 1728, height: 1117), mine: true), claude], screens: notched))
    check("a slideshow needs the whole screen: under the notch is just full-screen editing",
          !Shy.covers(browserBars + [browserPage], screens: notched, wholeOnly: true))
    let two = notched + [Shy.Screen(frame: CGRect(x: 1728, y: -200, width: 1920, height: 1080))]
    check("a second display without a notch, filled from its top", Shy.covers([W(rect: CGRect(x: 1728, y: -200, width: 1920, height: 1080), mine: true), claude], screens: two))

    Activity.ignoreRealKeys = true
    func typing(_ on: Bool) { Activity.fakeTypingUntil = on ? CACurrentMediaTime() + 1000 : 0 }
    var t = 5000.0
    let p = Pet(style: .ink, stage: 2)
    p.clock = { t }
    check("nothing is said while Void is still appearing", { p.remark("!"); return !p.isTalking && p.holdingRemark }())
    p.testSettle(); p.tickRemarks(); p.dropBubble()
    func said(_ text: String) -> Bool { p.emote?.text == text }

    p.chattiness = .quiet
    p.remark("who's that?")
    check("Quiet skips remarks", !p.isTalking && !p.holdingRemark)
    p.remark("full… only 2 GB left", notice: true)
    check("Quiet still gives notices", said("full… only 2 GB left"))
    p.dropBubble()

    p.chattiness = .normal
    p.remark("who's that?")
    check("Normal says a remark", said("who's that?"))
    p.dropBubble(); t += 60
    p.remark("rest?")
    check("Normal skips a second worded remark a minute later", !p.isTalking && !p.holdingRemark)
    p.remark("!")
    check("…but a one-symbol reaction is fine", said("!"))
    p.dropBubble(); t += Pet.remarkGap
    p.remark("rest?")
    check("Normal says one again after the gap", said("rest?"))
    p.dropBubble(); t += Pet.remarkGap

    typing(true)
    p.remark("hot…")
    check("while you type, a remark waits", !p.isTalking && p.holdingRemark)
    t += 5; p.tickRemarks()
    check("…and keeps waiting while you keep typing", !p.isTalking && p.holdingRemark)
    typing(false); p.tickRemarks()
    check("…and comes when you stop", said("hot…"))
    p.dropBubble(); t += Pet.remarkGap

    typing(true)
    p.remark("!")
    t += 7; typing(false); p.tickRemarks()
    check("a reaction that waited too long is dropped", !p.isTalking && !p.holdingRemark)
    typing(true)
    p.remark("who's that?")
    t += 21; typing(false); p.tickRemarks()
    check("a worded remark that waited too long is dropped", !p.isTalking && !p.holdingRemark)

    typing(true)
    p.remark("…low", notice: true)
    t += 300; p.tickRemarks()
    p.remark("{ }")
    check("a notice waits as long as you type, and chatter doesn't replace it", !p.isTalking && p.holdingRemark)
    typing(false); p.tickRemarks()
    check("…then it's said", said("…low"))
    p.dropBubble()

    p.say("kept · ⌘V")
    p.remark("!")
    check("a remark doesn't cut off a reply", said("kept · ⌘V") && p.holdingRemark)
    p.dropBubble(); p.tickRemarks()
    check("…it follows once the reply is done", said("!"))
    p.dropBubble()

    p.chattiness = .chatty
    p.remark("who's that?"); p.dropBubble(); t += 1
    p.remark("rest?")
    check("Chatty has no gap between remarks", said("rest?"))
    typing(true); p.dropBubble()
    p.say("noted.")
    check("replies never wait for typing", said("noted."))
    typing(false)

    print(fails == 0 ? "all manners tests passed" : "\(fails) FAILED")
    exit(fails == 0 ? 0 : 1)
}
if args.contains("--test-voice") {
    let synth = AVSpeechSynthesizer()
    let v = Voice()
    print("voice:", v.isWhisper ? "Whisper" : "regular voice, pitched down")
    for t in ["kept · ⌘V", "*gulp*", "…", "?", "meeting in 5 · Standup", "Rime Warden!"] { print("  \"\(t)\" ->", Voice.spoken(t).map { "\"\($0)\"" } ?? "(silent)") }
    let u = AVSpeechUtterance(string: "the stars are quiet tonight")
    u.voice = AVSpeechSynthesisVoice.speechVoices().first { $0.identifier.lowercased().contains("whisper") } ?? AVSpeechSynthesisVoice(language: "en-US")
    var frames: AVAudioFrameCount = 0
    synth.write(u) { buf in
        if let pcm = buf as? AVAudioPCMBuffer { frames += pcm.frameLength }
        if (buf as? AVAudioPCMBuffer)?.frameLength == 0 { print("synthesised \(frames) audio frames, nothing played"); exit(0) }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { print("synthesised \(frames) audio frames, nothing played"); exit(0) }
    RunLoop.main.run()
}
if args.contains("--test-sensors") {
    print("camera in use:", Shy.cameraInUse(), "· mic in use:", Shy.micInUse(), "· call app running:", Shy.callAppRunning(),
          "· presenting:", Shy.presenting(), "· shy reason:", Shy.reason() ?? "none")
    if let front = NSWorkspace.shared.frontmostApplication {
        print("in front:", front.localizedName ?? "?", "· fills a screen:", Shy.coversAScreen(front),
              "· keeps the display awake:", Shy.keepsDisplayAwake(front), "· full-screen play:", Shy.fullScreenPlay(front) ?? "none")
    }
    let h = Health()
    _ = h.cpuUsage(); usleep(1_000_000)
    print("cpu:", h.cpuUsage().map { String(format: "%.0f%%", $0 * 100) } ?? "?",
          "· disk free:", h.disk().map { String(format: "%.0f%% (%@)", $0.fraction * 100, ByteCountFormatter.string(fromByteCount: $0.free, countStyle: .file)) } ?? "?",
          "· online:", h.online)
    print("calendar access granted:", Meetings.authorized)
    print("screenshot folder:", ScreenshotCatcher.folder.path)
    for f in args.drop(while: { $0 != "--test-sensors" }).dropFirst() {
        print("is screenshot?", URL(fileURLWithPath: f).lastPathComponent, ScreenshotCatcher.isScreenshot(URL(fileURLWithPath: f)))
    }
    exit(0)
}
if args.contains("--test-notes") {
    let f = DateFormatter(); f.dateFormat = "HH:mm"
    let now = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
    for s in ["buy milk", "in 20 min: stretch", "in 2 hours call mom", "in 90 s - tea", "at 3pm: standup", "at 9:30am gym",
              "at 13:15 lunch", "at 25 nope"] {
        let (text, due) = NoteBook.parse(s, now: now)
        print(s.padding(toLength: 22, withPad: " ", startingAt: 0), "->", "\"\(text)\"", due.map { "due " + f.string(from: $0) + (Calendar.current.isDate($0, inSameDayAs: now) ? "" : " tomorrow") } ?? "note")
    }
    exit(0)
}
if let file = arg("--test-devour") {
    print("devoured:", Pocket.devour([URL(fileURLWithPath: file)]), "exists after:", FileManager.default.fileExists(atPath: file))
    exit(0)
}
if let spec = arg("--test-window") {
    // A plain window owned by a separate process, for testing climbing and peeking. Closes itself.
    let n = spec.split(separator: ",").compactMap { Double($0) }
    let app = NSApplication.shared
    app.setActivationPolicy(.regular)
    let w = NSPanel(contentRect: CGRect(x: n[0], y: n[1], width: n[2], height: n[3]),
                    styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
    w.level = .normal
    w.hidesOnDeactivate = false
    w.title = "Void test window (closes itself)"
    w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    w.setFrame(CGRect(x: n[0], y: n[1], width: n[2], height: n[3]), display: true)
    w.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { w.orderFrontRegardless() }
    DispatchQueue.main.asyncAfter(deadline: .now() + (n.count > 4 ? n[4] : 30)) { exit(0) }
    app.run()
}
if args.contains("--test-portal") {
    // Every form must vanish completely into its portal, and fit in the room kept below its feet.
    var bad = 0
    for style in Style.all {
        for stage in 1...4 {
            let r = VoidRenderer(style: style, stage: stage)
            var left = 0.0, below = 0.0
            for t in stride(from: 0.0, to: 12.0, by: 0.31) {
                for breath in [-Double.pi / 2, .pi / 2] {
                    var p = Pose()
                    p.t = t
                    p.breathPhase = breath
                    p.billow = 0.65
                    below = max(below, r.extent(of: p).below)
                    p.portal = 1
                    below = max(below, r.extent(of: p).below)
                    p.portal = 0
                    p.sink = 1
                    left = max(left, r.extent(of: p).above)
                }
            }
            let ok = left <= 0 && below <= Double(Pet.floorLift)
            if !ok { bad += 1 }
            print(String(format: "%@ %@ %d  drop %.0f  left above floor %.0f  reaches below feet %.0f", ok ? "ok " : "BAD", style.id, stage, r.sinkDepth, left, below))
        }
    }
    print(bad == 0 ? "all 24 forms pass" : "\(bad) forms fail")
    exit(bad == 0 ? 0 : 1)
}
if args.contains("--test-windows") {
    let t = WindowTracker()
    t.refresh(now: 0, force: true)
    print("windows:", t.windows.count)
    for w in t.windows.prefix(8) { print(" ", w.owner, w.frame) }
    print("platforms:", t.platforms(scale: 1).count)
    if let b = Battery.read() { print("battery:", Int(b.level * 100), "%", b.onAC ? "on AC" : "on battery") } else { print("battery: none") }
    print("idle seconds:", Int(Activity.idleSeconds()))
    exit(0)
}

if let p = ProcessInfo.processInfo.environment["VOID_POCKET"] {   // tests
    Pocket.folderOverride = URL(fileURLWithPath: p)
    if let days = ProcessInfo.processInfo.environment["VOID_POCKET_AGE_DAYS"].flatMap(Double.init),
       Bundle.main.bundleIdentifier != "local.desktoppet.void" { Pocket.ageShift = days * 86_400 }
}
if let name = ProcessInfo.processInfo.environment["VOID_PASTEBOARD"], Bundle.main.bundleIdentifier != "local.desktoppet.void" {
    ClipboardHistory.shared.pasteboard = NSPasteboard(name: NSPasteboard.Name(name))   // tests: never the real clipboard
}
let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
// In the Dock (with the dot while it runs) unless you turned that off: then only the menu bar.
app.setActivationPolicy(UserDefaults.standard.object(forKey: "dock") as? Bool ?? true ? .regular : .accessory)
app.run()
