import Cocoa
import SwiftUI
import NaturalLanguage
import Translation
import FoundationModels
import ApplicationServices

// MARK: - Translate what you highlight
// Highlight text in any app and press the Translate shortcut, or press it first and then highlight: Void reads the
// highlighted text (this needs macOS's Accessibility permission) and shows it in English beside the pointer.
// A language Apple's translation has downloaded on this Mac is translated on the Mac. Text in English letters (Spanish,
// say, or Hindi typed that way) can't be told apart reliably by its letters, so Apple Intelligence's model reads it
// instead, when it's on. Anything the Mac can't do goes to Claude with your own key (then the text goes to Anthropic).
// Nothing is kept.

enum TranslateText {
    static let maxLength = 2000

    /// Trimmed, no more than two line breaks in a row, at most 2,000 characters.
    static func clean(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        while t.contains("\n\n\n") { t = t.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        return String(t.prefix(maxLength))
    }

    /// The language it's written in (a code like "es"), if it can tell.
    static func language(of text: String) -> String? {
        let r = NLLanguageRecognizer()
        r.processString(text)
        guard let l = r.dominantLanguage, l != .undetermined else { return nil }
        return l.rawValue
    }

    /// "Spanish", for a code like "es".
    static func name(_ code: String?) -> String? {
        guard let code else { return nil }
        return Locale(identifier: "en").localizedString(forLanguageCode: code)
    }

    /// Written only in Latin letters (with accents), like English, Spanish or Hindi typed on an English keyboard.
    static func isLatin(_ text: String) -> Bool {
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        return !letters.isEmpty && letters.allSatisfy { $0.value < 0x250 || (0x1E00...0x1EFF).contains($0.value) }
    }

    /// Everyday Hindi and Malayalam words as people type them in English letters. Short words other languages
    /// share (ka, ko, se, to, main, the) are left out, and it takes two different ones to count.
    static let hindiWords: Set<String> = [
        "hai", "hain", "nahi", "nahin", "nhi", "kya", "kyun", "kyu", "kyon", "kyunki", "mujhe", "mujhko", "tujhe", "tumhe",
        "tumko", "tum", "tumhara", "tumhari", "aap", "apko", "aapko", "apne", "apna", "apni", "aapka", "aapki", "mera",
        "meri", "mere", "mene", "maine", "humari", "humara", "hamara", "hamari", "humko", "yeh", "woh", "kuch",
        "bahut", "bohat", "bohot", "accha", "acha", "achha", "theek", "thik", "karo", "karna", "karenge", "karega",
        "karegi", "kiya", "kiye", "raha", "rahi", "rahe", "tha", "thi", "hoga", "hogi", "hona", "hua", "hui", "toh",
        "bhi", "lekin", "magar", "aur", "mein", "bhai", "yaar", "chahiye", "pani", "kaise", "kaisa", "kaisi", "kahan",
        "kaun", "abhi", "phir", "sirf", "matlab", "samajh", "samjho", "samjhao", "maaf", "galat", "sahi", "dekho",
        "bolo", "diya", "diye", "liya", "liye", "gaya", "gayi", "gaye", "aaya", "aayi", "aaye", "haan", "kisi", "koi",
        "sabko", "wala", "wali", "wale", "zyada", "jyada", "paise", "ghar", "dost", "khana", "batao", "chalo", "ruko",
        "suno", "kar", "kal", "sonch", "soch",
    ]
    static let malayalamWords: Set<String> = [
        "ente", "njan", "ningal", "ninte", "avan", "aval", "enthu", "entha", "enthanu", "aanu", "alla", "illa", "undu",
        "evide", "ivide", "avide", "eppo", "eppol", "ippo", "ennu", "kollam", "sheri", "pinne", "onnum", "ariyilla",
        "venam", "venda", "cheyyu", "cheyyunnu", "cheyyan", "poyi", "vannu", "varum", "varilla", "naale", "innu", "aano",
        "chetta", "chechi", "mone", "nalla", "valare", "ishtam", "kazhicho", "paranju", "parayu", "nokku",
        "entho", "kure", "neram", "aayi", "ningalude", "enikku", "enik", "ival",
    ]

    /// "hi" or "ml" for Hindi or Malayalam typed in English letters, which the language detector takes for something
    /// else (Indonesian, Polish…). nil for anything else.
    static func romanized(_ text: String) -> String? {
        guard isLatin(text) else { return nil }
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard !words.isEmpty else { return nil }
        func score(_ set: Set<String>) -> (hits: Int, kinds: Int) {
            let h = words.filter(set.contains)
            return (h.count, Set(h).count)
        }
        let hi = score(hindiWords), ml = score(malayalamWords)
        let (code, best) = hi.hits >= ml.hits ? ("hi", hi) : ("ml", ml)
        guard best.kinds >= 2, Double(best.hits) >= 0.2 * Double(words.count) else { return nil }
        return code
    }
}

/// A language your own English can be translated into (Settings → Translate). Hindi and Malayalam can also be
/// written in English letters, the way people type them in chats.
struct TranslateTarget: Equatable {
    /// "hi", "hi-Latn" (in English letters), "ml", "es"…
    let id: String

