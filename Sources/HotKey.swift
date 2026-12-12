import Cocoa
import Carbon.HIToolbox

// Shortcuts that work from any app, without asking for Accessibility or Input Monitoring. You pick the keys on the
// dashboard (Settings → Shortcuts); Hide or Show starts as ⌃⌥V and the rest start empty.

/// A key and the modifiers held with it, as macOS's hot key API wants them.
struct KeyCombo: Equatable, Hashable {
    var keyCode: UInt32
    /// Carbon modifier bits: controlKey, optionKey, shiftKey, cmdKey.
    var mods: UInt32

    static let hideDefault = KeyCombo(keyCode: UInt32(kVK_ANSI_V), mods: UInt32(controlKey | optionKey))

    init(keyCode: UInt32, mods: UInt32) {
        self.keyCode = keyCode
        self.mods = mods & Self.allMods
    }

    /// From a key press. Caps Lock, fn and the number pad flag don't count.
    init(event: NSEvent) { self.init(keyCode: UInt32(event.keyCode), mods: Self.carbon(event.modifierFlags)) }

    static let allMods = UInt32(controlKey | optionKey | shiftKey | cmdKey)

    static func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        let f = flags.intersection(.deviceIndependentFlagsMask)
        var m: UInt32 = 0
        if f.contains(.control) { m |= UInt32(controlKey) }
        if f.contains(.option) { m |= UInt32(optionKey) }
        if f.contains(.shift) { m |= UInt32(shiftKey) }
        if f.contains(.command) { m |= UInt32(cmdKey) }
        return m
    }

    private func has(_ m: Int) -> Bool { mods & UInt32(m) != 0 }

    /// "⌃⌥V", in the order macOS shows them.
    var label: String {
        (has(controlKey) ? "⌃" : "") + (has(optionKey) ? "⌥" : "") + (has(shiftKey) ? "⇧" : "") + (has(cmdKey) ? "⌘" : "") + keyName
    }

    var keyName: String {
        if let n = Self.named[Int(keyCode)] { return n }
        if let c = Self.character(for: keyCode), !c.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return c.uppercased() }
        return Self.ansi[Int(keyCode)] ?? "key \(keyCode)"
    }

    var isFunctionKey: Bool { Self.functionKeys.contains(Int(keyCode)) }

    /// Why this can't be a shortcut that works everywhere, or nil if it can.
    var problem: String? {
        if Self.modifierKeys.contains(Int(keyCode)) { return "Press a key along with the modifiers." }
        let strong = [controlKey, optionKey, cmdKey].filter(has).count
        if !isFunctionKey && strong < 2 {
            return "Hold two of ⌃ ⌥ ⌘ with the key. With only one, \(label) would stop working in your other apps."
        }
        if Self.reserved.contains(self) { return "macOS already uses \(label)." }
        return nil
    }

    /// Shortcuts macOS keeps for itself (or every app has), which would stop working if Void took them.
    static let reserved: Set<KeyCombo> = {
        let c = UInt32(controlKey), o = UInt32(optionKey), cmd = UInt32(cmdKey)
        return [
            KeyCombo(keyCode: UInt32(kVK_ANSI_Q), mods: c | cmd),        // Lock Screen
            KeyCombo(keyCode: UInt32(kVK_Space), mods: c | cmd),         // Emoji & Symbols
            KeyCombo(keyCode: UInt32(kVK_ANSI_F), mods: c | cmd),        // Full Screen
            KeyCombo(keyCode: UInt32(kVK_Escape), mods: o | cmd),        // Force Quit
            KeyCombo(keyCode: UInt32(kVK_Space), mods: o | cmd),         // Finder search
            KeyCombo(keyCode: UInt32(kVK_ANSI_D), mods: o | cmd),        // Dock hiding
            KeyCombo(keyCode: UInt32(kVK_ANSI_H), mods: o | cmd),        // Hide Others
            KeyCombo(keyCode: UInt32(kVK_ANSI_M), mods: o | cmd),        // Minimize All
            KeyCombo(keyCode: UInt32(kVK_ANSI_W), mods: o | cmd),        // Close All
            KeyCombo(keyCode: UInt32(kVK_ANSI_8), mods: o | cmd),        // Zoom
            KeyCombo(keyCode: UInt32(kVK_ANSI_Equal), mods: o | cmd),    // Zoom in
            KeyCombo(keyCode: UInt32(kVK_ANSI_Minus), mods: o | cmd),    // Zoom out
            KeyCombo(keyCode: UInt32(kVK_F5), mods: o | cmd),            // Accessibility shortcuts
        ]
    }()

    static let modifierKeys: Set<Int> = [kVK_Command, kVK_RightCommand, kVK_Shift, kVK_RightShift, kVK_Option, kVK_RightOption,
                                         kVK_Control, kVK_RightControl, kVK_CapsLock, kVK_Function]
    static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                         kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]

    private static let named: [Int: String] = {
        var n: [Int: String] = [kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
                                kVK_ForwardDelete: "⌦", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
                                kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_DownArrow: "↓", kVK_UpArrow: "↑",
                                kVK_ANSI_KeypadEnter: "⌤", kVK_Help: "Help"]
        let f = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                 kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
        for (i, k) in f.enumerated() { n[k] = "F\(i + 1)" }
        return n
    }()

    /// US layout names, for when the keyboard layout can't be read.
    private static let ansi: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G",
        kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N",
        kVK_ANSI_O: "O", kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T", kVK_ANSI_U: "U",
        kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6",
        kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9", kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".",
        kVK_ANSI_Slash: "/", kVK_ANSI_Backslash: "\\", kVK_ANSI_Grave: "`",
    ]

    /// What the key types on the current keyboard layout (a Latin one, if the current layout isn't).
    private static func character(for code: UInt32) -> String? {
        guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> String? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var dead: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var len = 0
            let st = UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, chars.count, &len, &chars)
            guard st == noErr, len > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: len)
        }
    }
}

