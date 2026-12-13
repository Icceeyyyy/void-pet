import Cocoa
import SwiftUI
import Quartz
import ImageIO
import UniformTypeIdentifiers

// MARK: - State the dashboard shows (read back from AppController every second while it's open)

struct DashState: Equatable {
    struct Goal: Equatable { var stage: Int; var xp: Int }
    struct Clip: Equatable {
        var index: Int
        var kind: ClipboardHistory.Item.Kind
        var title: String
        var date: Date
        var file: URL?
        var imageFile: URL?
    }
    var styleID = "frost"
    var stageMode = 0
    var currentStage = 2
    var earnedStage = 2
    var xp = 0
    var nextGoal: Goal?
    var counts: [Progress.Event: Int] = [:]
    var sizeIndex = 1
    var hidden = false
    /// Hidden for a while: when Void comes back by itself.
    var hiddenUntil: Date?
    var shy = false
    /// Why it's shy: "camera", "call", "presenting", "video" or "game".
    var shyReason: String?
    var sleeping = false
    /// Pet.Chattiness: 0 Quiet, 1 Normal, 2 Chatty.
    var chattiness = 1
    /// Shortcuts by ShortcutAction raw value: the keys ("⌃⌥V"), the ones macOS refused, and why the last keys pressed
    /// while recording weren't taken.
    var shortcuts: [String: String] = [:]
    var shortcutsFailed: Set<String> = []
    var shortcutNotes: [String: String] = [:]
    /// The shortcut being recorded.
    var recordingShortcut: String?
    var shortcutsDefault = true
    /// "system", "light" or "dark".
    var appearance = "system"
    /// The first-run tour is running.
    var touring = false
    /// Translate: whether Void may read highlighted text (Accessibility), and the languages Apple can do here.
    var translateTrusted = false
    var translateOnDevice: [String] = []
    /// The language your English goes into ("" leaves it as it is).
    var translateInto = "ask"
    /// Updates: this copy knows where Void's releases are; a check is running; the newer version, if any; the status line.
    var appVersion = ""
    var updatesReady = false
    var updateChecking = false
    var updateAvailable: String?
    var updateHasDownload = false
    var updateLine = ""
    /// Wi-Fi sharing: the name others see, the Voids nearby, whether macOS blocks the local network, and what's running.
    var shareName = ""
    var sharePeers: [String] = []
    var shareDenied = false
    var shareBusyWith: String?
    /// Voids this one recognises by their key (after a finished delivery), newest first; and whether it can be remembered itself.
    struct KnownVoid: Equatable, Identifiable { var id: String; var name: String; var last: Date }
    var knownVoids: [KnownVoid] = []
    var shareRemembers = true
    /// TalkBrain's raw value.
    var talkBrain = "device"
    /// Whether a Claude API key is saved (never the key itself).
    var talkHasKey = false
    var talkShareContext = true
    /// Why Apple's on-device model can't answer right now; nil when it can.
    var talkDeviceProblem: String?
    var focusRemaining: TimeInterval?
    var focusLength: TimeInterval = 1
    var focusTodaySessions = 0
    var focusTodayMinutes = 0
    var focusStreak = 0
    var settings: [DashSetting: Bool] = [:]
    var weather: WeatherKind?
    var perchApps: [String] = []
    var peekingAt: String?
    var notes: [Note] = []
    var clips: [Clip] = []
    /// Files copied one after another (each within a minute of the last), oldest first.
    var bunch: [URL] = []
    var bunchDate: Date?
    struct WishRow: Equatable { var id: String; var text: String; var progress: Int; var target: Int; var done: Bool; var canHelp: Bool }
    var level = 1
    /// XP into this level and what it costs (0 at the top level).
    var levelInto = 0
    var levelCost = 0
    var title = ""
    var wishes: [WishRow] = []
    var wishStreak = 0
    var dayStreak = 0
    var trail = "skin"
    var bubble = "paper"
    var trueForm = false
    struct DayXP: Equatable { var date: Date; var xp: Int? }
    var xpToday = 0
    /// The last seven days, oldest first.
    var week: [DayXP] = []
    /// Days Void has kept an XP count for (the week chart waits for three).
    var trackedDays = 0
    /// Pocket tidying: how old "old" is, and whether Void tidies by itself once a day.
    var pocketTidyAge = 30
    var pocketAutoTidy = false

    func on(_ k: DashSetting) -> Bool { settings[k] ?? false }
    /// The keys while the shortcut works.
    func shortcut(_ a: ShortcutAction) -> String? { shortcutsFailed.contains(a.rawValue) ? nil : shortcuts[a.rawValue] }
    /// Why Void is out of sight, in a few words ("hiding during a call").
    var shyText: String {
        switch shyReason {
        case "video": return "hiding while a video is full screen"
        case "game": return "hiding while you play"
        case "presenting": return "hiding during a slideshow"
        default: return "hiding during a call"
        }
    }
    var shyIcon: String {
        switch shyReason {
        case "video": return "play.rectangle"
        case "game": return "gamecontroller"
        case "presenting": return "play.display"
        default: return "video"
        }
    }
    /// "hidden", or "hidden until 4:12 PM".
    var hiddenText: String {
        guard let t = hiddenUntil else { return "hidden" }
        return "hidden until " + DateFormatter.localizedString(from: t, dateStyle: .none, timeStyle: .short)
    }
    func count(_ e: Progress.Event) -> Int { counts[e] ?? 0 }
    var formName: String { Evolution.names(styleID)[currentStage - 1] }
    var skinName: String { Style.named(styleID).name }
}

enum DashSection: String, CaseIterable, Identifiable {
    case home = "Home", look = "Look", behaviour = "Behaviour", peek = "Peek Over Apps", focus = "Focus"
    case notes = "Notes", pocket = "Pocket", clipboard = "Clipboard", settings = "Settings", guide = "Guide"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .home: return "house"
        case .look: return "paintpalette"
        case .behaviour: return "figure.walk"
        case .peek: return "eye"
        case .focus: return "timer"
        case .notes: return "note.text"
        case .pocket: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        case .settings: return "gearshape"
        case .guide: return "book"
        }
    }
    /// ⌘1 … ⌘9, in sidebar order; pages after the ninth have none.
    var number: Int? {
        let n = (DashSection.allCases.firstIndex(of: self) ?? 0) + 1
        return n <= 9 ? n : nil
    }
    var key: KeyEquivalent? { number.map { KeyEquivalent(Character(String($0))) } }
}

extension DashSetting {
    var title: String {
        switch self {
        case .followCursor: return "Follow Cursor"
        case .climb: return "Climb Windows"
        case .sounds: return "Sounds"
        case .voice: return "Voice"
        case .weather: return "Desktop Weather now and then"
        case .clipboard: return "Clipboard History"
        case .shy: return "Shy Mode"
        case .fullScreen: return "Stay Out of Full Screen"
        case .health: return "Mac Health Moods"
        case .meetings: return "Meeting Heads-up"
        case .screenshots: return "Catch Screenshots"
        case .share: return "Share Over Wi-Fi"
        case .updates: return "Check for Updates Automatically"
        case .dock: return "Show in Dock"
        case .visits: return "Waves and Notes"
        case .appleReminders: return "Also Add to Apple Reminders"
        case .seasonal: return "Seasonal Touches"
        }
    }
    /// Which page its switch is on.
    var page: DashSection {
        switch self {
        case .followCursor, .climb, .weather, .shy, .fullScreen, .health, .meetings, .share, .visits, .seasonal: return .behaviour
        case .sounds, .voice, .updates, .dock: return .settings
        case .clipboard: return .clipboard
        case .appleReminders: return .notes
        case .screenshots: return .pocket
        }
    }
}

struct PeekApp: Identifiable {
    let id: String
    let name: String
    let icon: NSImage?
}

// MARK: - Model

final class DashboardModel: ObservableObject {
    weak var app: AppController?
    @Published var s = DashState()
    /// Opens on the page you used last.
    @Published var section: DashSection = DashSection(rawValue: UserDefaults.standard.string(forKey: "dashSection") ?? "") ?? .home {
        didSet {
            guard section != oldValue else { return }
            app?.stopRecordingShortcut()
            refresh(force: true)
            UserDefaults.standard.set(section.rawValue, forKey: "dashSection")
        }
    }
    @Published var paletteOpen = false
    /// What Void just said, shown at the bottom of the dashboard for a moment.
    @Published var toast: String?
    private var toastClear: DispatchWorkItem?
    /// When the dashboard last did something, so only Void's answers to it become toasts.
    private(set) var lastActAt = -100.0
    /// Everything in the Pocket, newest first.
    @Published var pocket: [Pocket.Entry] = []
    /// Same contents kept more than once (worked out in the background).
    @Published var pocketDuplicates: [[Pocket.Entry]] = []
    @Published var pocketSort: Pocket.Sort = Pocket.Sort(rawValue: UserDefaults.standard.string(forKey: "pocketSort") ?? "") ?? .newest {
        didSet { UserDefaults.standard.set(pocketSort.rawValue, forKey: "pocketSort") }
    }
    @Published var apps: [PeekApp] = []
    /// Tests only: bumping it opens the Notes page's "Delete all" confirmation.
    @Published var testConfirm = 0
    /// Opens the problem report once the Settings page is showing (from ⌘K or tests).
    @Published var reportPending = false
    /// The Pocket page's selection (arrow keys), the files in the order shown, how many fit across, and a file
    /// waiting for "Move to Trash?" (⌘⌫).
    @Published var pocketSelected: URL?
    var pocketOrder: [URL] = []
    var pocketColumns = 1
    @Published var pocketTrashAsk: URL?

    /// Keys on the Pocket page: arrows pick, Space previews, Return copies, ⌘⌫ asks to move to the Trash, Esc
    /// lets go. Not while typing in a field, in ⌘K, or with a dialog up. True when it used the key.
    func pocketKey(_ e: NSEvent, in w: NSWindow) -> Bool {
        guard section == .pocket, !paletteOpen, w.attachedSheet == nil, !(w.firstResponder is NSText) else { return false }
        let flags = e.modifierFlags.intersection([.command, .option, .control, .shift])
        let order = pocketOrder
        let at = pocketSelected.flatMap { order.firstIndex(of: $0) }
        func pick(_ i: Int) {
            guard !order.isEmpty else { return }
            let j = min(max(0, i), order.count - 1)
            pocketSelected = order[j]
            PocketPreview.shared.urls = order
            PocketPreview.shared.show(j)
        }
        switch (Int(e.keyCode), flags) {
        case (123, []): pick(at.map { $0 - 1 } ?? 0)
        case (124, []): pick(at.map { $0 + 1 } ?? 0)
        case (125, []): pick(at.map { $0 + pocketColumns } ?? 0)
        case (126, []): pick(at.map { $0 - pocketColumns } ?? 0)
        case (49, []):
            if at == nil { pick(0) }
            PocketPreview.shared.toggle(order, at: pocketSelected.flatMap { order.firstIndex(of: $0) } ?? 0)
        case (36, []), (76, []):
            guard let u = pocketSelected else { return false }
            act { $0.dashCopyPocket(u) }
        case (51, [.command]):
            guard let u = pocketSelected else { return false }
            pocketTrashAsk = u
        case (53, []):
            guard pocketSelected != nil else { return false }
            PocketPreview.shared.close()
            pocketSelected = nil
        default: return false
        }
        return true
    }
    private var pocketStamp: Date?
    private var appsAt = 0.0

    var accent: Color { Theme.accent(s.styleID) }

    /// Test only: how often the state actually changed (an idle dashboard shouldn't redraw).
    var changes = 0

    /// The menu bar's mini dashboard: no pages, so no Pocket listing or app list to keep fresh.
    var mini = false

    func refresh(force: Bool = false) {
        guard let app else { return }
        let now = app.dashboardState
        if now != s { s = now; changes += 1 }
        guard !mini else { return }
        if section == .pocket { refreshPocket(force: force) }
        if section == .peek, force || CACurrentMediaTime() - appsAt > 2 { refreshApps() }
    }

    /// Lists the Pocket only when its folder changed, so an open dashboard doesn't keep hitting the disk.
    private func refreshPocket(force: Bool) {
        let stamp = (try? Pocket.folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard force || stamp != pocketStamp else { return }
        pocketStamp = stamp
        let list = Pocket.entries()
        guard list != pocket else { return }
        pocket = list
        // Comparing contents reads the files, so it happens off the main thread.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let d = Pocket.duplicates(in: list)
            DispatchQueue.main.async { if self?.pocket == list { self?.pocketDuplicates = d } }
        }
    }

    private func refreshApps() {
        appsAt = CACurrentMediaTime()
        guard let app else { return }
        let list = app.dashPerchChoices()
        if list.map(\.id) != apps.map(\.id) {
            apps = list.map { c in
                c.icon?.size = NSSize(width: 20, height: 20)
                return PeekApp(id: c.id, name: c.name, icon: c.icon)
            }
        }
    }

    /// Runs an action, then shows what actually happened.
    func act(_ f: (AppController) -> Void) {
        guard let app else { return }
        lastActAt = CACurrentMediaTime()
        f(app)
        refresh(force: true)
    }

    func showToast(_ text: String) {
        toastClear?.cancel()
        withAnimation(.easeOut(duration: 0.18)) { toast = text }
        let clear = DispatchWorkItem { [weak self] in withAnimation(.easeOut(duration: 0.2)) { self?.toast = nil } }
        toastClear = clear
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: clear)
    }

    func binding(_ k: DashSetting) -> Binding<Bool> {
        Binding(get: { self.s.on(k) }, set: { v in self.act { $0.dashSet(k, v) } })
    }

    func keep(_ urls: [URL]) { act { $0.dashKeep(urls) } }
}

// MARK: - Window

/// Takes the keyboard straight away, like Void's note box, even when macOS won't make Void the active app
/// (Void's own windows are panels that float beside your work, so nothing else needs it to be).
final class DashboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    // Quick Look asks the key window whether it has something to preview: the Pocket page does.
    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { PocketPreview.shared.active }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) { PocketPreview.shared.attach(panel) }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) { PocketPreview.shared.detach(panel) }
}

