import Cocoa
import Network
import CryptoKit
import CoreServices
import IOKit.pwr_mgt

// MARK: - Wi-Fi sharing
//
// Pick files, pick a computer on the same Wi-Fi that runs Void, and Void carries them over. The other side sees who
// they're from and what they are, and nothing arrives unless they accept. Everything is encrypted between the two
// Voids and never leaves the local network. PROTOCOL.md describes the bytes, so another Void (Windows) can speak it.

enum ShareWire {
    static let version = 1
    static let serviceType = "_voidshare._tcp"
    /// Largest frame either side accepts (4 MiB), and the most file data put in one (1 MiB).
    static let maxFrame = 4 << 20
    static let chunk = 1 << 20
    static let maxFiles = 10_000
    static let maxNameLength = 64
    static let maxPathBytes = 1024
    static let maxTotal: Int64 = 1 << 40            // 1 TiB
    static let partSuffix = ".voidpart"
    static let infoSender = "void-share v1 sender"
    static let infoReceiver = "void-share v1 receiver"
    static let infoCode = "void-share v1 code"
    /// What each side signs with its long-term key (PROTOCOL.md, "Remembering a Void").
    static let proofSender = "void-share v1 sender proof"
    static let proofReceiver = "void-share v1 receiver proof"

    /// A name as others will see it: one line, no control characters, at most 64 characters.
    static func cleanName(_ raw: String) -> String {
        let t = String(raw.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F }).trimmingCharacters(in: .whitespacesAndNewlines)
        let short = String(t.prefix(maxNameLength))
        return short.isEmpty ? "Void" : short
    }

    /// A relative path ("Movies/Film.mp4") that's safe to create inside the receiving folder, in NFC; nil if not.
    static func cleanPath(_ raw: String) -> String? {
        let p = raw.precomposedStringWithCanonicalMapping
        guard !p.isEmpty, p.utf8.count <= maxPathBytes, !p.hasPrefix("/"), !p.contains("\\"),
              !p.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) else { return nil }
        let parts = p.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255 }) else { return nil }
        return p
    }
}

enum ShareError: Error, Equatable {
    case closed, cancelled, tooBig, badFrame, badHello, oldVersion(Int), invalid(String), failed(String)
}

/// Who this Void is on the network: a random id, and the name others see. The name is never taken from the
/// computer or from you unless you type it.
struct ShareIdentity: Equatable {
    let id: String
    var name: String
    /// This Void's long-term key: other Voids remember it after a first delivery, so they can skip the code next
    /// time. nil in tests and in the protocol's test vector (a Void without one behaves as before).
    var signing: P256.Signing.PrivateKey? = nil

    static func == (a: ShareIdentity, b: ShareIdentity) -> Bool {
        a.id == b.id && a.name == b.name && a.signing?.publicKey.rawRepresentation == b.signing?.publicKey.rawRepresentation
    }

    static func load(_ d: UserDefaults = .standard, keyFile: URL? = ShareIdentity.defaultKeyFile) -> ShareIdentity {
        let id: String
        if let saved = d.string(forKey: "shareID") { id = saved } else { id = UUID().uuidString; d.set(id, forKey: "shareID") }
        let fallback = "Void " + String(id.replacingOccurrences(of: "-", with: "").prefix(4)).uppercased()
        return ShareIdentity(id: id, name: ShareWire.cleanName(d.string(forKey: "shareName") ?? fallback),
                             signing: keyFile.flatMap(Self.loadKey))
    }

    /// Kept in a file only you can read (0600) in Void's Application Support folder, not the Keychain: with Void
    /// signed ad hoc, every update would make macOS ask again before Void could use it. Test copies keep their own.
    static var defaultKeyFile: URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let id = Bundle.main.bundleIdentifier ?? "local.desktoppet.void"
        let dir = id == "local.desktoppet.void" ? base.appendingPathComponent("Void") : base.appendingPathComponent("Void-test/\(id)")
        return dir.appendingPathComponent("identity.key")
    }

    /// Reads the key, or makes one the first time. nil if it can't be kept (then this Void is simply never remembered).
    static func loadKey(_ file: URL) -> P256.Signing.PrivateKey? {
        if let d = try? Data(contentsOf: file), let k = try? P256.Signing.PrivateKey(rawRepresentation: d) { return k }
        let k = P256.Signing.PrivateKey()
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard FileManager.default.createFile(atPath: file.path, contents: k.rawRepresentation, attributes: [.posixPermissions: 0o600]) else { return nil }
            return k
        } catch { return nil }
    }
}

/// The Voids this one has finished a delivery with, by the fingerprint of their long-term key (never by id or name,
/// which anyone on the network can copy). Thread-safe.
final class ShareTrust {
    struct Known: Codable, Equatable, Identifiable {
        var id: String          // fingerprint of the key
        var name: String        // the name it last had
        var since: Date
        var last: Date
    }
    static let shared = ShareTrust(.standard)
    private let d: UserDefaults
    private let lock = NSLock()
    private static let key = "shareKnown"

    init(_ d: UserDefaults) { self.d = d }

    var all: [Known] {
        lock.lock(); defer { lock.unlock() }
        return load().sorted { $0.last > $1.last }
    }

    private func load() -> [Known] {
        guard let data = d.data(forKey: Self.key), let l = try? JSONDecoder().decode([Known].self, from: data) else { return [] }
        return l
    }

    private func save(_ l: [Known]) { d.set(try? JSONEncoder().encode(l), forKey: Self.key) }

    func isKnown(_ fp: String?) -> Bool {
        guard let fp else { return false }
        lock.lock(); defer { lock.unlock() }
        return load().contains { $0.id == fp }
    }