/// What a shortcut can do.
enum ShortcutAction: String, CaseIterable {
    case hide, summon, talk, note, dashboard, focus, translate

    var title: String {
        switch self {
        case .hide: return "Hide or Show Void"
        case .summon: return "Summon Void"
        case .talk: return "Talk to Void"
        case .note: return "New Note"
        case .dashboard: return "Open the Dashboard"
        case .focus: return "Start or Stop Focus"
        case .translate: return "Translate Highlighted Text"
        }
    }

    var detail: String {
        switch self {
        case .hide: return "Gone at once, back the same way. Press it before you share your screen."
        case .summon: return "Void comes to your pointer."
        case .talk: return "Opens the talk box beside Void."
        case .note: return "A note or a reminder, without leaving the app you're in."
        case .dashboard: return "This window."
        case .focus: return "25 minutes, or stops the one running."
        case .translate: return "Highlight text in any app and press it, or press it first and then highlight: it's shown in English."
        }
    }

    var icon: String {
        switch self {
        case .hide: return "eye.slash"
        case .summon: return "wand.and.rays"
        case .talk: return "bubble.left.and.text.bubble.right"
        case .note: return "square.and.pencil"
        case .dashboard: return "macwindow"
        case .focus: return "timer"
        case .translate: return "character.bubble"
        }
    }

    var defaultCombo: KeyCombo? {
        switch self {
        case .hide: return .hideDefault
        case .translate: return KeyCombo(keyCode: UInt32(kVK_ANSI_T), mods: UInt32(controlKey | optionKey))
        default: return nil
        }
    }

    /// The number macOS hands back when it fires.
    var hotKeyID: UInt32 { UInt32((Self.allCases.firstIndex(of: self) ?? 0) + 1) }
}

/// The shortcuts you picked. Each is saved as [key code, modifiers], or [] once you clear it.
struct ShortcutStore {
    let d: UserDefaults
    init(_ d: UserDefaults = .standard) { self.d = d }

