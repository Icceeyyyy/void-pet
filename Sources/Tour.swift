import Cocoa
import SwiftUI

// MARK: - The first-run tour
// Void asks you to try the basics, one at a time, and notices when you do. Every step can be skipped, and so can the
// whole tour. Its panel sits beside Void and never takes the keyboard.

/// Something you did, as the tour hears it.
enum TourEvent: String { case poked, dragged, kept, menuOpened, dashboardOpened }

enum TourStep: Int, CaseIterable {
    case hello, poke, drag, drop, menu, dashboard, done

    /// What you do that finishes the step; nil when only the button moves on.
    var waitsFor: TourEvent? {
        switch self {
        case .poke: return .poked
        case .drag: return .dragged
        case .drop: return .kept
        case .menu: return .menuOpened
        case .dashboard: return .dashboardOpened
        case .hello, .done: return nil
        }
    }

    var title: String {
        switch self {
        case .hello: return "Hi, I'm Void"
        case .poke: return "Click me"
        case .drag: return "Pick me up"
        case .drop: return "Give me a file"
        case .menu: return "My menu"
        case .dashboard: return "The dashboard"
        case .done: return "That's the basics"
        }
    }

    /// The panel's text. `hideKeys` is the Hide or Show shortcut while it works.
    func text(hideKeys: String?) -> String {
        switch self {
        case .hello:
            return "I live on your desktop. Let's try a few things together: it takes a minute, and you can skip any step."
        case .poke:
            return "Click Void once. It notices, and pokes count toward its levels."
        case .drag:
            return "Drag Void anywhere and let go. It lands on the floor, or on top of a window."
        case .drop:
            return "Drag any file from Finder onto Void. It keeps a copy in its Pocket, and ⌘V pastes it."
        case .menu:
            return "Right-click Void. Talk, notes, focus, your clipboard and the Pocket are all in that menu."
        case .dashboard:
            return "Click Void's icon in the menu bar for a quick look, or open the dashboard for everything else."
        case .done:
            let hide = hideKeys.map { String(format: L("Press %@ any time to hide me, and again to bring me back."), $0) } ?? L("To hide me, use my menu.")
            return hide + " " + L("The Guide page on the dashboard has the rest: talking, Wi-Fi sharing, levels and shortcuts.")
        }
    }

    /// What Void says as the step starts.
    var say: String {
        switch self {
        case .hello: return "hi. I'm Void."
        case .poke: return "click me."
        case .drag: return "pick me up."
        case .drop: return "feed me a file."
        case .menu: return "right-click me."
        case .dashboard: return "my room's up there."
        case .done: return "that's me ✦"
        }
    }

    /// What Void says when you do it.
    var praise: String {
        switch self {
        case .poke: return "hi."
        case .drag: return "wheee."
        case .drop: return "kept it ✦"
        case .menu: return "all yours."
        case .dashboard: return "there it is."
        case .hello, .done: return ""
        }
    }
}

/// Where the tour is. Plain data, so the tests can walk it.
struct TourState: Equatable {
    var step: TourStep = .hello
    /// The steps you did rather than skipped.
    var did: Set<TourStep> = []

    /// Something you did. True if it finished the step you're on (anything else is ignored).
    mutating func heard(_ e: TourEvent) -> Bool {
        guard step.waitsFor == e else { return false }
        did.insert(step)
        return advance()
    }

    /// On to the next step. False at the last one: the tour is over.
    @discardableResult
    mutating func advance() -> Bool {
        guard let next = TourStep(rawValue: step.rawValue + 1) else { return false }
        step = next
        return true
    }

    /// 1-based, for "2 of 7".
    var number: Int { step.rawValue + 1 }
    static var count: Int { TourStep.allCases.count }
}

// MARK: - The panel

final class TourPanelModel: ObservableObject {
    @Published var step: TourStep = .hello
    @Published var hideKeys: String?
    @Published var styleID = "frost"
    /// Shown for a moment after you do a step.
    @Published var praised = false
    var onNext: () -> Void = {}
    var onEnd: () -> Void = {}
    var onDashboard: () -> Void = {}
    var onGuide: () -> Void = {}
}

struct TourView: View {
    @ObservedObject var m: TourPanelModel
    var body: some View {
        let accent = Theme.accent(m.styleID)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Text(L(m.step.title)).font(.headline)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    ForEach(TourStep.allCases, id: \.rawValue) { s in
                        Circle()
                            .fill(s.rawValue <= m.step.rawValue ? accent : Color.primary.opacity(0.18))
                            .frame(width: 6, height: 6)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Step \(m.step.rawValue + 1) of \(TourStep.allCases.count)")
            }
            Text(m.step == .done ? m.step.text(hideKeys: m.hideKeys) : L(m.step.text(hideKeys: nil)))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if m.step != .done {
                    Button("Skip Tour") { m.onEnd() }.buttonStyle(.plain).foregroundStyle(.secondary).font(.callout).fixedSize()
                }
                Spacer(minLength: 0)
                if m.step.waitsFor != nil && m.step != .dashboard {
                    Label("waiting for you", systemImage: "hand.point.up.left")
                        .font(.caption).foregroundStyle(.tertiary).labelStyle(.titleAndIcon).lineLimit(1)
                }
                switch m.step {
                case .hello:
                    Button("Start") { m.onNext() }.buttonStyle(AccentButtonStyle(styleID: m.styleID))
                case .dashboard:
                    Button("Skip") { m.onNext() }.controlSize(.small)
                    Button("Open Dashboard") { m.onDashboard() }.buttonStyle(AccentButtonStyle(styleID: m.styleID)).fixedSize()
                case .done:
                    Button("Open the Guide") { m.onGuide() }.controlSize(.small).fixedSize()
                    Button("Done") { m.onEnd() }.buttonStyle(AccentButtonStyle(styleID: m.styleID))
                default:
                    Button("Skip") { m.onNext() }.controlSize(.small)
                }
            }
        }
        .lineLimit(nil)
        .padding(14)
        .frame(width: TourPanel.width, alignment: .leading)
        .background(VisualEffect(material: .popover).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .tint(accent)
        .opacity(m.praised ? 0.55 : 1)
        .animation(.easeOut(duration: 0.15), value: m.praised)
    }
}

/// Takes clicks without first needing to be clicked into: the panel never becomes the key window.
private final class FirstClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class TourPanel: NSPanel {
    static let width: CGFloat = 310
    let model = TourPanelModel()
    private var host: NSHostingView<TourView>!

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 150), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        host = FirstClickHostingView(rootView: TourView(m: model))
        contentView = host
        fit()
    }

    /// Sized to its text.
    func fit() {
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        setContentSize(CGSize(width: Self.width, height: max(100, size.height)))
    }
}
