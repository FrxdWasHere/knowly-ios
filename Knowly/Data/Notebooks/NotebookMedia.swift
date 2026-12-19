import AVFoundation
import Combine
import CryptoKit
import Foundation
import ImageIO
import PDFKit
import UIKit

/// Phase 5 media boundary. Web stores image/audio/background media as
/// inline data URLs; native stores bytes as managed files (Phase 2
/// FileStorageService, media area) and keeps a `knowly-media:<file>`
/// reference in the payload. Data URLs exist only at the wire boundary:
/// bundle export, backup-v2 snapshot and cloud capture re-encode refs to
/// data URLs; bundle/backup import extracts data URLs back to files.
/// Remote http(s) image srcs are left untouched (web allows URL srcs).
enum NotebookMedia {
    static let refPrefix = "knowly-media:"

    static func isRef(_ src: String) -> Bool { src.hasPrefix(refPrefix) }
    static func fileName(ofRef src: String) -> String {
        String(src.dropFirst(refPrefix.count))
    }

    private static func fileExtension(forMime mime: String) -> String {
        switch mime.lowercased() {
        case "image/jpeg": return "jpg"
        case "image/png": return "png"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/heic": return "heic"
        case "audio/mp4", "audio/m4a", "audio/x-m4a": return "m4a"
        case "audio/mpeg": return "mp3"
        case "audio/wav", "audio/x-wav": return "wav"
        case "audio/webm": return "webm"
        case "audio/ogg": return "ogg"
        case "application/pdf": return "pdf"
        default: return "bin"
        }
    }

    private static func mimeType(forFileName name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "m4a": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "wav": return "audio/wav"
        case "webm": return "audio/webm"
        case "ogg": return "audio/ogg"
        case "pdf": return "application/pdf"
        default: return "application/octet-stream"
        }
    }

    /// Content-addressed name: identical media dedupes to one file
    /// (repeated PDF backgrounds share storage; web had no dedupe).
    static func store(data: Data, mimeType: String,
                      files: FileStorageService) throws -> String {
        let digest = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
        let name = "\(digest).\(fileExtension(forMime: mimeType))"
        if (try? files.read(area: .media, name: name)) == nil {
            try files.write(data, area: .media, name: name)
        }
        return refPrefix + name
    }

    static func data(forSrc src: String,
                     files: FileStorageService) -> Data? {
        if isRef(src) {
            return try? files.read(area: .media, name: fileName(ofRef: src))
        }
        if src.hasPrefix("data:") {
            return FileStorageService.decodeDataURL(src)?.data
        }
        return nil
    }

    /// One src value across the boundary. Extraction failure keeps the
    /// original data URL (never lose media to a storage error).
    static func extractSrc(_ src: String,
                           files: FileStorageService) -> String {
        guard src.hasPrefix("data:"),
              let decoded = FileStorageService.decodeDataURL(src),
              let ref = try? store(data: decoded.data,
                                   mimeType: decoded.mimeType,
                                   files: files) else { return src }
        return ref
    }

    /// Resolution failure keeps the ref visible rather than dropping the
    /// element; export callers surface it as a broken-media warning.
    static func resolveSrc(_ src: String,
                           files: FileStorageService) -> String {
        guard isRef(src),
              let data = try? files.read(area: .media,
                                         name: fileName(ofRef: src))
        else { return src }
        return FileStorageService.encodeDataURL(
            mimeType: mimeType(forFileName: fileName(ofRef: src)), data: data)
    }

    private static func mapMediaFields(
        in page: JSONValue, transform: (String) -> String
    ) -> JSONValue {
        var page = page
        if let background = page["background"]?.stringValue {
            page.set("background", .string(transform(background)))
        }
        if var elements = page["elements"]?.arrayValue {
            for index in elements.indices {
                let type = elements[index]["type"]?.stringValue
                guard type == "image" || type == "audio",
                      let src = elements[index]["src"]?.stringValue
                else { continue }
                elements[index].set("src", .string(transform(src)))
            }
            page.set("elements", .array(elements))
        }
        return page
    }

    /// Wire -> local: data URLs become managed files.
    static func extractMedia(in page: JSONValue,
                             files: FileStorageService) -> JSONValue {
        mapMediaFields(in: page) { extractSrc($0, files: files) }
    }

    /// Local -> wire: refs become data URLs again.
    static func resolveMedia(in page: JSONValue,
                             files: FileStorageService) -> JSONValue {
        mapMediaFields(in: page) { resolveSrc($0, files: files) }
    }

    static func unresolvedRefs(in page: JSONValue,
                               files: FileStorageService) -> [String] {
        var refs: [String] = []
        _ = mapMediaFields(in: page) { src in
            if isRef(src), data(forSrc: src, files: files) == nil {
                refs.append(src)
            }
            return src
        }
        return refs
    }

    /// Downscale an inserted image to the 1600px storage cap (web
    /// render.ts). PNG stays PNG (transparency); else JPEG 0.85.
    /// Returns (data, mime, pixelWidth, pixelHeight).
    static func prepareInsertedImage(
        _ data: Data
    ) -> (data: Data, mimeType: String, width: Double, height: Double)? {
        guard let image = UIImage(data: data), let cg = image.cgImage
        else { return nil }
        let pixelWidth = Double(cg.width), pixelHeight = Double(cg.height)
        let longest = max(pixelWidth, pixelHeight)
        let isPNG = data.starts(with: [0x89, 0x50, 0x4E, 0x47])
        guard longest > NotebookConstants.maxStoredImageDimension else {
            return (data, isPNG ? "image/png" : "image/jpeg",
                    pixelWidth, pixelHeight)
        }
        let scale = NotebookConstants.maxStoredImageDimension / longest
        let size = CGSize(width: (pixelWidth * scale).rounded(),
                          height: (pixelHeight * scale).rounded())
        let renderer = UIGraphicsImageRenderer(size: size)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        if isPNG, let png = resized.pngData() {
            return (png, "image/png", Double(size.width), Double(size.height))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.85)
        else { return nil }
        return (jpeg, "image/jpeg", Double(size.width), Double(size.height))
    }
}

