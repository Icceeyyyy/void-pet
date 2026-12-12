import Cocoa
import CryptoKit
import UniformTypeIdentifiers

/// Void's pocket: files dropped on it are kept as copies here, and put on the clipboard.
/// Devouring (⌥-drop) only ever moves files to the Trash, so they can always be put back.
enum Pocket {
    /// Tests point this somewhere disposable.
    static var folderOverride: URL?
    /// Tests only (with a disposable folder): pretend everything was kept this many seconds earlier.
    static var ageShift: TimeInterval = 0

    static var folder: URL {
        if let o = folderOverride { return o }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Void/Pocket", isDirectory: true)
    }

    /// Copies files into the pocket and puts the copies on the pasteboard. Returns the copies.
    @discardableResult
    static func keep(_ urls: [URL], pasteboard: NSPasteboard = .general) -> [URL] {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var kept: [URL] = []
        for src in urls {
            let dest = uniqueDestination(for: src.lastPathComponent)
            do {
                try fm.copyItem(at: src, to: dest)
                kept.append(dest)
            } catch {
                NSLog("Void: couldn't keep \(src.path): \(error.localizedDescription)")
                Diagnostics.note("couldn't keep a dropped file (\((error as NSError).domain) \((error as NSError).code))")
            }
        }
        if !kept.isEmpty { copyToPasteboard(kept, pasteboard: pasteboard) }
        return kept
    }

    /// Moves files to the Trash. Returns how many went.
    @discardableResult
    static func devour(_ urls: [URL]) -> Int {
        var n = 0
        for u in urls {
            do {
                try FileManager.default.trashItem(at: u, resultingItemURL: nil)
                n += 1
            } catch {
                NSLog("Void: couldn't devour \(u.path): \(error.localizedDescription)")
                Diagnostics.note("couldn't move a file to the Trash (\((error as NSError).domain) \((error as NSError).code))")
            }
        }
        return n
    }

