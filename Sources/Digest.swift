import Cocoa
import Vision
import AVFoundation
import PDFKit
import Quartz
import CoreImage
import UniformTypeIdentifiers

/// Void "digests" files: turns them into something new. Results are always new files in the
/// Pocket (never overwriting the original), and land on the clipboard.
enum Digest {
    enum Action: String, CaseIterable {
        case cutout, png, jpg, shrink, gif, smallerVideo, mergePDF, compressPDF

        var title: String {
            switch self {
            case .cutout: return "Cut out the background"
            case .png: return "Convert to PNG"
            case .jpg: return "Convert to JPG"
            case .shrink: return "Shrink"
            case .gif: return "Make a GIF (first 10 s)"
            case .smallerVideo: return "Make a smaller MP4"
            case .mergePDF: return "Merge into one PDF"
            case .compressPDF: return "Compress PDF"
            }
        }
    }

    struct Failure: LocalizedError {
        let message: String
        /// Not really a failure: there was nothing to make smaller. Void still did its digesting.
        var alreadySmall = false
        var errorDescription: String? { message }
    }

    static func type(of url: URL) -> UTType? { UTType(filenameExtension: url.pathExtension.lowercased()) }

    /// What can be done with these files.
    static func actions(for urls: [URL]) -> [Action] {
        let types = urls.map(type(of:))
        if urls.count > 1 {
            return types.allSatisfy { $0?.conforms(to: .pdf) == true } ? [.mergePDF] : []
        }
        guard let t = types.first ?? nil else { return [] }
        if t.conforms(to: .pdf) { return [.compressPDF] }
        if t.conforms(to: .image) {
            var list: [Action] = [.cutout]
            if !t.conforms(to: .png) { list.append(.png) }
            if !t.conforms(to: .jpeg) { list.append(.jpg) }
            list.append(.shrink)
            return list
        }
        if t.conforms(to: .movie) || t.conforms(to: .video) || t.conforms(to: .audiovisualContent) { return [.gif, .smallerVideo] }
        return []
    }

    /// Runs off the main thread; `done` is called on the main thread.
    static func run(_ action: Action, on urls: [URL], done: @escaping (Result<URL, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let finish: (Result<URL, Error>) -> Void = { r in DispatchQueue.main.async { done(r) } }
            do {
                try FileManager.default.createDirectory(at: Pocket.folder, withIntermediateDirectories: true)
                switch action {
                case .cutout: finish(.success(try cutout(urls[0])))
                case .png: finish(.success(try convert(urls[0], to: .png, ext: "png", suffix: "")))
                case .jpg: finish(.success(try convert(urls[0], to: .jpeg, ext: "jpg", suffix: "")))
                case .shrink: finish(.success(try shrink(urls[0])))
                case .gif: finish(.success(try gif(urls[0])))
                case .mergePDF: finish(.success(try merge(urls)))
                case .compressPDF: finish(.success(try compress(urls[0])))
                case .smallerVideo: smallerVideo(urls[0], done: finish)
                }
            } catch {
                finish(.failure(error))
            }
        }
    }

    // MARK: Images

    private static func output(_ url: URL, suffix: String, ext: String) -> URL {
        let stem = url.deletingPathExtension().lastPathComponent
        return Pocket.uniqueDestination(for: suffix.isEmpty ? "\(stem).\(ext)" : "\(stem) \(suffix).\(ext)")
    }

