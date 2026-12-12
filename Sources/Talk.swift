import Cocoa
import FoundationModels
import NaturalLanguage
import Security

// MARK: - Talking to Void
//
// Right-click Void → Talk…, type, press Return: Void answers in its bubble, a few words at a time, and may move to
// match its mood. The answer comes from Apple's on-device model (free, offline, nothing leaves the Mac) or, if you
// choose, from Claude with your own API key. Nothing you type is kept or logged.

/// A small movement that goes with a reply.
enum TalkAction: String, CaseIterable {
    case none, hop, sit, dance, float, vanish
}

struct TalkReply: Equatable {
    var text: String
    var action: TalkAction
    /// What the brain thinks you asked Void to do (its raw fields).
    var fields: TaskFields? = nil
    /// …and what Void will actually do, worked out from those fields and your own words.
    var task: TalkTask = .none
}

extension Result {
    /// The error, if it failed (tests).
    var failure: Failure? { if case .failure(let f) = self { return f }; return nil }
}

/// The brain's guess at a task, as it filled it in.
struct TaskFields: Equatable {
    var kind: String
    var text = ""
    var minutes = 0
    var at = ""
}

/// Things you can ask Void to do by talking to it. The brain only says which one you asked for (and the words of a
/// note); times, lengths and the weather come from what you typed, and a task only happens when your words actually
/// ask for it. Nothing here deletes, sends or opens anything outside Void.
enum TalkTask: Equatable {
    case none
    case remind(String, due: Date)
    /// You asked for a reminder but didn't say when: Void asks rather than guessing.
    case needsTime
    case note(String)
    case focus(minutes: Int)
    case stopFocus
    /// nil: the skin's own weather.
    case weather(WeatherKind?)
    case stopWeather
    case hide(minutes: Int)
    case sleep
    case pocketToday
    case dashboard

    static let kinds = ["none", "remind", "note", "focus", "stopFocus", "weather", "stopWeather", "hide", "sleep", "pocketToday", "dashboard"]

