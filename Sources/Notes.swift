import Cocoa
import EventKit

struct Note: Codable, Equatable {
    var id = UUID()
    var text: String
    var created = Date()
    var due: Date?
    var fired = false
    /// The matching reminder in Apple's Reminders app, when Void added one (notes saved before this have none).
    var appleID: String? = nil
}

/// Where reminders can also go: Apple's Reminders app, or a stand-in in tests (never the real one).
protocol ReminderStore: AnyObject {
    var authorized: Bool { get }
    func requestAccess(_ done: @escaping (Bool) -> Void)
    /// Adds a reminder with an alert at `due`; its identifier, or nil if it couldn't.
    func add(title: String, due: Date) -> String?
    /// Removes one Void added, unless you've already ticked it off.
    func remove(_ id: String)
}

/// Apple's Reminders, one way only: Void adds and removes the reminders it made, and never reads yours.
final class AppleReminders: ReminderStore {
    private let store = EKEventStore()

    var authorized: Bool {
        let s = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14.0, *) { return s == .fullAccess }
        return s == .authorized
    }

    func requestAccess(_ done: @escaping (Bool) -> Void) {
        let finish: (Bool) -> Void = { ok in DispatchQueue.main.async { done(ok) } }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToReminders { ok, _ in finish(ok) }
        } else {
            store.requestAccess(to: .reminder) { ok, _ in finish(ok) }
        }
    }

    func add(title: String, due: Date) -> String? {
        guard authorized, let list = store.defaultCalendarForNewReminders() else { return nil }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = list
        r.dueDateComponents = ReminderSync.components(due)
        r.addAlarm(EKAlarm(absoluteDate: due))
        do {
            try store.save(r, commit: true)
            return r.calendarItemIdentifier
        } catch {
            Diagnostics.note("couldn't add a reminder to Apple Reminders (\((error as NSError).domain) \((error as NSError).code))")
            return nil
        }
    }

    func remove(_ id: String) {
        guard authorized, let r = store.calendarItem(withIdentifier: id) as? EKReminder, !r.isCompleted else { return }
        try? store.remove(r, commit: true)
    }
}

enum ReminderSync {
    /// The due date as Reminders wants it: to the minute, in this calendar and time zone.
    static func components(_ d: Date, calendar: Calendar = .current) -> DateComponents {
        var c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: d)
        c.calendar = calendar
        c.timeZone = calendar.timeZone
        return c
    }
}

/// Notes and reminders Void holds for you, saved between launches.
final class NoteBook {
    static let shared = NoteBook()
    private let key = "notes.v1"
    private let d: UserDefaults
    private(set) var notes: [Note] = []
    /// Reminders (notes with a time) also go to Apple's Reminders app while this is on.
    var syncToReminders = false
    var reminders: ReminderStore?

    init(defaults: UserDefaults = .standard) {
        d = defaults
        if let data = d.data(forKey: key), let list = try? JSONDecoder().decode([Note].self, from: data) {
            notes = list
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(notes) { d.set(data, forKey: key) }
    }

    /// Every new note comes through here: one with a time also goes to Apple Reminders, if that's on.
    private func insert(_ note: Note) -> Note {
        var n = note
        if syncToReminders, let due = n.due, due > Date(), let id = reminders?.add(title: n.text, due: due) { n.appleID = id }
        notes.insert(n, at: 0)
        save()
        return n
    }

    private func forgetApple(_ n: Note) {
        if let id = n.appleID { reminders?.remove(id) }
    }

    /// Adds a note; "in 20 min: stretch" or "at 3pm: call mom" become reminders.
    @discardableResult
    /// A note with a time already worked out (Talk reads it from your words).
    func add(text: String, due: Date?) -> Note? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return insert(Note(text: t, due: due))
    }

    func add(_ raw: String, now: Date = Date()) -> Note? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let (text, due) = NoteBook.parse(trimmed, now: now)
        return insert(Note(text: text.isEmpty ? trimmed : text, due: due))
    }

    func remove(_ id: UUID) {
        notes.filter { $0.id == id }.forEach(forgetApple)
        notes.removeAll { $0.id == id }
        save()
    }

    func clear() {
        notes.forEach(forgetApple)
        notes.removeAll()
        save()
    }

    /// Reminders whose time has come; marks them as fired.
    func dueNow(_ now: Date = Date()) -> [Note] {
        var due: [Note] = []
        for i in notes.indices where !notes[i].fired {
            if let d = notes[i].due, d <= now {
                notes[i].fired = true
                due.append(notes[i])
            }
        }
        if !due.isEmpty { save() }
        return due
    }

    static func parse(_ s: String, now: Date) -> (String, Date?) {
        let lower = s.lowercased()
        let ns = s as NSString
        // in 20 min / in 2 hours / in 90 seconds
        if let re = try? NSRegularExpression(pattern: #"^\s*in\s+(\d+(?:\.\d+)?)\s*(s|sec|secs|seconds?|m|min|mins|minutes?|h|hr|hrs|hours?)\b\s*[:,\-–]?\s*(.*)$"#,
                                             options: [.caseInsensitive]),
           let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
            let amount = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let unit = ns.substring(with: m.range(at: 2)).lowercased()
            let secs = unit.hasPrefix("h") ? amount * 3600 : (unit.hasPrefix("s") ? amount : amount * 60)
            return (ns.substring(with: m.range(at: 3)), now.addingTimeInterval(secs))
        }
        // at 3pm / at 15:30 / at 9:05am
        if lower.hasPrefix("at "),
           let re = try? NSRegularExpression(pattern: #"^\s*at\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b\s*[:,\-–]?\s*(.*)$"#,
                                             options: [.caseInsensitive]),
           let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) {
            var hour = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let minute = m.range(at: 2).location != NSNotFound ? Int(ns.substring(with: m.range(at: 2))) ?? 0 : 0
            if m.range(at: 3).location != NSNotFound {
                let ampm = ns.substring(with: m.range(at: 3)).lowercased()
                if ampm == "pm" && hour < 12 { hour += 12 }
                if ampm == "am" && hour == 12 { hour = 0 }
            }
            guard hour < 24, minute < 60 else { return (s, nil) }
            let cal = Calendar.current
            var date = cal.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
            if date <= now { date = cal.date(byAdding: .day, value: 1, to: date) ?? date }
            return (ns.substring(with: m.range(at: 4)), date)
        }
        return (s, nil)
    }
}

/// A small text box that appears above Void for writing a note.
final class NotePanel: NSPanel, NSTextFieldDelegate {
    private let field = NSTextField()
    var onSubmit: ((String) -> Void)?

    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: 300, height: 44),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let box = NSVisualEffectView(frame: CGRect(x: 0, y: 0, width: 300, height: 44))
        box.material = .popover
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 12
        box.layer?.masksToBounds = true
        field.frame = CGRect(x: 12, y: 11, width: 276, height: 22)
        field.placeholderString = "Note, or \u{201C}in 20 min: stretch\u{201D}"
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont.systemFont(ofSize: 14)
        field.delegate = self
        field.target = self
        field.action = #selector(submit)
        box.addSubview(field)
        contentView = box
    }

    func show(above point: CGPoint) {
        field.stringValue = ""
        setFrameOrigin(CGPoint(x: point.x - 150, y: point.y + 8))
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
    }

    @objc private func submit() {
        let text = field.stringValue
        orderOut(nil)
        if !text.trimmingCharacters(in: .whitespaces).isEmpty { onSubmit?(text) }
    }

    override func cancelOperation(_ sender: Any?) { orderOut(nil) }
    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
}
