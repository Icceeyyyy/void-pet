import Cocoa

/// Void grows through four stages. Every skin has its own name and its own changes for each one.
enum Evolution {
    static let count = 4
    static let titles = ["Hatchling", "Adult", "Elder", "Ascended"]
    /// XP needed to *earn* each stage (levels 10 and 20). Hatchling and Adult are there from the start.
    static let thresholds = Levels.stageLevels.map(Levels.xp(for:))

    static func names(_ id: String) -> [String] {
        switch id {
        case "ink": return ["Inkling", "Ink Wraith", "Ink Reaper", "Sumi Sovereign"]
        case "frost": return ["Snowling", "Frost", "Rime Warden", "Glacier Sovereign"]
        case "abyss": return ["Mote", "Abyss", "Void Walker", "Event Horizon"]
        case "ember": return ["Cinder", "Ember", "Flame Wraith", "Phoenix Shade"]
        case "paper": return ["Scrap", "Paper Ghost", "Origami Spirit", "Scroll Sage"]
        case "lantern": return ["Wick", "Lantern Keeper", "Lamplighter", "Beacon"]
        default: return titles
        }
    }

    static func blurbs(_ id: String) -> [String] {
        let hatch = "Small and round, big hood, short soft tatters."
        let adult = "The look you know."
        switch id {
        case "ink": return [hatch, adult, "Carries an ink scythe; ink drips from the hem.", "An ink-brush circle hangs behind the hood."]
        case "frost": return [hatch, adult, "Icicle crown and frost shards on the shoulders.", "Ice crystals orbit it under an aurora."]
        case "abyss": return [hatch, adult, "Two dark moons circle the hood.", "A black hole with a glowing ring behind it."]
        case "ember": return [hatch, adult, "Flames on the shoulders, a burning hem.", "Spreads wings of fire."]
        case "paper": return [hatch, adult, "Paper cranes circle it.", "Cranes and floating paper talismans."]
        case "lantern": return [hatch, adult, "A bigger, brighter lantern with moths.", "The lantern becomes a floating beacon of light."]
        default: return [hatch, adult, "", ""]
        }
    }

    /// Proportions and colours for a stage; the extras (crowns, wings, orbits) are drawn in EvolutionArt.
    static func shaped(_ base: Style, stage: Int) -> Style {
        var s = base
        switch stage {
        case 1:
            s.headScale *= 1.34
            s.bodyLength *= 0.6
            s.width *= 0.84
            s.tatter *= 0.45
            s.hatchAlpha *= 0.65
            s.outline += 0.25
            s.cloakStars /= 2
        case 3:
            s.bodyLength *= 1.08
            s.width *= 1.05
            s.tatter *= 1.22
            s.starBrightness *= 1.3
        case 4:
            s.bodyLength *= 1.12
            s.width *= 1.08
            s.tatter *= 1.32
            s.starBrightness *= 1.6
        default:
            break
        }
        switch (s.id, stage) {
        case ("ink", 3...):
            s.rim = rgb(0.85, 0.08, 0.08, 0.9)
            if stage == 4 { s.halo = rgb(0.75, 0.1, 0.1, 0.28) }
        case ("ember", 3...):
            s.hemShade = 0.6
            if stage == 4 { s.halo = rgb(1.0, 0.5, 0.1, 0.3) }
        case ("paper", 4):
            s.halo = rgb(0.55, 0.42, 0.3, 0.25)
        case ("lantern", 4):
            s.lantern = false          // the lantern becomes a floating beacon
            s.halo = rgb(1.0, 0.75, 0.3, 0.3)
        case ("abyss", 4):
            s.cloakStars += 14
        default:
            break
        }
        return s
    }
}

/// Void's experience and journal, kept in UserDefaults.
final class Progress {
    enum Event: String, CaseIterable {
        case kept, devoured, digested, focusMinute, focusDone, day, poke, note, reminder, screenshot
        case gathered, weather, visit, wish, allWishes
    }