    /// Another Void we know goes by `name`, but with a different key (or none): someone may be pretending.
    func claimsKnownName(_ name: String, fingerprint fp: String?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let l = load()
        return !l.contains { $0.id == fp } && l.contains { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    func remember(_ fp: String, name: String, now: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        var l = load()
        if let i = l.firstIndex(where: { $0.id == fp }) { l[i].name = name; l[i].last = now } else { l.append(Known(id: fp, name: name, since: now, last: now)) }
        save(l)
    }

    func forget(_ fp: String) {
        lock.lock(); defer { lock.unlock() }
        save(load().filter { $0.id != fp })
    }
}

/// One file in an offer.
struct ShareFile: Equatable {
    var path: String
    var size: Int64
}

/// A visit without files: a wave, or a one-line note. Only between Voids that already know each other (a finished file
/// delivery, both keys proved), since nobody is asked first. It never makes two Voids remember each other.
struct ShareVisit: Equatable {
    enum Kind: String { case wave, note }
    var name: String
    var style: String
    var stage: Int
    var kind: Kind
    var text: String

    static let maxText = 80

    /// One line, no control characters, at most 80 characters.
    static func cleanText(_ raw: String) -> String {
        let one = raw.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
        let t = String(one.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F && !(0x202A...0x202E).contains($0.value) && !(0x2066...0x2069).contains($0.value) })
        return String(t.trimmingCharacters(in: .whitespaces).prefix(maxText))
    }

    var json: [String: Any] {
        ["type": "visit", "name": name, "style": style, "stage": stage, "kind": kind.rawValue, "text": kind == .note ? text : ""]
    }

    static func parse(_ o: [String: Any]) -> ShareVisit? {
        guard o["type"] as? String == "visit", let k = (o["kind"] as? String).flatMap(Kind.init) else { return nil }
        let text = k == .note ? cleanText(o["text"] as? String ?? "") : ""
        if k == .note && text.isEmpty { return nil }
        let style = String((o["style"] as? String ?? "frost").prefix(32))
        let stage = min(max((o["stage"] as? NSNumber)?.intValue ?? 2, 1), 4)
        return ShareVisit(name: ShareWire.cleanName(o["name"] as? String ?? ""), style: style, stage: stage, kind: k, text: text)
    }
}

/// What a sender proposes: who it's from, how its Void looks, and the files.
struct ShareOffer: Equatable {
    var name: String
    var style: String
    var stage: Int
    var files: [ShareFile]
    var total: Int64

    var json: [String: Any] {
        ["type": "offer", "name": name, "style": style, "stage": stage, "total": NSNumber(value: total),
         "files": files.map { ["path": $0.path, "size": NSNumber(value: $0.size)] }]
    }

    /// Only a well-formed, safe offer gets through: clean relative paths, no duplicates (ignoring case, as macOS
    /// does), no file that's also a folder, sizes that add up.
    static func parse(_ o: [String: Any]) -> ShareOffer? {
        guard o["type"] as? String == "offer", let list = o["files"] as? [[String: Any]],
              !list.isEmpty, list.count <= ShareWire.maxFiles,
              let total = (o["total"] as? NSNumber)?.int64Value, total >= 0, total <= ShareWire.maxTotal else { return nil }
        var files: [ShareFile] = []
        var seen = Set<String>(), folders = Set<String>()
        var sum: Int64 = 0
        for f in list {
            guard let raw = f["path"] as? String, let path = ShareWire.cleanPath(raw),
                  let size = (f["size"] as? NSNumber)?.int64Value, size >= 0, size <= ShareWire.maxTotal else { return nil }
            let key = path.lowercased()
            guard !seen.contains(key) else { return nil }
            seen.insert(key)
            var parent = (key as NSString).deletingLastPathComponent
            while !parent.isEmpty { folders.insert(parent); parent = (parent as NSString).deletingLastPathComponent }
            sum += size
            guard sum <= ShareWire.maxTotal else { return nil }
            files.append(ShareFile(path: path, size: size))
        }
        guard sum == total, seen.isDisjoint(with: folders) else { return nil }
        let style = (o["style"] as? String).map { String($0.prefix(32)) } ?? "frost"
        let stage = min(max((o["stage"] as? NSNumber)?.intValue ?? 2, 1), 4)
        return ShareOffer(name: ShareWire.cleanName(o["name"] as? String ?? ""), style: style, stage: stage, files: files, total: total)
    }
}

// MARK: Framing and encryption

/// A TCP connection that reads and writes length-prefixed frames (4-byte big-endian length, then the bytes).
final class ShareConn {
    let conn: NWConnection
    private let queue = DispatchQueue(label: "void.share.connection")
    private var openContinuation: CheckedContinuation<Void, Error>?

    init(_ c: NWConnection) { conn = c }

    func open() async throws {
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            queue.async {
                self.openContinuation = k
                self.conn.stateUpdateHandler = { [weak self] st in
                    guard let self, let k = self.openContinuation else { return }
                    switch st {
                    case .ready: self.openContinuation = nil; k.resume()
                    case .failed(let e), .waiting(let e): self.openContinuation = nil; k.resume(throwing: e)
                    case .cancelled: self.openContinuation = nil; k.resume(throwing: ShareError.closed)
                    default: break
                    }
                }
                self.conn.start(queue: self.queue)
            }
        }
    }

    func read(_ n: Int) async throws -> Data {
        var out = Data()
        out.reserveCapacity(n)
        while out.count < n {
            let part: Data = try await withCheckedThrowingContinuation { k in
                conn.receive(minimumIncompleteLength: 1, maximumLength: n - out.count) { data, _, done, error in
                    if let error { k.resume(throwing: error) }
                    else if let data, !data.isEmpty { k.resume(returning: data) }
                    else if done { k.resume(throwing: ShareError.closed) }
                    else { k.resume(returning: Data()) }
                }
            }
            out.append(part)
        }
        return out
    }

    func write(_ d: Data) async throws {
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            conn.send(content: d, completion: .contentProcessed { e in
                if let e { k.resume(throwing: e) } else { k.resume() }
            })
        }
    }

    func readFrame() async throws -> Data {
        let head = try await read(4)
        let len = head.reduce(0) { $0 << 8 | Int($1) }
        guard len > 0, len <= ShareWire.maxFrame else { throw ShareError.tooBig }
        return try await read(len)
    }

    func writeFrame(_ body: Data) async throws {
        let n = UInt32(body.count)
        var frame = Data([UInt8(n >> 24), UInt8(n >> 16 & 0xFF), UInt8(n >> 8 & 0xFF), UInt8(n & 0xFF)])
        frame.append(body)
        try await write(frame)
    }

    func close() { conn.cancel() }
}

/// After the handshake every frame is sealed with AES-256-GCM: one key per direction, and a nonce that counts up.
/// Inside, the first byte says what it is: 1 = a JSON message, 2 = file bytes.
final class ShareChannel {
    let io: ShareConn
    private let sendKey: SymmetricKey
    private let recvKey: SymmetricKey
    private var sent: UInt64 = 0
    private var got: UInt64 = 0
    /// Tests: spoil the next frame sent.
    var corruptNext = false