    var code: String { String(id.prefix { $0 != "-" }) }
    var inEnglishLetters: Bool { id.hasSuffix("-Latn") }
    var name: String {
        let n = TranslateText.name(code) ?? code
        return inEnglishLetters ? "\(n) in English letters" : n
    }
    /// How the language is named when asking for it.
    var asked: String {
        let n = TranslateText.name(code) ?? code
        return inEnglishLetters ? "\(n), written in English letters the way people type it in chats" : n
    }

    static let ids = ["hi", "hi-Latn", "ml", "ml-Latn", "ta", "te", "kn", "bn", "mr", "gu", "pa", "ur",
                      "ar", "zh", "fr", "de", "id", "it", "ja", "ko", "pt", "ru", "es", "tr"]
    static var all: [TranslateTarget] { ids.map(TranslateTarget.init) }
    /// Languages Apple's translation doesn't offer: only Claude writes them.
    static let claudeOnly: Set<String> = ["ml", "ta", "te", "kn", "bn", "mr", "gu", "pa", "ur"]
    static func named(_ id: String?) -> TranslateTarget? { id.flatMap { ids.contains($0) ? TranslateTarget(id: $0) : nil } }

    static let key = "translateInto"
    /// Saved when Void should ask which language each time (what nothing saved means too); "" leaves English as it is.
    static let ask = "ask"
    /// The one language chosen in Settings for all your English. nil: none (Void asks, or leaves English as it is).
    static func saved(_ d: UserDefaults = .standard) -> TranslateTarget? {
        guard let id = d.string(forKey: key) else { return nil }
        return named(id)
    }
    /// Void asks which language to put your English into, each time (the default).
    static func asksEachTime(_ d: UserDefaults = .standard) -> Bool {
        let v = d.string(forKey: key)
        return v == nil || v == ask
    }

    /// Every language, by name (Arabic, Bengali, Chinese…).
    static var byName: [TranslateTarget] {
        all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// Languages you picked lately, newest first.
    static let recentKey = "translateRecent"
    static func recent(_ d: UserDefaults = .standard) -> [TranslateTarget] {
        (d.stringArray(forKey: recentKey) ?? []).compactMap { named($0) }
    }
    /// Keeps the last three picks, so they come first next time.
    static func remember(_ t: TranslateTarget, _ d: UserDefaults = .standard) {
        let ids = [t.id] + (d.stringArray(forKey: recentKey) ?? []).filter { $0 != t.id }
        d.set(Array(ids.prefix(3)), forKey: recentKey)
    }
    /// What Void offers when it asks: your recent picks, then every other language by name.
    static func offered(_ d: UserDefaults = .standard) -> [TranslateTarget] {
        let r = recent(d)
        return r + byName.filter { !r.contains($0) }
    }
}

/// Asking Claude for a plain translation (not Void's cryptic voice).
enum TranslateAPI {
    static let system = """
    Translate the user's text into English. It may be in any language, including Hindi or Malayalam typed in English \
    letters. Reply with the translation only: no quotation marks, notes or explanations. Keep the meaning, the tone and \
    the line breaks. If the text is already English, reply with it unchanged.
    """