    /// Everything one event earned: XP (with any wishes it granted), levels crossed, a new stage.
    struct Gain {
        var xp = 0
        var fromLevel = 1
        var toLevel = 1
        var newStage: Int?
        var wishesDone: [Wish] = []
        var allWishes = false
        var newDay = false
        var dayStreak = 0
        var leveledUp: Bool { toLevel > fromLevel }
        /// Everything unlocked between the two levels.
        var rewards: [Reward] { leveledUp ? (fromLevel + 1...toLevel).flatMap(Rewards.at) : [] }
    }

    static let shared = Progress()
    private let d: UserDefaults
    var now: () -> Date = Date.init
    /// Which wishes Void may ask for (not "copy them all" while clipboard history is off).
    var wishAllowed: (Wish) -> Bool = { _ in true }

    init(defaults: UserDefaults = .standard) { d = defaults }

    static func xpEach(_ e: Event) -> Int {
        switch e {
        case .kept, .devoured: return 3
        case .digested: return 5
        case .focusMinute: return 1
        case .focusDone: return 10
        case .day: return 25
        case .poke: return 1
        case .note, .reminder: return 3
        case .screenshot: return 1
        case .gathered: return 5
        case .weather: return 2
        case .visit: return 0
        case .wish: return 10
        case .allWishes: return 15
        }
    }
    /// Most a day can earn from things that are easy to repeat. Wishes still count past these.
    static let dailyCap: [Event: Int] = [.poke: 10, .note: 5, .reminder: 5, .screenshot: 10, .gathered: 3, .weather: 3]
    /// Files that earn XP from one drop.
    static let perDrop = 5
    /// Extra XP for coming back day after day: +5 a day in a row, up to +25.
    static func streakBonus(_ streak: Int) -> Int { min(25, 5 * max(0, streak - 1)) }

    var xp: Int { d.integer(forKey: "evo.xp") }
    func count(_ e: Event) -> Int { d.integer(forKey: "evo.count.\(e.rawValue)") }
    var level: Int { Levels.level(for: xp) }
    /// XP into this level and what the level costs; nil at the top level.
    var levelProgress: (into: Int, cost: Int)? {
        level < Levels.max ? (xp - Levels.xp(for: level), Levels.cost(level)) : nil
    }

    /// Highest stage Void has grown into.
    var earnedStage: Int { (1...Evolution.count).last { xp >= Evolution.thresholds[$0 - 1] } ?? 2 }

    var nextGoal: (stage: Int, xp: Int)? {
        guard earnedStage < Evolution.count else { return nil }
        return (earnedStage + 1, Evolution.thresholds[earnedStage])
    }