    init(io: ShareConn, send: SymmetricKey, receive: SymmetricKey) {
        self.io = io
        sendKey = send
        recvKey = receive
    }

    /// 4 zero bytes, then the frame's number as 8 big-endian bytes.
    static func nonce(_ n: UInt64) -> AES.GCM.Nonce {
        var b = [UInt8](repeating: 0, count: 12)
        for i in 0..<8 { b[11 - i] = UInt8(n >> (8 * UInt64(i)) & 0xFF) }
        return try! AES.GCM.Nonce(data: b)
    }

    func send(_ kind: UInt8, _ payload: Data) async throws {
        var plain = Data([kind])
        plain.append(payload)
        let box = try AES.GCM.seal(plain, using: sendKey, nonce: Self.nonce(sent))
        sent += 1
        var body = box.ciphertext + box.tag
        if corruptNext { corruptNext = false; body[body.startIndex] ^= 0xFF }
        try await io.writeFrame(body)
    }

    func receive() async throws -> (UInt8, Data) {
        let f = try await io.readFrame()
        guard f.count >= 17 else { throw ShareError.badFrame }
        let box = try AES.GCM.SealedBox(nonce: Self.nonce(got), ciphertext: f.prefix(f.count - 16), tag: f.suffix(16))
        got += 1
        guard let plain = try? AES.GCM.open(box, using: recvKey), let kind = plain.first else { throw ShareError.badFrame }
        return (kind, Data(plain.dropFirst()))
    }

    func sendJSON(_ o: [String: Any]) async throws {
        try await send(1, try JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]))
    }

    func receiveJSON() async throws -> [String: Any] {
        let (kind, d) = try await receive()
        guard kind == 1, let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { throw ShareError.badFrame }
        return o
    }
}

/// The opening exchange: each side sends a hello (plain JSON with a fresh P-256 public key), and both derive the
/// session keys from the shared secret, salted with both hellos exactly as sent.
enum ShareHandshake {
    struct Peer {
        let id: String
        let name: String
        let key: P256.KeyAgreement.PublicKey
        let version: Int
        /// Its long-term key, when it sent one ("ik"). Only trusted once it signs this session with it.
        var identity: P256.Signing.PublicKey? = nil
    }

    /// The sender's first frame: a SHA-256 of the hello it will send third, so it can't pick its key after seeing
    /// the receiver's (which would let someone in the middle make the 4-digit codes match).
    static func commit(to hello: Data) -> Data {
        let o: [String: Any] = ["type": "commit", "v": ShareWire.version, "hash": Data(SHA256.hash(data: hello)).base64EncodedString()]
        return try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
    }

    /// The commit's version and hash, if it's one.
    static func parseCommit(_ d: Data) -> (version: Int, hash: Data)? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], o["type"] as? String == "commit",
              let v = (o["v"] as? NSNumber)?.intValue, let h = (o["hash"] as? String).flatMap({ Data(base64Encoded: $0) }), h.count == 32
        else { return nil }
        return (v, h)
    }

    static func hello(_ me: ShareIdentity, key: P256.KeyAgreement.PublicKey) -> Data {
        var o: [String: Any] = ["type": "hello", "v": ShareWire.version, "id": me.id, "name": me.name,
                                "key": key.x963Representation.base64EncodedString()]
        if let s = me.signing { o["ik"] = s.publicKey.x963Representation.base64EncodedString() }
        return try! JSONSerialization.data(withJSONObject: o, options: [.sortedKeys])
    }

    /// SHA-256 of both hellos as sent (the same bytes that salt the session keys).
    static func transcript(senderHello: Data, receiverHello: Data) -> Data { Data(SHA256.hash(data: senderHello + receiverHello)) }

    /// A signature with this Void's long-term key over a role label and the transcript (raw r‖s, base64).
    static func prove(_ key: P256.Signing.PrivateKey, role: String, transcript: Data) -> String {
        ((try? key.signature(for: Data(role.utf8) + transcript))?.rawRepresentation ?? Data()).base64EncodedString()
    }

    static func verify(_ key: P256.Signing.PublicKey, role: String, transcript: Data, proof: Any?) -> Bool {
        guard let b = proof as? String, let raw = Data(base64Encoded: b),
              let sig = try? P256.Signing.ECDSASignature(rawRepresentation: raw) else { return false }
        return key.isValidSignature(sig, for: Data(role.utf8) + transcript)
    }

    /// How a long-term key is remembered: SHA-256 of its X9.63 bytes, in hex.
    static func fingerprint(_ k: P256.Signing.PublicKey) -> String {
        SHA256.hash(data: k.x963Representation).map { String(format: "%02x", $0) }.joined()
    }

    static func parse(_ d: Data) -> Peer? {
        guard let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], o["type"] as? String == "hello",
              let v = (o["v"] as? NSNumber)?.intValue, let id = o["id"] as? String, !id.isEmpty, id.count <= 64,
              let k64 = o["key"] as? String, let kd = Data(base64Encoded: k64),
              let key = try? P256.KeyAgreement.PublicKey(x963Representation: kd) else { return nil }
        let ik = (o["ik"] as? String).flatMap { Data(base64Encoded: $0) }.flatMap { try? P256.Signing.PublicKey(x963Representation: $0) }
        return Peer(id: id, name: ShareWire.cleanName(o["name"] as? String ?? ""), key: key, version: v, identity: ik)
    }

    /// Keys for this side (send, receive) and the 4-digit code both screens show.
    static func keys(mine: P256.KeyAgreement.PrivateKey, peer: P256.KeyAgreement.PublicKey,
                     senderHello: Data, receiverHello: Data, iAmSender: Bool) throws -> (send: SymmetricKey, receive: SymmetricKey, code: String) {
        let z = try mine.sharedSecretFromKeyAgreement(with: peer)
        let salt = Data(SHA256.hash(data: senderHello + receiverHello))
        func derive(_ info: String, _ n: Int) -> SymmetricKey {
            z.hkdfDerivedSymmetricKey(using: SHA256.self, salt: salt, sharedInfo: Data(info.utf8), outputByteCount: n)
        }
        let s = derive(ShareWire.infoSender, 32), r = derive(ShareWire.infoReceiver, 32)
        let n = derive(ShareWire.infoCode, 4).withUnsafeBytes { b in b.reduce(UInt32(0)) { $0 << 8 | UInt32($1) } } % 10_000
        return iAmSender ? (s, r, String(format: "%04u", n)) : (r, s, String(format: "%04u", n))
    }
}

