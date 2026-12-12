import Cocoa

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}

/// A "look" for Void. Every design is drawn by the same renderer; a style only changes
/// colours, proportions and a few extras (lantern, embers, starry cloak).
struct Style {
    var id: String
    var name: String
    var blurb: String

    var body: [(CGFloat, CGColor)] = [
        (0.00, gray(0.88)), (0.22, gray(0.74)), (0.42, gray(0.45)), (0.58, gray(0.17)), (1.00, gray(0.06)),
    ]
    var hood: [(CGFloat, CGColor)] = [
        (0.00, gray(0.90)), (0.40, gray(0.72)), (0.62, gray(0.38)), (0.85, gray(0.14)), (1.00, gray(0.08)),
    ]
    var ink: CGColor = gray(0.02)
    var hatch: CGColor = gray(0.03)
    var hatchAlpha = 1.0
    var highlight = 1.0
    var hemShade: CGFloat = 0.9
    var rim: CGColor? = rgb(0.62, 0.12, 0.12, 0.55)
    var halo: CGColor? = nil
    var stars = 4
    var starBrightness = 1.0
    var starColor = rgb(0.82, 0.84, 1.0)
    var cloakStars = 0
    var headScale = 1.0
    var bodyLength = 1.0
    var width = 1.0
    var tatter = 1.0
    var embers = false
    var lantern = false
    var smoke: CGColor = gray(0.04)
    var smokeAlpha = 0.32
    var outline: CGFloat = 1.3
    var portalRim = rgb(0.50, 0.32, 0.90)
    var faceGlow = rgb(0.045, 0.035, 0.07)

    /// What drifts off the cloak.
    enum Motes { case smoke, sparks, flakes, pixels, fireflies }
    var motes: Motes = .smoke
    var frostFringe = false     // ice glints on the hem tips
    var glitch = false          // RGB-split tears every few seconds
    var scanlines = false
    var squareStars = false     // pixel stars in the hood
    var flowers = false         // tiny flowers caught in the hem

    init(id: String, name: String, blurb: String) {
        self.id = id
        self.name = name
        self.blurb = blurb
    }

    static let ink = Style(id: "ink", name: "Ink Wraith",
                           blurb: "The original: manga ink hatching, red rim light.")

    static let abyss: Style = {
        var s = Style(id: "abyss", name: "Abyss", blurb: "Pitch black, scratched in pale ink, a galaxy in the cloak.")
        s.body = [(0.0, gray(0.22)), (0.3, gray(0.13)), (0.55, gray(0.06)), (1.0, gray(0.02))]
        s.hood = [(0.0, gray(0.28)), (0.45, gray(0.16)), (0.75, gray(0.06)), (1.0, gray(0.03))]
        s.hatch = gray(0.62)
        s.hatchAlpha = 0.38
        s.highlight = 0.35
        s.hemShade = 0.6
        s.rim = rgb(0.62, 0.45, 1.0, 0.85)
        s.halo = rgb(0.55, 0.42, 0.95, 0.38)
        s.stars = 10
        s.starBrightness = 1.7
        s.cloakStars = 34
        s.smoke = rgb(0.14, 0.07, 0.24)
        s.smokeAlpha = 0.42
        s.faceGlow = rgb(0.09, 0.05, 0.16)
        return s
    }()

    static let ember: Style = {
        var s = Style(id: "ember", name: "Ember", blurb: "Charcoal cloak with a smouldering hem that sheds sparks.")
        s.body = [(0.0, gray(0.42)), (0.3, gray(0.28)), (0.55, gray(0.14)), (1.0, gray(0.04))]
        s.hood = [(0.0, gray(0.50)), (0.45, gray(0.33)), (0.75, gray(0.14)), (1.0, gray(0.05))]
        s.hatchAlpha = 0.8
        s.highlight = 0.45
        s.hemShade = 0.75
        s.rim = rgb(1.0, 0.45, 0.12, 0.85)
        s.embers = true
        s.motes = .sparks
        s.stars = 3
        s.starColor = rgb(1.0, 0.55, 0.2)
        s.smoke = gray(0.16)
        s.portalRim = rgb(1.0, 0.45, 0.12)
        s.faceGlow = rgb(0.10, 0.03, 0.01)
        return s
    }()

    static let paper: Style = {
        var s = Style(id: "paper", name: "Paper Ghost", blurb: "Parchment cloak, brown ink, a perfectly empty hood.")
        s.body = [(0.0, rgb(0.98, 0.96, 0.91)), (0.35, rgb(0.93, 0.90, 0.82)), (0.65, rgb(0.80, 0.75, 0.65)),
                  (1.0, rgb(0.62, 0.56, 0.47))]
        s.hood = [(0.0, rgb(0.99, 0.97, 0.93)), (0.5, rgb(0.92, 0.88, 0.80)), (1.0, rgb(0.70, 0.64, 0.55))]
        s.ink = rgb(0.16, 0.10, 0.07)
        s.hatch = rgb(0.30, 0.20, 0.13)
        s.hatchAlpha = 0.55
        s.highlight = 0
        s.hemShade = 0.25
        s.rim = nil
        s.stars = 0
        s.outline = 1.5
        s.smoke = rgb(0.45, 0.38, 0.30)
        s.smokeAlpha = 0.22
        s.portalRim = rgb(0.30, 0.20, 0.13)
        s.faceGlow = rgb(0, 0, 0)
        return s
    }()