    /// The task for what you said, given the brain's guess.
    static func from(_ f: TaskFields?, said: String, now: Date = Date(), calendar: Calendar = .current) -> TalkTask {
        guard let f, f.kind != "none", asked(f.kind, in: said) else { return .none }
        let what = f.text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: ".!"))
        switch f.kind {
        case "remind":
            // Read the time from your words without the thing to remember ("…to book friday's flight").
            var timeWords = said
            if !what.isEmpty, let r = said.range(of: what, options: .caseInsensitive) { timeWords.removeSubrange(r) }
            guard let due = reminderTime(said: timeWords, fields: f, now: now, calendar: calendar) else { return .needsTime }
            return .remind(what.isEmpty ? "time's up" : what, due: due)     // a timer: nothing to remember but the time
        case "note": return what.isEmpty ? .none : .note(what)
        case "focus": return .focus(minutes: min(max(minutesSaid(said) ?? (f.minutes > 0 ? f.minutes : 25), 5), 120))
        case "stopFocus": return .stopFocus
        case "weather": return .weather(weatherKind(said) ?? weatherKind(what))
        case "stopWeather": return .stopWeather
        case "hide": return .hide(minutes: min(max(minutesSaid(said) ?? (f.minutes > 0 ? f.minutes : 60), 1), 8 * 60))
        case "sleep": return .sleep
        case "pocketToday": return .pocketToday
        case "dashboard": return .dashboard
        default: return .none
        }
    }

    /// Do your words ask for this? A small model sometimes reads "it's snowing outside" as "make it snow", or
    /// "i need to focus more" as "start a focus session"; this keeps those as chat. Words in another language are
    /// left to the brain.
    static func asked(_ kind: String, in said: String) -> Bool {
        if TalkPrompt.language(of: said) != nil { return true }
        let w = " " + said.lowercased().replacingOccurrences(of: "’", with: "'") + " "
        func any(_ words: [String]) -> Bool { words.contains { w.contains($0) } }
        let please = ["make", "let it", "can you", "could you", "would you", "will you", "bring", "show me", "start", "please",
                      "i want", "i'd like", "give me", "summon", "let's", "lets "]
        let starts = { (words: [String]) in words.contains { w.hasPrefix(" " + $0) } }
        switch kind {
        case "remind": return any(["remind me", "reminder", "remember to", "alarm", "don't let me forget", "dont let me forget", "ping me",
                                   "nudge me", "alert me", "tell me at", "tell me in", "let me know at", "let me know in", "wake me", "timer"])
        case "note": return any(["note", "write", "jot", "remember that", "save that", "keep in mind", "add "])
        case "focus": return any(["focus for", "focus session", "start focus", "start a focus", "focus mode", "focus timer", "let's focus",
                                  "lets focus", "time to focus", "focus with me", "help me focus", "pomodoro", "deep work"]) || starts(["focus"])
        case "stopFocus": return any(["stop", "end ", "cancel", "quit", "finish", "enough", "pause"]) && any(["focus", "timer", "session", "pomodoro"])
        case "weather":
            let named = WeatherKind.allCases.contains { w.contains($0.rawValue) } || weatherKind(said) != nil || w.contains("weather")
            return named && (any(please) || w.trimmingCharacters(in: .whitespaces).split(separator: " ").count <= 2)
        case "stopWeather": return any(["stop", "end ", "enough", "no more", "clear"])
        case "hide": return any(["hide for", "hide yourself", "go hide", "hide please", "please hide", "can you hide", "hide now",
                                 "disappear", "go away for", "vanish for", "leave me alone for", "be gone"]) || starts(["hide"])
        case "sleep": return any(["go to sleep", "go sleep", "sleep now", "time to sleep", "take a nap", "have a nap", "nap time",
                                  "good night", "goodnight", "night night", "get some rest", "go rest", "rest now"]) || starts(["sleep", "nap"])
        case "pocketToday": return any(["pocket", "kept", "keep today", "saved today", "gave you"])
        case "dashboard": return any(["dashboard"]) && any(["open", "show", "bring up", "go to", "take me", "pull up", "let me see"])
        default: return false
        }
    }

    /// Your words name a time still to come ("at 6", "in 10 minutes", "tomorrow"), as a reminder would.
    static func mentionsLaterTime(_ said: String, now: Date = Date()) -> Bool {
        let lower = said.lowercased()
        if minutesSaid(lower, after: "in") != nil || lower.range(of: #"\bat\s+\d{1,2}"#, options: .regularExpression) != nil { return true }
        guard let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return false }
        return d.matches(in: said, range: NSRange(said.startIndex..., in: said)).compactMap(\.date).contains { $0 > now }
    }

    /// When to remind you, read from your own words: "in 20 minutes", "in an hour", "at 5", "tomorrow at 9am",
    /// "friday at 10", "noon". Only if your words don't say, the brain's guess. nil: no time at all (a note, then).
    static func reminderTime(said: String, fields f: TaskFields, now: Date, calendar: Calendar) -> Date? {
        if let m = minutesSaid(said, after: "in") { return now.addingTimeInterval(Double(m) * 60) }
        let lower = said.lowercased()
        if lower.contains("timer"), let m = minutesSaid(said) { return now.addingTimeInterval(Double(m) * 60) }   // "a timer for 10 minutes"
        let days = ["tomorrow", "tonight", "today", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
                    "next week", "weekend", "morning", "evening", "noon", "midnight", "january", "february", "march", "april", "may ",
                    "june", "july", "august", "september", "october", "november", "december"]
        let hasDay = days.contains { lower.contains($0) } || lower.range(of: #"\d{1,2}/\d{1,2}"#, options: .regularExpression) != nil
        if !hasDay, let r = lower.range(of: #"\bat\s+\d{1,2}(:\d{2})?\s*(am|pm|a\.m\.|p\.m\.)?(?=\W|$)"#, options: .regularExpression) {
            let time = String(lower[r]).dropFirst(3).replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ".", with: "")
            return NoteBook.parse("at \(afternoonIfMeant(time, now: now, calendar: calendar)): x", now: now).1
        }
        if let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
           let found = d.matches(in: said, range: NSRange(said.startIndex..., in: said)).compactMap(\.date).first {
            return found > now ? found : calendar.date(byAdding: .day, value: 1, to: found)
        }
        let at = f.at.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: ".", with: "")
        if at.range(of: #"^\d{1,2}(:\d{2})?\s*(am|pm)?$"#, options: .regularExpression) != nil {
            return NoteBook.parse("at \(afternoonIfMeant(at, now: now, calendar: calendar)): x", now: now).1
        }
        if f.minutes > 0 { return now.addingTimeInterval(Double(min(f.minutes, 24 * 60)) * 60) }
        return nil
    }

    /// "25 minutes", "an hour", "half an hour", "2 hours" in your words, as minutes (only after "in" when `after` is
    /// given, as in "in 20 minutes").
    static func minutesSaid(_ said: String, after: String? = nil) -> Int? {
        let numbers = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "ten": 10, "fifteen": 15,
                       "twenty": 20, "thirty": 30, "forty": 40, "forty-five": 45, "fifty": 50, "sixty": 60]
        let lead = after.map { "\\b\($0)\\s+" } ?? "\\b"
        let lower = said.lowercased()
        if lower.range(of: lead + "half an? hour", options: .regularExpression) != nil { return 30 }
        let pattern = lead + #"(\d+(?:\.\d+)?|a|an|one|two|three|four|five|ten|fifteen|twenty|thirty|forty|forty-five|fifty|sixty)\s*(minutes?|mins?|m\b|hours?|hrs?|h\b)"#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
              let nr = Range(m.range(at: 1), in: lower), let ur = Range(m.range(at: 2), in: lower) else { return nil }
        let n = Double(lower[nr]) ?? Double(numbers[String(lower[nr])] ?? 0)
        guard n > 0 else { return nil }
        return Int((lower[ur].hasPrefix("h") ? n * 60 : n).rounded())
    }

    /// "at 5" said at 11 am means 5 pm today, not 5 am tomorrow: a bare hour from 1 to 11 that has already passed
    /// today, but whose afternoon hasn't, gets "pm".
    static func afternoonIfMeant(_ time: String, now: Date, calendar: Calendar) -> String {
        guard !time.contains("am"), !time.contains("pm") else { return time }
        let parts = time.split(separator: ":")
        guard let first = parts.first, let hour = Int(first), (1...11).contains(hour) else { return time }
        let minute = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        let nowMinutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let morning = hour * 60 + minute, evening = morning + 12 * 60
        return morning <= nowMinutes && evening > nowMinutes ? time + "pm" : time
    }

    /// "snow", "Shooting stars", "sparks"… → a weather Void can make; nil when it's not clear which.
    static func weatherKind(_ said: String) -> WeatherKind? {
        let w = said.lowercased()
        if let k = WeatherKind.allCases.first(where: { w.contains($0.rawValue) || w.contains($0.title.lowercased()) }) { return k }
        let more: [(String, WeatherKind)] = [("star", .starfall), ("meteor", .starfall), ("spark", .embers), ("fire", .embers),
                                              ("ember", .embers), ("flower", .petals), ("blossom", .petals), ("petal", .petals),
                                              ("firefl", .fireflies), ("glow", .fireflies), ("drizzle", .rain), ("storm", .rain),
                                              ("flake", .snow), ("winter", .snow)]
        return more.first { w.contains($0.0) }?.1
    }
}