/// Space on the Pocket page: the selected file in Quick Look; arrows there move through the Pocket.
final class PocketPreview: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = PocketPreview()
    var urls: [URL] = []
    var index = 0
    /// While the Pocket page is showing.
    var active = false
    /// Arrows pressed in Quick Look move the selection on the page too.
    var onMove: ((Int) -> Void)?

    var isOpen: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    func toggle(_ urls: [URL], at index: Int) {
        if isOpen { QLPreviewPanel.shared().orderOut(nil); return }
        guard !urls.isEmpty else { return }
        self.urls = urls
        self.index = min(max(0, index), urls.count - 1)
        QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
    }

    func show(_ i: Int) {
        guard urls.indices.contains(i) else { return }
        index = i
        if isOpen, QLPreviewPanel.shared().dataSource === self { QLPreviewPanel.shared().currentPreviewItemIndex = i }
    }

    func close() { if isOpen { QLPreviewPanel.shared().orderOut(nil) } }

    func attach(_ p: QLPreviewPanel) {
        p.dataSource = self
        p.delegate = self
        p.reloadData()
        p.currentPreviewItemIndex = index
    }

    func detach(_ p: QLPreviewPanel) {
        p.dataSource = nil
        p.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { urls.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { urls[index] as NSURL }

    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        switch Int(event.keyCode) {
        case 49: panel.orderOut(nil); return true                     // Space again closes it, as in Finder
        case 123, 126: onMove?(-1); return true                       // ← ↑
        case 124, 125: onMove?(1); return true                        // → ↓
        default: return false
        }
    }
}

final class DashboardWindow: NSObject, NSWindowDelegate {
    let model = DashboardModel()
    private var window: DashboardPanel?
    private var timer: Timer?

    init(app: AppController) {
        super.init()
        model.app = app
    }

    var isOpen: Bool { window?.isVisible == true }
    var nsWindow: NSWindow? { window }

    func show(section: DashSection? = nil) {
        let wasOpen = isOpen
        let w = window ?? makeWindow()
        window = w
        if !(w.contentView is NSHostingView<DashboardRoot>) {
            w.contentView = NSHostingView(rootView: DashboardRoot(m: model))
        }
        if let section { model.section = section }
        model.refresh(force: true)
        // On screen first, on the Space you're on (a full-screen app's too): if Void became the active app with no
        // window here, macOS would take you to another Space.
        w.orderFrontRegardless()
        NSApp.activateCompat()
        w.makeKeyAndOrderFront(nil)
        startTimer()
        if !wasOpen { model.app?.record(.visit) }
        model.app?.tourHeard(.dashboardOpened)
    }

    func close() { window?.performClose(nil) }

    /// Something Void said. Shown as a toast if it answers something you just did here, or is news
    /// (a level, a wish), and only while the dashboard is on screen.
    func heard(_ text: String, news: Bool) {
        guard let w = window, w.isVisible, w.occlusionState.contains(.visible),
              text.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        if news || CACurrentMediaTime() - model.lastActAt < 2.5 { model.showToast(text) }
    }

    private var keyMonitor: Any?

    private func makeWindow() -> DashboardPanel {
        if let k = keyMonitor { NSEvent.removeMonitor(k) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let w = self.window, e.window === w, w.isKeyWindow else { return e }
            return self.model.pocketKey(e, in: w) ? nil : e
        }
        PocketPreview.shared.onMove = { [weak self] step in
            guard let m = self?.model else { return }
            let order = m.pocketOrder
            guard !order.isEmpty else { return }
            let at = m.pocketSelected.flatMap { order.firstIndex(of: $0) } ?? 0
            let j = min(max(0, at + step), order.count - 1)
            m.pocketSelected = order[j]
            PocketPreview.shared.show(j)
        }
        let w = DashboardPanel(contentRect: NSRect(x: 0, y: 0, width: 920, height: 640),
                               styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        w.hidesOnDeactivate = false
        w.isFloatingPanel = false
        w.becomesKeyOnlyIfNeeded = false
        w.level = .normal
        w.title = "Void"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 800, height: 560)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.delegate = self
        if !w.setFrameUsingName("VoidDashboard") { w.center() }
        w.setFrameAutosaveName("VoidDashboard")
        return w
    }

    func windowWillClose(_ notification: Notification) {
        model.app?.stopRecordingShortcut()
        PocketPreview.shared.close()
        stopTimer()
        // Drop the views (and the live preview's timer) until it's opened again.
        window?.contentView = NSView()
        // Let go of the window itself: a closed window can stay tied to the Space it was on, and clicking Void (in the
        // Dock or the menu bar) from a full-screen app might take you back to that Space. Its size and place are
        // already saved under its name, which a new window reuses.
        window?.setFrameAutosaveName("")
        DispatchQueue.main.async { [weak self] in if self?.window?.isVisible == false { self?.window = nil } }
        // Hand the keyboard back to the app you were in.
        if NSApp.isActive { DispatchQueue.main.async { NSApp.deactivate() } }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard let w = window else { return }
        if w.isVisible && w.occlusionState.contains(.visible) && !w.isMiniaturized {
            model.refresh()
            startTimer()
        } else {
            stopTimer()
        }
    }

    func windowDidMiniaturize(_ notification: Notification) { stopTimer() }
    /// Recording a shortcut ends when you click away: the keys would go to another app anyway.
    func windowDidResignKey(_ notification: Notification) { model.app?.stopRecordingShortcut() }
    func windowDidDeminiaturize(_ notification: Notification) { model.refresh(); startTimer() }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.model.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    var timerRunning: Bool { timer != nil }
}

// MARK: - Look

enum Theme {
    static func accentRGB(_ id: String) -> (Double, Double, Double) {
        switch id {
        case "ink": return (0.88, 0.30, 0.30)
        case "frost": return (0.42, 0.74, 1.0)
        case "abyss": return (0.62, 0.47, 1.0)
        case "ember": return (1.0, 0.52, 0.22)
        case "paper": return (0.84, 0.64, 0.42)
        case "lantern": return (1.0, 0.76, 0.30)
        default: return (0.55, 0.5, 0.95)
        }
    }
    /// The skin's colour. In light mode it's a darker shade, so pale ones (Lantern, Frost) still stand out on white.
    /// The undarkened colour, for surfaces that stay dark in light mode too (the Home hero, form tiles).
    static func accentBright(_ id: String) -> Color {
        let c = accentRGB(id)
        return Color(red: c.0, green: c.1, blue: c.2)
    }
    static func accent(_ id: String) -> Color {
        let c = accentRGB(id)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let k = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 1.0 : 0.72
            return NSColor(srgbRed: c.0 * k, green: c.1 * k, blue: c.2 * k, alpha: 1)
        })
    }
    /// The night-sky backdrop Void is shown on: a dark wash of the skin's colour.
    static func sky(_ id: String) -> LinearGradient {
        let c = accentRGB(id)
        return LinearGradient(colors: [Color(red: 0.05 + c.0 * 0.16, green: 0.05 + c.1 * 0.16, blue: 0.08 + c.2 * 0.18),
                                       Color(red: 0.025, green: 0.025, blue: 0.04)],
                              startPoint: .top, endPoint: .bottom)
    }
    static let tile = Color(red: 0.085, green: 0.09, blue: 0.12)
}

/// The main button of a card: the bright skin colour with near-black text, which reads on every skin
/// (white text on Paper, Lantern or Frost doesn't).
struct AccentButtonStyle: ButtonStyle {
    let styleID: String
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.black.opacity(0.85))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Theme.accentBright(styleID).opacity(configuration.isPressed ? 0.75 : 1)))
            .contentShape(Rectangle())
    }
}

/// Still pictures of every form, drawn once and kept.
enum VoidThumbs {
    private static var cache: [String: NSImage] = [:]
    private static var boxes: [String: CGRect] = [:]

    static func pose(_ stage: Int) -> Pose {
        var p = Pose()
        p.t = 1.3 + Double(stage) * 0.7
        p.lookX = 0.15
        return p
    }

    /// Where a form's ink actually lands, relative to its feet at scale 1. Measured once by drawing it
    /// in a few poses, so halos, wings and orbiting bits are framed as well as the cloak.
    static func inkBox(_ styleID: String, _ stage: Int) -> CGRect {
        let key = "\(styleID)-\(stage)"
        if let b = boxes[key] { return b }
        let w = 640, h = 640, fx = 320.0, fy = 220.0
        let fallback = CGRect(x: -80, y: -10, width: 160, height: 200)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return fallback }
        let r = VoidRenderer(style: Style.named(styleID), stage: stage)
        for t in [0.0, 2.5, 5.0, 7.5] {
            var p = pose(stage)
            p.t += t
            p.breathPhase = t
            r.draw(in: ctx, pose: p, feet: CGPoint(x: fx, y: fy), scale: 1)
        }
        let px = data.assumingMemoryBound(to: UInt8.self)
        var minX = w, maxX = -1, minRow = h, maxRow = -1
        for row in 0..<h {
            for x in 0..<w where px[row * w * 4 + x * 4 + 3] > 50 {
                minX = min(minX, x); maxX = max(maxX, x)
                minRow = min(minRow, row); maxRow = max(maxRow, row)
            }
        }
        guard maxX >= 0 else { return fallback }
        // Row 0 of the bitmap is the top of the picture.
        let box = CGRect(x: Double(minX) - fx, y: Double(h - 1 - maxRow) - fy,
                         width: Double(maxX - minX + 1), height: Double(maxRow - minRow + 1))
        boxes[key] = box
        return box
    }

    /// Scale and feet position that fit `box` (at scale 1, relative to the feet) inside `size` with `pad` around it.
    static func fit(_ box: CGRect, in size: CGSize, pad: CGFloat) -> (scale: CGFloat, feet: CGPoint) {
        let k = min((size.width - 2 * pad) / box.width, (size.height - 2 * pad) / box.height)
        return (k, CGPoint(x: size.width / 2 - box.midX * k, y: size.height / 2 - box.midY * k))
    }

    /// A still of one form. `frameWith` lists the forms whose combined outline sets the scale, so forms
    /// shown side by side keep their sizes relative to each other.
    static func image(_ styleID: String, _ stage: Int, size: CGSize, frameWith: [(String, Int)]? = nil, pad: CGFloat = 8) -> NSImage {
        let group = frameWith ?? [(styleID, stage)]
        let key = "\(styleID)-\(stage)-\(Int(size.width))x\(Int(size.height))-" + group.map { "\($0.0)\($0.1)" }.joined()
        if let i = cache[key] { return i }
        let union = group.map { inkBox($0.0, $0.1) }.reduce(CGRect.null) { $0.union($1) }
        let own = inkBox(styleID, stage)
        // Fit the group's size, but centre this form's own outline horizontally and keep the feet on a shared line.
        let (k, groupFeet) = fit(union, in: size, pad: pad)
        let feet = CGPoint(x: size.width / 2 - own.midX * k, y: groupFeet.y)
        let px = 2.0
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * px), pixelsHigh: Int(size.height * px),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let g = NSGraphicsContext(bitmapImageRep: rep) else { return NSImage(size: size) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = g
        let ctx = g.cgContext
        ctx.scaleBy(x: px, y: px)
        let r = VoidRenderer(style: Style.named(styleID), stage: stage)
        r.draw(in: ctx, pose: pose(stage), feet: feet, scale: k)
        g.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        rep.size = size
        let img = NSImage(size: size)
        img.addRepresentation(rep)
        cache[key] = img
        return img
    }
}

/// Small previews of files, made off the main thread.
@MainActor
enum FileThumbs {
    private static var cache: [URL: NSImage] = [:]

    static func cached(_ url: URL) -> NSImage? { cache[url] }

    static func load(_ url: URL) async -> NSImage {
        if let i = cache[url] { return i }
        let cg: CGImage? = await Task.detached(priority: .utility) { () -> CGImage? in
            guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
                  let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 192,
                kCGImageSourceCreateThumbnailWithTransform: true,
            ] as CFDictionary)
        }.value
        let img: NSImage
        if let cg {
            img = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
        } else {
            img = NSWorkspace.shared.icon(forFile: url.path)
        }
        if cache.count > 400 { cache.removeAll() }
        cache[url] = img
        return img
    }
}

/// Live Void for the dashboard: breathes, turns its hood toward your cursor, and flinches when poked.
/// Draws only while its window is on screen.
final class VoidPreviewNSView: NSView {
    private var renderer: VoidRenderer?
    private var key = ""
    private var box = CGRect(x: -80, y: -10, width: 160, height: 200)
    var sleeping = false
    private var timer: Timer?
    private let t0 = CACurrentMediaTime()
    private var lookX = 0.0, lookY = 0.0, crouch = 0.0
    private var pokeAt = -10.0
    private var occlusion: NSObjectProtocol?

