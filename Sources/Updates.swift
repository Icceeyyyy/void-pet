import Cocoa

// MARK: - Checking GitHub for a newer Void
// Off until you turn it on (Settings → Updates) or press Check Now. It asks GitHub for the newest release and nothing
// else: no cookies, no account, nothing about you or your Mac beyond what any web request carries (its address).

/// The newest release, as GitHub describes it.
struct ReleaseInfo: Equatable, Codable {
    var version: String
    var page: URL
    /// The download for this kind of Mac, when the release has one.
    var download: URL?
    var notes: String
}

enum UpdateCheck {
    /// "owner/repo" where Void's releases live: Info.plist's VoidReleases (empty until Void is published).
    static var repo: String? {
        let env = ProcessInfo.processInfo.environment["VOID_RELEASES"]
        let r = (env ?? Bundle.main.object(forInfoDictionaryKey: "VoidReleases") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return isRepo(r) ? r : nil
    }

    static func isRepo(_ s: String) -> Bool {
        s.range(of: #"^[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9._-]{1,100}$"#, options: .regularExpression) != nil && !s.contains("..")
    }

    static var currentVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }

    /// Dotted versions compared as numbers ("v1.10" is newer than "1.9"); a pre-release ("1.2-beta") comes before its release.
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        func parts(_ s: String) -> ([Int], Bool) {
            var t = s.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("v") || t.hasPrefix("V") { t.removeFirst() }
            let pieces = t.split(separator: "-", maxSplits: 1)
            let core = pieces.first.map(String.init) ?? ""
            return (core.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }, pieces.count > 1)
        }
        let (x, xPre) = parts(a), (y, yPre) = parts(b)
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p < q ? .orderedAscending : .orderedDescending }
        }
        if xPre != yPre { return xPre ? .orderedAscending : .orderedDescending }
        return .orderedSame
    }

    /// Only https links on github.com are ever opened.
    static func safe(_ s: String?) -> URL? {
        guard let s, let u = URL(string: s), u.scheme == "https", u.host == "github.com" else { return nil }
        return u
    }

    /// GitHub's answer about the newest release; `appleChip` picks which download to offer.
    static func parse(_ data: Data, appleChip: Bool) -> ReleaseInfo? {
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              o["draft"] as? Bool != true, o["prerelease"] as? Bool != true,
              var v = o["tag_name"] as? String, !v.isEmpty,
              let page = safe(o["html_url"] as? String) else { return nil }
        if v.hasPrefix("v") || v.hasPrefix("V") { v.removeFirst() }
        let want = appleChip ? "applesilicon" : "intel"
        let assets = o["assets"] as? [[String: Any]] ?? []
        let dmg = assets.first {
            let name = ($0["name"] as? String ?? "").lowercased()
            return name.contains(want) && name.hasSuffix(".dmg")
        }
        let notes = (o["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return ReleaseInfo(version: v, page: page, download: safe(dmg?["browser_download_url"] as? String), notes: String(notes.prefix(600)))
    }

    enum Outcome: Equatable {
        case newer(ReleaseInfo)
        case upToDate(String)
        case failed(String)
    }

    static func request(repo: String) -> URLRequest? {
        guard isRepo(repo), let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("Void-update-check", forHTTPHeaderField: "User-Agent")
        req.httpShouldHandleCookies = false
        return req
    }

    /// Asks GitHub once and answers on the main queue.
    static func run(repo: String, current: String, appleChip: Bool, session: URLSession = UpdateCheck.session,
                    done: @escaping (Outcome) -> Void) {
        guard let req = request(repo: repo) else { done(.failed("updates aren't set up in this copy")); return }
        session.dataTask(with: req) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let out: Outcome
            if err != nil { out = .failed("couldn't reach GitHub") }
            else if code == 404 { out = .failed("no releases yet") }
            else if code == 403 || code == 429 { out = .failed("GitHub is busy · try later") }
            else if code != 200 { out = .failed("GitHub answered \(code)") }
            else if let r = data.flatMap({ parse($0, appleChip: appleChip) }) {
                out = compare(r.version, current) == .orderedDescending ? .newer(r) : .upToDate(r.version)
            } else { out = .failed("couldn't read GitHub's answer") }
            DispatchQueue.main.async { done(out) }
        }.resume()
    }

    /// No cookies, no cache, nothing kept between checks.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.urlCache = nil
        c.timeoutIntervalForRequest = 15
        c.timeoutIntervalForResource = 30
        return URLSession(configuration: c)
    }()

    /// Whether the Mac has an Apple chip, even while Void runs under Rosetta.
    static var appleChipMac: Bool {
        var v: Int32 = 0
        var n = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &v, &n, nil, 0) == 0 && v == 1
    }
}