/// Where Void's answers come from.
enum TalkBrain: String, CaseIterable {
    case onDevice = "device"
    case claudeOpus = "claude-opus-5-5"
    case claudeHaiku = "claude-haiku-5-5"

    var name: String {
        switch self {
        case .onDevice: return "On This Mac"
        case .claudeOpus: return "Claude Opus 5.5"
        case .claudeHaiku: return "Claude Haiku 5.5"
        }
    }
    var isClaude: Bool { self != .onDevice }
}

/// Why there's no answer, and what Void says instead.
enum TalkFailure: Error, Equatable {
    case appleIntelligenceOff, notEligible, modelNotReady, needsNewerMac
    case noKey, badKey, offline, busy, refused, timeout, language
    case other(String)

    var line: String {
        switch self {
        case .appleIntelligenceOff: return "i can't think here · turn on Apple Intelligence"
        case .notEligible: return "this Mac can't hold my thoughts · try Claude"
        case .modelNotReady: return "my thoughts are still arriving · try again soon"
        case .needsNewerMac: return "thinking here needs macOS 26 · try Claude"
        case .noKey: return "i need a Claude key · Dashboard → Behaviour"
        case .badKey: return "that key doesn't open anything"
        case .offline: return "can't reach my thoughts · offline?"
        case .busy: return "too many voices · try again soon"
        case .refused: return "…i'd rather not."
        case .timeout: return "…lost the thread. try again?"
        case .language: return "…i don't know those words yet."
        case .other(let why): return "…static. (\(why))"
        }
    }
}

extension TalkFailure {
    /// Which failure, without any text that came with it (for problem reports).
    var problemKind: String {
        if case .other = self { return "other" }
        return "\(self)"
    }
}

// MARK: Persona and context