    /// Kept files, newest first.
    static func items() -> [URL] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey]
        guard let list = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys,
                                                                       options: [.skipsHiddenFiles]) else { return [] }
        func date(_ u: URL) -> Date {
            let v = try? u.resourceValues(forKeys: Set(keys))
            return v?.addedToDirectoryDate ?? v?.creationDate ?? .distantPast
        }
        // A delivery still arriving isn't kept yet.
        return list.filter { !$0.lastPathComponent.hasSuffix(".voidpart") }.sorted { date($0) > date($1) }
    }

    /// Moves everything in the pocket to the Trash.
    static func empty() -> Int { devour(items()) }

    // MARK: Tidying

    enum Kind: String, CaseIterable {
        case pictures, documents, videos, audio, archives, folders, other
        var title: String {
            switch self {
            case .pictures: return "Pictures"
            case .documents: return "Documents"
            case .videos: return "Videos"
            case .audio: return "Audio"
            case .archives: return "Archives"
            case .folders: return "Folders"
            case .other: return "Other"
            }
        }
        var icon: String {
            switch self {
            case .pictures: return "photo"
            case .documents: return "doc.text"
            case .videos: return "film"
            case .audio: return "waveform"
            case .archives: return "archivebox"
            case .folders: return "folder"
            case .other: return "doc"
            }
        }
        static func of(_ url: URL, isFolder: Bool) -> Kind {
            if isFolder { return .folders }
            guard let t = UTType(filenameExtension: url.pathExtension) else { return .other }
            if t.conforms(to: .image) { return .pictures }
            if t.conforms(to: .movie) || t.conforms(to: .video) { return .videos }
            if t.conforms(to: .audio) { return .audio }
            if t.conforms(to: .archive) || t.conforms(to: .diskImage) { return .archives }
            if t.conforms(to: .pdf) || t.conforms(to: .text) || t.conforms(to: .presentation) || t.conforms(to: .spreadsheet)
                || t.conforms(to: .compositeContent) || t.conforms(to: .rtf) { return .documents }
            return .other
        }
    }

    enum Sort: String, CaseIterable {
        case newest, oldest, name, largest
        var title: String {
            switch self {
            case .newest: return "Newest first"
            case .oldest: return "Oldest first"
            case .name: return "Name"
            case .largest: return "Largest first"
            }
        }
    }

    /// A kept file and what the Pocket page shows about it.
    struct Entry: Equatable, Identifiable {
        let url: URL
        var id: URL { url }
        var name: String { url.lastPathComponent }
        /// When it went into the Pocket (for showing and sorting; falls back to the creation date).
        let added: Date
        /// The file system recorded when it went into the Pocket. Tidying only ever goes by this.
        let addedKnown: Bool
        let size: Int64
        let isFolder: Bool
        let kind: Kind
        var sizeText: String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
    }

    static func entries() -> [Entry] {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .creationDateKey, .fileSizeKey, .isDirectoryKey]
        return items().map { u in
            let v = try? u.resourceValues(forKeys: keys)
            let folder = v?.isDirectory == true
            return Entry(url: u, added: (v?.addedToDirectoryDate ?? v?.creationDate ?? Date()).addingTimeInterval(-ageShift),
                         addedKnown: v?.addedToDirectoryDate != nil,
                         size: folder ? folderSize(u) : Int64(v?.fileSize ?? 0), isFolder: folder, kind: .of(u, isFolder: folder))
        }
    }

    /// Size of everything in a kept folder (stops counting after 5,000 items).
    private static func folderSize(_ url: URL) -> Int64 {
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0, n = 0
        for case let f as URL in e {
            total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            n += 1
            if n >= 5000 { break }
        }
        return total
    }

    static func sorted(_ list: [Entry], by sort: Sort) -> [Entry] {
        switch sort {
        case .newest: return list.sorted { $0.added > $1.added }
        case .oldest: return list.sorted { $0.added < $1.added }
        case .name: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .largest: return list.sorted { $0.size > $1.size }
        }
    }

    /// Every word typed must appear in the name, in any order and case.
    static func matching(_ list: [Entry], _ query: String) -> [Entry] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return list }
        return list.filter { e in let n = e.name.lowercased(); return words.allSatisfy { n.contains($0) } }
    }

    /// Kept more than `days` days ago. A file whose kept date isn't known is never old.
    static func older(than days: Int, in list: [Entry], now: Date = Date()) -> [Entry] {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        return list.filter { $0.addedKnown && $0.added < cutoff }
    }

    /// Files with exactly the same contents, in groups; the first of each group is the one kept earliest
    /// (the one to keep), the rest are the extra copies. Folders are left out.
    static func duplicates(in list: [Entry]) -> [[Entry]] {
        let bySize = Dictionary(grouping: list.filter { !$0.isFolder && $0.size > 0 }, by: \.size).values.filter { $0.count > 1 }
        var groups: [[Entry]] = []
        for same in bySize {
            let byHash = Dictionary(grouping: same) { hash($0.url) ?? $0.url.path }
            for g in byHash.values where g.count > 1 {
                groups.append(g.sorted { ($0.added, $0.name.count) < ($1.added, $1.name.count) })
            }
        }
        return groups.sorted { $0[0].name.localizedStandardCompare($1[0].name) == .orderedAscending }
    }

    /// SHA-256 of a file's contents, read a megabyte at a time.
    private static func hash(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var sha = SHA256()
        while let chunk = try? h.read(upToCount: 1 << 20), !chunk.isEmpty { sha.update(data: chunk) }
        return sha.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Puts files on the pasteboard so ⌘V pastes them anywhere. A single image also carries its
    /// picture, and a small text file its text, so apps that don't take files can still paste them.
    static func copyToPasteboard(_ urls: [URL], pasteboard pb: NSPasteboard = .general) {
        pb.clearContents()
        guard urls.count == 1, let url = urls.first else {
            pb.writeObjects(urls.map { $0 as NSURL })
            if pb == NSPasteboard.general { ClipboardHistory.shared.noteOwnWrite() }
            return
        }
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        let type = UTType(filenameExtension: url.pathExtension)
        if let type, type.conforms(to: .image), let img = NSImage(contentsOf: url), let tiff = img.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
            if let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
                item.setData(png, forType: .png)
            }
        } else if let type, type.conforms(to: .text),
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 512 * 1024,
                  let text = try? String(contentsOf: url, encoding: .utf8) {
            item.setString(text, forType: .string)
        }
        pb.writeObjects([item])
        if pb == NSPasteboard.general { ClipboardHistory.shared.noteOwnWrite() }
    }

    static func uniqueDestination(for name: String) -> URL {
        let fm = FileManager.default
        var dest = folder.appendingPathComponent(name)
        let stem = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var i = 2
        while fm.fileExists(atPath: dest.path) {
            dest = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(i)" : "\(stem) \(i).\(ext)")
            i += 1
        }
        return dest
    }
}
