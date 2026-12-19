import Foundation

/// Managed file storage (spec 4, 7.3): large bytes live as files in
/// Application Support, Core Data keeps metadata/references. Backup-v2
/// media travels as data URLs; this service converts at the boundary so
/// avatar/wallpaper/attachments can be file-backed locally (Phase 5)
/// without changing the wire format.
struct FileStorageService {
    enum Area: String, CaseIterable {
        case media, recovery, quarantine, staging, session
    }

    let root: URL
    private let fileManager: FileManager

    init(root: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        if let root {
            self.root = root
        } else {
            let support = fileManager.urls(for: .applicationSupportDirectory,
                                           in: .userDomainMask).first
                ?? fileManager.temporaryDirectory
            self.root = support.appendingPathComponent("KnowlyFiles", isDirectory: true)
        }
    }

    func directory(_ area: Area) throws -> URL {
        let url = root.appendingPathComponent(area.rawValue, isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Reject path traversal in caller-supplied names (imported IDs are
    /// untrusted input).
    static func safeFileName(_ name: String) -> String? {
        guard !name.isEmpty, name.count <= 200,
              !name.contains("/"), !name.contains("\\"), !name.contains(".."),
              !name.hasPrefix(".") else { return nil }
        return name
    }

    /// Atomic write: temp file in the same directory, then rename, so an
    /// interrupted write never leaves a torn file at the final path.
    @discardableResult
    func write(_ data: Data, area: Area, name: String) throws -> URL {
        guard let safe = Self.safeFileName(name) else {
            throw KnowlyError.validationFailed(reason: "Unsafe file name.")
        }
        let dir = try directory(area)
        let destination = dir.appendingPathComponent(safe)
        let temp = dir.appendingPathComponent(".\(safe).tmp-\(UUID().uuidString)")
        try data.write(to: temp, options: [.atomic])
        if fileManager.fileExists(atPath: destination.path) {
            _ = try fileManager.replaceItemAt(destination, withItemAt: temp)
        } else {
            try fileManager.moveItem(at: temp, to: destination)
        }
        return destination
    }

    func read(area: Area, name: String) throws -> Data {
        guard let safe = Self.safeFileName(name) else {
            throw KnowlyError.validationFailed(reason: "Unsafe file name.")
        }
        return try Data(contentsOf: directory(area).appendingPathComponent(safe))
    }

    func list(_ area: Area) -> [URL] {
        let dir = (try? directory(area)) ?? root
        let urls = (try? fileManager.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.sorted {
            let lhs = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            let rhs = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            return lhs > rhs
        }
    }

    func remove(_ url: URL) throws {
        // Only ever delete inside our own root.
        guard url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path) else {
            throw KnowlyError.validationFailed(reason: "Refusing to delete outside Knowly storage.")
        }
        try fileManager.removeItem(at: url)
    }

    // MARK: Data URLs (backup-v2 media boundary)

    static func decodeDataURL(_ value: String, maxBytes: Int = 64 * 1024 * 1024)
        -> (mimeType: String, data: Data)? {
        guard value.hasPrefix("data:"),
              let comma = value.firstIndex(of: ",") else { return nil }
        let header = value[value.index(value.startIndex, offsetBy: 5)..<comma]
        guard header.hasSuffix(";base64") else { return nil }
        let mime = String(header.dropLast(";base64".count))
        let payload = String(value[value.index(after: comma)...])
        guard payload.count <= maxBytes * 4 / 3 + 4,
              let data = Data(base64Encoded: payload), data.count <= maxBytes else { return nil }
        return (mime.isEmpty ? "application/octet-stream" : mime, data)
    }

    static func encodeDataURL(mimeType: String, data: Data) -> String {
        "data:\(mimeType);base64,\(data.base64EncodedString())"
    }
}
