import Cocoa

// Levels, the small rewards each one unlocks, and the three things Void wishes for each day.

/// Levels 1–30. Each level costs a little more XP than the one before; the stages arrive at set levels.
enum Levels {
    static let max = 30
    /// The level each stage is earned at. Hatchling and Adult are there from the start.
    static let stageLevels = [1, 1, 10, 20]

    /// XP it takes to go from `level` to the next one: 28, 36, 44 … 252.
    static func cost(_ level: Int) -> Int { 20 + 8 * level }

    /// Total XP needed to reach `level`: the sum of the costs below it.
    static func xp(for level: Int) -> Int {
        let n = Swift.min(Swift.max(level, 1), max)
        return (n - 1) * (20 + 4 * n)
    }

    static func level(for xp: Int) -> Int { (1...max).last { xp >= self.xp(for: $0) } ?? 1 }
}

/// What drifts off Void as it moves: a symbol, or one of the kinds of mote the skins already have.
struct Trail {
    let id: String
    let name: String
    let glyph: String?
    let motes: Style.Motes?
    let colors: [CGColor]

    static let skin = Trail(id: "skin", name: "Skin's own", glyph: nil, motes: nil, colors: [])
    static let all: [Trail] = [
        skin,
        Trail(id: "stardust", name: "Stardust", glyph: "✦", motes: nil, colors: [rgb(1, 0.95, 0.72), rgb(0.82, 0.86, 1)]),
        Trail(id: "snow", name: "Snowfall", glyph: nil, motes: .flakes, colors: [rgb(0.96, 0.98, 1)]),
        Trail(id: "fireflies", name: "Fireflies", glyph: nil, motes: .fireflies, colors: []),
        Trail(id: "petals", name: "Petals", glyph: "✿", motes: nil, colors: [rgb(1, 0.72, 0.8), rgb(1, 0.86, 0.9), rgb(0.97, 0.6, 0.72)]),
        Trail(id: "sparks", name: "Sparks", glyph: nil, motes: .sparks, colors: []),
        Trail(id: "music", name: "Music", glyph: "♪", motes: nil, colors: [rgb(0.78, 0.64, 1), rgb(0.56, 0.8, 1), rgb(1, 0.76, 0.5)]),
        Trail(id: "pixels", name: "Pixels", glyph: nil, motes: .pixels, colors: []),
        Trail(id: "hearts", name: "Hearts", glyph: "♥", motes: nil, colors: [rgb(1, 0.38, 0.5), rgb(1, 0.6, 0.7)]),
        Trail(id: "moons", name: "Moons", glyph: "☾", motes: nil, colors: [rgb(1, 0.95, 0.72), rgb(0.86, 0.9, 1)]),
        Trail(id: "golddust", name: "Gold Dust", glyph: "✦", motes: nil, colors: [rgb(1, 0.82, 0.3), rgb(1, 0.9, 0.52), rgb(0.95, 0.7, 0.2)]),
    ]
    static func named(_ id: String) -> Trail { all.first { $0.id == id } ?? skin }
}

/// Colours for Void's speech bubble.
struct BubbleTint {
    let id: String
    let name: String
    let fill: CGColor
    let stroke: CGColor
    let text: NSColor

    private init(_ id: String, _ name: String, fill: CGColor, ink: (CGFloat, CGFloat, CGFloat)) {
        self.id = id
        self.name = name
        self.fill = fill
        stroke = rgb(ink.0, ink.1, ink.2)
        text = NSColor(red: ink.0, green: ink.1, blue: ink.2, alpha: 1)
    }

    static let paper = BubbleTint("paper", "Paper", fill: gray(0.98), ink: (0.02, 0.02, 0.02))
    static let all: [BubbleTint] = [
        paper,
        BubbleTint("mist", "Mist", fill: rgb(0.87, 0.93, 1.0), ink: (0.07, 0.13, 0.27)),
        BubbleTint("blush", "Blush", fill: rgb(1.0, 0.87, 0.9), ink: (0.3, 0.06, 0.13)),
        BubbleTint("mint", "Mint", fill: rgb(0.84, 0.97, 0.9), ink: (0.03, 0.24, 0.14)),
        BubbleTint("butter", "Butter", fill: rgb(1.0, 0.95, 0.74), ink: (0.3, 0.2, 0.0)),
        BubbleTint("lilac", "Lilac", fill: rgb(0.91, 0.87, 1.0), ink: (0.2, 0.08, 0.36)),
        BubbleTint("midnight", "Midnight", fill: rgb(0.1, 0.1, 0.17), ink: (0.86, 0.88, 1.0)),
        BubbleTint("ember", "Ember", fill: rgb(1.0, 0.8, 0.63), ink: (0.36, 0.1, 0.0)),
        BubbleTint("sky", "Sky", fill: rgb(0.7, 0.87, 1.0), ink: (0.02, 0.16, 0.37)),
        BubbleTint("gold", "Gold", fill: rgb(1.0, 0.85, 0.42), ink: (0.33, 0.2, 0.0)),
    ]
    static func named(_ id: String) -> BubbleTint { all.first { $0.id == id } ?? paper }
}