    static var today: String { dayKey(Date()) }
    static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }
    private var todayKey: String { Progress.dayKey(now()) }
    private var yesterdayKey: String {
        Progress.dayKey(Calendar.current.date(byAdding: .day, value: -1, to: now()) ?? now().addingTimeInterval(-86_400))
    }

    /// Days in a row Void has been run (today counts once it has started).
    var dayStreak: Int {
        let last = d.string(forKey: "evo.lastDay")
        return last == todayKey || last == yesterdayKey ? d.integer(forKey: "evo.dayStreak") : 0
    }
    /// Days in a row with all three wishes granted.
    var wishStreak: Int {
        let last = d.string(forKey: "evo.wishDay")
        return last == todayKey || last == yesterdayKey ? d.integer(forKey: "evo.wishStreak") : 0
    }

    // MARK: Today: capped counts and wishes, in one record that's replaced each day

    private struct Today {
        var day: String
        var used: [String: Int] = [:]
        var wishes: [String] = []
        var progress: [String: Int] = [:]
        func done(_ w: Wish) -> Bool { progress[w.id, default: 0] >= w.target }
        var allDone: Bool { !wishes.isEmpty && wishes.allSatisfy { id in Wish.named(id).map(done) ?? true } }
    }

    private func loadToday() -> Today {
        let r = d.dictionary(forKey: "evo.today") ?? [:]
        if let day = r["day"] as? String, day == todayKey {
            return Today(day: day, used: r["used"] as? [String: Int] ?? [:], wishes: r["wishes"] as? [String] ?? [],
                         progress: r["progress"] as? [String: Int] ?? [:])
        }
        let t = Today(day: todayKey, wishes: rollWishes())
        save(t)
        return t
    }

    private func save(_ t: Today) {
        d.set(["day": t.day, "used": t.used, "wishes": t.wishes, "progress": t.progress] as [String: Any], forKey: "evo.today")
    }

    /// Three different wishes, at most one of them about focus.
    private func rollWishes() -> [String] {
        var picked: [Wish] = []
        for w in Wish.pool.filter(wishAllowed).shuffled() where picked.count < 3 {
            if w.isFocus && picked.contains(where: \.isFocus) { continue }
            picked.append(w)
        }
        return picked.map(\.id)
    }

    var todayWishes: [(wish: Wish, progress: Int, done: Bool)] {
        let t = loadToday()
        return t.wishes.compactMap(Wish.named).map { ($0, min($0.target, t.progress[$0.id, default: 0]), t.done($0)) }
    }

    /// Test and debug only: replace today's wishes.
    func setWishes(_ ids: [String]) {
        var t = loadToday()
        t.wishes = ids.filter { Wish.named($0) != nil }
        t.progress = [:]
        save(t)
    }

    // MARK: Earning

    private func bump(_ e: Event, _ times: Int) {
        d.set(count(e) + times, forKey: "evo.count.\(e.rawValue)")
    }

    /// Records something Void experienced and says what it earned.
    @discardableResult
    func add(_ e: Event, times: Int = 1, bonus: Int = 0) -> Gain {
        var g = Gain()
        let before = xp
        g.fromLevel = Levels.level(for: before)
        g.toLevel = g.fromLevel
        guard times > 0 else { return g }
        let stageBefore = earnedStage
        var t = loadToday()
        bump(e, times)

        // Wishes count every time, even once the day's XP cap is reached.
        let wasAllDone = t.allDone
        for id in t.wishes {
            guard let w = Wish.named(id), w.event == e, !t.done(w) else { continue }
            t.progress[id] = min(w.target, t.progress[id, default: 0] + times)
            if t.done(w) { g.wishesDone.append(w) }
        }

        var counted = times
        if e == .kept || e == .devoured { counted = min(counted, Progress.perDrop) }
        if let cap = Progress.dailyCap[e] {
            let used = t.used[e.rawValue, default: 0]
            counted = max(0, min(counted, cap - used))
            t.used[e.rawValue] = used + counted
        }
        var earned = Progress.xpEach(e) * counted + bonus
        if !g.wishesDone.isEmpty {
            bump(.wish, g.wishesDone.count)
            earned += Progress.xpEach(.wish) * g.wishesDone.count
        }
        if !wasAllDone && t.allDone {
            g.allWishes = true
            bump(.allWishes, 1)
            earned += Progress.xpEach(.allWishes)
            let streak = d.string(forKey: "evo.wishDay") == yesterdayKey ? d.integer(forKey: "evo.wishStreak") + 1 : 1
            d.set(streak, forKey: "evo.wishStreak")
            d.set(todayKey, forKey: "evo.wishDay")
        }
        save(t)
        d.set(before + earned, forKey: "evo.xp")
        if earned > 0 { logDay(earned) }
        g.xp = earned
        g.toLevel = Levels.level(for: before + earned)
        if earnedStage > stageBefore { g.newStage = earnedStage }
        return g
    }

    // MARK: XP by day

    /// XP earned each day Void kept count (the last 60), keyed "yyyy-MM-dd".
    var history: [String: Int] { d.dictionary(forKey: "evo.history") as? [String: Int] ?? [:] }
    var xpToday: Int { history[todayKey] ?? 0 }

    private func logDay(_ earned: Int) {
        var h = history
        h[todayKey, default: 0] += earned
        if h.count > 60 { for k in h.keys.sorted().prefix(h.count - 60) { h[k] = nil } }
        d.set(h, forKey: "evo.history")
    }

    /// The last `n` days ending today, oldest first, with the XP earned (nil: Void wasn't counting that day).
    func recentDays(_ n: Int) -> [(day: Date, xp: Int?)] {
        let h = history
        return (0..<n).reversed().map { back in
            // Start of each day, so the dashboard's state doesn't change every second.
            let date = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: -back, to: now()) ?? now())
            return (date, h[Progress.dayKey(date)])
        }
    }

    /// Counts a new day together the first time Void runs each day, with a bonus for days in a row.
    func checkNewDay() -> Gain? {
        let last = d.string(forKey: "evo.lastDay")
        guard last != todayKey else { return nil }
        let streak = last == yesterdayKey ? d.integer(forKey: "evo.dayStreak") + 1 : 1
        d.set(streak, forKey: "evo.dayStreak")
        d.set(todayKey, forKey: "evo.lastDay")
        var g = add(.day, bonus: Progress.streakBonus(streak))
        g.newDay = true
        g.dayStreak = streak
        return g
    }

    /// The first run with levels starts quietly from where Void already is. True that one time, if it had XP.
    func startLevels() -> Bool {
        guard d.object(forKey: "evo.levelsSince") == nil else { return false }
        d.set(todayKey, forKey: "evo.levelsSince")
        if d.object(forKey: "evo.dayStreak") == nil && d.string(forKey: "evo.lastDay") != nil { d.set(1, forKey: "evo.dayStreak") }
        // Pokes were counted per day under an older key: carry today's over so the new cap applies.
        let old = d.integer(forKey: "evo.pokes.\(todayKey)")
        if old > 0 {
            var t = loadToday()
            t.used[Event.poke.rawValue] = min(Progress.dailyCap[.poke] ?? 10, max(t.used[Event.poke.rawValue, default: 0], old))
            save(t)
        }
        return xp > 0
    }

    // MARK: Rewards you've picked

    func equipped(_ kind: Reward.Kind) -> String {
        let id = d.string(forKey: "reward.\(kind.rawValue)") ?? Rewards.defaultID(kind)
        return Rewards.level(kind, id) <= level ? id : Rewards.defaultID(kind)
    }

    /// Wear a reward. Ones you pick yourself stay; new unlocks only replace what Void picked.
    func equip(_ kind: Reward.Kind, _ id: String, byYou: Bool) {
        guard Rewards.level(kind, id) <= level else { return }
        if !byYou && d.bool(forKey: "reward.\(kind.rawValue).picked") { return }
        d.set(id, forKey: "reward.\(kind.rawValue)")
        if byYou { d.set(true, forKey: "reward.\(kind.rawValue).picked") }
    }

    var title: String { equipped(.title) }

    // MARK: Focus stats

    func recordFocus(minutes: Int, completed: Bool) {
        let key = "focus.\(Progress.today)"
        var day = d.dictionary(forKey: key) as? [String: Int] ?? [:]
        day["minutes", default: 0] += minutes
        if completed { day["sessions", default: 0] += 1 }
        d.set(day, forKey: key)
    }

    func focusDay(_ date: Date = Date()) -> (sessions: Int, minutes: Int) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let day = d.dictionary(forKey: "focus.\(f.string(from: date))") as? [String: Int] ?? [:]
        return (day["sessions"] ?? 0, day["minutes"] ?? 0)
    }

    /// Consecutive days (ending today or yesterday) with at least one finished session.
    var focusStreak: Int {
        var streak = 0
        var date = Date()
        if focusDay(date).sessions == 0 { date = date.addingTimeInterval(-86_400) }
        while focusDay(date).sessions > 0 {
            streak += 1
            date = date.addingTimeInterval(-86_400)
        }
        return streak
    }
}