    /// Apple Intelligence's model needs examples to write Hindi in English letters (told only, it answers in English
    /// or in Hindi script).
    static let chatHindi = """
    You turn English into Hindi typed in English letters, like a WhatsApp message from Delhi. Never answer in English \
    and never use Devanagari. Reply with only the Hindi.
    English: Where are you?
    Hindi: Tum kahan ho?
    English: I am going home now.
    Hindi: Main ab ghar ja raha hoon.
    """

    /// Into English, or into the language you write to.
    static func system(into target: TranslateTarget?) -> String {
        guard let target else { return system }
        return """
        Translate the user's text into \(target.asked). Reply with the translation only: no quotation marks, notes or \
        explanations. Keep the meaning, the tone and the line breaks, and write it the way a native speaker would.
        """
    }

    static func body(_ text: String, into target: TranslateTarget? = nil) -> [String: Any] {
        ["model": TalkBrain.claudeHaiku.rawValue,
         "max_tokens": 3000,
         "system": system(into: target),
         "output_config": ["effort": "low"],
         "messages": [ClaudeAPI.userMessage(text)]]
    }

    static func parse(status: Int, data: Data) -> Result<String, TalkFailure> {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            switch status {
            case 401, 403: return .failure(.badKey)
            case 429, 529: return .failure(.busy)
            default: return .failure(.other("error \(status)"))
            }
        }
        guard let json, let content = json["content"] as? [[String: Any]] else { return .failure(.other("odd answer")) }
        if json["stop_reason"] as? String == "refusal" { return .failure(.refused) }
        let text = content.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .failure(.other("odd answer")) : .success(text)
    }
}

enum Translator {
    /// Apple's translation, Apple Intelligence's model (both on this Mac), or Claude.
    enum Engine: String, Equatable { case apple, appleModel, claude }
    enum Outcome: Equatable {
        /// `into`: your English in another language (the panel's title says which); nil for into English.
        case translated(String, from: String?, by: Engine, into: String? = nil)
        case alreadyEnglish
        case failed(String)
    }

    enum Step: Equatable { case apple(from: String, to: String), model, claude }

    /// What to try, in order, until one gives an answer.
    struct Plan: Equatable {
        var english = false
        /// The language to name in the panel's title, when Void can tell.
        var from: String?
        /// Hindi or Malayalam typed in English letters.
        var romanized = false
        /// Your English going into another language (a `TranslateTarget` id).
        var into: String?
        var steps: [Step] = []
    }

    /// Text in its own script (हिन्दी, Русский, 日本語): Apple's translation when the language is downloaded, then
    /// Claude. Hindi typed in English letters: Claude, then Apple Intelligence's model, which gets the gist. Malayalam
    /// typed that way: only Claude (the model gets it wrong with confidence). Anything else in English letters: the
    /// model first, because the detector can't be trusted there (it takes Hindi for Indonesian), then Apple's
    /// translation, then Claude. `claudeKey` and `model` are only asked when needed.
    /// English goes into `target` when you've chosen one: Apple's translation when that pair is downloaded, then
    /// Claude; Hindi in English letters: Claude, then the model; Malayalam in English letters: only Claude.
    /// Plain English (not another language, nor Hindi or Malayalam typed in English letters).
    static func isEnglish(_ text: String) -> Bool {
        TranslateText.romanized(text) == nil && TranslateText.language(of: text) == "en"
    }

    static func plan(_ text: String, into target: TranslateTarget? = nil, claudeKey: () -> Bool, model: () -> Bool) -> Plan {
        let roman = TranslateText.romanized(text)
        let lang = TranslateText.language(of: text)
        if roman == nil, lang == "en" {
            guard let target else { return Plan(english: true) }
            let key = claudeKey()
            if target.inEnglishLetters {
                let canModel = target.code == "hi" && model()
                return Plan(from: "en", into: target.id, steps: (key ? [.claude] : []) + (canModel ? [.model] : []))
            }
            return Plan(from: "en", into: target.id, steps: [.apple(from: "en", to: target.code)] + (key ? [.claude] : []))
        }
        let key = claudeKey(), canModel = model()
        if let r = roman {
            return Plan(from: r, romanized: true, steps: (key ? [.claude] : []) + (canModel && r == "hi" ? [.model] : []))
        }
        let apple: [Step] = lang.map { [.apple(from: $0, to: "en")] } ?? []
        if TranslateText.isLatin(text) {
            return Plan(from: lang, steps: (canModel ? [.model] : []) + apple + (key ? [.claude] : []))
        }
        return Plan(from: lang, steps: apple + (key ? [.claude] : []))
    }