/// Something a level unlocks.
struct Reward: Equatable {
    enum Kind: String, CaseIterable { case trail, bubble, title, stage }
    let level: Int
    let kind: Kind
    /// A trail or bubble id, the title itself, or a stage number.
    let id: String

    /// What it's called, e.g. "Petals trail", "Blush bubble", "Desk Ghost title", "Elder: Origami Spirit".
    func name(skin: String) -> String {
        switch kind {
        case .trail: return "\(Trail.named(id).name) trail"
        case .bubble: return "\(BubbleTint.named(id).name) bubble"
        case .title: return "\(id) title"
        case .stage:
            let n = (Int(id) ?? 3) - 1
            return "\(Evolution.titles[n]): \(Evolution.names(skin)[n])"
        }
    }
}

enum Rewards {
    /// One reward for every level from 2 to 30 (two at 30). Stages 3 and 4 arrive at levels 10 and 20.
    static let all: [Reward] = [
        Reward(level: 2, kind: .trail, id: "stardust"),
        Reward(level: 3, kind: .bubble, id: "mist"),
        Reward(level: 4, kind: .title, id: "Desk Ghost"),
        Reward(level: 5, kind: .trail, id: "snow"),
        Reward(level: 6, kind: .bubble, id: "blush"),
        Reward(level: 7, kind: .title, id: "File Keeper"),
        Reward(level: 8, kind: .trail, id: "fireflies"),
        Reward(level: 9, kind: .bubble, id: "mint"),
        Reward(level: 10, kind: .stage, id: "3"),
        Reward(level: 11, kind: .title, id: "Wish Granter"),
        Reward(level: 12, kind: .trail, id: "petals"),
        Reward(level: 13, kind: .bubble, id: "butter"),
        Reward(level: 14, kind: .title, id: "Focus Friend"),
        Reward(level: 15, kind: .trail, id: "sparks"),
        Reward(level: 16, kind: .bubble, id: "lilac"),
        Reward(level: 17, kind: .title, id: "Night Wanderer"),
        Reward(level: 18, kind: .trail, id: "music"),
        Reward(level: 19, kind: .bubble, id: "midnight"),
        Reward(level: 20, kind: .stage, id: "4"),
        Reward(level: 21, kind: .title, id: "Old Soul"),
        Reward(level: 22, kind: .trail, id: "pixels"),
        Reward(level: 23, kind: .bubble, id: "ember"),
        Reward(level: 24, kind: .title, id: "Clipboard Sage"),
        Reward(level: 25, kind: .trail, id: "hearts"),
        Reward(level: 26, kind: .bubble, id: "sky"),
        Reward(level: 27, kind: .title, id: "Desk Legend"),
        Reward(level: 28, kind: .trail, id: "moons"),
        Reward(level: 29, kind: .bubble, id: "gold"),
        Reward(level: 30, kind: .trail, id: "golddust"),
        Reward(level: 30, kind: .title, id: "Void Eternal"),
    ]

    /// What each kind starts as; always available.
    static func defaultID(_ kind: Reward.Kind) -> String {
        switch kind {
        case .trail: return Trail.skin.id
        case .bubble: return BubbleTint.paper.id
        case .title, .stage: return ""
        }
    }

    static func at(_ level: Int) -> [Reward] { all.filter { $0.level == level } }
    static func of(_ kind: Reward.Kind) -> [Reward] { all.filter { $0.kind == kind } }

    /// The level that unlocks this, or 1 for a default.
    static func level(_ kind: Reward.Kind, _ id: String) -> Int {
        id == defaultID(kind) ? 1 : (all.first { $0.kind == kind && $0.id == id }?.level ?? Int.max)
    }
}

/// Something small Void asks for. Three are picked each day.
struct Wish: Equatable {
    let id: String
    let text: String
    let event: Progress.Event
    let target: Int

    static let pool: [Wish] = [
        Wish(id: "poke", text: "Pet me 5 times", event: .poke, target: 5),
        Wish(id: "keep", text: "Give me a file to keep (drop it on me)", event: .kept, target: 1),
        Wish(id: "focus", text: "Do a focus session with me", event: .focusDone, target: 1),
        Wish(id: "focus15", text: "Focus for 15 minutes", event: .focusMinute, target: 15),
        Wish(id: "note", text: "Write me a note", event: .note, target: 1),
        Wish(id: "reminder", text: "Set a reminder (a note like “in 20 min stretch”)", event: .reminder, target: 1),
        Wish(id: "gather", text: "Copy two files one after another, then click me", event: .gathered, target: 1),
        Wish(id: "weather", text: "Ask me for some weather", event: .weather, target: 1),
        Wish(id: "digest", text: "Let me digest a picture, video or PDF (drop it on me with ⇧)", event: .digested, target: 1),
        Wish(id: "visit", text: "Visit me in the dashboard", event: .visit, target: 1),
    ]
    static func named(_ id: String) -> Wish? { pool.first { $0.id == id } }

    var isFocus: Bool { event == .focusDone || event == .focusMinute }
    /// Void can start this one for you from the menu or the dashboard.
    var canHelp: Bool { ["focus", "focus15", "note", "reminder", "weather", "visit"].contains(id) }
}