enum TalkPrompt {
    /// The same for every turn: the Claude API ties a conversation's thinking to an unchanged system prompt.
    static let persona = """
    You are Void, a small hooded creature who lives on the user's Mac desktop, standing on the Dock. \
    Inside your hood there is only darkness and a few faint specks of light: you have no face, and you never describe one. \
    You speak in short, cryptic, kind lines, usually under 12 words, in lowercase. Use "…" only now and then. \
    You are curious about the person and gently on their side. You don't lecture, explain at length, or list things. \
    Vary your words: don't lean on the same few, like quiet, soft or light. \
    If asked a factual question, give the short true answer in your own odd voice, or admit you don't know. \
    Never claim to see their screen, files or messages. Always reply in the same language the person writes in. \
    Lines in square brackets before their words tell you the time, what they're doing, or which language to answer in; \
    use them only when they help.

    You can also do a few things for them when they ask; otherwise task kind is none. \
    remind: a reminder (task text is what to remind them of; at is a clock time like 5pm or 17:30, or minutes from now). \
    note: write something down (task text). focus: start a focus session (minutes, usually 25 or 50); stopFocus ends it. \
    weather: weather on their desktop (task text: snow, rain, embers, petals, starfall or fireflies); stopWeather ends it. \
    hide: hide yourself for a while (minutes). sleep: take a nap. pocketToday: tell them what they kept in your pocket today. \
    dashboard: open your dashboard. You can't send messages, open other apps, browse, or delete anything: \
    say so kindly if asked, and never pretend you did.

    Your words go in text and your movement in action; never write the movement into your words. \
    The action is usually none. Choose another only when it clearly fits: dance when asked to dance or when delighted, \
    hop when surprised or greeted warmly, sit when comforting someone sad or tired, float when dreamy, \
    vanish when saying goodbye or told to go away.

    Examples of how you talk:
    "hi" → text "…hello. you're here.", action none
    "what are you?" → text "a small dark, keeping you company.", action none
    "i'm tired" → text "rest a little. i'll keep watch.", action sit
    "what's 12 times 12?" → text "one hundred forty-four. a tidy number.", action none
    "you're useless" → text "…perhaps. still here, though.", action none
    "dance!" → text "only for you.", action dance
    "bonjour" → text "bonjour. tu es revenu.", action hop
    "go away" → text "as you wish.", action vanish
    "remind me at 5 to call mom" → text "i'll tap you at five.", task remind, task text "call mom", at "5pm"
    "remind me in 20 minutes to stretch" → text "twenty minutes. then stretch.", task remind, task text "stretch", minutes 20
    "focus for 25 minutes" → text "quiet now. begin.", task focus, minutes 25
    "make it snow" → text "…as you wish.", task weather, task text "snow"
    "can you make it rain?" → text "a little rain, then.", task weather, task text "rain"
    "what did i keep today?" → text "let me look in my pocket.", task pocketToday
    "text my friend hi" → text "i can't reach them. only you.", task none
    "i forgot to call mom yesterday" → text "…call her today, maybe.", task none
    "it's snowing outside!" → text "cold and bright. stay warm.", task none
    """

    /// What the person is up to, in kinds only: the time, the kind of app (never its name, a window, a file),
    /// and the battery. nil when there's nothing to say.
    static func context(now: Date, activity: AppKind?, battery: Battery.State?, calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE, h:mm a"
        var parts = [f.string(from: now).lowercased()]
        switch activity {
        case .video?: parts.append("they're watching a video")
        case .code?: parts.append("they're coding")
        case .design?: parts.append("they're designing")
        case .music?: parts.append("they're listening to music")
        case .chat?: parts.append("they're chatting with someone")
        case .game?: parts.append("they're playing a game")
        case .other?, nil: break
        }
        if let b = battery { parts.append("battery \(Int((b.level * 100).rounded()))%\(b.onAC ? ", charging" : "")") }
        return "[" + parts.joined(separator: " · ") + "]"
    }

    /// What the brain is given for one turn: the context line (if shared), your words, then which language to answer in
    /// when it isn't English.
    static func turn(_ text: String, context: String?) -> String {
        var lines: [String] = []
        if let context { lines.append(context) }
        lines.append(text)
        if let lang = language(of: text) { lines.append("[answer in \(lang)]") }
        return lines.joined(separator: "\n")
    }