    private func key(_ a: ShortcutAction) -> String { "shortcut.\(a.rawValue)" }

    func combo(_ a: ShortcutAction) -> KeyCombo? {
        if let saved = d.array(forKey: key(a)) as? [Int] {
            return saved.count == 2 ? KeyCombo(keyCode: UInt32(saved[0]), mods: UInt32(saved[1])) : nil
        }
        // Hide used to be a switch: off meant no shortcut.
        if a == .hide, d.object(forKey: "hideShortcut") as? Bool == false { return nil }
        return a.defaultCombo
    }

    func set(_ a: ShortcutAction, _ c: KeyCombo?) {
        d.set(c.map { [Int($0.keyCode), Int($0.mods)] } ?? [], forKey: key(a))
        if a == .hide { d.removeObject(forKey: "hideShortcut") }
    }

    func reset() {
        for a in ShortcutAction.allCases { d.removeObject(forKey: key(a)) }
        d.removeObject(forKey: "hideShortcut")
    }

    var all: [ShortcutAction: KeyCombo] {
        var out: [ShortcutAction: KeyCombo] = [:]
        for a in ShortcutAction.allCases { if let c = combo(a) { out[a] = c } }
        return out
    }

    /// Whether anything differs from how Void starts.
    var isDefault: Bool { ShortcutAction.allCases.allSatisfy { combo($0) == $0.defaultCombo } }

    /// The other action that already uses `c`.
    func owner(of c: KeyCombo, except a: ShortcutAction) -> ShortcutAction? {
        ShortcutAction.allCases.first { $0 != a && combo($0) == c }
    }
}

/// Registers the shortcuts with macOS and says which one fired.
final class HotKeys {
    var onPress: ((ShortcutAction) -> Void)?
    private var refs: [ShortcutAction: EventHotKeyRef] = [:]
    /// The ones macOS refused.
    private(set) var failed: Set<ShortcutAction> = []
    private static var handlerInstalled = false
    private static weak var current: HotKeys?
    static let signature = OSType(0x566F_6964)   // 'Void'

    /// Registers exactly these, letting go of any others. (macOS doesn't say when another app uses the same keys:
    /// registering still succeeds.)
    func apply(_ combos: [ShortcutAction: KeyCombo]) {
        unregisterAll()
        Self.installHandler()
        Self.current = self
        for a in ShortcutAction.allCases {
            guard let c = combos[a] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: a.hotKeyID)
            let status = RegisterEventHotKey(c.keyCode, c.mods, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs[a] = ref } else {
                failed.insert(a)
                NSLog("Void: couldn't register \(c.label) for \(a.rawValue) (error \(status))")
                Diagnostics.note("macOS refused the \(a.title) shortcut \(c.label) (error \(status))")
            }
        }
    }

    func unregisterAll() {
        for r in refs.values { UnregisterEventHotKey(r) }
        refs = [:]
        failed = []
    }

    func isRegistered(_ a: ShortcutAction) -> Bool { refs[a] != nil }
    var registeredCount: Int { refs.count }

    /// Tests: hand the app the same event macOS sends for a press, so the installed handler runs.
    static func sendTestEvent(_ a: ShortcutAction) -> OSStatus {
        var ev: EventRef?
        var status = CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeNone), &ev)
        guard status == noErr, let ev else { return status }
        var id = EventHotKeyID(signature: signature, id: a.hotKeyID)
        SetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        status = SendEventToEventTarget(ev, GetApplicationEventTarget())
        ReleaseEvent(ev)
        return status
    }

    private static func installHandler() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                       MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard st == noErr, id.signature == HotKeys.signature,
                  let a = ShortcutAction.allCases.first(where: { $0.hotKeyID == id.id }) else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async {
                // Only a shortcut that's on: tests also send events for ones that aren't.
                guard let hk = HotKeys.current, hk.isRegistered(a) else { return }
                hk.onPress?(a)
            }
            return noErr
        }, 1, &spec, nil, nil)
    }
}