    override var isOpaque: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func set(styleID: String, stage: Int) {
        let k = "\(styleID)-\(stage)"
        guard k != key else { return }
        key = k
        renderer = VoidRenderer(style: Style.named(styleID), stage: stage)
        box = VoidThumbs.inkBox(styleID, stage)
        needsDisplay = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let o = occlusion { NotificationCenter.default.removeObserver(o); occlusion = nil }
        if let w = window {
            occlusion = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                               object: w, queue: .main) { [weak self] _ in self?.retime() }
        }
        retime()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { timer?.invalidate(); timer = nil }
        super.viewWillMove(toWindow: newWindow)
    }

    deinit {
        timer?.invalidate()
        if let o = occlusion { NotificationCenter.default.removeObserver(o) }
    }

    private func retime() {
        let visible = window.map { $0.isVisible && $0.occlusionState.contains(.visible) && !$0.isMiniaturized } ?? false
        if visible, timer == nil {
            let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !visible {
            timer?.invalidate()
            timer = nil
        }
    }

    var animating: Bool { timer != nil }
    private var ticks = 0

    /// 15 frames a second while it just breathes; 30 while its hood follows the cursor or it was just poked.
    private func tick() {
        ticks += 1
        let lively = CACurrentMediaTime() - t0 - pokeAt < 0.8 || abs(lookTarget().x - lookX) > 0.03 || abs(lookTarget().y - lookY) > 0.03
        if lively || ticks % 2 == 0 { needsDisplay = true }
    }

    private func lookTarget() -> (x: Double, y: Double) {
        guard !sleeping, let w = window else { return (0, 0) }
        let m = convert(w.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        return (max(-1, min(1, Double(m.x - bounds.midX) / 260)), max(-1, min(1, Double(m.y - bounds.midY - 30) / 260)))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let r = renderer, let ctx = NSGraphicsContext.current?.cgContext else { return }
        let t = CACurrentMediaTime() - t0
        let (tx, ty) = lookTarget()
        lookX += (tx - lookX) * 0.18
        lookY += (ty - lookY) * 0.18
        crouch += ((sleeping ? 1 : 0) - crouch) * 0.06
        var p = Pose()
        p.t = t
        p.breathPhase = t * (sleeping ? 0.9 : 1.6)
        p.lookX = lookX
        p.lookY = lookY * 0.6
        p.crouch = crouch
        let since = t - pokeAt
        if since < 0.7 {
            let k = since / 0.7
            p.squash = sin(k * .pi) * 0.3 * (1 - k)
            p.glow = (1 - k) * 0.8
        }
        let (s, feet) = VoidThumbs.fit(box, in: bounds.size, pad: 16)
        r.draw(in: ctx, pose: p, feet: feet, scale: s)
    }

    override func mouseDown(with event: NSEvent) { pokeAt = CACurrentMediaTime() - t0 }
}

struct VoidPreview: NSViewRepresentable {
    let styleID: String
    let stage: Int
    var sleeping = false
    func makeNSView(context: Context) -> VoidPreviewNSView { VoidPreviewNSView() }
    func updateNSView(_ v: VoidPreviewNSView, context: Context) {
        v.set(styleID: styleID, stage: stage)
        v.sleeping = sleeping
    }
}

struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .followsWindowActiveState
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// A few fixed stars behind Void.
struct Stars: View {
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 7
            func rnd() -> Double {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                return Double(seed >> 33) / Double(1 << 31)
            }
            for _ in 0..<70 {
                let x = rnd() * size.width, y = rnd() * size.height * 0.8
                let r = 0.4 + rnd() * 1.1
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(0.15 + rnd() * 0.5)))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Building blocks

struct Card<Content: View>: View {
    var title: String?
    var subtitle: String?
    /// A symbol in the skin's colour beside the title.
    var icon: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 7) {
                        if let icon {
                            Image(systemName: icon).font(.subheadline.weight(.semibold)).foregroundStyle(Color.accentColor)
                        }
                        Text(L(title)).font(.headline)
                    }
                    if let subtitle { Text(L(subtitle)).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

struct SettingRow: View {
    let title: String
    let detail: String
    @Binding var on: Bool
    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L(title))
                Text(L(detail)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: $on).toggleStyle(.switch).labelsHidden()
        }
    }
}

struct PageHeader: View {
    let section: DashSection
    let subtitle: String
    init(_ section: DashSection, _ subtitle: String) {
        self.section = section
        self.subtitle = subtitle
    }
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: section.icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 2) {
                Text(L(section.rawValue)).font(.system(size: 24, weight: .bold))
                Text(L(subtitle)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.bottom, 2)
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 20, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

struct ActionTile: View {
    let icon: String
    let title: String
    var disabled = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 20, weight: .medium)).frame(height: 24)
                Text(L(title)).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hover && !disabled ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .onHover { hover = $0 }
    }
}

struct Chip: View {
    let icon: String
    let text: String
    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(.white.opacity(0.12)))
            .foregroundStyle(.white.opacity(0.9))
    }
}

struct XPBar: View {
    let s: DashState
    var light = false
    var body: some View {
        let frac = s.levelCost > 0 ? Double(s.levelInto) / Double(s.levelCost) : 1
        let next = Rewards.at(s.level + 1).map { $0.name(skin: s.styleID) }.joined(separator: " + ")
        let dim = light ? Color.white.opacity(0.7) : Color.secondary
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Level \(s.level)").font(.headline).foregroundStyle(light ? Color.white : Color.primary)
                if !s.title.isEmpty { Text(s.title).font(.subheadline).foregroundStyle(dim).lineLimit(1) }
                Spacer(minLength: 8)
                Text(s.levelCost > 0 ? "\(s.levelInto) / \(s.levelCost) XP" : "\(s.xp) XP")
                    .font(.caption.monospacedDigit()).foregroundStyle(dim)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill((light ? Color.white : Color.primary).opacity(0.14))
                    Capsule().fill(light ? Theme.accentBright(s.styleID) : Color.accentColor)
                        .frame(width: max(6, geo.size.width * min(1, max(0, frac))))
                }
            }
            .frame(height: 8)
            Text(s.levelCost > 0 ? "Level \(s.level + 1): \(next)" : "Top level · \(s.xp) XP")
                .font(.caption)
                .foregroundStyle(dim)
                .lineLimit(1)
        }
    }
}

// MARK: - Root

struct DashboardRoot: View {
    @ObservedObject var m: DashboardModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 0) {
            Sidebar(m: m)
                .frame(width: 210)
                .background(VisualEffect(material: .sidebar).ignoresSafeArea())
            Divider().ignoresSafeArea()
            ScrollView {
                page
                    .padding(.horizontal, 28)
                    .padding(.top, 30)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 900, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .id(m.section)
            .transition(.opacity)
            .background(Color(nsColor: .windowBackgroundColor))
            .overlay(alignment: .bottom) { toast }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: m.section)
        .overlay { if m.paletteOpen { CommandPalette(m: m) } }
        .ignoresSafeArea()
        .tint(m.accent)
        .accentColor(m.accent)
        .frame(minWidth: 800, minHeight: 560)
    }

    @ViewBuilder private var page: some View {
        switch m.section {
        case .home: HomePage(m: m)
        case .look: LookPage(m: m)
        case .behaviour: BehaviourPage(m: m)
        case .peek: PeekPage(m: m)
        case .focus: FocusPage(m: m)
        case .notes: NotesPage(m: m)
        case .pocket: PocketPage(m: m)
        case .clipboard: ClipboardPage(m: m)
        case .settings: SettingsPage(m: m)
        case .guide: GuidePage(m: m)
        }
    }

    @ViewBuilder private var toast: some View {
        if let text = m.toast {
            HStack(spacing: 8) {
                Image(nsImage: VoidThumbs.image(m.s.styleID, m.s.currentStage, size: CGSize(width: 22, height: 24), pad: 2))
                    .frame(width: 22, height: 24)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.sky(m.s.styleID)))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                Text(text).font(.callout.weight(.medium)).lineLimit(2)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .padding(.bottom, 18)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .allowsHitTesting(false)
        }
    }
}

struct Sidebar: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 10) {
                Image(nsImage: VoidThumbs.image(m.s.styleID, m.s.currentStage, size: CGSize(width: 40, height: 46)))
                    .frame(width: 40, height: 46)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.sky(m.s.styleID)))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(m.s.shareName).font(.headline).lineLimit(1).truncationMode(.tail)
                    Text("\(m.s.formName) · level \(m.s.level)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)

            search.padding(.bottom, 10)
            row(.home)
            group("Void")
            row(.look); row(.behaviour); row(.peek)
            group("Helpers")
            row(.focus); row(.notes); row(.pocket); row(.clipboard)
            Spacer()
            row(.guide)
            row(.settings).padding(.bottom, 10)
            status
        }
        .padding(.top, 46)
        .padding(.horizontal, 10)
        .padding(.bottom, 14)
    }

    private func row(_ sec: DashSection) -> some View {
        SidebarRow(section: sec, selected: m.section == sec, badge: badge(sec)) { m.section = sec }
    }

    private func group(_ title: String) -> some View {
        Text(L(title))
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.top, 14)
            .padding(.bottom, 3)
    }

    private var search: some View {
        Button { m.paletteOpen.toggle() } label: {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                Text("Search or do…").foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text("⌘K").font(.caption.monospaced()).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut("k", modifiers: .command)
        .help("Find a page or setting, or do something: ⌘K")
    }

    private func badge(_ sec: DashSection) -> String? {
        switch sec {
        case .focus: return m.s.focusRemaining.map { "\(Int(ceil($0 / 60)))m" }
        case .notes: return m.s.notes.isEmpty ? nil : "\(m.s.notes.count)"
        case .peek: return m.s.perchApps.isEmpty ? nil : "\(m.s.perchApps.count)"
        case .settings: return m.s.updateAvailable == nil ? nil : "new"
        default: return nil
        }
    }

    @ViewBuilder private var status: some View {
        VStack(alignment: .leading, spacing: 8) {
            if m.s.hidden {
                Label("Void is \(m.s.hiddenText)", systemImage: "eye.slash").font(.caption).foregroundStyle(.secondary)
            } else if m.s.shy {
                Label(m.s.shyText.prefix(1).uppercased() + m.s.shyText.dropFirst(), systemImage: m.s.shyIcon)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
            } else if m.s.sleeping {
                Label("Void is asleep", systemImage: "moon.zzz").font(.caption).foregroundStyle(.secondary)
            } else if let app = m.s.peekingAt {
                Label("Peeking over \(app)", systemImage: "eye").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(spacing: 8) {
                if m.s.hidden {
                    Button("Show Void") { m.act { $0.dashToggleHidden() } }
                        .buttonStyle(.bordered)
                        .tint(.gray)
                } else {
                    // Click hides; the arrow offers an hour.
                    Menu("Hide Void") {
                        Button("Hide for an Hour") { m.act { $0.dashHideForAnHour() } }
                    } primaryAction: { m.act { $0.dashToggleHidden() } }
                    .menuStyle(.borderedButton)
                    .fixedSize()
                }
                Spacer(minLength: 0)
                AppearanceToggle(m: m)
            }
        }
        .padding(.horizontal, 8)
    }
}

struct SidebarRow: View {
    let section: DashSection
    let selected: Bool
    let badge: String?
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: section.icon)
                    .frame(width: 20)
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                Text(L(section.rawValue))
                Spacer()
                if let badge {
                    Text(badge).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                } else if hover, let n = section.number {
                    Text("⌘\(n)").font(.caption.monospaced()).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.2) : (hover ? Color.primary.opacity(0.06) : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(PageKey(key: section.key))
        .onHover { hover = $0 }
    }
}

// MARK: - Pages

struct HomePage: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 14) {
            hero(s)
            TodayStrip(s: s)
            WishesCard(m: m)
            Card(title: "Quick actions", icon: "bolt") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    ActionTile(icon: "wand.and.rays", title: "Summon") { m.act { $0.dashSummon() } }
                    ActionTile(icon: s.sleeping ? "sun.max" : "moon.zzz", title: s.sleeping ? "Wake" : "Sleep",
                               disabled: s.hidden) { m.act { $0.dashToggleSleep() } }
                    ActionTile(icon: s.hidden ? "eye" : "eye.slash", title: s.hidden ? "Show" : "Hide") { m.act { $0.dashToggleHidden() } }
                        .contextMenu { if !s.hidden { Button("Hide for an Hour") { m.act { $0.dashHideForAnHour() } } } }
                        .help(s.hidden ? "" : "Right-click to hide for an hour")
                    ActionTile(icon: "square.and.pencil", title: "New note") { m.section = .notes }
                    if s.focusRemaining != nil {
                        ActionTile(icon: "stop.circle", title: "Stop focus") { m.act { $0.dashStopFocus() } }
                    } else {
                        ActionTile(icon: "timer", title: "Focus 25") { m.act { $0.dashFocus(minutes: 25) } }
                    }
                    if s.weather != nil {
                        ActionTile(icon: "cloud.sun", title: "Stop weather") { m.act { $0.dashWeather(nil) } }
                    } else {
                        let k = WeatherKind.forSkin(s.styleID)
                        ActionTile(icon: WeatherIcons.icon(k), title: k.title, disabled: s.hidden || s.shy) { m.act { $0.dashWeather(k) } }
                    }
                }
            }
            AllTimeCard(s: s)
        }
    }

    private func hero(_ s: DashState) -> some View {
        HStack(spacing: 22) {
            VoidPreview(styleID: s.styleID, stage: s.currentStage, sleeping: s.sleeping)
                .frame(width: 168, height: 188)
                .help("Poke me")
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(s.shareName).font(.system(size: 30, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    RenameButton(name: s.shareName, m: m)
                }
                Text(([s.formName == s.skinName ? nil : s.formName, Evolution.titles[s.currentStage - 1], s.skinName].compactMap { $0 }
                      + (s.stageMode == 0 ? [] : ["stage picked by you"])).joined(separator: " · "))
                    .foregroundStyle(.white.opacity(0.7))
                XPBar(s: s, light: true).frame(maxWidth: 360)
                chips(s)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(ZStack { Theme.sky(s.styleID); Stars() })
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    private func chips(_ s: DashState) -> some View {
        HStack(spacing: 6) {
            if s.hidden { Chip(icon: "eye.slash", text: s.hiddenText.prefix(1).uppercased() + s.hiddenText.dropFirst()) }
            else if s.shy { Chip(icon: s.shyIcon, text: s.shyText.prefix(1).uppercased() + s.shyText.dropFirst()) }
            else if s.sleeping { Chip(icon: "moon.zzz", text: "Asleep") }
            else { Chip(icon: "sparkles", text: "Awake") }
            if let r = s.focusRemaining { Chip(icon: "timer", text: "Focus · \(Int(ceil(r / 60))) min left") }
            if let app = s.peekingAt { Chip(icon: "eye", text: "Peeking over \(app)") }
            if let w = s.weather { Chip(icon: WeatherIcons.icon(w), text: w.title) }
            if s.trueForm { Chip(icon: "sparkles", text: "True form") }
        }
        .padding(.top, 2)
    }
}

/// Four numbers about today, with XP's last seven days once there are a few to show.
struct TodayStrip: View {
    let s: DashState
    var body: some View {
        let done = s.wishes.filter(\.done).count
        HStack(spacing: 10) {
            TodayTile(icon: "sparkles", label: "XP today", value: "+\(s.xpToday)", week: s.trackedDays >= 3 ? s.week : nil)
            TodayTile(icon: "star", label: "Wishes granted", value: "\(done) of \(s.wishes.count)")
            TodayTile(icon: "timer", label: "Focus today", value: "\(s.focusTodayMinutes) min")
            TodayTile(icon: "flame", label: "Days in a row", value: "\(max(1, s.dayStreak))")
        }
    }
}

struct TodayTile: View {
    let icon: String
    let label: String
    let value: String
    var week: [DashState.DayXP]? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption.weight(.semibold)).foregroundStyle(Color.accentColor)
                Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            HStack(alignment: .bottom, spacing: 8) {
                Text(value).font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1)
                Spacer(minLength: 0)
                if let week { WeekBars(days: week) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .accessibilityElement(children: .combine)
    }
}

/// XP per day for the last week: earlier days in grey, today in the skin's colour. Hover a bar for its number.
struct WeekBars: View {
    let days: [DashState.DayXP]
    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return f
    }()
    var body: some View {
        let top = max(1, days.compactMap(\.xp).max() ?? 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                TopRoundedBar(radius: 2)
                    .fill(i == days.count - 1 ? Color.accentColor : Color.secondary.opacity(d.xp == nil ? 0.18 : 0.5))
                    .frame(width: 6, height: d.xp.map { max(3, 28 * CGFloat($0) / CGFloat(top)) } ?? 2)
                    .help("\(Self.day.string(from: d.date)): \(d.xp.map { "\($0) XP" } ?? "not counted")")
            }
        }
        .frame(height: 28, alignment: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("XP each day this week: " + days.map { d in d.xp.map(String.init) ?? "none" }.joined(separator: ", "))
    }
}