/// Decoded-image cache for page rendering. Cleared on memory warning
/// (A10 / 3 GB device rule); thumbnails and backgrounds share it.
@MainActor
final class NotebookImageCache {
    static let shared = NotebookImageCache()
    private let cache = NSCache<NSString, UIImage>()
    private var observer: NSObjectProtocol?

    init() {
        // Phase 8 A10 budget: bounded count + decoded-byte cost.
        cache.countLimit = PerformanceBudgets.imageCacheCountLimit
        cache.totalCostLimit = PerformanceBudgets.imageCacheCostLimit
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil, queue: .main) { [weak self] _ in
                self?.cache.removeAllObjects()
            }
    }

    func image(forSrc src: String, files: FileStorageService) -> UIImage? {
        if let cached = cache.object(forKey: src as NSString) {
            return cached
        }
        guard let data = NotebookMedia.data(forSrc: src, files: files),
              let image = Self.downsampledImage(from: data)
        else { return nil }
        // Charge decoded bitmap bytes, not compressed file bytes:
        // a small JPEG can decode to tens of MB on a 3 GB device.
        let cost = Int(image.size.width * image.scale)
            * Int(image.size.height * image.scale) * 4
        guard cost <= PerformanceBudgets.imageCacheCostLimit else {
            return image
        }
        cache.setObject(image, forKey: src as NSString, cost: cost)
        return image
    }

    /// Decode via ImageIO thumbnailing so a full-resolution bitmap is
    /// never materialised just to display at notebook size (A10).
    static func downsampledImage(from data: Data) -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize:
                PerformanceBudgets.maxDecodedImageDimension,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let source = CGImageSourceCreateWithData(
                data as CFData, nil),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(
                source, 0, options as CFDictionary)
        else { return UIImage(data: data) }
        return UIImage(cgImage: cgImage)
    }
}

// MARK: - PDF import (PDFKit)