    /// Translates into English (or your English into `target`) and answers on the main queue, trying each step of
    /// the plan in turn.
    static func translate(_ text: String, into target: TranslateTarget? = nil, done: @escaping (Outcome) -> Void) {
        let p = plan(text, into: target, claudeKey: { ClaudeKey.exists }, model: { DeviceBrain.unavailable() == nil })
        if p.english { done(.alreadyEnglish); return }
        let goal = TranslateTarget.named(p.into)
        Task { @MainActor in
            var claudeFailure: TalkFailure?
            for step in p.steps {
                switch step {
                case .apple(let from, let to):
                    if let t = await onDevice(text, from: from, to: to) { done(.translated(t, from: from, by: .apple, into: p.into)); return }
                case .model:
                    // The model doesn't say what it read, so the title names the language only when Void knows it.
                    if let t = await withModel(text, into: goal) {
                        done(.translated(t, from: p.romanized || goal != nil ? p.from : nil, by: .appleModel, into: p.into)); return
                    }
                case .claude:
                    switch await claude(text, into: goal) {
                    case .success(let t): done(.translated(t, from: p.from, by: .claude, into: p.into)); return
                    case .failure(let f): claudeFailure = f
                    }
                }
            }
            done(.failed(claudeFailure.map(message) ?? cantMessage(p, modelOn: DeviceBrain.unavailable() == nil)))
        }
    }

    /// When nothing on this Mac could do it and there's no Claude key.
    static func cantMessage(_ p: Plan, modelOn: Bool) -> String {
        let key = "add a Claude key under Behaviour → Talking"
        if let goal = TranslateTarget.named(p.into) {
            if goal.id == "hi-Latn" && !modelOn {
                return "To write Hindi in English letters, turn on Apple Intelligence, or \(key)."
            }
            if goal.inEnglishLetters || TranslateTarget.claudeOnly.contains(goal.code) {
                return "This Mac can't write \(goal.name) well. To translate into it, \(key)."
            }
            return "This Mac can't write \(goal.name) by itself. Download it in System Settings → General → Language & Region → Translation Languages, if it's there, or \(key). You can also choose another language in Settings → Translate."
        }
        if p.romanized && p.from == "ml" {
            return "This looks like Malayalam typed in English letters, which this Mac can't translate well. To translate it, \(key)."
        }
        if p.romanized {
            return modelOn ? "Apple Intelligence couldn't translate that. To try Claude, \(key)."
                           : "This looks like Hindi typed in English letters. Turn on Apple Intelligence to translate it on this Mac, or \(key)."
        }
        let n = TranslateText.name(p.from) ?? "that language"
        return "This Mac can't translate \(n) by itself. Download it in System Settings → General → Language & Region → Translation Languages, or \(key)."
    }

    static func message(_ f: TalkFailure) -> String {
        switch f {
        case .badKey: return "Claude didn't accept your key. Paste a working one under Behaviour → Talking."
        case .busy: return "Claude is busy. Try again in a moment."
        case .offline, .timeout: return "Couldn't reach Claude. Are you online?"
        case .refused: return "Claude wouldn't translate that."
        case .noKey: return "Add a Claude key under Behaviour → Talking."
        default: return "Couldn't translate that (\(f.problemKind))."
        }
    }

    /// Apple Intelligence's model, on this Mac. nil when it's off or unavailable, or it won't (its guardrails are wary).
    @MainActor
    private static func withModel(_ text: String, into target: TranslateTarget?) async -> String? {
        guard DeviceBrain.unavailable() == nil, #available(macOS 26.0, *) else { return nil }
        let chat = target?.inEnglishLetters == true
        let session = LanguageModelSession(instructions: chat ? TranslateAPI.chatHindi : TranslateAPI.system(into: target))
        guard let r = try? await session.respond(to: chat ? "English: \(text)\nHindi:" : text) else { return nil }
        let t = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
        // Asked for Hindi in English letters, it sometimes answers in English or in Hindi script: that's no answer.
        if chat && (!TranslateText.isLatin(t) || t.caseInsensitiveCompare(text) == .orderedSame) { return nil }
        return t.isEmpty ? nil : t
    }