/// Closes a connection that stops making progress (a frozen or vanished computer). `limit` can change as the delivery
/// moves on (longer while a person decides); 0 pauses it.
final class ShareWatchdog {
    private let lock = NSLock()
    private var last = Date()
    private var limitValue: TimeInterval
    private let timer = DispatchSource.makeTimerSource(queue: .global())
    /// How long without progress before giving up during a transfer (tests shorten it).
    static var stall: TimeInterval = 30

    init(limit: TimeInterval, onStall: @escaping () -> Void) {
        limitValue = limit
        timer.schedule(deadline: .now() + 1, repeating: 1)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            let late = self.limitValue > 0 && Date().timeIntervalSince(self.last) > self.limitValue
            self.lock.unlock()
            if late { self.timer.cancel(); onStall() }
        }
        timer.resume()
    }

    var limit: TimeInterval {
        get { lock.lock(); defer { lock.unlock() }; return limitValue }
        set { lock.lock(); limitValue = newValue; last = Date(); lock.unlock() }
    }

    func touch() { lock.lock(); last = Date(); lock.unlock() }
    func stop() { timer.cancel() }
}

/// Keeps the Mac awake (not the display) while a delivery runs.
final class ShareAwake {
    private var id: IOPMAssertionID = 0
    init(_ why: String) {
        IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                    IOPMAssertionLevel(kIOPMAssertionLevelOn), why as CFString, &id)
    }
    deinit { IOPMAssertionRelease(id) }
}

// MARK: Sending

struct ShareItem: Equatable {
    let url: URL
    let path: String
    let size: Int64

    /// Everything to send for what you picked: files as they are, folders with what's inside (not following links,
    /// skipping .DS_Store). Two picks with the same name get " 2" added, as a copy in Finder would.
    static func collect(_ urls: [URL]) -> [ShareItem] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .isDirectoryKey, .fileSizeKey]
        var out: [ShareItem] = []
        var tops = Set<String>()
        func uniqueTop(_ name: String) -> String {
            let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
            var n = name, i = 2
            while tops.contains(n.lowercased()) { n = ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)"; i += 1 }
            tops.insert(n.lowercased())
            return n
        }
        for url in urls {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isSymbolicLink != true else { continue }
            let top = uniqueTop(url.lastPathComponent.precomposedStringWithCanonicalMapping)
            if v.isRegularFile == true {
                out.append(ShareItem(url: url, path: top, size: Int64(v.fileSize ?? 0)))
            } else if v.isDirectory == true, let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) {
                let base = url.standardizedFileURL.path
                for case let f as URL in e {
                    guard let fv = try? f.resourceValues(forKeys: Set(keys)) else { continue }
                    if fv.isSymbolicLink == true { if fv.isDirectory == true { e.skipDescendants() }; continue }
                    guard fv.isRegularFile == true, f.lastPathComponent != ".DS_Store" else { continue }
                    let full = f.standardizedFileURL.path
                    guard full.hasPrefix(base + "/") else { continue }
                    let rel = String(full.dropFirst(base.count + 1)).precomposedStringWithCanonicalMapping
                    out.append(ShareItem(url: f, path: top + "/" + rel, size: Int64(fv.fileSize ?? 0)))
                }
            }
        }
        return Array(out.prefix(ShareWire.maxFiles))
    }
}

/// Carries files to another Void. Events arrive on the main thread.
final class ShareSender {
    enum Event: Equatable {
        case code(String), waiting, accepted, progress(Int64, Int64), finished, declined(String), failed(String)
    }

    let items: [ShareItem]
    let total: Int64
    var onEvent: ((Event) -> Void)?
    private let endpoint: NWEndpoint
    private let me: ShareIdentity
    private let style: String
    private let stage: Int
    private var conn: ShareConn?
    private var cancelled = false
    /// Tests: spoil a frame after this many bytes of file data, or freeze for a while.
    var corruptAfter: Int64?
    var freezeAfter: Int64?
    /// The 4-digit code, once known (main thread).
    private(set) var code: String?

    /// Both Voids proved they're ones that already know each other: no code to compare.
    private(set) var peerKnown = false
    /// The receiver goes by the name of a Void we know, but isn't it (a different key, or none).
    private(set) var impostor = false
    private let trust: ShareTrust
    /// Tests: sign with a key that isn't the one in our hello (as an impostor would have to).
    var proveWith: P256.Signing.PrivateKey?

    /// A wave or a note instead of files.
    private(set) var visit: ShareVisit?

    init(items: [ShareItem], to endpoint: NWEndpoint, as me: ShareIdentity, style: String, stage: Int, trust: ShareTrust = .shared) {
        self.items = items
        self.total = items.reduce(0) { $0 + $1.size }
        self.endpoint = endpoint
        self.me = me
        self.style = style
        self.stage = stage
        self.trust = trust
    }

    /// Sends a wave or a note. Finishes when the other Void showed it; declines with "unknown" if the two don't
    /// already know each other (then nothing is sent at all).
    convenience init(visit: ShareVisit, to endpoint: NWEndpoint, as me: ShareIdentity, trust: ShareTrust = .shared) {
        self.init(items: [], to: endpoint, as: me, style: visit.style, stage: visit.stage, trust: trust)
        self.visit = visit
    }

    func start() { Task { await run() } }

    func cancel() {
        cancelled = true
        conn?.close()
    }

    private func emit(_ e: Event) { DispatchQueue.main.async { self.onEvent?(e) } }