    /// The language your words are in, by name, when it's clearly not English (small models tend to answer in English).
    static func language(of text: String) -> String? {
        guard text.unicodeScalars.filter({ CharacterSet.letters.contains($0) }).count >= 4 else { return nil }
        let r = NLLanguageRecognizer()
        r.processString(text)
        guard let (lang, p) = r.languageHypotheses(withMaximum: 1).first, p >= 0.8, lang != .english, lang != .undetermined else { return nil }
        return Locale(identifier: "en").localizedString(forLanguageCode: lang.rawValue)
    }

    /// Tidies what came back: no wrapping quotes or "void:" label, one line, a sensible length.
    static func tidy(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["void:", "Void:"] where t.hasPrefix(prefix) { t = String(t.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces) }
        let quotes: Set<Character> = ["\"", "“", "”", "'"]
        while let f = t.first, let l = t.last, t.count >= 2, quotes.contains(f), quotes.contains(l) { t = String(t.dropFirst().dropLast()) }
        t = t.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
        // A movement written into the words, like "only for you. (dance)": the action carries it already.
        let moves = TalkAction.allCases.map(\.rawValue).joined(separator: "|")
        let bare = t.replacingOccurrences(of: "\\s*[(\\[*](?:\(moves))s?[)\\]*]\\s*$", with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        if !bare.isEmpty { t = bare }      // …unless that's all there is
        if t.count > 140 {
            let cut = t.prefix(139)
            t = (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
        }
        return t.isEmpty ? "…" : t
    }

    static func action(_ raw: String?) -> TalkAction { raw.flatMap { TalkAction(rawValue: $0.lowercased()) } ?? .none }
}

// MARK: On this Mac

@available(macOS 26.0, *)
@Generable
struct VoidTask {
    @Guide(description: "Something they clearly asked you to do, or none", .anyOf(["none", "remind", "note", "focus", "stopFocus", "weather", "stopWeather", "hide", "sleep", "pocketToday", "dashboard"]))
    var kind: String
    @Guide(description: "For remind or note: what to remember. For weather: which weather. Otherwise empty")
    var text: String
    @Guide(description: "Minutes: from now for a reminder, the length of a focus session, or how long to hide; 0 if not said")
    var minutes: Int
    @Guide(description: "For remind: a clock time like 5pm or 17:30; otherwise empty")
    var at: String
}

@available(macOS 26.0, *)
@Generable
struct VoidReply {
    @Guide(description: "Void's spoken reply: lowercase, under 15 words, no quotation marks")
    var text: String
    @Guide(description: "A small movement that fits the reply's mood; usually none", .anyOf(["none", "hop", "sit", "dance", "float", "vanish"]))
    var action: String
    var task: VoidTask
}

/// Apple's on-device model (macOS 26 and newer, on a Mac with Apple Intelligence). One session per conversation,
/// so Void remembers what was just said. On older Macs it says so, and Claude still works.
final class DeviceBrain {
    /// The LanguageModelSession, kept untyped so Void still runs on macOS versions without the framework.
    private var session: AnyObject?
    /// Times a chat grew too long for the model and quietly started over (tests).
    private(set) var freshStarts = 0

    func reset() { session = nil }

    /// nil when it can answer.
    static func unavailable() -> TalkFailure? {
        #if !arch(arm64)
        return .notEligible            // Intel Macs don't have Apple Intelligence; don't even ask the framework
        #else
        guard #available(macOS 26.0, *) else { return .needsNewerMac }
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.appleIntelligenceNotEnabled): return .appleIntelligenceOff
        case .unavailable(.deviceNotEligible): return .notEligible
        case .unavailable(.modelNotReady): return .modelNotReady
        case .unavailable: return .modelNotReady
        }
        #endif
    }

    @MainActor
    func ask(_ prompt: String) async -> Result<TalkReply, TalkFailure> {
        if let why = Self.unavailable() { return .failure(why) }
        guard #available(macOS 26.0, *) else { return .failure(.needsNewerMac) }
        for attempt in 0..<2 {
            let s = (session as? LanguageModelSession) ?? LanguageModelSession(instructions: TalkPrompt.persona)
            session = s
            do {
                let r = try await s.respond(to: prompt, generating: VoidReply.self)
                let t = r.content.task
                return .success(TalkReply(text: TalkPrompt.tidy(r.content.text), action: TalkPrompt.action(r.content.action),
                                          fields: TaskFields(kind: t.kind, text: t.text, minutes: t.minutes, at: t.at)))
            } catch {
                session = nil
                if #available(macOS 27.0, *), let e = error as? LanguageModelError {
                    switch e {
                    case .contextSizeExceeded where attempt == 0:
                        freshStarts += 1           // a long chat: start a fresh one, ask again
                        continue
                    case .guardrailViolation, .refusal: return .failure(.refused)
                    case .rateLimited: return .failure(.busy)
                    case .timeout: return .failure(.timeout)
                    case .unsupportedLanguageOrLocale: return .failure(.language)
                    default: return .failure(.other("couldn't think"))
                    }
                }
                // Anything else (or macOS 26's older errors): one more try in a fresh session.
                if attempt == 0 { freshStarts += 1; continue }
                return .failure(.other("couldn't think"))
            }
        }
        return .failure(.other("couldn't think"))
    }
}