    /// Apple's translation, only for a language already downloaded here (nothing is fetched without you).
    @MainActor
    private static func onDevice(_ text: String, from code: String, to target: String) async -> String? {
        guard #available(macOS 26.0, *) else { return nil }
        let src = Locale.Language(identifier: code), dst = Locale.Language(identifier: target)
        guard await LanguageAvailability().status(from: src, to: dst) == .installed else { return nil }
        let session = TranslationSession(installedSource: src, target: dst)
        return try? await session.translate(text).targetText
    }

    @MainActor
    private static func claude(_ text: String, into target: TranslateTarget?) async -> Result<String, TalkFailure> {
        guard let key = ClaudeKey.read() else { return .failure(.noKey) }
        var req = URLRequest(url: ClaudeAPI.url, timeoutInterval: 40)
        req.httpMethod = "POST"
        for (k, v) in ClaudeAPI.headers(model: .claudeHaiku, key: key) { req.setValue(v, forHTTPHeaderField: k) }
        guard let body = try? JSONSerialization.data(withJSONObject: TranslateAPI.body(text, into: target)) else { return .failure(.other("couldn't ask")) }
        req.httpBody = body
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let r = TranslateAPI.parse(status: (resp as? HTTPURLResponse)?.statusCode ?? 0, data: data)
            if case .failure(.badKey) = r { ClaudeKey.forgetCached() }
            return r
        } catch {
            return .failure(ClaudeAPI.failure(for: error))
        }
    }

    /// For the Settings card: which languages Apple's translation has downloaded on this Mac (into English).
    @MainActor
    static func onDeviceLanguages() async -> [String] {
        guard #available(macOS 26.0, *) else { return [] }
        let a = LanguageAvailability(), en = Locale.Language(identifier: "en")
        var out = Set<String>()
        for l in await a.supportedLanguages where l.minimalIdentifier != "en" {
            // Regional variants (two kinds of Chinese, say) share a language name: list it once.
            if await a.status(from: l, to: en) == .installed, let code = l.languageCode?.identifier, code != "en",
               let n = TranslateText.name(code) { out.insert(n) }
        }
        return out.sorted()
    }
}

// MARK: - Reading what's highlighted

enum Highlight {
    static var trusted: Bool { AXIsProcessTrusted() }