    private func run() async {
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        let c = ShareConn(NWConnection(to: endpoint, using: NWParameters(tls: nil, tcp: tcp)))
        conn = c
        let awake = ShareAwake("Void is delivering files")
        let dog = ShareWatchdog(limit: 20) { c.close() }
        defer { withExtendedLifetime(awake) {}; dog.stop(); c.close() }
        do {
            try await c.open()
            let priv = P256.KeyAgreement.PrivateKey()
            let mine = ShareHandshake.hello(me, key: priv.publicKey)
            try await c.writeFrame(ShareHandshake.commit(to: mine))
            let theirs = try await c.readFrame()
            guard let peer = ShareHandshake.parse(theirs) else { throw ShareError.badHello }
            guard peer.version == ShareWire.version else { throw ShareError.oldVersion(peer.version) }
            try await c.writeFrame(mine)
            let k = try ShareHandshake.keys(mine: priv, peer: peer.key, senderHello: mine, receiverHello: theirs, iAmSender: true)
            let ch = ShareChannel(io: c, send: k.send, receive: k.receive)
            let offer = ShareOffer(name: me.name, style: style, stage: stage,
                                   files: items.map { ShareFile(path: $0.path, size: $0.size) }, total: total)
            var offerJSON = offer.json
            // Both have long-term keys: the receiver proves it holds its key before any file name leaves, then we prove ours.
            var peerFP: String?
            var known = false
            if let mySign = me.signing, let theirKey = peer.identity {
                let t = ShareHandshake.transcript(senderHello: mine, receiverHello: theirs)
                let proof = try await ch.receiveJSON()
                guard proof["type"] as? String == "proof",
                      ShareHandshake.verify(theirKey, role: ShareWire.proofReceiver, transcript: t, proof: proof["sig"]) else {
                    throw ShareError.failed("their Void couldn't prove who it is")
                }
                let fp = ShareHandshake.fingerprint(theirKey)
                peerFP = fp
                let iKnow = trust.isKnown(fp)
                known = iKnow && proof["knows"] as? Bool == true
                offerJSON["proof"] = ShareHandshake.prove(proveWith ?? mySign, role: ShareWire.proofSender, transcript: t)
                offerJSON["knows"] = iKnow
            }
            if let v = visit {
                // Only to a Void that knows us and that we know: otherwise say nothing and hang up.
                // "old": their Void has no key (a version from before waves), so no file delivery would help.
                guard known else { emit(.declined(me.signing != nil && peer.identity == nil ? "old" : "unknown")); return }
                var j = v.json
                j["proof"] = offerJSON["proof"]
                j["knows"] = offerJSON["knows"]
                try await ch.sendJSON(j)
                let reply = try await ch.receiveJSON()
                if reply["type"] as? String == "received" { emit(.finished) }
                else { emit(.declined(String((reply["reason"] as? String ?? "declined").prefix(32)))) }
                return
            }
            let fake = !known && trust.claimsKnownName(peer.name, fingerprint: peerFP)
            DispatchQueue.main.async { self.code = k.code; self.peerKnown = known; self.impostor = fake }
            emit(.code(k.code))
            try await ch.sendJSON(offerJSON)
            emit(.waiting)
            dog.limit = 150          // a person is deciding (the receiver gives up at 120 s itself)
            let reply = try await ch.receiveJSON()
            dog.limit = ShareWatchdog.stall
            guard reply["type"] as? String == "accept" else {
                emit(.declined(String((reply["reason"] as? String ?? "declined").prefix(32))))
                return
            }
            emit(.accepted)
            var sent: Int64 = 0
            var shown = Date.distantPast
            for it in items where it.size > 0 {
                let h = try FileHandle(forReadingFrom: it.url)
                defer { try? h.close() }
                var left = it.size
                while left > 0 {
                    if cancelled { throw ShareError.cancelled }
                    let want = Int(min(Int64(ShareWire.chunk), left))
                    guard let d = try h.read(upToCount: want), !d.isEmpty else { throw ShareError.failed("a file changed while sending") }
                    if let at = corruptAfter, sent >= at { corruptAfter = nil; ch.corruptNext = true }
                    if let at = freezeAfter, sent >= at { freezeAfter = nil; try? await Task.sleep(nanoseconds: UInt64(ShareWatchdog.stall * 2.5e9)) }
                    try await ch.send(2, d)
                    dog.touch()
                    left -= Int64(d.count)
                    sent += Int64(d.count)
                    if Date().timeIntervalSince(shown) > 0.25 { shown = Date(); emit(.progress(sent, total)) }
                }
            }
            emit(.progress(sent, total))
            try await ch.sendJSON(["type": "done"])
            let end = try await ch.receiveJSON()
            guard end["type"] as? String == "received" else { throw ShareError.failed("they didn't get it all") }
            // A delivery that went all the way: next time this Void is recognised by its key.
            if let fp = peerFP { trust.remember(fp, name: peer.name) }
            emit(.finished)
        } catch ShareError.oldVersion {
            emit(.failed("their Void is a different version"))
        } catch {
            emit(.failed(cancelled ? "cancelled" : Self.describe(error)))
        }
    }

    static func describe(_ e: Error) -> String {
        if let s = e as? ShareError {
            switch s {
            case .failed(let why): return why
            case .cancelled: return "cancelled"
            case .badFrame, .tooBig, .badHello, .invalid: return "the connection was garbled"
            default: return "the connection closed"
            }
        }
        if let n = e as? NWError {
            if case .posix(let code) = n, code == .ECONNREFUSED { return "their Void isn't listening" }
            if case .posix(let code) = n, code == .ETIMEDOUT { return "couldn't reach them" }
            if case .dns = n { return "couldn't find them" }
        }
        return "the connection closed"
    }
}

// MARK: Receiving

/// Listens for deliveries (and tells the local network it's here). One delivery at a time.
final class ShareService {
    let identity: ShareIdentity
    let destination: URL
    /// Asked when an offer arrives (main thread). Call accept() or decline() on it.
    var onOffer: ((ShareIncoming) -> Void)?
    /// Told when an offer was turned away without asking (busy, no room…), main thread.
    var onTurnedAway: ((ShareOffer, String) -> Void)?
    /// Whether to turn offers away without asking (a call, Void hidden…).
    var isBusy: () -> Bool = { false }
    /// Free space where deliveries go (tests replace it). If it can't be told, deliveries aren't refused for it: a full
    /// disk then fails the delivery while saving, which cleans up after itself.
    var freeSpace: (URL) -> Int64 = { ShareService.availableSpace(at: $0) ?? .max }