/// The journal, without the zeros.
struct AllTimeCard: View {
    let s: DashState
    var body: some View {
        let items: [(Int, String)] = [
            (s.count(.day), "days together"), (s.xp, "XP in all"), (s.count(.wish), "wishes granted"),
            (s.count(.focusMinute), "focus minutes"), (s.count(.focusDone), "focus sessions"),
            (s.count(.kept), "files kept"), (s.count(.devoured), "files devoured"), (s.count(.digested), "files digested"),
            (s.count(.gathered), "Copy Alls"), (s.count(.note), "notes"), (s.count(.reminder), "reminders"),
            (s.count(.screenshot), "screenshots caught"), (s.count(.weather), "weathers asked for"), (s.count(.poke), "pokes"),
        ].filter { $0.0 > 0 }
        Card(title: "All time", icon: "book.closed") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 10) {
                ForEach(items, id: \.1) { value, label in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(value.formatted()).font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                        Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

enum WeatherIcons {
    static func icon(_ k: WeatherKind) -> String {
        switch k {
        case .snow: return "snowflake"
        case .rain: return "cloud.rain"
        case .embers: return "flame"
        case .petals: return "leaf"
        case .starfall: return "sparkles"
        case .fireflies: return "lightbulb.min"
        }
    }
}

struct LookPage: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(.look, "Six skins, four stages each. Click any of the 24 forms to wear it.")
            current(s)
            FormGrid(m: m)
            RewardsCard(m: m)
            LevelRoad(s: s)
            Card(title: "Size", icon: "arrow.up.left.and.arrow.down.right") {
                Picker("Size", selection: Binding(get: { s.sizeIndex }, set: { i in m.act { $0.dashSetSize(i) } })) {
                    ForEach(Array((m.app?.dashSizeNames ?? ["Small", "Medium", "Large"]).enumerated()), id: \.offset) { i, n in
                        Text(n).tag(i)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
    }

    private func current(_ s: DashState) -> some View {
        HStack(spacing: 18) {
            VoidPreview(styleID: s.styleID, stage: s.currentStage, sleeping: s.sleeping)
                .frame(width: 118, height: 132)
                .background(ZStack { Theme.sky(s.styleID); Stars() })
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(s.formName).font(.title2.weight(.bold))
                Text("\(s.skinName) · \(Evolution.titles[s.currentStage - 1])\(s.trueForm ? " · true form" : "")")
                    .foregroundStyle(.secondary)
                Toggle("Grow with Void", isOn: Binding(get: { s.stageMode == 0 },
                                                       set: { on in m.act { $0.dashSetStage(on ? 0 : s.currentStage) } }))
                    .toggleStyle(.switch)
                    .padding(.top, 4)
                Text(s.stageMode == 0 ? "Shows the highest stage Void has earned, and evolves on its own."
                                      : "Showing a stage you picked. Turn this on to let Void grow again.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// Every skin at every stage. Picking the form Auto would show keeps Auto on; any other pins that stage.
struct FormGrid: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        Card(title: "All 24 forms", subtitle: "Elder comes at level 10 and Ascended at level 20. You can wear a locked one anyway; it shows in its true form once earned.",
             icon: "square.grid.3x3") {
            if #available(macOS 13.0, *) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Color.clear.frame(width: 1, height: 1)
                        ForEach(Style.all, id: \.id) { st in skinName(st, s) }
                    }
                    ForEach(1...Evolution.count, id: \.self) { stage in
                        GridRow {
                            stageLabel(stage)
                            ForEach(Style.all, id: \.id) { st in cell(st, stage, s) }
                        }
                    }
                }
            } else {
                // macOS 12: the same table, as rows of equal columns.
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        Color.clear.frame(width: 80, height: 1)
                        ForEach(Style.all, id: \.id) { st in skinName(st, s) }
                    }
                    ForEach(1...Evolution.count, id: \.self) { stage in
                        HStack(spacing: 6) {
                            stageLabel(stage)
                            ForEach(Style.all, id: \.id) { st in cell(st, stage, s).frame(maxWidth: .infinity) }
                        }
                    }
                }
            }
        }
    }

    private func skinName(_ st: Style, _ s: DashState) -> some View {
        Text(st.name)
            .font(.caption.weight(st.id == s.styleID ? .semibold : .regular))
            .foregroundStyle(st.id == s.styleID ? Color.primary : Color.secondary)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .frame(maxWidth: .infinity)
            .help(st.blurb)
    }

    private func stageLabel(_ stage: Int) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(Evolution.titles[stage - 1]).font(.caption.weight(.semibold))
            Text(stage <= 2 ? "from the start" : "level \(Levels.stageLevels[stage - 1])")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(width: 80, alignment: .leading)
    }

    private func cell(_ st: Style, _ stage: Int, _ s: DashState) -> some View {
        FormCell(styleID: st.id, stage: stage, name: Evolution.names(st.id)[stage - 1],
                 selected: st.id == s.styleID && stage == s.currentStage,
                 locked: stage > s.earnedStage, ring: Theme.accentBright(s.styleID)) {
            m.act { $0.dashPickForm(st.id, stage) }
        }
    }
}

struct FormCell: View {
    let styleID: String
    let stage: Int
    let name: String
    let selected: Bool
    let locked: Bool
    /// The selection ring: the bright skin colour, since the tiles stay dark in light mode.
    let ring: Color
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: VoidThumbs.image(styleID, stage, size: CGSize(width: 96, height: 104),
                                                frameWith: (1...Evolution.count).map { (styleID, $0) }))
                    .resizable()
                    .aspectRatio(96.0 / 104.0, contentMode: .fit)
                    .opacity(locked ? 0.55 : 1)
                if locked {
                    Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.75)).padding(6)
                }
            }
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.tile))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(selected ? ring : Color.white.opacity(hover ? 0.3 : 0), lineWidth: selected ? 2.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(locked ? "\(name): earned at level \(Levels.stageLevels[stage - 1]). You can wear it now anyway." : name)
        .accessibilityLabel(name)
    }
}

// MARK: - Levels, rewards and wishes

struct WishesCard: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        Card(title: "Today's wishes · \(s.wishes.filter(\.done).count) of \(s.wishes.count)",
             subtitle: "Three small things Void wants today. +10 XP each, and +15 more for all three.", icon: "star") {
            VStack(spacing: 2) {
                ForEach(s.wishes, id: \.id) { w in
                    HStack(spacing: 10) {
                        Image(systemName: w.done ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(w.done ? Color.accentColor : Color.secondary)
                        Text(w.text).foregroundStyle(w.done ? .secondary : .primary)
                        Spacer(minLength: 8)
                        if !w.done && w.target > 1 {
                            Text("\(w.progress) of \(w.target)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if !w.done && w.canHelp {
                            Button("Do It") { m.act { $0.dashDoWish(w.id) } }.controlSize(.small)
                        }
                    }
                    .padding(.vertical, 5)
                }
            }
            if s.wishStreak > 0 {
                Label("All three wishes \(s.wishStreak) day\(s.wishStreak == 1 ? "" : "s") running", systemImage: "star")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct RewardChip<Swatch: View>: View {
    let name: String
    let level: Int
    let open: Bool
    let selected: Bool
    @ViewBuilder var swatch: Swatch
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                swatch.frame(width: 26, height: 20)
                Text(name).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
                if !open {
                    Text("Lv \(level)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.18) : Color.primary.opacity(hover && open ? 0.08 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 1.5))
            .opacity(open ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!open)
        .onHover { hover = $0 }
        .help(open ? name : "Unlocks at level \(level)")
    }
}

struct RewardsCard: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        Card(title: "Rewards", subtitle: "Every level unlocks something. Void wears each new one until you pick your own.", icon: "gift") {
            section("Trail", width: 158) {
                ForEach([Trail.skin.id] + Rewards.of(.trail).map(\.id), id: \.self) { id in
                    let t = Trail.named(id)
                    let lv = Rewards.level(.trail, id)
                    RewardChip(name: t.name, level: lv, open: lv <= s.level, selected: s.trail == id) {
                        TrailSwatch(trail: t)
                    } action: { m.act { $0.dashEquip(.trail, id) } }
                }
            }
            Divider()
            section("Bubble", width: 140) {
                ForEach([BubbleTint.paper.id] + Rewards.of(.bubble).map(\.id), id: \.self) { id in
                    let b = BubbleTint.named(id)
                    let lv = Rewards.level(.bubble, id)
                    RewardChip(name: b.name, level: lv, open: lv <= s.level, selected: s.bubble == id) {
                        Text("Aa")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(nsColor: b.text))
                            .frame(width: 26, height: 18)
                            .background(Capsule().fill(Color(cgColor: b.fill)))
                            .overlay(Capsule().strokeBorder(Color(cgColor: b.stroke), lineWidth: 1.2))
                    } action: { m.act { $0.dashEquip(.bubble, id) } }
                }
            }
            Divider()
            section("Title", width: 196) {
                ForEach([""] + Rewards.of(.title).map(\.id), id: \.self) { id in
                    let lv = Rewards.level(.title, id)
                    RewardChip(name: id.isEmpty ? "None" : id, level: lv, open: lv <= s.level, selected: s.title == id) {
                        Image(systemName: id.isEmpty ? "minus" : "rosette").foregroundStyle(.secondary)
                    } action: { m.act { $0.dashEquip(.title, id) } }
                }
            }
        }
    }

    private func section<C: View>(_ title: String, width: CGFloat, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(title)).font(.subheadline.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 8)], alignment: .leading, spacing: 8) { content() }
        }
    }
}

struct TrailSwatch: View {
    let trail: Trail
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black.opacity(0.78))
            if let g = trail.glyph {
                HStack(spacing: 0) {
                    ForEach(Array(trail.colors.prefix(2).enumerated()), id: \.offset) { i, c in
                        Text(g).font(.system(size: i == 0 ? 11 : 8, weight: .bold)).foregroundStyle(Color(cgColor: c))
                            .offset(y: i == 0 ? 2 : -3)
                    }
                }
            } else {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
            }
        }
    }
    private var symbol: String {
        switch trail.motes {
        case .flakes?: return "snowflake"
        case .fireflies?: return "sparkle"
        case .sparks?: return "flame.fill"
        case .pixels?: return "square.grid.3x3.fill"
        default: return "wind"
        }
    }
    private var tint: Color {
        switch trail.motes {
        case .flakes?: return Color(white: 0.95)
        case .fireflies?: return Color(red: 0.8, green: 1, blue: 0.4)
        case .sparks?: return Color(red: 1, green: 0.62, blue: 0.2)
        case .pixels?: return Color(red: 0.3, green: 1, blue: 0.95)
        default: return Color(white: 0.7)
        }
    }
}