    /// macOS's own "Void would like to control this computer" request, which opens the Accessibility settings.
    static func askForTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }

    /// A press-and-release that highlights: a drag, or a double or triple click. A plain click doesn't.
    static func isHighlight(from down: CGPoint, to up: CGPoint, clicks: Int) -> Bool {
        clicks >= 2 || hypot(up.x - down.x, up.y - down.y) > 3
    }

    enum Read: Equatable { case text(String), nothing, unsupported }

    /// What Translate does with what it found: show it in English, copy it with ⌘C first, or wait for a highlight.
    enum Next: Equatable { case translate(String), copy, wait }

    /// When the shortcut is pressed. With Void itself in front (the dashboard) there's nothing of yours to read.
    /// Chat apps keep reporting the empty box you type in even when you've highlighted a message, so anything but
    /// text is copied with ⌘C; if that finds nothing either, Void waits for you to highlight.
    static func onPress(_ read: Read, voidInFront: Bool) -> Next {
        if voidInFront { return .wait }
        if case .text(let t) = read { return .translate(t) }
        return .copy
    }

    /// Just after a drag or double click while waiting. Some apps keep reporting the box you type in, not the text
    /// you just highlighted, so anything but text is copied with ⌘C.
    static func afterHighlight(_ read: Read) -> Next {
        if case .text(let t) = read { return .translate(t) }
        return .copy
    }

    /// Runs `done` once no modifier keys are held (or after `limit` seconds), so the ⌘C Void sends isn't read as
    /// ⌃⌥⌘C while your fingers are still on the shortcut.
    static func whenKeysUp(limit: TimeInterval = 1.5, _ done: @escaping () -> Void) {
        let held: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl, .maskShift]
        let start = Date()
        func check() {
            if CGEventSource.flagsState(.hidSystemState).intersection(held).isEmpty || Date().timeIntervalSince(start) >= limit {
                done()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: check)
            }
        }
        check()
    }

    /// The highlighted text in the app in front, as Accessibility reports it.
    static func selectedText() -> Read {
        if let app = NSWorkspace.shared.frontmostApplication {
            // Chrome and Electron apps only describe their text once something asks for it.
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(app.processIdentifier), "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return .unsupported }
        var sel: CFTypeRef?
        guard AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSelectedTextAttribute as CFString, &sel) == .success,
              let s = sel as? String else { return .unsupported }
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .nothing : .text(s)
    }

    private static var copying = false

    /// Replace: types `text` over what's highlighted in the app in front, by pasting it (⌘V), then puts your
    /// clipboard back as it was. Clipboard history doesn't see any of it.
    static func paste(_ text: String) {
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        ClipboardHistory.shared.pause(for: 3)
        pb.clearContents()
        pb.setString(text, forType: .string)
        whenKeysUp {
            let src = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: down)      // V
                e?.flags = .maskCommand
                e?.post(tap: .cghidEventTap)
            }
            // The app reads the clipboard as it pastes; give it a moment before putting yours back.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                pb.clearContents()
                if !saved.isEmpty { pb.writeObjects(saved) }
                ClipboardHistory.shared.resume()
            }
        }
    }

    /// For apps that don't report their selection: ⌘C, read the copy, and put your clipboard back as it was.
    /// Clipboard history doesn't see any of it. One at a time, so a second copy never saves the first one's text.
    static func copySelection(_ done: @escaping (String?) -> Void) {
        guard !copying else { done(nil); return }
        copying = true
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        }
        let before = pb.changeCount
        ClipboardHistory.shared.pause(for: 2)
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: 8, keyDown: down)      // C
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let text = pb.changeCount != before ? pb.string(forType: .string) : nil
            if pb.changeCount != before {
                pb.clearContents()
                if !saved.isEmpty { pb.writeObjects(saved) }
            }
            ClipboardHistory.shared.resume()
            copying = false
            done(text)
        }
    }
}

// MARK: - The panel beside the pointer

final class TranslateModel: ObservableObject {
    /// `choose`: the text is English and Void asks which language to put it into.
    enum Phase: Equatable { case waiting, choose, working, done(Translator.Outcome) }
    @Published var phase: Phase = .waiting
    @Published var styleID = "frost"
    /// The languages offered while choosing, recent picks first (`recentCount` of them).
    @Published var offered: [TranslateTarget] = []
    @Published var recentCount = 0
    var onChoose: (TranslateTarget) -> Void = { _ in }
    var onCopy: (String) -> Void = { _ in }
    var onReplace: (String) -> Void = { _ in }
    var onClose: () -> Void = {}
}