    /// Free space on the disk holding `url`. The folder may not exist yet (a new install has no Pocket until something
    /// is kept), so this asks the nearest folder above it that does.
    static func availableSpace(at url: URL) -> Int64? {
        var u = url.standardizedFileURL
        while true {
            if FileManager.default.fileExists(atPath: u.path),
               let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage {
                return v
            }
            let up = u.deletingLastPathComponent()
            if up.path == u.path { return nil }
            u = up
        }
    }
    /// How long to wait for Accept before saying no.
    var askFor: TimeInterval = 120
    /// After you decline someone, their offers are turned away for this long.
    var coolDown: TimeInterval = 30
    private var declinedAt: [String: Date] = [:]
    private(set) var port: UInt16?
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "void.share.listener")
    fileprivate var active: ShareIncoming?
    fileprivate let lock = NSLock()

    /// The Voids this one recognises by their key.
    var trust: ShareTrust = .shared
    /// A wave or note to show (main thread), whether they're welcome at all, and how long one Void waits between them.
    var onVisit: ((ShareVisit) -> Void)?
    var allowsVisits: () -> Bool = { true }
    var visitGap: TimeInterval = 10
    private var lastVisit: [String: Date] = [:]

    /// False while a delivery is coming in, or if this Void visited less than `visitGap` ago.
    fileprivate func noteVisit(_ fp: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard active == nil else { return false }
        if let t = lastVisit[fp], Date().timeIntervalSince(t) < visitGap { return false }
        lastVisit[fp] = Date()
        return true
    }

    init(identity: ShareIdentity, destination: URL) {
        self.identity = identity
        self.destination = destination
    }

    /// Starts listening. `advertise`: tell the local network (Bonjour); tests connect directly instead.
    func start(advertise: Bool, ready: @escaping (Bool) -> Void) {
        do {
            let l = try NWListener(using: .tcp, on: .any)
            if advertise {
                let txt = NWTXTRecord(["v": "\(ShareWire.version)", "id": identity.id])
                l.service = NWListener.Service(name: identity.name, type: ShareWire.serviceType, domain: nil, txtRecord: txt)
            }
            l.newConnectionHandler = { [weak self] c in
                guard let self else { c.cancel(); return }
                let incoming = ShareIncoming(ShareConn(c), service: self)
                Task { await incoming.run() }
            }
            l.stateUpdateHandler = { [weak self] st in
                switch st {
                case .ready: self?.port = l.port?.rawValue; DispatchQueue.main.async { ready(true) }
                case .failed: DispatchQueue.main.async { ready(false) }
                default: break
                }
            }
            listener = l
            l.start(queue: queue)
        } catch {
            ready(false)
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    fileprivate func noteDeclined(_ id: String) {
        lock.lock(); declinedAt[id] = Date(); lock.unlock()
    }

    fileprivate func recentlyDeclined(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return declinedAt[id].map { Date().timeIntervalSince($0) < coolDown } ?? false
    }

    fileprivate func claim(_ i: ShareIncoming) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard active == nil else { return false }
        active = i
        return true
    }

    fileprivate func release(_ i: ShareIncoming) {
        lock.lock(); defer { lock.unlock() }
        if active === i { active = nil }
    }
}

/// One delivery coming in. Events arrive on the main thread.
final class ShareIncoming {
    enum Event: Equatable { case progress(Int64, Int64), finished([URL]), failed(String) }

    private(set) var offer: ShareOffer?
    private(set) var code = ""
    /// Both Voids proved they're ones that already know each other: no code to compare.
    private(set) var peerKnown = false
    /// The sender goes by the name of a Void we know, but isn't it (a different key, or none).
    private(set) var impostor = false
    var onEvent: ((Event) -> Void)?
    private let c: ShareConn
    private let service: ShareService
    private var decision: CheckedContinuation<Bool, Never>?
    private var decided = false
    private let gate = NSLock()
    private var cancelled = false
    /// Top-level items created in the destination for this delivery (removed again if it fails).
    private var created: [URL] = []
    private var senderID = ""

    fileprivate init(_ c: ShareConn, service: ShareService) {
        self.c = c
        self.service = service
    }

    func accept() { decide(true) }
    func decline() { decide(false) }

    /// Stops a delivery that's running; what had arrived is removed.
    func cancel() {
        cancelled = true
        decide(false)
        c.close()
    }

    private func decide(_ yes: Bool) {
        gate.lock()
        let k = decided ? nil : decision
        decided = true
        decision = nil
        gate.unlock()
        k?.resume(returning: yes)
    }

    private func emit(_ e: Event) { DispatchQueue.main.async { self.onEvent?(e) } }