struct LevelRoad: View {
    let s: DashState
    var body: some View {
        Card(title: "Level road", subtitle: "Level \(s.level) of \(Levels.max). What each level brings.", icon: "flag") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 128), spacing: 8)], spacing: 8) {
                ForEach(2...Levels.max, id: \.self) { lv in
                    let got = lv <= s.level
                    let next = lv == s.level + 1
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 4) {
                            Text("Level \(lv)").font(.caption.weight(.semibold))
                            Spacer(minLength: 0)
                            Image(systemName: got ? "checkmark.circle.fill" : next ? "arrow.right.circle" : "lock")
                                .font(.caption2)
                                .foregroundStyle(got || next ? Color.accentColor : Color.secondary)
                        }
                        Text(Rewards.at(lv).map { $0.name(skin: s.styleID) }.joined(separator: " + "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(got ? Color.accentColor.opacity(0.13) : Color.primary.opacity(0.035)))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(next ? Color.accentColor : Color.clear, lineWidth: 1.5))
                }
            }
            Text("XP: 25 a day (+5 for each day in a row, up to +25 more) · 10 per wish, +15 for all three · 1 per focus minute, +10 per finished session · 3 per kept or devoured file (up to 5 a drop) · 5 per digest or Copy All · 3 per note or reminder · 2 for weather you ask for · 1 per screenshot · 1 per poke (10 a day).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct BehaviourPage: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(.behaviour, "How Void gets around and how it reacts to you and your Mac.")
            Card(title: "Getting around", icon: "figure.walk") {
                SettingRow(title: "Follow Cursor", detail: "Void trails after your pointer.", on: m.binding(.followCursor))
                Divider()
                SettingRow(title: "Climb Windows", detail: "Jumps onto windows, climbs their sides and hangs from their tops.", on: m.binding(.climb))
            }
            Card(title: "Talking", subtitle: "Right-click Void → Talk…, type, and press Return.", icon: "bubble.left.and.text.bubble.right") {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Brain")
                        Text(talkBrainDetail(s)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Picker("Brain", selection: Binding(get: { s.talkBrain }, set: { v in m.act { $0.dashSetTalkBrain(v) } })) {
                        ForEach(TalkBrain.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
                    }
                    .labelsHidden().fixedSize()
                }
                Divider()
                ClaudeKeyRow(hasKey: s.talkHasKey, m: m)
                Divider()
                SettingRow(title: "Share Time & Activity",
                           detail: "Sends the time, the kind of app you're in (coding, a video…) and the battery along with what you type. Never app names, windows or files.",
                           on: Binding(get: { s.talkShareContext }, set: { v in m.act { $0.dashSetTalkContext(v) } }))
                Divider()
                HStack {
                    Text(s.hidden || s.shy ? "Show Void to talk to it." : "Nothing you type is kept.").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Button("Talk to Void") { m.act { $0.dashTalk() } }.disabled(s.hidden || s.shy)
                }
            }
            Card(title: "Wi-Fi Sharing", subtitle: "Hold ⌃ while dropping files on Void, or Send Files… in its menu.", icon: "wifi") {
                SettingRow(title: "Share Over Wi-Fi",
                           detail: "Void carries files to another computer running Void on the same Wi-Fi, encrypted and never over the internet. Nothing arrives here unless you accept; it lands in Void's Pocket.",
                           on: m.binding(.share))
                if s.on(.share) {
                    Divider()
                    ShareNameRow(name: s.shareName, m: m)
                    Divider()
                    HStack {
                        Text(s.shareDenied ? "macOS isn't letting Void use the local network: System Settings → Privacy & Security → Local Network."
                             : s.shareBusyWith ?? (s.sharePeers.isEmpty ? "No other Void nearby right now." : "Nearby: " + s.sharePeers.joined(separator: ", ")))
                            .font(.caption).foregroundStyle(s.shareDenied ? Color.red : Color.secondary).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Button("Send Files…") { m.act { $0.dashSendFiles() } }.disabled(s.shareBusyWith != nil)
                    }
                    Divider()
                    KnownVoidsRow(s: s, m: m)
                    Divider()
                    SettingRow(title: "Waves and Notes",
                               detail: "Voids you know can wave or leave you a one-line note: their Void pops out and says it, and notes stay on your Notes page. Others are turned away.",
                               on: m.binding(.visits))
                    if !s.sharePeers.isEmpty {
                        HStack(spacing: 8) {
                            Menu("Wave at") { ForEach(s.sharePeers, id: \.self) { n in Button(n) { m.act { $0.dashVisit(.wave, to: n) } } } }
                                .fixedSize()
                            Menu("Send a Note to") { ForEach(s.sharePeers, id: \.self) { n in Button(n) { m.act { $0.dashVisit(.note, to: n) } } } }
                                .fixedSize()
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            Card(title: "Staying out of your way", icon: "hand.raised") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 16) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Chattiness")
                            Text(chattinessDetail(s.chattiness)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Picker("Chattiness", selection: Binding(get: { s.chattiness }, set: { v in m.act { $0.dashSetChattiness(v) } })) {
                            ForEach(Pet.Chattiness.allCases, id: \.rawValue) { Text($0.name).tag($0.rawValue) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    Text("Void never talks over your typing: what it wants to say waits until you pause. Replies to you, reminders, meetings and focus aren't affected.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Divider()
                SettingRow(title: "Stay Out of Full Screen", detail: "Hides while a video or game fills the screen, and comes back when you leave it. Other full-screen apps still get a peek.", on: m.binding(.fullScreen))
                Divider()
                ShortcutRow(m: m, action: .hide, title: "Hide Shortcut",
                            detail: "Hides or shows Void at once, from any app. Press it before you share your screen. Click to change the keys; the other shortcuts are in Settings.")
                Divider()
                SettingRow(title: "Shy Mode", detail: "Fades out during calls, while a camera is on, and during Keynote or PowerPoint slideshows.", on: m.binding(.shy))
            }
            Card(title: "Reacting to your Mac", icon: "waveform.path.ecg") {
                SettingRow(title: "Mac Health Moods", detail: "Steams when the CPU runs hot, glitches when you're offline, says “full…” when the disk is nearly full.", on: m.binding(.health))
                Divider()
                SettingRow(title: "Meeting Heads-up", detail: "A bubble five minutes before calendar events. Asks for Calendar access the first time.",
                           on: m.binding(.meetings))
            }
            Card(title: "Weather", subtitle: s.hidden || s.shy ? "Show Void to call the weather." : "Call any weather for a minute (+2 XP, up to 3 a day).",
                 icon: "cloud.sun") {
                SettingRow(title: "Now and then", detail: "Every so often the skin's own weather drifts across your desktop.", on: m.binding(.weather))
                Divider()
                SettingRow(title: "Seasonal Touches",
                           detail: "Bats in the last week of October, snow through December, and fireworks for New Year, with a word from Void on those days. Only the date: nothing about where you are.",
                           on: m.binding(.seasonal))
                Divider()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(WeatherKind.allCases, id: \.self) { k in
                        Button { m.act { $0.dashWeather(k) } } label: {
                            Label(k.title, systemImage: WeatherIcons.icon(k)).frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .tint(s.weather == k ? Color.accentColor : nil)
                    }
                }
                .disabled(s.hidden || s.shy)
                if s.weather != nil {
                    Button("Stop the weather") { m.act { $0.dashWeather(nil) } }
                }
            }
        }
    }
}

/// A language for your English, marked when only a Claude key can do it and none is saved.
private func targetLabel(_ t: TranslateTarget, _ s: DashState) -> String {
    let onMac = (!t.inEnglishLetters && s.translateOnDevice.contains(TranslateText.name(t.code) ?? ""))
        || (t.id == "hi-Latn" && s.talkDeviceProblem == nil)
    return onMac || s.talkHasKey ? t.name : "\(t.name) (needs a Claude key)"
}

private func talkBrainDetail(_ s: DashState) -> String {
    if TalkBrain(rawValue: s.talkBrain)?.isClaude == true {
        return s.talkHasKey ? "Claude, with your API key: sharper answers. What you type goes to Anthropic, and each message is billed to your key (Haiku costs far less than Opus)."
                            : "Paste your Claude API key below to use Claude."
    }
    return s.talkDeviceProblem ?? "Apple's model, on this Mac: free, works offline, and nothing you type leaves your Mac."
}

/// The name other computers see for this Void.
struct ShareNameRow: View {
    let name: String
    @ObservedObject var m: DashboardModel
    @State private var draft = ""
    @State private var editing = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Your Void's Name")
                Text("What the dashboard calls it and what other computers see when you share. Not your name or your Mac's unless you type it.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if editing {
                TextField("Name", text: $draft).frame(width: 160).onSubmit(save)
                Button("Save", action: save)
            } else {
                Text(name).foregroundStyle(.secondary)
                Button("Rename") { draft = name; editing = true }
            }
        }
    }

    private func save() {
        m.act { $0.dashRenameForSharing(draft) }
        editing = false
    }
}

/// Where the Claude API key goes in. It's handed straight to the Keychain and the field is cleared.
struct ClaudeKeyRow: View {
    let hasKey: Bool
    @ObservedObject var m: DashboardModel
    @State private var key = ""
    @State private var failed = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Claude API Key")
                Text(hasKey ? "Saved in your Keychain. Void reads it only to talk to Claude."
                     : failed ? "Couldn't save that to the Keychain."
                     : "For the Claude brains. Create one at console.anthropic.com under API Keys; it's kept in your Keychain.")
                    .font(.caption).foregroundStyle(failed && !hasKey ? .red : .secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if hasKey {
                Button("Remove") { m.act { $0.dashRemoveClaudeKey() } }
            } else {
                SecureField("Paste key", text: $key).frame(width: 170).onSubmit(save)
                Button("Save", action: save).disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    private func save() {
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        var ok = false
        m.act { ok = $0.dashSaveClaudeKey(key) }
        key = ""
        failed = !ok
    }
}

private func chattinessDetail(_ level: Int) -> String {
    switch level {
    case 0: return "No remarks: only replies to you, news and warnings."
    case 2: return "Comments on whatever you're doing."
    default: return "A remark now and then, a few minutes apart at most."
    }
}

struct PeekPage: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(.peek, "While you use a ticked app, Void tucks itself behind its window with only its hood showing.")
            if let app = s.peekingAt {
                Label("Peeking over \(app) right now", systemImage: "eye").foregroundStyle(Color.accentColor)
            }
            Card(title: "Apps", subtitle: "Apps that are open now, plus any you've ticked.") {
                VStack(spacing: 0) {
                    ForEach(Array(m.apps.enumerated()), id: \.element.id) { i, a in
                        if i > 0 { Divider() }
                        HStack(spacing: 10) {
                            if let icon = a.icon { Image(nsImage: icon).resizable().frame(width: 20, height: 20) }
                            Text(a.name)
                            Spacer(minLength: 0)
                            Toggle(a.name, isOn: Binding(get: { s.perchApps.contains(a.id) }, set: { _ in m.act { $0.dashTogglePerch(a.id) } }))
                                .toggleStyle(.switch).labelsHidden()
                        }
                        .padding(.vertical, 5)
                    }
                    if m.apps.isEmpty { Text("No apps open").foregroundStyle(.secondary) }
                }
                if !s.perchApps.isEmpty {
                    Button("Untick All") { m.act { $0.dashClearPerch() } }.padding(.top, 4)
                }
            }
            Card(title: "Tips") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("• On a maximised window Void peeks over the menu bar; in full screen it peeks up from the bottom, except over a full-screen video or game.")
                    Text("• Click the hood to poke it, double-click to make it slip along the edge.")
                    Text("• Drag Void out or Summon it and it stays away for 90 seconds.")
                }
                .font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

struct FocusPage: View {
    @ObservedObject var m: DashboardModel
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(.focus, "Void wears a progress ring while you work, and the menu bar counts down.")
            if let remain = s.focusRemaining {
                Card {
                    HStack(spacing: 28) {
                        ZStack {
                            Circle().stroke(Color.primary.opacity(0.1), lineWidth: 12)
                            Circle().trim(from: 0, to: 1 - remain / max(1, s.focusLength))
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            VStack(spacing: 2) {
                                Text(String(format: "%d:%02d", Int(remain) / 60, Int(remain) % 60))
                                    .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                                Text("left").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 150, height: 150)
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Focusing for \(Int(s.focusLength / 60)) minutes").font(.title3.weight(.semibold))
                            Text("Stopping early still counts the minutes you did.").foregroundStyle(.secondary)
                            Button(role: .destructive) { m.act { $0.dashStopFocus() } } label: { Text("Stop Focus").padding(.horizontal, 8) }
                                .controlSize(.large)
                        }
                    }
                }
            } else {
                HStack(spacing: 12) {
                    focusButton(25, "A short sprint")
                    focusButton(50, "Deep work")
                }
            }
            Card(title: "Your focus") {
                HStack(spacing: 10) {
                    StatTile(value: "\(s.focusTodayMinutes) min", label: "today · \(s.focusTodaySessions) session\(s.focusTodaySessions == 1 ? "" : "s")")
                    StatTile(value: "\(s.focusStreak) day\(s.focusStreak == 1 ? "" : "s")", label: "streak")
                    StatTile(value: "\(s.count(.focusMinute)) min", label: "all time · \(s.count(.focusDone)) sessions")
                }
            }
        }
    }

    private func focusButton(_ minutes: Int, _ detail: String) -> some View {
        Button { m.act { $0.dashFocus(minutes: Double(minutes)) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "timer").font(.title2).foregroundStyle(Color.accentColor)
                Text("\(minutes) minutes").font(.title3.weight(.semibold))
                Text(L(detail)).font(.callout).foregroundStyle(.secondary)
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct NotesPage: View {
    @ObservedObject var m: DashboardModel
    @State private var draft = ""
    @State private var confirmClear = false
    @FocusState private var typing: Bool
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.timeStyle = .short
        f.doesRelativeDateFormatting = true
        f.dateStyle = .short
        return f
    }()

    var body: some View {
        let notes = m.s.notes
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(.notes, "Jot things down. Void pops up with a chime when a reminder is due.")
            Card {
                HStack(spacing: 8) {
                    TextField("A note, or “in 20 min: stretch”, or “at 3pm: call mom”", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .focused($typing)
                        .onSubmit(add)
                    Button("Add", action: add)
                        .controlSize(.large)
                        .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Text("You can also drop text on Void, or pick New Note… in its menu.").font(.caption).foregroundStyle(.secondary)
            }
            Card {
                SettingRow(title: "Also Add to Apple Reminders",
                           detail: "Reminders you give Void (ones with a time) also go to your Reminders list, so they reach your iPhone. Your Mac shows the Reminders alert too. Void only adds and removes its own, and never reads yours. Asks for Reminders access the first time.",
                           on: m.binding(.appleReminders))
            }
            if notes.isEmpty {
                Card(title: "No notes yet", subtitle: "Notes stay until you delete them. Start one with a time and it becomes a reminder: Void pops up with a chime when it's due.",
                     icon: "lightbulb") {
                    HStack(spacing: 8) {
                        ForEach(["in 20 min: stretch", "at 3pm: call mom", "buy oat milk"], id: \.self) { ex in
                            Button(ex) { draft = ex; typing = true }.buttonStyle(.bordered)
                        }
                    }
                }
            } else {
                Card {
                    VStack(spacing: 0) {
                        ForEach(Array(notes.enumerated()), id: \.element.id) { i, n in
                            if i > 0 { Divider() }
                            NoteRow(note: n, time: n.due.map { Self.time.string(from: $0) }, m: m)
                        }
                    }
                }
                Button("Delete All Notes…") { confirmClear = true }
                    .alert("Delete all \(notes.count) notes?", isPresented: $confirmClear) {
                        Button("Delete All", role: .destructive) { m.act { $0.dashClearNotes() } }
                        Button("Cancel", role: .cancel) {}
                    } message: { Text("Reminders in them won't go off. This can't be undone.") }
            }
        }
        .onAppear { typing = true }
        .onChangeCompat(of: m.testConfirm) { confirmClear = true }
    }

    private func add() {
        let t = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        m.act { $0.dashAddNote(t) }
        draft = ""
    }
}

struct NoteRow: View {
    let note: Note
    let time: String?
    let m: DashboardModel
    @State private var hover = false
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: note.due == nil ? "note.text" : (note.fired ? "bell.slash" : "bell"))
                .foregroundStyle(note.due != nil && !note.fired ? Color.accentColor : Color.secondary)
                .frame(width: 18)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(note.text.isEmpty ? "(reminder)" : note.text).lineLimit(4).textSelection(.enabled)
                if let time {
                    Text(note.fired ? "done · \(time)" : "reminds you \(time)").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 2) {
                iconButton("bubble.left", "Void says it") { m.act { $0.dashShowNote(note.id) } }
                iconButton("doc.on.doc", "Copy") { m.act { $0.dashCopyNote(note.id) } }
                iconButton("trash", "Delete") { m.act { $0.dashDeleteNote(note.id) } }
            }
            .opacity(hover ? 1 : 0.35)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onHover { hover = $0 }
    }

    private func iconButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 26, height: 22) }
            .buttonStyle(.borderless)
            .help(help)
    }
}