/// PDF import mirrors web behaviour, with PDFKit doing the work:
/// each PDF page is rasterized (scale 1.5, white ground, JPEG 0.86) into
/// a page `background`, template "blank", page size = PDF page size,
/// `searchText` = extracted text (best-effort), createdAt staggered
/// now+pageNumber. Annotations are ordinary notebook elements overlaid
/// on the background — exported/re-imported with the bundle, never
/// written into the PDF. Deviation from web (documented): the source
/// PDF is ALSO retained as a managed file with a local-only index
/// (never in the wire payload), so it can be viewed in PDFKit; the
/// raster background remains what bundle/backup carry, exactly as web.
enum NotebookPDFImporter {
    struct Result {
        var pages: [NotePageModel]
        var imported: Int
        var total: Int
        var truncated: Bool
    }

    enum ImportError: LocalizedError {
        case tooLarge, unreadable, empty
        var errorDescription: String? {
            switch self {
            case .tooLarge:
                return "That PDF is over the 50 MB import limit."
            case .unreadable:
                return "That file couldn't be read as a PDF. Nothing was imported."
            case .empty:
                return "That PDF has no pages. Nothing was imported."
            }
        }
    }

    static func importPDF(data: Data, notebookId: String,
                          sectionId: String?, now: Double,
                          files: FileStorageService) throws -> Result {
        guard data.count <= PdfRules.maxFileSize else {
            throw ImportError.tooLarge
        }
        guard let document = PDFDocument(data: data) else {
            throw ImportError.unreadable
        }
        let plan = PdfRules.importPlan(totalPages: document.pageCount)
        guard plan.total > 0 else { throw ImportError.empty }
        var pages: [NotePageModel] = []
        for index in 0..<plan.imported {
            guard let pdfPage = document.page(at: index) else { continue }
            let bounds = pdfPage.bounds(for: .mediaBox)
            let renderSize = CGSize(
                width: (bounds.width * PdfRules.renderScale).rounded(),
                height: (bounds.height * PdfRules.renderScale).rounded())
            let renderer = UIGraphicsImageRenderer(size: renderSize)
            let image = renderer.image { context in
                // JPEG has no alpha: white ground first (web rule).
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: renderSize))
                context.cgContext.translateBy(x: 0, y: renderSize.height)
                context.cgContext.scaleBy(x: PdfRules.renderScale,
                                          y: -PdfRules.renderScale)
                context.cgContext.translateBy(x: -bounds.origin.x,
                                              y: -bounds.origin.y)
                pdfPage.draw(with: .mediaBox, to: context.cgContext)
            }
            guard let jpeg = image.jpegData(
                compressionQuality: PdfRules.jpegQuality) else { continue }
            let background = (try? NotebookMedia.store(
                data: jpeg, mimeType: "image/jpeg", files: files))
                ?? FileStorageService.encodeDataURL(
                    mimeType: "image/jpeg", data: jpeg)
            let searchText = (pdfPage.string ?? "")
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }.joined(separator: " ")
            var page = NotePageModel.empty(
                notebookId: notebookId, template: .blank,
                width: Double(bounds.width.rounded()),
                height: Double(bounds.height.rounded()),
                sectionId: sectionId, now: now + Double(index + 1))
            page.set("background", .string(background))
            page.set("templateOpacity", .number(100))
            if !searchText.isEmpty {
                page.set("searchText", .string(searchText))
            }
            pages.append(page)
        }
        guard !pages.isEmpty else { throw ImportError.unreadable }
        // Retain source PDF locally (index is device-local, not wire).
        if let ref = try? NotebookMedia.store(
            data: data, mimeType: "application/pdf", files: files) {
            recordSource(ref: ref, notebookId: notebookId, files: files)
        }
        return Result(pages: pages, imported: pages.count,
                      total: plan.total, truncated: plan.truncated)
    }

    private static let indexName = "pdf-source-index.json"

    private static func recordSource(ref: String, notebookId: String,
                                     files: FileStorageService) {
        var index = sourceIndex(files: files)
        index[notebookId] = ref
        if let data = try? JSONSerialization.data(
            withJSONObject: index, options: [.sortedKeys]) {
            try? files.write(data, area: .media, name: indexName)
        }
    }

    static func sourceIndex(files: FileStorageService) -> [String: String] {
        guard let data = try? files.read(area: .media, name: indexName),
              let object = try? JSONSerialization.jsonObject(with: data),
              let index = object as? [String: String] else { return [:] }
        return index
    }

    static func sourceURL(notebookId: String,
                          files: FileStorageService) -> URL? {
        guard let ref = sourceIndex(files: files)[notebookId],
              NotebookMedia.isRef(ref),
              let directory = try? files.directory(.media) else { return nil }
        let url = directory.appendingPathComponent(
            NotebookMedia.fileName(ofRef: ref))
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

// MARK: - Audio record / playback

/// Voice-note recorder: AAC .m4a (web-playable), 10-minute auto-stop cap,
/// 100 ms peak sampling downsampled to 48 bars. Transcript is manual —
/// typed or pasted from OS dictation; no STT is invented.
@MainActor
final class NotebookAudioRecorder: NSObject, ObservableObject,
    AVAudioRecorderDelegate {
    @Published private(set) var isRecording = false
    @Published private(set) var elapsedMs: Double = 0
    @Published var errorMessage: String?

    private var recorder: AVAudioRecorder?
    private var timer: Timer?
    private var peaks: [Double] = []
    private var startedAt: Date?
    var onFinish: ((Data, Double, [Double]) -> Void)?

    func requestPermissionAndStart() {
        AVAudioSession.sharedInstance().requestRecordPermission {
            [weak self] granted in
            Task { @MainActor in
                guard let self else { return }
                if granted {
                    self.start()
                } else {
                    self.errorMessage = "Microphone access is off. "
                        + "Turn it on in Settings to record a voice note."
                }
            }
        }
    }

    private func start() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-recording-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.delegate = self
            recorder.isMeteringEnabled = true
            guard recorder.record() else {
                errorMessage = "Recording couldn't start. Try again."
                return
            }
            self.recorder = recorder
            peaks = []
            elapsedMs = 0
            startedAt = Date()
            isRecording = true
            timer = Timer.scheduledTimer(
                withTimeInterval: AudioRules.waveformSampleMs / 1000,
                repeats: true) { [weak self] _ in
                    Task { @MainActor in self?.tick() }
                }
        } catch {
            errorMessage = "Recording couldn't start. Try again."
        }
    }

    private func tick() {
        guard let recorder, let startedAt else { return }
        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0)
        peaks.append(power <= -60 ? 0 : pow(10, Double(power) / 20))
        elapsedMs = Date().timeIntervalSince(startedAt) * 1000
        if AudioRules.recordingHitCap(elapsedMs) {
            stop()
        }
    }

    func stop() {
        guard let recorder else { return }
        timer?.invalidate()
        timer = nil
        let duration = elapsedMs
        recorder.stop()
        isRecording = false
        let url = recorder.url
        self.recorder = nil
        defer { try? FileManager.default.removeItem(at: url) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty,
              data.count <= AudioRules.maxBytes else {
            errorMessage = "That recording couldn't be saved."
            return
        }
        onFinish?(data, min(duration, AudioRules.maxDurationMs),
                  AudioRules.downsampleWaveform(peaks))
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        recorder?.stop()
        if let url = recorder?.url {
            try? FileManager.default.removeItem(at: url)
        }
        recorder = nil
        isRecording = false
    }
}

@MainActor
final class NotebookAudioPlayer: NSObject, ObservableObject,
    AVAudioPlayerDelegate {
    @Published private(set) var playingElementID: String?
    @Published var errorMessage: String?
    private var player: AVAudioPlayer?
    private var tempURL: URL?

    func toggle(elementID: String, src: String,
                files: FileStorageService) {
        if playingElementID == elementID {
            stop()
            return
        }
        stop()
        guard let data = NotebookMedia.data(forSrc: src, files: files)
        else {
            errorMessage = "That recording's audio file is missing."
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            // AVAudioPlayer sniffs m4a/mp3/wav from data; webm/opus from
            // web MediaRecorder may not decode on iOS — surface, don't hide.
            let player = try AVAudioPlayer(data: data)
            player.delegate = self
            guard player.play() else {
                errorMessage = "That recording couldn't be played on this device."
                return
            }
            self.player = player
            playingElementID = elementID
        } catch {
            errorMessage = "That recording couldn't be played on this device. "
                + "Its transcript and label are still here."
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playingElementID = nil
        if let tempURL { try? FileManager.default.removeItem(at: tempURL) }
        tempURL = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer, successfully flag: Bool
    ) {
        Task { @MainActor in self.stop() }
    }
}