// MARK: - Problem reports
// A plain-text report to paste into a GitHub issue. It's built only from Void's settings and facts about the system,
// and shown in full before it's copied. Never file names, folder paths, other Voids' names, notes, the clipboard,
// what you said to Void, or your API key. Nothing is sent by Void.

enum Diagnostics {
    private(set) static var problems: [(date: Date, what: String)] = []

    /// Something that went wrong, for the report. Say what failed in general words: no file names, paths or names.
    static func note(_ what: String, at date: Date = Date()) {
        problems.append((date, what))
        if problems.count > 20 { problems.removeFirst(problems.count - 20) }
    }

    static func clear() { problems = [] }
}

struct ReportFacts {
    var version = "1.0", build = "1"
    var builtFor: [String] = []
    var runningAs = "arm64"
    var rosetta = false
    var macOS = ""
    var model = ""
    var memoryGB = 0
    var displays: [String] = []
    var runningFor: TimeInterval = 0
    var look = ""
    var settings: [(String, Bool)] = []
    var shortcuts: [(String, String, Bool)] = []
    var talk = ""
    var sharing = ""
    var pocket = ""
    var updates = ""
    var tour = ""
    var problems: [(date: Date, what: String)] = []
    var now = Date()
}

enum ProblemReport {
    static func text(_ f: ReportFacts) -> String {
        func ago(_ d: Date) -> String {
            let s = max(0, Int(f.now.timeIntervalSince(d)))
            if s < 60 { return "just now" }
            if s < 3600 { return "\(s / 60) min ago" }
            if s < 86400 { return "\(s / 3600) h ago" }
            return "\(s / 86400) d ago"
        }
        func span(_ t: TimeInterval) -> String {
            let m = Int(t) / 60
            return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min"
        }
        var lines = ["Void problem report", ""]
        lines.append("Void \(f.version) (build \(f.build)) · built for \(f.builtFor.joined(separator: " + ")) · running as \(f.runningAs)\(f.rosetta ? " under Rosetta" : "")")
        lines.append("macOS: \(f.macOS)")
        lines.append("Mac: \(f.model), \(f.memoryGB) GB")
        lines.append("Displays: \(f.displays.isEmpty ? "none found" : f.displays.joined(separator: ", "))")
        lines.append("Running for: \(span(f.runningFor))")
        lines.append("Look: \(f.look)")
        lines.append("Settings: " + f.settings.map { "\($0.0) \($0.1 ? "on" : "off")" }.joined(separator: ", "))
        lines.append("Shortcuts: " + (f.shortcuts.isEmpty ? "none"
            : f.shortcuts.map { "\($0.0) \($0.1)\($0.2 ? "" : " (macOS refused it)")" }.joined(separator: ", ")))
        lines.append("Talk: \(f.talk)")
        lines.append("Wi-Fi sharing: \(f.sharing)")
        lines.append("Pocket: \(f.pocket)")
        lines.append("Updates: \(f.updates)")
        lines.append("Tour: \(f.tour)")
        lines.append("")
        lines.append("Recent problems (newest first):")
        if f.problems.isEmpty { lines.append("  none") }
        for p in f.problems.reversed() { lines.append("  \(ago(p.date)) · \(p.what)") }
        return lines.joined(separator: "\n")
    }

    static func displays() -> [String] {
        NSScreen.screens.map { s in
            var t = "\(Int(s.frame.width))×\(Int(s.frame.height))"
            if #available(macOS 12.0, *), s.safeAreaInsets.top > 0 { t += " (notch)" }
            if s.backingScaleFactor > 1 { t += " @\(Int(s.backingScaleFactor))x" }
            return t
        }
    }

    static func sysctlString(_ name: String) -> String {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: buf)
    }

    static var rosetta: Bool {
        var v: Int32 = 0
        var n = MemoryLayout<Int32>.size
        return sysctlbyname("sysctl.proc_translated", &v, &n, nil, 0) == 0 && v == 1
    }

    static var runningArch: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    /// The architectures in Void's own binary.
    static var builtFor: [String] {
        guard let archs = Bundle.main.executableArchitectures else { return [runningArch] }
        return archs.map { $0.intValue == NSBundleExecutableArchitectureARM64 ? "arm64" : $0.intValue == NSBundleExecutableArchitectureX86_64 ? "x86_64" : "other" }
    }
}