struct PocketPage: View {
    @ObservedObject var m: DashboardModel
    @State private var dropping = false
    @State private var query = ""
    @State private var kind: Pocket.Kind?
    @State private var asking: Ask?
    /// Turning on the daily tidy when it would move this many things to the Trash right away: asks first.
    @State private var turningOn: Int?
    @FocusState private var searching: Bool
    private static let shownMax = 150

    /// What a "Move to Trash…" button is about to do, waiting for a yes.
    private struct Ask: Identifiable {
        let id = UUID()
        let title: String
        let urls: [URL]
    }

    var body: some View {
        let all = m.pocket
        let s = m.s
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(.pocket, "Copies of files you've given Void. Click one to copy it, or use the arrow keys: Space previews, Return copies, ⌘⌫ moves to the Trash.")
            if all.isEmpty {
                dropZone(big: true)
                onVoid
            } else {
                let filtered = Pocket.sorted(Pocket.matching(all.filter { kind == nil || $0.kind == kind }, query), by: m.pocketSort)
                toolbar
                chips(all)
                Text(summary(filtered, all)).font(.caption).foregroundStyle(.secondary)
                if filtered.isEmpty {
                    HStack {
                        Text(query.isEmpty ? "Nothing of that kind in the Pocket." : "Nothing in the Pocket matches “\(query)”.").foregroundStyle(.secondary)
                        Button("Show All") { query = ""; kind = nil }
                    }
                } else {
                    let shown = Array(filtered.prefix(Self.shownMax))
                    ScrollViewReader { proxy in
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), spacing: 12)], spacing: 12) {
                            ForEach(shown) { f in
                                PocketTile(file: f, m: m, selected: m.pocketSelected == f.url) { asking = Ask(title: "Move “\(f.name)” to the Trash?", urls: [f.url]) }
                                    .id(f.url)
                            }
                        }
                        .background(GeometryReader { g in
                            Color.clear
                                .onAppear { m.pocketColumns = max(1, Int((g.size.width + 12) / 130)) }
                                .onChange(of: g.size.width) { m.pocketColumns = max(1, Int(($0 + 12) / 130)) }
                        })
                        .onChange(of: m.pocketSelected) { u in if let u { withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(u, anchor: nil) } } }
                    }
                    .onAppear { syncOrder(shown.map(\.url)) }
                    .onChange(of: shown.map(\.url)) { syncOrder($0) }
                    if filtered.count > Self.shownMax {
                        Text("Showing \(Self.shownMax) of \(filtered.count). Search to narrow it down.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                tidy(all, s)
                HStack(alignment: .top, spacing: 12) {
                    onVoid
                    dropZone(big: false)
                }
            }
            Card {
                SettingRow(title: "Catch Screenshots", detail: "New screenshots move into the Pocket and onto your clipboard. Asks for Desktop access.",
                           on: m.binding(.screenshots))
            }
        }
        .onAppear { PocketPreview.shared.active = true }
        .onDisappear { PocketPreview.shared.active = false; PocketPreview.shared.close(); m.pocketSelected = nil }
        .onChange(of: m.pocketTrashAsk) { u in
            guard let u else { return }
            m.pocketTrashAsk = nil
            asking = Ask(title: "Move “\(u.lastPathComponent)” to the Trash?", urls: [u])
        }
        .alert(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })) {
            Button("Move to Trash", role: .destructive) {
                if let urls = asking?.urls { m.act { $0.dashTrash(urls) } }
                asking = nil
            }
            Button("Cancel", role: .cancel) { asking = nil }
        } message: { Text("You can put them back from the Trash.") }
        .alert("Tidy up every day?", isPresented: Binding(get: { turningOn != nil }, set: { if !$0 { turningOn = nil } })) {
            Button("Turn On and Tidy Now") { m.act { $0.dashSetAutoTidy(true) }; turningOn = nil }
            Button("Cancel", role: .cancel) { turningOn = nil }
        } message: {
            Text("\(turningOn ?? 0) thing\(turningOn == 1 ? "" : "s") kept more than \(m.s.pocketTidyAge) days ago will go to the Trash now, and older things once a day after that. You can put them back from the Trash.")
        }
    }

    /// The files in the order shown, for the arrow keys and Quick Look. A selection that's gone (trashed, filtered
    /// out) is let go.
    private func syncOrder(_ urls: [URL]) {
        m.pocketOrder = urls
        PocketPreview.shared.urls = urls
        if let s = m.pocketSelected, !urls.contains(s) { m.pocketSelected = nil; PocketPreview.shared.close() }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search kept files", text: $query)
                    .textFieldStyle(.plain)
                    .focused($searching)
                    .escapeKey { query = ""; searching = false }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain)
                        .help("Clear the search")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            Picker("Sort", selection: $m.pocketSort) {
                ForEach(Pocket.Sort.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .fixedSize()
            Button("Show in Finder") { m.act { $0.dashShowPocket() } }
            // ⌘F jumps to the search field.
            Button("") { searching = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private func chips(_ all: [Pocket.Entry]) -> some View {
        let counts = Dictionary(grouping: all, by: \.kind).mapValues(\.count)
        return HStack(spacing: 6) {
            chip(nil, "All", all.count)
            ForEach(Pocket.Kind.allCases.filter { counts[$0] != nil }, id: \.self) { k in chip(k, k.title, counts[k] ?? 0) }
        }
    }

    private func chip(_ k: Pocket.Kind?, _ title: String, _ n: Int) -> some View {
        let on = kind == k
        return Button { kind = k } label: {
            HStack(spacing: 5) {
                if let k { Image(systemName: k.icon).font(.caption) }
                Text(L(title))
                Text("\(n)").foregroundStyle(.secondary).monospacedDigit()
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(on ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06)))
            .overlay(Capsule().strokeBorder(on ? Color.accentColor : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func summary(_ shown: [Pocket.Entry], _ all: [Pocket.Entry]) -> String {
        func bytes(_ l: [Pocket.Entry]) -> String { ByteCountFormatter.string(fromByteCount: l.reduce(0) { $0 + $1.size }, countStyle: .file) }
        let n = all.count == 1 ? "1 thing" : "\(all.count) things"
        return shown.count == all.count ? "\(n) · \(bytes(all))" : "\(shown.count) of \(all.count) · \(bytes(shown))"
    }

    /// Duplicates, old files, the daily tidy, and emptying it all.
    private func tidy(_ all: [Pocket.Entry], _ s: DashState) -> some View {
        let present = Set(all.map(\.url))
        let extras = m.pocketDuplicates.map { $0.filter { present.contains($0.url) } }.filter { $0.count > 1 }.flatMap { $0.dropFirst() }
        let old = Pocket.older(than: s.pocketTidyAge, in: all)
        func bytes(_ l: [Pocket.Entry]) -> String { ByteCountFormatter.string(fromByteCount: l.reduce(0) { $0 + $1.size }, countStyle: .file) }
        return Card(title: "Tidy up", subtitle: "Everything here goes to the Trash, so you can always put it back.", icon: "wand.and.stars") {
            HStack(spacing: 10) {
                Image(systemName: extras.isEmpty ? "checkmark.circle" : "doc.on.doc").frame(width: 18).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(extras.isEmpty ? "No duplicates" : "\(extras.count) duplicate cop\(extras.count == 1 ? "y" : "ies") · \(bytes(extras))")
                    Text(extras.isEmpty ? "Nothing is kept twice." : "The same file kept more than once. The first one kept stays.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if !extras.isEmpty {
                    Button("Move Copies to Trash…") {
                        asking = Ask(title: "Move \(extras.count) duplicate cop\(extras.count == 1 ? "y" : "ies") to the Trash?", urls: extras.map(\.url))
                    }
                }
            }
            Divider()
            HStack(spacing: 10) {
                Image(systemName: "clock.arrow.circlepath").frame(width: 18).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("Kept more than")
                        Picker("Age", selection: Binding(get: { s.pocketTidyAge }, set: { d in m.act { $0.dashSetTidyAge(d) } })) {
                            ForEach([7, 30, 90, 180], id: \.self) { Text("\($0) days").tag($0) }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .fixedSize()
                        Text("ago")
                    }
                    Text(old.isEmpty ? "None yet." : "\(old.count) thing\(old.count == 1 ? "" : "s") · \(bytes(old))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if !old.isEmpty {
                    Button("Move to Trash…") {
                        asking = Ask(title: "Move \(old.count) thing\(old.count == 1 ? "" : "s") kept more than \(s.pocketTidyAge) days ago to the Trash?",
                                     urls: old.map(\.url))
                    }
                }
            }
            Divider()
            SettingRow(title: "Tidy up every day",
                       detail: "Once a day, anything kept more than \(s.pocketTidyAge) days ago goes to the Trash." + (old.isEmpty ? "" : " Right now that's \(old.count)."),
                       on: Binding(get: { s.pocketAutoTidy }, set: { v in
                           if v && !old.isEmpty { turningOn = old.count } else { m.act { $0.dashSetAutoTidy(v) } }
                       }))
            Divider()
            Button("Empty Pocket…") {
                asking = Ask(title: "Move all \(all.count) things in the Pocket to the Trash?", urls: all.map(\.url))
            }
        }
    }

    private var onVoid: some View {
        Card(title: "On Void", icon: "hand.point.up.left") {
            VStack(alignment: .leading, spacing: 5) {
                gesture("arrow.down.doc", "Drop a file", "keeps a copy, ⌘V pastes it")
                gesture("option", "⌥ Option-drop", "devours it (to the Trash)")
                gesture("shift", "⇧ Shift-drop", "digest: convert, shrink, cut out…")
                gesture("command", "⌘-drag Void", "pulls the last file out")
            }
        }
    }

    private func gesture(_ icon: String, _ what: String, _ detail: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).frame(width: 18).foregroundStyle(.secondary)
            Text(L(what)).fontWeight(.medium)
            Text(L(detail)).foregroundStyle(.secondary)
        }
        .font(.callout)
    }

    private func dropZone(big: Bool) -> some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down").font(.system(size: big ? 34 : 26)).foregroundStyle(Color.accentColor)
            Text(big ? "Nothing kept yet. Drop files here, or on Void." : "Drop files here").font(.headline)
            Text(big ? "Void keeps a copy, so it stays even if you delete the original. Click it later to copy it again."
                     : "to keep a copy")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minHeight: big ? 170 : 120)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(dropping ? Color.accentColor.opacity(0.15) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(dropping ? Color.accentColor : Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
        .frame(width: big ? nil : 220)
        .onDrop(of: [.fileURL], isTargeted: $dropping) { providers in
            var urls: [URL] = []
            let group = DispatchGroup()
            let lock = NSLock()
            for p in providers {
                group.enter()
                _ = p.loadObject(ofClass: NSURL.self) { obj, _ in
                    if let u = obj as? NSURL, let url = u as URL? { lock.lock(); urls.append(url); lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue: .main) { if !urls.isEmpty { m.keep(urls) } }
            return true
        }
    }
}

struct PocketTile: View {
    let file: Pocket.Entry
    let m: DashboardModel
    var selected = false
    /// Asks before moving it to the Trash.
    let trash: () -> Void
    private static let ago: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()
    @State private var thumb: NSImage?
    @State private var hover = false
    var body: some View {
        Button { m.pocketSelected = file.url; m.act { $0.dashCopyPocket(file.url) } } label: {
            VStack(spacing: 6) {
                Group {
                    if let t = thumb ?? FileThumbs.cached(file.url) {
                        Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 64, height: 64)
                Text(file.name).font(.caption).lineLimit(2).truncationMode(.middle).multilineTextAlignment(.center)
                Text("\(file.sizeText) · \(Self.ago.localizedString(for: file.added, relativeTo: Date()))")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .top)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.16) : Color.primary.opacity(hover ? 0.08 : 0.035)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("\(file.name)\nKept \(file.added.formatted(date: .abbreviated, time: .shortened)) · click to copy, Space to preview, right-click for more")
        .onHover { hover = $0 }
        .task(id: file.url) { thumb = await FileThumbs.load(file.url) }
        .contextMenu {
            Button("Copy") { m.act { $0.dashCopyPocket(file.url) } }
            Button("Quick Look") {
                m.pocketSelected = file.url
                let order = m.pocketOrder
                PocketPreview.shared.toggle(order, at: order.firstIndex(of: file.url) ?? 0)
            }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            let actions = Digest.actions(for: [file.url])
            if !actions.isEmpty {
                Menu("Digest") {
                    ForEach(Array(actions.enumerated()), id: \.offset) { _, a in
                        Button(a.title) { m.act { $0.dashDigest(a, file.url) } }
                    }
                }
            }
            Divider()
            Button("Move to Trash…", role: .destructive, action: trash)
        }
    }
}

struct ClipboardPage: View {
    @ObservedObject var m: DashboardModel
    private static let ago: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(.clipboard, "The last 20 things you copied. Click one to copy it again.")
            Card {
                SettingRow(title: "Keep Clipboard History", detail: "Kept in memory only and forgotten when Void quits. Password-manager items are never recorded.",
                           on: m.binding(.clipboard))
            }
            if !s.on(.clipboard) {
                Text("History is off, so nothing you copy is kept here.").foregroundStyle(.secondary).padding(.leading, 4)
            }
            if s.on(.clipboard), s.bunch.count >= 2 {
                BunchCard(files: s.bunch, ago: s.bunchDate.map { Self.ago.localizedString(for: $0, relativeTo: Date()) }, m: m)
            }
            if s.on(.clipboard) {
                if s.clips.isEmpty {
                    Card(title: "Nothing copied yet", icon: "lightbulb") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Copy anything (text, a picture, files) and it shows up here. Click it to copy it again.")
                            Text("Copy two files one after another, within a minute, and they wait together: click Void or Copy All, then ⌘V pastes them all at once.")
                        }
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Card {
                        VStack(spacing: 0) {
                            ForEach(s.clips, id: \.index) { c in
                                if c.index > 0 { Divider() }
                                ClipRow(clip: c, ago: Self.ago.localizedString(for: c.date, relativeTo: Date()), m: m)
                            }
                        }
                    }
                    Button("Clear History") { m.act { $0.dashClearClips() } }
                }
            }
        }
    }
}

/// The files you copied one after another, with a button that puts them all on the clipboard.
struct BunchCard: View {
    let files: [URL]
    let ago: String?
    let m: DashboardModel
    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Copied one after another").font(.headline)
                        Text("Files you copy within a minute of each other wait here together." + (ago.map { " Last one \($0)." } ?? ""))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { m.act { $0.dashCopyBunch() } } label: {
                        Label("Copy All \(files.count)", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(AccentButtonStyle(styleID: m.s.styleID))
                    .help("Puts every one of these files on the clipboard; then ⌘V pastes them all")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                    ForEach(files.prefix(12), id: \.self) { f in
                        HStack(spacing: 6) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 18, height: 18)
                            Text(f.lastPathComponent).font(.callout).lineLimit(1).truncationMode(.middle)
                        }
                        .help(f.path)
                    }
                    if files.count > 12 {
                        Text("+\(files.count - 12) more").font(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct ClipRow: View {
    let clip: DashState.Clip
    let ago: String
    let m: DashboardModel
    @State private var thumb: NSImage?
    @State private var hover = false
    var body: some View {
        Button { m.act { $0.dashRestoreClip(clip.index) } } label: {
            HStack(spacing: 10) {
                Group {
                    switch clip.kind {
                    case .text:
                        Image(systemName: "text.alignleft").foregroundStyle(.secondary)
                    case .image, .files:
                        if let t = thumb { Image(nsImage: t).resizable().aspectRatio(contentMode: .fit) }
                        else { Image(systemName: clip.kind == .image ? "photo" : "doc").foregroundStyle(.secondary) }
                    }
                }
                .frame(width: 28, height: 28)
                Text(clip.title).lineLimit(1).truncationMode(.tail)
                Spacer()
                Text(hover ? "Copy again" : ago).font(.caption).foregroundStyle(hover ? Color.accentColor : Color.secondary)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .task(id: clip.imageFile ?? clip.file) {
            // Copied images live in Void's own temporary folder. Copied files stay where they are (often Desktop,
            // Documents or Downloads), so show only their icon: opening them could ask for folder access.
            if let u = clip.imageFile { thumb = await FileThumbs.load(u) }
            else if let f = clip.file { thumb = NSWorkspace.shared.icon(forFile: f.path) }
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var m: DashboardModel
    @State private var confirmQuit = false
    @State private var report: String?
    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(.settings, "Appearance, sound, shortcuts, and the Pocket folder.")
            Card(title: "Appearance", icon: "circle.lefthalf.filled") {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Light or Dark")
                        Text("For the dashboard, menus and Void's panels. Void itself looks the same either way.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Picker("Appearance", selection: Binding(get: { s.appearance }, set: { v in m.act { $0.dashSetAppearance(v) } })) {
                        Text("Match System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                Divider()
                SettingRow(title: "Show in Dock",
                           detail: "Void's icon in the Dock, with the dot while it's running. Click it to open the dashboard, right-click it for quick actions. Off, Void lives only in the menu bar.",
                           on: m.binding(.dock))
            }
            Card(title: "Translate", icon: "character.bubble") {
                ShortcutRow(m: m, action: .translate)
                Divider()
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Accessibility")
                        Text(s.translateTrusted
                             ? "Allowed. Void reads highlighted text only when you use Translate."
                             : "Needed to read what you highlight. Void asks the first time you press the shortcut. After Void is updated you may need to switch it off and on again.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if s.translateTrusted {
                        Label("On", systemImage: "checkmark.circle.fill").foregroundStyle(.green).labelStyle(.titleAndIcon)
                    } else {
                        Button("Open Accessibility Settings") { m.act { $0.dashOpenAccessibility() } }.controlSize(.small)
                    }
                }
                Divider()
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your English Into")
                        Text("Highlight something you wrote in English and press the shortcut: Void asks which language to put it into, or always uses the one you choose here. Replace puts it in place of what you wrote. Done on this Mac when it can; otherwise with your Claude key.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Picker("Your English Into", selection: Binding(get: { s.translateInto }, set: { v in m.act { $0.dashSetTranslateInto(v) } })) {
                        Text("Ask Me Each Time").tag(TranslateTarget.ask)
                        Text("Leave It as English").tag("")
                        Divider()
                        ForEach(TranslateTarget.byName, id: \.id) { t in Text(targetLabel(t, s)).tag(t.id) }
                    }
                    .labelsHidden().fixedSize()
                }
                Divider()
                Text(s.translateOnDevice.isEmpty
                     ? "Into English. No language is downloaded for Apple's translation on this Mac (System Settings → General → Language & Region → Translation Languages). Text in English letters uses Apple Intelligence on this Mac when it's on. Hindi or Malayalam typed in English letters, and the rest, use Claude with your key (Behaviour → Talking), and that text goes to Anthropic."
                     : "Into English. On this Mac, with nothing sent anywhere: \(s.translateOnDevice.joined(separator: ", ")), and text in English letters when Apple Intelligence is on. Hindi or Malayalam typed in English letters, and other languages, use Claude with your key (Behaviour → Talking), and that text goes to Anthropic.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Card(title: "Updates", icon: "arrow.down.circle") {
                SettingRow(title: "Check for Updates Automatically",
                           detail: "Once a day, Void asks GitHub whether a newer version is out, and tells you once. Nothing about you or your Mac is sent. Off until you turn it on.",
                           on: m.binding(.updates))
                    .disabled(!s.updatesReady)
                Divider()
                HStack(spacing: 10) {
                    Text(s.updateLine).font(.callout).foregroundStyle(s.updateAvailable != nil ? .primary : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if s.updateChecking { ProgressView().controlSize(.small) }
                    if s.updateAvailable != nil {
                        Button("Release Notes") { m.act { $0.dashOpenUpdate(download: false) } }.controlSize(.small)
                        Button(s.updateHasDownload ? "Download" : "Open on GitHub") { m.act { $0.dashOpenUpdate(download: true) } }
                            .buttonStyle(AccentButtonStyle(styleID: s.styleID))
                    } else if s.updatesReady {
                        Button("Check Now") { m.act { $0.dashCheckForUpdates() } }.controlSize(.small).disabled(s.updateChecking)
                    }
                }
            }
            Card(title: "Sound", icon: "speaker.wave.2") {
                SettingRow(title: "Sounds", detail: "Whooshes, pops and chimes.", on: m.binding(.sounds))
                Divider()
                SettingRow(title: "Voice", detail: s.on(.sounds) ? "Whispers what Void says, using macOS's Whisper voice." : "Whispers what Void says. Needs Sounds on.",
                           on: m.binding(.voice))
            }
            Card(title: "Pocket folder", icon: "folder") {
                HStack(spacing: 8) {
                    Text(Pocket.folder.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .font(.callout.monospaced()).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    Spacer(minLength: 0)
                    Button("Show in Finder") { m.act { $0.dashShowPocket() } }.controlSize(.small)
                }
            }
            Card(title: "Shortcuts", subtitle: "These work from any app. Click one and press the keys: two of ⌃ ⌥ ⌘ with a key (⌃⌥ is the safest), or an F key. Esc stops, Delete clears.", icon: "keyboard") {
                ForEach(Array(ShortcutAction.allCases.enumerated()), id: \.element) { i, a in
                    if i > 0 { Divider() }
                    ShortcutRow(m: m, action: a)
                }
                HStack(spacing: 10) {
                    Text("If another app stops answering one of its own shortcuts, give Void's a different one here.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    if !s.shortcutsDefault {
                        Button("Restore Defaults") { m.act { $0.dashResetShortcuts() } }.controlSize(.small)
                    }
                }
            }
            Card(title: "In this window", icon: "macwindow") {
                VStack(alignment: .leading, spacing: 7) {
                    shortcut("⌘K", "Find a page or setting, or do something")
                    shortcut("⌘1 to ⌘9", "Go to a page, in sidebar order")
                    shortcut("⌘W", "Close")
                }
                Text("Open it from the quick look (click the menu bar icon), from the top of Void's menu, or by opening Void.app again. Catch Screenshots is on the Pocket page, Meeting Heads-up under Behaviour, and clipboard history on the Clipboard page.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Card(title: "Help", icon: "questionmark.circle") {
                HStack(spacing: 10) {
                    Text("Something not working? Report a Problem shows you a report about your setup (never your files, notes or words) and copies it, ready to paste into a GitHub issue.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("Open the Guide") { m.section = .guide }.controlSize(.small)
                    Button("Report a Problem…") { m.act { report = $0.problemReport() } }.controlSize(.small)
                }
            }
            Button("Quit Void…") { confirmQuit = true }
                .alert("Quit Void?", isPresented: $confirmQuit) {
                    Button("Quit", role: .destructive) { m.act { $0.dashQuit() } }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Void leaves your desktop until you open it again.") }
        }
        .sheet(isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
            ReportSheet(m: m, text: report ?? "") { report = nil }
        }
        .onChange(of: m.reportPending) { if $0 { openReport() } }
        .onAppear { if m.reportPending { openReport() } }
    }

    private func openReport() {
        m.reportPending = false
        m.act { report = $0.problemReport() }
    }

    private func shortcut(_ keys: String, _ what: String) -> some View {
        HStack(spacing: 10) {
            Text(keys).font(.callout.monospaced()).frame(width: 96, alignment: .leading)
            Text(L(what)).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Command bar (⌘K)

struct PaletteCommand: Identifiable {
    let id: String
    let title: String
    var detail = ""
    let icon: String
    var words = ""
    let run: (DashboardModel) -> Void

    /// Everything the command bar can find. Nothing here deletes, empties or quits.
    static func all(_ s: DashState) -> [PaletteCommand] {
        var c: [PaletteCommand] = []
        func keys(_ detail: String, _ a: ShortcutAction) -> String { [detail, s.shortcut(a) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ") }
        c.append(.init(id: "summon", title: "Summon Void", detail: keys("to your pointer", .summon), icon: "wand.and.rays", words: "call come here") { $0.act { $0.dashSummon() } })
        if s.focusRemaining != nil {
            c.append(.init(id: "stopfocus", title: "Stop focus", icon: "stop.circle", words: "timer end") { $0.act { $0.dashStopFocus() } })
        } else {
            c.append(.init(id: "focus25", title: "Focus for 25 minutes", detail: keys("", .focus), icon: "timer", words: "timer pomodoro start") { $0.act { $0.dashFocus(minutes: 25) } })
            c.append(.init(id: "focus50", title: "Focus for 50 minutes", icon: "timer", words: "timer deep work start") { $0.act { $0.dashFocus(minutes: 50) } })
        }
        if !s.hidden {
            c.append(.init(id: "sleep", title: s.sleeping ? "Wake Void" : "Put Void to sleep", icon: s.sleeping ? "sun.max" : "moon.zzz",
                           words: "nap rest") { $0.act { $0.dashToggleSleep() } })
        }
        c.append(.init(id: "hide", title: s.hidden ? "Show Void" : "Hide Void", detail: keys("", .hide),
                       icon: s.hidden ? "eye" : "eye.slash", words: "away") { $0.act { $0.dashToggleHidden() } })
        if !s.hidden && !s.shy {
            c.append(.init(id: "talk", title: "Talk to Void", detail: keys(TalkBrain(rawValue: s.talkBrain)?.name ?? "", .talk), icon: "bubble.left.and.text.bubble.right",
                           words: "chat ask say speak conversation") { $0.act { $0.dashTalk() } })
        }
        if !s.hidden {
            c.append(.init(id: "hidehour", title: "Hide Void for an hour", detail: "then it comes back", icon: "clock",
                           words: "away later snooze") { $0.act { $0.dashHideForAnHour() } })
        }
        for ch in Pet.Chattiness.allCases where ch.rawValue != s.chattiness {
            c.append(.init(id: "chat-\(ch.rawValue)", title: "Chattiness: \(ch.name)", detail: "on the Behaviour page", icon: "bubble.left",
                           words: "talk speak quiet chatty bubbles") { $0.act { $0.dashSetChattiness(ch.rawValue) } })
        }
        for k in WeatherKind.allCases {
            c.append(.init(id: "weather-\(k.rawValue)", title: "Weather: \(k.title)", detail: "for a minute", icon: WeatherIcons.icon(k),
                           words: "make it call") { $0.act { $0.dashWeather(k) } })
        }
        if s.weather != nil {
            c.append(.init(id: "stopweather", title: "Stop the weather", icon: "cloud.sun") { $0.act { $0.dashWeather(nil) } })
        }
        if s.on(.clipboard) && s.bunch.count >= 2 {
            c.append(.init(id: "copyall", title: "Copy all \(s.bunch.count) files", detail: "then ⌘V pastes them", icon: "doc.on.doc",
                           words: "gather paste bunch clipboard") { $0.act { $0.dashCopyBunch() } })
        }
        for w in s.wishes where w.canHelp && !w.done {
            c.append(.init(id: "wish-\(w.id)", title: "Wish: \(w.text)", icon: "star") { $0.act { $0.dashDoWish(w.id) } })
        }
        for sec in DashSection.allCases {
            c.append(.init(id: "page-\(sec.id)", title: "Go to \(sec.rawValue)", detail: sec.number.map { "⌘\($0)" } ?? "", icon: sec.icon,
                           words: sec == .guide ? "page open show help how tutorial manual" : "page open show") { $0.section = sec })
        }
        if s.on(.share) {
            for n in s.sharePeers {
                c.append(.init(id: "wave-\(n)", title: "Wave at \(n)", detail: "a Void you know", icon: "hand.wave", words: "hi hello friend visit") { $0.act { $0.dashVisit(.wave, to: n) } })
                c.append(.init(id: "note-\(n)", title: "Send a note to \(n)", detail: "one line", icon: "text.bubble", words: "message friend visit") { $0.act { $0.dashVisit(.note, to: n) } })
            }
        }
        c.append(.init(id: "tour", title: s.touring ? "Restart the tour" : "Take the tour", detail: "Void shows you the basics", icon: "sparkles",
                       words: "help tutorial guide start learn") { $0.act { $0.dashStartTour() } })
        for (mode, name, icon) in [("system", "Match System", "circle.lefthalf.filled"), ("light", "Light", "sun.max"), ("dark", "Dark", "moon")]
            where mode != s.appearance {
            c.append(.init(id: "appearance-\(mode)", title: "Appearance: \(name)", detail: "on the Settings page", icon: icon,
                           words: "dark mode light mode theme colour color night") { $0.act { $0.dashSetAppearance(mode) } })
        }
        if s.updatesReady {
            c.append(.init(id: "checkupdates", title: s.updateAvailable.map { "Get Void \($0)" } ?? "Check for updates", detail: "on the Settings page",
                           icon: "arrow.down.circle", words: "update upgrade new version release download") { m in
                m.section = .settings
                if m.s.updateAvailable == nil { m.act { $0.dashCheckForUpdates() } }
            })
        }
        c.append(.init(id: "translate", title: "Translate highlighted text", detail: keys("then highlight text in any app", .translate),
                       icon: "character.bubble", words: "translate english language meaning") { m in
            m.act { $0.startTranslate() }
        })
        c.append(.init(id: "report", title: "Report a problem", detail: "on the Settings page", icon: "ladybug",
                       words: "bug issue help broken feedback diagnostics") { m in m.section = .settings; m.reportPending = true })
        c.append(.init(id: "shortcuts", title: "Change shortcuts", detail: "on the Settings page", icon: "keyboard",
                       words: "keys hotkey keyboard record") { $0.section = .settings })
        for k in DashSetting.allCases where !(k == .clipboard && s.on(k)) && !(k == .updates && !s.updatesReady) {   // turning history off clears it
            let on = s.on(k)
            c.append(.init(id: "set-\(k)", title: "\(on ? "Turn off" : "Turn on") \(k.title)", detail: "on the \(k.page.rawValue) page",
                           icon: on ? "switch.2" : "power", words: "setting toggle switch") { m in m.act { $0.dashSet(k, !on) } })
        }
        for st in Style.all where st.id != s.styleID {
            c.append(.init(id: "skin-\(st.id)", title: "Skin: \(st.name)", icon: "paintpalette", words: "look wear") { $0.act { $0.dashSetLook(st.id) } })
        }
        if s.stageMode != 0 {
            c.append(.init(id: "stage-auto", title: "Stage: grow with Void", detail: "Auto", icon: "arrow.up.forward", words: "auto evolve") { $0.act { $0.dashSetStage(0) } })
        }
        for st in 1...Evolution.count where !(s.stageMode == st) {
            c.append(.init(id: "stage-\(st)", title: "Stage: \(Evolution.titles[st - 1])", detail: Evolution.names(s.styleID)[st - 1],
                           icon: "figure.stand", words: "evolve form") { $0.act { $0.dashSetStage(st) } })
        }
        for r in Rewards.all where r.level <= s.level && r.kind != .stage {
            let current = r.kind == .trail ? s.trail : r.kind == .bubble ? s.bubble : s.title
            guard r.id != current else { continue }
            let name = r.kind == .trail ? Trail.named(r.id).name : r.kind == .bubble ? BubbleTint.named(r.id).name : r.id
            c.append(.init(id: "reward-\(r.kind.rawValue)-\(r.id)", title: "\(r.kind.rawValue.capitalized): \(name)", icon: "gift",
                           words: "reward wear look") { $0.act { $0.dashEquip(r.kind, r.id) } })
        }
        c.append(.init(id: "pocket", title: "Show the Pocket in Finder", icon: "folder", words: "kept files") { $0.act { $0.dashShowPocket() } })
        return c
    }
}

struct CommandPalette: View {
    @ObservedObject var m: DashboardModel
    @State private var query = ""
    @State private var selected = 0
    @FocusState private var focused: Bool
    /// Where the pointer was when the bar opened: a pointer just resting there doesn't pick a row.
    @State private var restingAt = NSEvent.mouseLocation

    var body: some View {
        let list = matches()
        ZStack(alignment: .top) {
            Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { m.paletteOpen = false }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Find a page or setting, or do something", text: $query)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .focused($focused)
                        .onSubmit { run(list, selected) }
                        .paletteKeys(up: { selected = max(selected - 1, 0) },
                                     down: { selected = min(selected + 1, max(0, min(list.count, 8) - 1)) },
                                     escape: { m.paletteOpen = false })
                    Text("esc").font(.caption.monospaced()).foregroundStyle(.tertiary)
                }
                .padding(14)
                Divider()
                VStack(spacing: 2) {
                    ForEach(Array(list.prefix(8).enumerated()), id: \.element.id) { i, c in
                        Button { run(list, i) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: c.icon).frame(width: 20).foregroundStyle(i == selected ? Color.accentColor : Color.secondary)
                                Text(c.title).lineLimit(1)
                                Spacer(minLength: 8)
                                Text(c.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(i == selected ? Color.accentColor.opacity(0.18) : .clear))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(c.title)
                        .onHover { inside in
                            guard inside, NSEvent.mouseLocation != restingAt else { return }
                            selected = i
                        }
                    }
                }
                .padding(6)
            }
            .frame(width: 540)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.3), radius: 28, y: 10)
            .padding(.top, 72)
        }
        .onAppear { focused = true }
        .onChangeCompat(of: query) { selected = 0 }
    }

    /// Every word you type must start a word of the command; commands whose title starts with what you typed come first.
    /// Whatever you type can also become a note ("note buy milk" puts that first).
    private func matches() -> [PaletteCommand] {
        let text = query.trimmingCharacters(in: .whitespaces)
        let all = PaletteCommand.all(m.s)
        guard !text.isEmpty else { return all }
        let q = text.lowercased()
        let terms = q.split(separator: " ").map(String.init)
        var scored: [(Int, PaletteCommand)] = []
        for (i, c) in all.enumerated() {
            let words = (c.title + " " + c.words).lowercased().split { !$0.isLetter && !$0.isNumber }
            guard terms.allSatisfy({ t in words.contains { $0.hasPrefix(t) } }) else { continue }
            scored.append(((c.title.lowercased().hasPrefix(q) ? 0 : 1000) + i, c))
        }
        var list = scored.sorted { $0.0 < $1.0 }.map(\.1)
        var noteText = text
        let asked = q.hasPrefix("note ")
        if asked { noteText = String(text.dropFirst(5)).trimmingCharacters(in: .whitespaces) }
        if !noteText.isEmpty {
            let note = PaletteCommand(id: "note", title: "Add a note: “\(noteText)”", icon: "square.and.pencil") { $0.act { $0.dashAddNote(noteText) } }
            if asked { list.insert(note, at: 0) } else { list.append(note) }
        }
        return list
    }

    private func run(_ list: [PaletteCommand], _ i: Int) {
        guard list.indices.contains(i) else { return }
        m.paletteOpen = false
        list[i].run(m)
    }
}

// MARK: - Mini dashboard (click the menu bar icon)

/// Void at a glance and the things you do most, under the menu bar icon. Right-click the icon for the full menu.
struct MiniDashboard: View {
    @ObservedObject var m: DashboardModel
    let close: () -> Void

    /// What the popover shows; it sizes itself to the view.
    static func controller(_ m: DashboardModel, close: @escaping () -> Void) -> NSViewController {
        let host = NSHostingController(rootView: MiniDashboard(m: m, close: close))
        // macOS 12 hosting controllers already follow their view's size.
        if #available(macOS 13.0, *) { host.sizingOptions = [.preferredContentSize] }
        return host
    }
    private static let ago: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    var body: some View {
        let s = m.s
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(nsImage: VoidThumbs.image(s.styleID, s.currentStage, size: CGSize(width: 46, height: 52), pad: 4))
                    .frame(width: 46, height: 52)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.sky(s.styleID)))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.shareName).font(.headline).lineLimit(1)
                    Text(status(s)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            XPBar(s: s)

            if let remain = s.focusRemaining {
                HStack(spacing: 8) {
                    Image(systemName: "timer").foregroundStyle(Color.accentColor)
                    Text("Focus · \(String(format: "%d:%02d", Int(remain) / 60, Int(remain) % 60)) left").monospacedDigit()
                    Spacer(minLength: 0)
                    Button("Stop") { m.act { $0.dashStopFocus() } }.controlSize(.small)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.12)))
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                MiniAction(icon: "wand.and.rays", title: "Summon") { close(); m.act { $0.dashSummon() } }
                MiniAction(icon: s.sleeping ? "sun.max" : "moon.zzz", title: s.sleeping ? "Wake" : "Sleep", disabled: s.hidden) {
                    m.act { $0.dashToggleSleep() }
                }
                MiniAction(icon: s.hidden ? "eye" : "eye.slash", title: s.hidden ? "Show" : "Hide") { m.act { $0.dashToggleHidden() } }
                    .contextMenu { if !s.hidden { Button("Hide for an Hour") { m.act { $0.dashHideForAnHour() } } } }
                    .help(s.hidden ? "" : "Right-click to hide for an hour")
                if s.focusRemaining != nil {
                    MiniAction(icon: "stop.circle", title: "Stop focus") { m.act { $0.dashStopFocus() } }
                } else {
                    MiniAction(icon: "timer", title: "Focus 25") { m.act { $0.dashFocus(minutes: 25) } }
                }
                if s.weather != nil {
                    MiniAction(icon: "cloud.sun", title: "Stop weather") { m.act { $0.dashWeather(nil) } }
                } else {
                    let k = WeatherKind.forSkin(s.styleID)
                    MiniAction(icon: WeatherIcons.icon(k), title: k.title, disabled: s.hidden || s.shy) { m.act { $0.dashWeather(k) } }
                }
                MiniAction(icon: "square.and.pencil", title: "New note") { close(); m.act { $0.dashNewNote() } }
            }

            if !s.wishes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("Today's wishes · \(s.wishes.filter(\.done).count) of \(s.wishes.count)")
                    ForEach(s.wishes, id: \.id) { w in
                        HStack(spacing: 8) {
                            Image(systemName: w.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(w.done ? Color.accentColor : Color.secondary)
                            Text(w.text + (w.target > 1 && !w.done ? " (\(w.progress) of \(w.target))" : ""))
                                .font(.callout)
                                .foregroundStyle(w.done ? .secondary : .primary)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            if !w.done && w.canHelp {
                                Button("Do It") {
                                    if w.id == "note" || w.id == "reminder" || w.id == "visit" { close() }
                                    m.act { $0.dashDoWish(w.id) }
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }

            if s.on(.clipboard) && s.bunch.count >= 2 {
                Button { close(); m.act { $0.dashCopyBunch() } } label: {
                    Label("Copy All \(s.bunch.count) Files", systemImage: "doc.on.doc").frame(maxWidth: .infinity)
                }
                .buttonStyle(AccentButtonStyle(styleID: s.styleID))
                .help("The files you copied one after another; then ⌘V pastes them all")
            }

            if s.on(.clipboard) && !s.clips.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    sectionTitle("Recent copies")
                    ForEach(s.clips.prefix(3), id: \.index) { c in
                        MiniClipRow(clip: c, ago: Self.ago.localizedString(for: c.date, relativeTo: Date())) {
                            close()
                            m.act { $0.dashRestoreClip(c.index) }
                        }
                    }
                }
            }

            Divider()
            HStack {
                Button("Open Dashboard") { close(); m.act { $0.dashOpenDashboard() } }
                    .keyboardShortcut(",", modifiers: .command)
                Spacer()
                Button("All Options…") {
                    close()
                    DispatchQueue.main.async { m.app?.dashShowMenu() }
                }
                .help("The full menu. Right-click the icon to open it straight away.")
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 320)
        .tint(m.accent)
        .accentColor(m.accent)
    }

    private func sectionTitle(_ t: String) -> some View {
        Text(t).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func status(_ s: DashState) -> String {
        var parts = [s.formName]
        if s.hidden { parts.append(s.hiddenText) }
        else if s.shy { parts.append(s.shyText) }
        else if s.sleeping { parts.append("asleep") }
        else if let app = s.peekingAt { parts.append("peeking over \(app)") }
        else { parts.append("awake") }
        if let w = s.weather { parts.append(w.title.lowercased()) }
        return parts.joined(separator: " · ")
    }
}

struct MiniAction: View {
    let icon: String
    let title: String
    var disabled = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium)).frame(height: 18)
                Text(L(title)).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hover && !disabled ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.45 : 1)
        .onHover { hover = $0 }
        .accessibilityLabel(title)
    }
}

struct MiniClipRow: View {
    let clip: DashState.Clip
    let ago: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: clip.kind == .text ? "text.alignleft" : clip.kind == .image ? "photo" : "doc")
                    .frame(width: 16).foregroundStyle(.secondary)
                Text(clip.title).font(.callout).lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                Text(hover ? "Copy again" : ago).font(.caption).foregroundStyle(hover ? Color.accentColor : Color.secondary)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Color.primary.opacity(0.06) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}


// MARK: - Older macOS
// Void runs on macOS 12 and newer. These use the newest way where there is one and the older one elsewhere.

extension View {
    /// Up and down arrows and Escape in a text field. Before macOS 14 only Escape works (Return still runs the top match).
    @ViewBuilder func paletteKeys(up: @escaping () -> Void, down: @escaping () -> Void, escape: @escaping () -> Void) -> some View {
        if #available(macOS 14.0, *) {
            self.onKeyPress(.downArrow) { down(); return .handled }
                .onKeyPress(.upArrow) { up(); return .handled }
                .onKeyPress(.escape) { escape(); return .handled }
        } else {
            self.onExitCommand(perform: escape)
        }
    }

    /// Escape in a focused text field: the macOS 14 way where there is one, the older one elsewhere.
    @ViewBuilder func escapeKey(_ action: @escaping () -> Void) -> some View {
        if #available(macOS 14.0, *) {
            self.onKeyPress(.escape) { action(); return .handled }
        } else {
            self.onExitCommand(perform: action)
        }
    }

    /// Runs `action` when `value` changes.
    @ViewBuilder func onChangeCompat<V: Equatable>(of value: V, perform action: @escaping () -> Void) -> some View {
        if #available(macOS 14.0, *) {
            self.onChange(of: value) { _, _ in action() }
        } else {
            self.onChange(of: value) { _ in action() }
        }
    }
}

extension NSApplication {
    /// Brings Void forward (macOS 14 changed how).
    func activateCompat() {
        if #available(macOS 14.0, *) { activate() } else { activate(ignoringOtherApps: true) }
    }
}


/// A bar with only its top corners rounded (UnevenRoundedRectangle needs macOS 13).
struct TopRoundedBar: Shape {
    var radius: CGFloat
    func path(in r: CGRect) -> Path {
        let c = min(radius, r.width / 2, r.height)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        p.addQuadCurve(to: CGPoint(x: r.minX + c, y: r.minY), control: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