    fileprivate func run() async {
        // A connection that doesn't get through the handshake and offer quickly, or stalls later, is dropped.
        let conn = c
        let dog = ShareWatchdog(limit: 15) { conn.close() }
        defer { dog.stop() }
        var claimed = false
        do {
            try await c.open()
            guard let commit = ShareHandshake.parseCommit(try await c.readFrame()), commit.version == ShareWire.version else { throw ShareError.badHello }
            let priv = P256.KeyAgreement.PrivateKey()
            let mine = ShareHandshake.hello(service.identity, key: priv.publicKey)
            try await c.writeFrame(mine)
            let theirs = try await c.readFrame()
            guard Data(SHA256.hash(data: theirs)) == commit.hash, let peer = ShareHandshake.parse(theirs),
                  peer.version == ShareWire.version else { throw ShareError.badHello }
            senderID = peer.id
            let k = try ShareHandshake.keys(mine: priv, peer: peer.key, senderHello: theirs, receiverHello: mine, iAmSender: false)
            let ch = ShareChannel(io: c, send: k.send, receive: k.receive)
            code = k.code
            // Both have long-term keys: prove ours first (the sender checks it before sending any file name), then
            // check the sender's proof inside its offer.
            let trust = service.trust
            var senderFP: String?
            var iKnow = false
            let t = ShareHandshake.transcript(senderHello: theirs, receiverHello: mine)
            let mutual = service.identity.signing != nil && peer.identity != nil
            if mutual, let mySign = service.identity.signing, let theirKey = peer.identity {
                let fp = ShareHandshake.fingerprint(theirKey)
                senderFP = fp
                iKnow = trust.isKnown(fp)
                try await ch.sendJSON(["type": "proof", "sig": ShareHandshake.prove(mySign, role: ShareWire.proofReceiver, transcript: t), "knows": iKnow])
            }
            let raw = try await ch.receiveJSON()
            if raw["type"] as? String == "visit" {
                // A wave or a note: shown at once, so only from a Void both sides already know, proved by key.
                func no(_ why: String) async { try? await ch.sendJSON(["type": "decline", "reason": why]); c.close() }
                guard mutual, let theirKey = peer.identity, let fp = senderFP else { await no("unknown"); return }
                guard ShareHandshake.verify(theirKey, role: ShareWire.proofSender, transcript: t, proof: raw["proof"]) else { await no("invalid"); return }
                guard iKnow, raw["knows"] as? Bool == true else { await no("unknown"); return }
                guard let v = ShareVisit.parse(raw) else { await no("invalid"); return }
                guard service.allowsVisits() else { await no("off"); return }
                guard !service.isBusy(), service.noteVisit(fp) else { await no("busy"); return }
                DispatchQueue.main.async { self.service.onVisit?(v) }
                try? await ch.sendJSON(["type": "received"])
                c.close()
                return
            }
            guard let offer = ShareOffer.parse(raw) else {
                try? await ch.sendJSON(["type": "decline", "reason": "invalid"])
                throw ShareError.invalid("offer")
            }
            if mutual, let theirKey = peer.identity {
                guard ShareHandshake.verify(theirKey, role: ShareWire.proofSender, transcript: t, proof: raw["proof"]) else {
                    try? await ch.sendJSON(["type": "decline", "reason": "invalid"])
                    throw ShareError.invalid("proof")
                }
                peerKnown = iKnow && raw["knows"] as? Bool == true
            }
            impostor = !peerKnown && trust.claimsKnownName(offer.name, fingerprint: senderFP)
            self.offer = offer
            func turnAway(_ why: String) async {
                try? await ch.sendJSON(["type": "decline", "reason": why])
                DispatchQueue.main.async { self.service.onTurnedAway?(offer, why) }
            }
            if service.isBusy() { await turnAway("busy"); c.close(); return }
            if service.recentlyDeclined(peer.id) { try? await ch.sendJSON(["type": "decline", "reason": "declined"]); c.close(); return }
            guard service.claim(self) else { await turnAway("busy"); c.close(); return }
            claimed = true
            let room = service.freeSpace(service.destination)
            guard room - offer.total > 200 << 20 else { await turnAway("space"); throw ShareError.cancelled }

            // Ask, and wait for an answer (or say no after a while).
            dog.limit = 0
            let yes: Bool = await withCheckedContinuation { k in
                gate.lock(); decision = k; gate.unlock()
                DispatchQueue.main.async { self.service.onOffer?(self) ?? self.decline() }
                DispatchQueue.global().asyncAfter(deadline: .now() + service.askFor) { [weak self] in self?.decline() }
            }
            guard yes, !cancelled else {
                if !cancelled { service.noteDeclined(peer.id) }
                try? await ch.sendJSON(["type": "decline", "reason": cancelled ? "cancelled" : "declined"])
                throw ShareError.cancelled
            }
            dog.limit = ShareWatchdog.stall
            let awake = ShareAwake("Void is receiving files")
            defer { withExtendedLifetime(awake) {} }
            let places = try prepare(offer)
            try await ch.sendJSON(["type": "accept"])
            var got: Int64 = 0
            var shown = Date.distantPast
            for (file, place) in zip(offer.files, places) where file.size > 0 {     // empty ones were made in prepare
                let part = place.appendingPathExtension(String(ShareWire.partSuffix.dropFirst()))
                guard FileManager.default.createFile(atPath: part.path, contents: nil),
                      let h = try? FileHandle(forWritingTo: part) else { throw ShareError.failed("couldn't save") }
                var left = file.size
                do {
                    defer { try? h.close() }
                    while left > 0 {
                        let (kind, d) = try await ch.receive()
                        guard kind == 2, !d.isEmpty, Int64(d.count) <= left else { throw ShareError.badFrame }
                        try h.write(contentsOf: d)
                        dog.touch()
                        left -= Int64(d.count)
                        got += Int64(d.count)
                        if Date().timeIntervalSince(shown) > 0.25 { shown = Date(); emit(.progress(got, offer.total)) }
                    }
                }
                try FileManager.default.moveItem(at: part, to: place)
                Self.markDownloaded(place)
            }
            emit(.progress(got, offer.total))
            guard (try await ch.receiveJSON())["type"] as? String == "done" else { throw ShareError.badFrame }
            try await ch.sendJSON(["type": "received"])
            if let fp = senderFP { trust.remember(fp, name: offer.name) }
            let tops = created
            created = []
            emit(.finished(tops))
        } catch {
            cleanUp()
            if offer != nil, claimed { emit(.failed(cancelled ? "cancelled" : ShareSender.describe(error))) }
        }
        if claimed { service.release(self) }
        c.close()
    }

    /// Where each file goes: under a top-level name that isn't taken yet (" 2", " 3"… as Finder would), folders made.
    private func prepare(_ offer: ShareOffer) throws -> [URL] {
        let fm = FileManager.default
        try fm.createDirectory(at: service.destination, withIntermediateDirectories: true)
        var tops: [String: URL] = [:]
        var out: [URL] = []
        for f in offer.files {
            let parts = f.path.split(separator: "/").map(String.init)
            let topName = parts[0]
            let top: URL
            if let t = tops[topName.lowercased()] { top = t } else {
                top = Self.unique(topName, in: service.destination)
                tops[topName.lowercased()] = top
                created.append(top)
                if parts.count > 1 { try fm.createDirectory(at: top, withIntermediateDirectories: true) }
            }
            var place = top
            for p in parts.dropFirst() { place.appendPathComponent(p) }
            if parts.count > 2 { try fm.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true) }
            if parts.count == 1 { _ = fm.createFile(atPath: place.path + ShareWire.partSuffix, contents: nil) }
            out.append(place)
        }
        // Empty files have no data to wait for: make them now.
        for (f, place) in zip(offer.files, out) where f.size == 0 {
            _ = fm.createFile(atPath: place.path, contents: nil)
            try? fm.removeItem(atPath: place.path + ShareWire.partSuffix)
            Self.markDownloaded(place)
        }
        return out
    }

    static func unique(_ name: String, in dir: URL) -> URL {
        let fm = FileManager.default
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        var dest = dir.appendingPathComponent(name)
        var i = 2
        while fm.fileExists(atPath: dest.path) || fm.fileExists(atPath: dest.path + ShareWire.partSuffix) {
            dest = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)")
            i += 1
        }
        return dest
    }

    /// Like a download, so macOS still checks anything you open from it (an app, a script).
    static func markDownloaded(_ url: URL) {
        var v = URLResourceValues()
        v.quarantineProperties = [kLSQuarantineAgentNameKey as String: "Void", kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String]
        var u = url
        try? u.setResourceValues(v)
    }

    private func cleanUp() {
        let fm = FileManager.default
        for top in created {
            try? fm.removeItem(at: top)
            try? fm.removeItem(atPath: top.path + ShareWire.partSuffix)
        }
        created = []
    }
}