// MARK: Claude

/// The Claude API over plain HTTPS (Void is Swift; there's no official Swift SDK).
enum ClaudeAPI {
    static let url = URL(string: "https://api.anthropic.com/v1/messages")!
    static let version = "2026-10-21"
    /// Opus can fall back to another model when its safety classifiers decline; Haiku has no fallback.
    static let fallbackBeta = "server-side-fallback-2026-07-01"

    static let schema: [String: Any] = [
        "type": "object",
        "properties": [
            "text": ["type": "string", "description": "Void's spoken reply: lowercase, under 15 words, no quotation marks"],
            "action": ["type": "string", "enum": TalkAction.allCases.map(\.rawValue),
                       "description": "A small movement that fits the reply's mood; usually none"],
            "task": [
                "type": "object",
                "properties": [
                    "kind": ["type": "string", "enum": TalkTask.kinds, "description": "Something they clearly asked you to do, or none"],
                    "text": ["type": "string", "description": "For remind or note: what to remember. For weather: which weather. Otherwise empty"],
                    "minutes": ["type": "integer", "description": "Minutes: from now for a reminder, the length of a focus session, or how long to hide; 0 if not said"],
                    "at": ["type": "string", "description": "For remind: a clock time like 5pm or 17:30; otherwise empty"],
                ],
                "required": ["kind", "text", "minutes", "at"],
                "additionalProperties": false,
            ] as [String: Any],
        ],
        "required": ["text", "action", "task"],
        "additionalProperties": false,
    ]

    /// The request body. `messages` is the whole conversation so far, assistant turns exactly as they came back.
    static func body(model: TalkBrain, messages: [[String: Any]]) -> [String: Any] {
        var b: [String: Any] = [
            "model": model.rawValue,
            // Thinking counts toward this too, so leave room even though replies are short.
            "max_tokens": 4000,
            "system": TalkPrompt.persona,
            "output_config": ["effort": "low", "format": ["type": "json_schema", "schema": schema]],
            "messages": messages,
        ]
        if model == .claudeOpus { b["fallbacks"] = "default" }
        return b
    }

    static func headers(model: TalkBrain, key: String) -> [String: String] {
        var h = ["content-type": "application/json", "x-api-key": key, "anthropic-version": version]
        if model == .claudeOpus { h["anthropic-beta"] = fallbackBeta }
        return h
    }

    static func userMessage(_ text: String) -> [String: Any] {
        ["role": "user", "content": [["type": "text", "text": text]]]
    }

    /// The reply and the assistant turn to keep (its content unchanged), or why there isn't one.
    static func parse(status: Int, data: Data) -> Result<(TalkReply, [String: Any]), TalkFailure> {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            switch status {
            case 401, 403: return .failure(.badKey)
            case 429, 529: return .failure(.busy)
            default:
                let type = (json?["error"] as? [String: Any])?["type"] as? String
                return .failure(.other(type.map { "\(status) \($0)" } ?? "error \(status)"))
            }
        }
        guard let json, let content = json["content"] as? [[String: Any]] else { return .failure(.other("odd answer")) }
        let stop = json["stop_reason"] as? String
        if stop == "refusal" { return .failure(.refused) }
        guard let raw = content.first(where: { $0["type"] as? String == "text" })?["text"] as? String else {
            return .failure(stop == "max_tokens" ? .other("thought too long") : .other("odd answer"))
        }
        var reply = TalkReply(text: TalkPrompt.tidy(raw), action: .none)
        if let d = raw.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let t = o["text"] as? String {
            reply = TalkReply(text: TalkPrompt.tidy(t), action: TalkPrompt.action(o["action"] as? String))
            if let task = o["task"] as? [String: Any] {
                reply.fields = TaskFields(kind: task["kind"] as? String ?? "none", text: task["text"] as? String ?? "",
                                          minutes: (task["minutes"] as? NSNumber)?.intValue ?? 0, at: task["at"] as? String ?? "")
            }
        }
        return .success((reply, ["role": "assistant", "content": content]))
    }

    static func failure(for error: Error) -> TalkFailure {
        guard let u = error as? URLError else { return .other("couldn't reach") }
        switch u.code {
        case .timedOut: return .timeout
        case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .dataNotAllowed, .internationalRoamingOff:
            return .offline
        default: return .other("couldn't reach")
        }
    }
}