    static let lantern: Style = {
        var s = Style(id: "lantern", name: "Lantern Keeper", blurb: "Dusk-grey cloak, carries a swinging lantern.")
        s.body = [(0.0, gray(0.66)), (0.3, gray(0.48)), (0.55, gray(0.24)), (1.0, gray(0.05))]
        s.hood = [(0.0, gray(0.72)), (0.45, gray(0.52)), (0.75, gray(0.24)), (1.0, gray(0.07))]
        s.rim = rgb(1.0, 0.70, 0.30, 0.5)
        s.lantern = true
        s.stars = 2
        s.portalRim = rgb(1.0, 0.72, 0.32)
        return s
    }()

    static let frost: Style = {
        var s = Style(id: "frost", name: "Frost", blurb: "Ice-blue cloak, frosted hem, sheds snowflakes as it walks.")
        s.body = [(0.0, rgb(0.94, 0.97, 1.0)), (0.28, rgb(0.76, 0.86, 0.95)), (0.5, rgb(0.42, 0.55, 0.70)),
                  (0.75, rgb(0.17, 0.24, 0.35)), (1.0, rgb(0.07, 0.10, 0.16))]
        s.hood = [(0.0, rgb(0.97, 0.99, 1.0)), (0.42, rgb(0.80, 0.89, 0.97)), (0.66, rgb(0.40, 0.52, 0.68)),
                  (1.0, rgb(0.10, 0.14, 0.22))]
        s.ink = rgb(0.04, 0.07, 0.13)
        s.hatch = rgb(0.07, 0.13, 0.24)
        s.hatchAlpha = 0.85
        s.highlight = 0.9
        s.hemShade = 0.7
        s.rim = rgb(0.55, 0.86, 1.0, 0.85)
        s.halo = rgb(0.70, 0.90, 1.0, 0.30)
        s.stars = 5
        s.starColor = rgb(0.85, 0.95, 1.0)
        s.cloakStars = 18
        s.frostFringe = true
        s.motes = .flakes
        s.smoke = rgb(0.92, 0.97, 1.0)
        s.smokeAlpha = 0.9
        s.portalRim = rgb(0.55, 0.86, 1.0)
        s.faceGlow = rgb(0.03, 0.06, 0.11)
        return s
    }()

    static let glitch: Style = {
        var s = Style(id: "glitch", name: "Glitch", blurb: "Scanlined cloak that glitches into cyan and magenta.")
        s.body = [(0.0, gray(0.34)), (0.35, gray(0.20)), (0.6, gray(0.09)), (1.0, gray(0.03))]
        s.hood = [(0.0, gray(0.40)), (0.45, gray(0.24)), (0.75, gray(0.09)), (1.0, gray(0.03))]
        s.hatch = rgb(0.25, 0.95, 0.95)
        s.hatchAlpha = 0.22
        s.highlight = 0.25
        s.hemShade = 0.6
        s.rim = rgb(1.0, 0.25, 0.75, 0.75)
        s.stars = 6
        s.starBrightness = 1.8
        s.starColor = rgb(0.3, 1.0, 0.95)
        s.squareStars = true
        s.glitch = true
        s.scanlines = true
        s.motes = .pixels
        s.smoke = rgb(0.3, 1.0, 0.95)
        s.portalRim = rgb(0.3, 1.0, 0.95)
        s.faceGlow = rgb(0.0, 0.06, 0.07)
        return s
    }()

    static let bloom: Style = {
        var s = Style(id: "bloom", name: "Bloom", blurb: "Moss-green cloak, flowers in the hem, fireflies.")
        s.body = [(0.0, rgb(0.62, 0.72, 0.52)), (0.28, rgb(0.43, 0.55, 0.37)), (0.52, rgb(0.22, 0.32, 0.20)),
                  (0.78, rgb(0.10, 0.16, 0.09)), (1.0, rgb(0.05, 0.08, 0.05))]
        s.hood = [(0.0, rgb(0.70, 0.79, 0.60)), (0.45, rgb(0.48, 0.60, 0.40)), (0.72, rgb(0.20, 0.30, 0.18)),
                  (1.0, rgb(0.06, 0.10, 0.06))]
        s.ink = rgb(0.04, 0.07, 0.03)
        s.hatch = rgb(0.06, 0.12, 0.05)
        s.hatchAlpha = 0.85
        s.highlight = 0.6
        s.hemShade = 0.7
        s.rim = rgb(1.0, 0.86, 0.45, 0.55)
        s.stars = 3
        s.starColor = rgb(0.85, 1.0, 0.45)
        s.flowers = true
        s.motes = .fireflies
        s.smoke = rgb(0.85, 1.0, 0.4)
        s.portalRim = rgb(0.6, 0.9, 0.35)
        s.faceGlow = rgb(0.03, 0.07, 0.02)
        return s
    }()

    /// The designs in the Look menu. Frost took Little Wisp's place.
    static let all: [Style] = [.ink, .frost, .abyss, .ember, .paper, .lantern]

    /// Options shown for Little Wisp's slot.
    static let candidates: [Style] = [.frost, .glitch, .bloom]

    static func named(_ id: String) -> Style {
        let id = id == "wisp" ? "frost" : id
        return (all + candidates).first { $0.id == id } ?? .ink
    }
}