// MARK: Finding other Voids

/// Other Voids on the same network, by name. Notices when macOS has said no to local network access.
final class ShareBrowser {
    struct Peer: Hashable {
        let id: String
        let name: String
        let endpoint: NWEndpoint
    }

    private(set) var peers: [Peer] = []
    /// macOS refused local network access (System Settings → Privacy & Security → Local Network).
    private(set) var denied = false
    var onChange: (() -> Void)?
    private let ownID: String
    private var browser: NWBrowser?

    init(ownID: String) { self.ownID = ownID }

    func start() {
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: ShareWire.serviceType, domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            var list: [Peer] = []
            for r in results {
                guard case let .service(name, _, _, _) = r.endpoint else { continue }
                var id = name
                if case let .bonjour(txt) = r.metadata, let tid = txt["id"] {
                    if tid == self.ownID { continue }
                    if let v = txt["v"], v != "\(ShareWire.version)" { continue }
                    id = tid
                }
                list.append(Peer(id: id, name: ShareWire.cleanName(name), endpoint: r.endpoint))
            }
            self.peers = list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            self.onChange?()
        }
        b.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .waiting(let e), .failed(let e):
                if case .dns(let code) = e, code == -65570 { self.denied = true; self.onChange?() }   // kDNSServiceErr_PolicyDenied
            case .ready:
                if self.denied { self.denied = false; self.onChange?() }
            default: break
            }
        }
        browser = b
        b.start(queue: .main)
    }

    func stop() {
        browser?.cancel()
        browser = nil
        peers = []
    }
}

// MARK: - On screen

/// A yes/no that can be read from another thread (the listener asks whether Void is busy).
final class ShareFlag {
    private let lock = NSLock()
    private var v = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return v }
        set { lock.lock(); v = newValue; lock.unlock() }
    }
}

enum ShareText {
    static func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }

    /// "Film.mp4 · 2.4 GB", or "3 items · 2.4 GB" (counting what you picked, not every file in a folder).
    static func summary(_ paths: [String], total: Int64) -> String {
        let tops = Array(Set(paths.map { String($0.split(separator: "/").first ?? "") })).sorted()
        guard tops.count == 1, let one = tops.first else { return "\(tops.count) items · \(size(total))" }
        let name = one.count > 40 ? String(one.prefix(39)) + "…" : one
        return paths.count == 1 ? "\(name) · \(size(total))" : "\(name) (\(paths.count) files) · \(size(total))"
    }
}

/// Asks whether to take a delivery. It never takes the keyboard (a stray Return can't accept) and stays until
/// you answer or the sender gives up.
final class SharePanel: NSPanel {
    private final class Button: NSButton {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
    var onAccept: (() -> Void)?
    var onDecline: (() -> Void)?
    static let size = CGSize(width: 300, height: 104)

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(from name: String, what: String, code: String, known: Bool = false, impostor: Bool = false) {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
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
        let title = NSTextField(labelWithString: impostor ? "A delivery from someone calling itself \(name)" : "A delivery from \(name)")
        title.font = .boldSystemFont(ofSize: 13)
        title.lineBreakMode = .byTruncatingTail
        title.frame = CGRect(x: 14, y: 76, width: 272, height: 18)
        let detail = NSTextField(labelWithString: what)
        detail.font = .systemFont(ofSize: 12)
        detail.lineBreakMode = .byTruncatingMiddle
        detail.frame = CGRect(x: 14, y: 54, width: 272, height: 17)
        let code = NSTextField(labelWithString: known ? "✓ a Void you know" : impostor ? "code \(code) · check it" : "code \(code)")
        code.font = .monospacedDigitSystemFont(ofSize: 11, weight: impostor ? .semibold : .regular)
        code.textColor = impostor ? .systemOrange : .secondaryLabelColor
        code.frame = CGRect(x: 14, y: 16, width: 110, height: 15)
        code.toolTip = known ? "You've finished a delivery with this Void before, and it proved it's the same one, so there's no code to compare."
            : impostor ? "This isn't the \(name) you know: it has a different key. Only accept if the sender's Void shows the same code."
            : "The sender's Void shows the same code"
        let no = Button(title: L("Decline"), target: nil, action: nil)
        no.bezelStyle = .rounded
        no.frame = CGRect(x: 124, y: 9, width: 80, height: 28)
        let yes = Button(title: L("Accept"), target: nil, action: nil)
        yes.bezelStyle = .rounded
        yes.frame = CGRect(x: 206, y: 9, width: 82, height: 28)
        no.target = self; no.action = #selector(declined)
        yes.target = self; yes.action = #selector(accepted)
        [title, detail, code, no, yes].forEach(box.addSubview)
        contentView = box
    }

    /// Above `point` (screen coordinates), kept on that screen.
    func show(above point: CGPoint) {
        let scr = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens[0]
        let vf = scr.visibleFrame
        let x = min(max(point.x - Self.size.width / 2, vf.minX + 8), vf.maxX - Self.size.width - 8)
        let y = min(max(point.y + 8, vf.minY + 8), vf.maxY - Self.size.height - 8)
        setFrameOrigin(CGPoint(x: x.rounded(), y: y.rounded()))
        orderFrontRegardless()
    }

    @objc private func accepted() { orderOut(nil); onAccept?(); onAccept = nil; onDecline = nil }
    @objc private func declined() { orderOut(nil); onDecline?(); onAccept = nil; onDecline = nil }
}

/// What a menu item carries when you pick where to send.
final class ShareJob: NSObject {
    let urls: [URL]
    let peer: ShareBrowser.Peer
    init(_ urls: [URL], _ peer: ShareBrowser.Peer) {
        self.urls = urls
        self.peer = peer
    }
}