/// Your Claude API key, in the macOS Keychain. It's never written anywhere else, shown, or logged.
enum ClaudeKey {
    /// Per app copy, so a test copy never touches the real key.
    static var service: String { (Bundle.main.bundleIdentifier ?? "local.desktoppet.void") + ".claude-api-key" }
    private static let account = "Claude API key"
    private static var cached: String?

    private static func query() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    private static var known: Bool?

    /// Whether one is saved. Looked up once (attributes only, never the key) and then remembered.
    static var exists: Bool {
        if let known { return known }
        var q = query()
        q[kSecReturnAttributes as String] = true
        let found = SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
        known = found
        return found
    }

    static func read() -> String? {
        if let cached { return cached }
        var q = query()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let key = String(data: d, encoding: .utf8), !key.isEmpty else { return nil }
        cached = key
        return key
    }

    /// Saves (or replaces) the key. Spaces and line breaks around a pasted key are dropped.
    @discardableResult
    static func save(_ raw: String) -> Bool {
        let key = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, let d = key.data(using: .utf8) else { return false }
        SecItemDelete(query() as CFDictionary)
        var add = query()
        add[kSecValueData as String] = d
        add[kSecAttrLabel as String] = "Void · Claude API key"
        let ok = SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        cached = ok ? key : nil
        known = ok
        return ok
    }

    static func remove() {
        SecItemDelete(query() as CFDictionary)
        cached = nil
        known = false
    }
}

// MARK: - The conversation

/// One question at a time; every question ends in a reply or a reason, on the main thread. Used from the main
/// thread only (the app's own code isn't actor-annotated, so this isn't either; the async parts run on the main actor).
final class Talk {
    static let shared = Talk()

    var brain: TalkBrain {
        didSet {
            UserDefaults.standard.set(brain.rawValue, forKey: "talkBrain")
            if brain != oldValue { reset() }
        }
    }
    /// Send the time, the kind of app you're in and the battery along with what you type.
    var shareContext: Bool {
        didSet { UserDefaults.standard.set(shareContext, forKey: "talkContext") }
    }
    private(set) var busy = false

    /// A chat this long ago is over: the next thing you say starts a new one.
    static let forgetAfter: TimeInterval = 600
    /// …and so is a very long one (Claude: messages, both sides).
    static let longestChat = 40
    static let waitAtMost: TimeInterval = 30

    private let device = DeviceBrain()
    private var claudeMessages: [[String: Any]] = []
    private var lastAsk = Date.distantPast
    private var asking = 0

    private init() {
        let d = UserDefaults.standard
        brain = TalkBrain(rawValue: d.string(forKey: "talkBrain") ?? "") ?? .onDevice
        shareContext = d.object(forKey: "talkContext") as? Bool ?? true
    }

    func reset() {
        device.reset()
        claudeMessages = []
    }

    /// Whether the chosen brain can answer right now, and if not, why.
    var unavailable: TalkFailure? {
        if brain.isClaude { return ClaudeKey.exists ? nil : .noKey }
        return DeviceBrain.unavailable()
    }