    private static func write(_ image: CGImage, to url: URL, as type: UTType, quality: Double = 0.9) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw Failure(message: "can't write that")
        }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Failure(message: "can't write that") }
    }

    private static func loadImage(_ url: URL, maxPixel: Int? = nil) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw Failure(message: "can't read that image") }
        var opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        if let m = maxPixel {
            opts[kCGImageSourceThumbnailMaxPixelSize] = m
        } else if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int {
            opts[kCGImageSourceThumbnailMaxPixelSize] = max(w, h)
        }
        guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
            throw Failure(message: "can't read that image")
        }
        return img
    }

    private static func convert(_ url: URL, to type: UTType, ext: String, suffix: String) throws -> URL {
        let img = try loadImage(url)
        let out = output(url, suffix: suffix, ext: ext)
        try write(img, to: out, as: type)
        return out
    }

    /// Half the size (never below 400 px on the long side). Keeps transparency as PNG, else JPG.
    private static func shrink(_ url: URL) throws -> URL {
        let full = try loadImage(url)
        let target = max(400, max(full.width, full.height) / 2)
        let img = try loadImage(url, maxPixel: target)
        let hasAlpha = ![.none, .noneSkipLast, .noneSkipFirst].contains(img.alphaInfo)
        let out = output(url, suffix: "small", ext: hasAlpha ? "png" : "jpg")
        try write(img, to: out, as: hasAlpha ? .png : .jpeg, quality: 0.82)
        return out
    }

    /// Lifts the subject off its background (Vision, on this Mac — nothing is uploaded).
    private static func cutout(_ url: URL) throws -> URL {
        let img = try loadImage(url)
        guard #available(macOS 14.0, *) else { throw Failure(message: "needs macOS 14") }
        let handler = VNImageRequestHandler(cgImage: img)
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else {
            throw Failure(message: "couldn't find a subject")
        }
        let buffer = try result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: false)
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let cg = CIContext().createCGImage(ci, from: ci.extent) else { throw Failure(message: "couldn't cut it out") }
        let out = output(url, suffix: "cutout", ext: "png")
        try write(cg, to: out, as: .png)
        return out
    }

    // MARK: Video

    /// The first 10 seconds at 10 frames a second, at most 480 px wide.
    private static func gif(_ url: URL) throws -> URL {
        let asset = AVURLAsset(url: url)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        gen.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 20)
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 20)
        let seconds = min(10, max(0.5, CMTimeGetSeconds(asset.duration)))
        let fps = 10.0
        let count = Int(seconds * fps)
        let out = output(url, suffix: "", ext: "gif")
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw Failure(message: "can't write the GIF")
        }
        CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        let frameProps = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary
        var added = 0
        for i in 0..<count {
            let t = CMTime(seconds: Double(i) / fps, preferredTimescale: 600)
            if let frame = try? gen.copyCGImage(at: t, actualTime: nil) {
                CGImageDestinationAddImage(dest, frame, frameProps)
                added += 1
            }
        }
        guard added > 0, CGImageDestinationFinalize(dest) else { throw Failure(message: "couldn't read the video") }
        return out
    }

    private static func smallerVideo(_ url: URL, done: @escaping (Result<URL, Error>) -> Void) {
        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            done(.failure(Failure(message: "can't shrink that video")))
            return
        }
        let out = output(url, suffix: "small", ext: "mp4")
        session.outputURL = out
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.exportAsynchronously {
            if session.status == .completed {
                done(.success(out))
            } else {
                done(.failure(Failure(message: session.error?.localizedDescription ?? "couldn't shrink the video")))
            }
        }
    }

    // MARK: PDF

    private static func merge(_ urls: [URL]) throws -> URL {
        let merged = PDFDocument()
        for u in urls {
            guard let doc = PDFDocument(url: u) else { throw Failure(message: "can't read \(u.lastPathComponent)") }
            for i in 0..<doc.pageCount {
                if let page = doc.page(at: i) { merged.insert(page, at: merged.pageCount) }
            }
        }
        let out = Pocket.uniqueDestination(for: "Merged.pdf")
        guard merged.write(to: out) else { throw Failure(message: "couldn't write the PDF") }
        return out
    }

    /// Uses macOS's own "Reduce File Size" filter (the one Preview uses). Keeps text selectable.
    private static func compress(_ url: URL) throws -> URL {
        guard let doc = PDFDocument(url: url) else { throw Failure(message: "can't read that PDF") }
        let out = output(url, suffix: "small", ext: "pdf")
        var options: [PDFDocumentWriteOption: Any] = [:]
        if #available(macOS 13.4, *) {
            options[.saveImagesAsJPEGOption] = true
            options[.optimizeImagesForScreenOption] = true
        }
        if let filter = QuartzFilter(url: URL(fileURLWithPath: "/System/Library/Filters/Reduce File Size.qfilter")) {
            options[PDFDocumentWriteOption(rawValue: "QuartzFilter")] = filter
        }
        guard doc.write(to: out, withOptions: options) else { throw Failure(message: "couldn't write the PDF") }
        let before = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let after = (try? out.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if before > 0 && after >= before {
            try? FileManager.default.removeItem(at: out)
            throw Failure(message: "it's already as small as it gets", alreadySmall: true)
        }
        return out
    }
}