struct TranslateView: View {
    @ObservedObject var m: TranslateModel
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "character.bubble").foregroundStyle(Theme.accent(m.styleID))
                Text(title).font(.headline)
                Spacer(minLength: 0)
                Button { m.onClose() } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary) }
                    .buttonStyle(.plain).help("Close (Esc)")
            }
            switch m.phase {
            case .waiting:
                Text(L("Highlight some text in any app. It's translated into English when you let go. Esc cancels."))
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            case .choose:
                Text(L("This is English. Translate it into:")).font(.callout).foregroundStyle(.secondary)
                ScrollView {
                    VStack(alignment: .leading, spacing: 5) {
                        if m.recentCount > 0 {
                            Text(L("Recent")).font(.caption).foregroundStyle(.secondary)
                            languageGrid(Array(m.offered.prefix(m.recentCount)))
                            Text(L("All languages")).font(.caption).foregroundStyle(.secondary).padding(.top, 3)
                        }
                        languageGrid(Array(m.offered.dropFirst(m.recentCount)))
                    }
                    .padding(.vertical, 1)
                }
                .frame(height: chooserHeight)
                Text(L("To always use one language, choose it in Settings → Translate."))
                    .font(.caption).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true)
            case .working:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Translating…")).font(.callout).foregroundStyle(.secondary)
                }
            case .done(.translated(let t, _, let by, _)):
                ScrollView {
                    Text(t).font(.body).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxHeight: 220)
                HStack(spacing: 8) {
                    Text(by == .claude ? L("By Claude") : L("On this Mac")).font(.caption).foregroundStyle(.tertiary)
                    Spacer(minLength: 0)
                    Button(L("Replace")) { m.onReplace(t) }.help(L("Put this in place of what you highlighted, where you can type"))
                    Button(L("Copy")) { m.onCopy(t) }.buttonStyle(AccentButtonStyle(styleID: m.styleID))
                }
            case .done(.alreadyEnglish):
                Text(L("That's already English.")).font(.callout).foregroundStyle(.secondary)
            case .done(.failed(let why)):
                Text(why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: TranslatePanel.width, alignment: .leading)
        .background(VisualEffect(material: .popover).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .tint(Theme.accent(m.styleID))
    }

    /// Two languages to a row; they all look alike, recent ones included, so none seems already chosen.
    private func languageGrid(_ list: [TranslateTarget]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(list, id: \.id) { t in
                Button { m.onChoose(t) } label: {
                    Text(t.name).lineLimit(1).minimumScaleFactor(0.75).frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(LanguageButtonStyle(styleID: m.styleID))
            }
        }
    }

    private var chooserHeight: CGFloat {
        let rows = { (n: Int) in CGFloat((n + 1) / 2) * 30 }
        let recent = min(m.recentCount, m.offered.count)
        let full = recent > 0 ? rows(recent) + rows(m.offered.count - recent) + 44 : rows(m.offered.count)
        return min(212, full)
    }

    private var title: String {
        if m.phase == .choose { return L("Into which language?") }
        if case .done(.translated(_, let from, _, let into)) = m.phase {
            if let n = TranslateTarget.named(into)?.name { return String(format: L("Into %@"), n) }
            if let n = TranslateText.name(from) { return String(format: L("From %@"), n) }
        }
        return L("Translate")
    }
}

/// A language to pick in the panel. Pressing one fills it with Void's colour for a moment.
struct LanguageButtonStyle: ButtonStyle {
    let styleID: String
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .foregroundStyle(configuration.isPressed ? Color.black.opacity(0.85) : Color.primary)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(configuration.isPressed ? Theme.accentBright(styleID).opacity(0.9) : Color.primary.opacity(0.07)))
            .contentShape(Rectangle())
    }
}

/// Never takes the keyboard from the app you're reading in; its buttons work on the first click.
final class TranslatePanel: NSPanel {
    static let width: CGFloat = 340
    let model = TranslateModel()
    private var host: NSHostingView<TranslateView>!

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Self.width, height: 90), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        level = .floating
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        host = FirstClickHostingView(rootView: TranslateView(m: model))
        contentView = host
    }

    /// Below and to the right of `point` (screen coordinates), kept on that screen.
    func show(near point: CGPoint) {
        host.layoutSubtreeIfNeeded()
        let size = CGSize(width: Self.width, height: max(70, host.fittingSize.height))
        setContentSize(size)
        let scr = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = scr.visibleFrame
        var x = point.x + 14, y = point.y - size.height - 14
        if x + size.width > vf.maxX - 8 { x = point.x - size.width - 14 }
        if y < vf.minY + 8 { y = point.y + 14 }
        setFrameOrigin(CGPoint(x: min(max(x, vf.minX + 8), vf.maxX - size.width - 8).rounded(),
                               y: min(max(y, vf.minY + 8), vf.maxY - size.height - 8).rounded()))
        orderFrontRegardless()
    }

    /// Tests: the panel drawn off screen, without showing it.
    func renderPNG(to path: String, dark: Bool) {
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.layoutSubtreeIfNeeded()
        host.frame = CGRect(origin: .zero, size: CGSize(width: Self.width, height: max(70, host.fittingSize.height)))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        host.appearance = nil
    }

    /// Grows or shrinks to the text, keeping its top edge where it was.
    func refit() {
        host.layoutSubtreeIfNeeded()
        let h = max(70, host.fittingSize.height)
        var f = frame
        f.origin.y += f.height - h
        f.size.height = h
        setFrame(f, display: true)
    }
}