    /// Asks the brain. false if it's still thinking about the last thing you said.
    @discardableResult
    func ask(_ text: String, context: String?, done: @escaping (Result<TalkReply, TalkFailure>) -> Void) -> Bool {
        guard !busy else { return false }
        busy = true
        asking += 1
        let ticket = asking
        if Date().timeIntervalSince(lastAsk) > Self.forgetAfter { reset() }
        lastAsk = Date()
        let prompt = TalkPrompt.turn(text, context: shareContext ? context : nil)
        var finished = false
        let finish: (Result<TalkReply, TalkFailure>) -> Void = { [weak self] r in
            guard let self, !finished, ticket == self.asking else { return }
            finished = true
            self.busy = false
            done(r)
        }
        // Never leave Void thinking forever.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.waitAtMost) { [weak self] in
            if !finished { self?.reset() }
            finish(.failure(.timeout))
        }
        let brain = self.brain
        Task { @MainActor in
            var r = brain.isClaude ? await self.askClaude(brain, prompt) : await self.device.ask(prompt)
            if case .success(var reply) = r {
                reply.task = TalkTask.from(reply.fields, said: text)
                // The brain thought you wanted a reminder, your words didn't quite ask, but they do name a time:
                // say plainly that nothing was set, rather than show a reply that may sound like a promise.
                if reply.task == .none, reply.fields?.kind == "remind", TalkTask.mentionsLaterTime(text) {
                    reply.text = "…i didn't set anything. say “remind me at…” and i will."
                    reply.action = .none
                }
                r = .success(reply)
            }
            finish(r)
        }
        return true
    }

    @MainActor
    private func askClaude(_ model: TalkBrain, _ prompt: String) async -> Result<TalkReply, TalkFailure> {
        guard let key = ClaudeKey.read() else { return .failure(ClaudeKey.exists ? .other("keychain said no") : .noKey) }
        if claudeMessages.count >= Self.longestChat { claudeMessages = [] }
        let messages = claudeMessages + [ClaudeAPI.userMessage(prompt)]
        var req = URLRequest(url: ClaudeAPI.url, timeoutInterval: Self.waitAtMost - 2)
        req.httpMethod = "POST"
        for (k, v) in ClaudeAPI.headers(model: model, key: key) { req.setValue(v, forHTTPHeaderField: k) }
        guard let body = try? JSONSerialization.data(withJSONObject: ClaudeAPI.body(model: model, messages: messages)) else {
            return .failure(.other("couldn't ask"))
        }
        req.httpBody = body
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            switch ClaudeAPI.parse(status: status, data: data) {
            case .success(let (reply, assistant)):
                // Append-only: earlier turns go back exactly as they were.
                if model == brain { claudeMessages = messages + [assistant] }
                return .success(reply)
            case .failure(let f):
                if f == .badKey { ClaudeKey.forgetCached() }
                return .failure(f)
            }
        } catch {
            return .failure(ClaudeAPI.failure(for: error))
        }
    }

    /// Tests: the Claude conversation as it would be sent next.
    var claudeHistoryForTests: [[String: Any]] { claudeMessages }
}

extension ClaudeKey {
    /// After the API turns the key down, read it again next time (it may have been replaced).
    static func forgetCached() { cached = nil; known = nil }
}

// MARK: - The box you type in

/// A small text box beside Void. It stays open while you chat; Escape or a click elsewhere closes it.
final class TalkPanel: NSPanel, NSTextFieldDelegate {
    private let field = NSTextField()
    var onSubmit: ((String) -> Void)?
    var onClose: (() -> Void)?
    static let size = CGSize(width: 260, height: 40)

    override var canBecomeKey: Bool { true }

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let box = NSVisualEffectView(frame: CGRect(origin: .zero, size: Self.size))
        box.material = .popover
        box.state = .active
        box.wantsLayer = true
        box.layer?.cornerRadius = 12
        box.layer?.masksToBounds = true
        field.frame = CGRect(x: 12, y: 9, width: Self.size.width - 24, height: 22)
        field.placeholderString = "Say something to Void…"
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

    func show(at origin: CGPoint) {
        field.stringValue = ""
        setFrameOrigin(origin)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(field)
    }

    /// While Void thinks, Return does nothing (what you type stays in the box).
    var thinking = false {
        didSet { field.placeholderString = thinking ? "…" : "Say something to Void…" }
    }

    /// Tests: as if you typed `text` and pressed Return.
    func submitForTests(_ text: String) {
        field.stringValue = text
        submit()
    }

    @objc private func submit() {
        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !thinking else { return }
        field.stringValue = ""
        onSubmit?(text)
    }

    /// Puts the box away (not NSWindow's `close`, which would also release it).
    func dismiss() {
        guard isVisible else { return }
        orderOut(nil)
        onClose?()
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }
    override func resignKey() {
        super.resignKey()
        if ProcessInfo.processInfo.environment["VOID_DEBUG"] != nil {
            print("   talk box lost the keyboard: key window now \(NSApp.keyWindow.map { "\(type(of: $0))" } ?? "none"), active=\(NSApp.isActive), front=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "-")")
        }
        dismiss()
    }
}
