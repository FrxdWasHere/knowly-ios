import Foundation

/// Backup-v2 codec (spec section 9). Mirrors web `src/lib/backup-v2.ts`
/// at commit 4232b19: envelope, manifest counts, error strings, replace-only
/// semantics. Disclosed native deviations (docs/phase2/01):
/// - D-POTATO-1: native export strips `state.settings.potatoMode`
///   (device-local, Fred's rule; web export leaks it — fixture F-14a).
///   Import ignores the field either way, like web.
/// - D-PREVIEW-1: preview counts are recomputed from the payload, never
///   trusted from the manifest; a lying manifest (F-11c) warns instead.
/// - D-STRICT-1: damaged internals (F-17) are rejected with an explicit
///   problem list before any mutation; web shallow-parses and repairs.
///   Nothing is ever partially applied.
enum BackupV2 {
    static let bundleVersion = 2
    static let kind = "knowly-backup"
    /// Refuse absurd inputs before parsing (zip-bomb style JSON). Web has
    /// no cap; 256 MiB matches the chunked-sync raw ceiling (spec 10.2).
    static let maxBundleBytes = 256 * 1024 * 1024

    struct Counts: Equatable {
        var decks = 0, cards = 0, courses = 0, modules = 0, sessions = 0
        var notebooks = 0, notebookPages = 0, restorePoints = 0, modulePrintPages = 0
    }

    struct Preview: Equatable {
        var version: Int
        var appVersion: String
        var createdAt: String
        var owner: String
        var counts: Counts
        var byteSize: Int
        var warnings: [String] = []
        /// One-line preview, same wording as web `describeBackupPreview`.
        var summaryLine: String {
            func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
            return "\(plural(counts.decks, "deck")), \(plural(counts.cards, "card")), "
                + "\(plural(counts.notebooks, "notebook")), "
                + "\(counts.restorePoints) restore point\(counts.restorePoints == 1 ? "" : "s")"
                + " — replaces your current library?"
        }
    }

    struct Parsed {
        var bundle: JSONValue
        var preview: Preview
        var state: JSONValue { bundle["state"] ?? .object([:]) }
        var notes: JSONValue { bundle["notes"] ?? .object([:]) }
        var localContent: JSONValue { bundle["localContent"] ?? .object([:]) }
        var avatar: String? { bundle["avatar"]?.stringValue }
        var wallpaper: String? { bundle["wallpaper"]?.stringValue }
    }

    enum ParseResult {
        case success(Parsed)
        case failure(String)
    }

    static func counts(state: JSONValue, notes: JSONValue, localContent: JSONValue) -> Counts {
        let decks = state["decks"]?.arrayValue ?? []
        return Counts(
            decks: decks.count,
            cards: decks.reduce(0) { $0 + ($1["questions"]?.arrayValue?.count ?? 0) },
            courses: state["courses"]?.arrayValue?.count ?? 0,
            modules: state["modules"]?.arrayValue?.count ?? 0,
            sessions: state["history"]?.arrayValue?.count ?? 0,
            notebooks: notes["notebooks"]?.arrayValue?.count ?? 0,
            notebookPages: notes["pages"]?.arrayValue?.count ?? 0,
            restorePoints: localContent["restorePoints"]?.arrayValue?.count ?? 0,
            modulePrintPages: localContent["modulePrintPages"]?.objectValue?.count ?? 0)
    }

    /// Validate fully before any mutation. Error strings match web where
    /// web has one; native-only strictness is prefixed by its problem list.
    static func parse(_ data: Data) -> ParseResult {
        guard data.count <= maxBundleBytes else {
            return .failure("That backup file is too large to import safely.")
        }
        guard let parsed = try? JSONValue.parse(data) else {
            return .failure("We can't read that file — is it the right backup file?")
        }
        guard let root = parsed.objectValue else {
            return .failure("That file doesn't look like a Knowly backup.")
        }
        guard root["kind"]?.stringValue == kind else {
            if root["decks"]?.arrayValue != nil {
                return .failure("That's an older (v1) backup — it holds decks only, not notebooks "
                    + "or restore points. Import it from Snapshots & Backup, which still reads v1 files.")
            }
            return .failure("That file doesn't look like a Knowly backup.")
        }
        guard let versionNumber = root["version"]?.numberValue, versionNumber.isFinite else {
            return .failure("That backup file is missing its version — it may be damaged.")
        }
        let version = Int(versionNumber)
        guard version <= bundleVersion else {
            return .failure("That backup was made by a newer Knowly (v\(version)) — update the app before restoring it.")
        }
        guard let state = root["state"], state.objectValue != nil, state["decks"]?.arrayValue != nil else {
            return .failure("That backup file is missing its library — it may be damaged.")
        }
        guard let notes = root["notes"], notes["notebooks"]?.arrayValue != nil,
              notes["pages"]?.arrayValue != nil else {
            return .failure("That backup file is missing its notebooks — it may be damaged.")
        }
        guard let local = root["localContent"], local["restorePoints"]?.arrayValue != nil,
              local["modulePrintPages"]?.objectValue != nil else {
            return .failure("That backup file is missing its restore points — it may be damaged.")
        }
        let problems = validateInternals(state: state, notes: notes, localContent: local)
        guard problems.isEmpty else {
            return .failure("That backup file is damaged and was not imported. "
                + problems.prefix(5).joined(separator: " "))
        }
        var warnings: [String] = []
        let actual = counts(state: state, notes: notes, localContent: local)
        let manifest = root["manifest"]
        if let manifestCounts = manifest?["counts"]?.objectValue {
            let claimed = Counts(
                decks: Int(manifestCounts["decks"]?.numberValue ?? -1),
                cards: Int(manifestCounts["cards"]?.numberValue ?? -1),
                courses: Int(manifestCounts["courses"]?.numberValue ?? -1),
                modules: Int(manifestCounts["modules"]?.numberValue ?? -1),
                sessions: Int(manifestCounts["sessions"]?.numberValue ?? -1),
                notebooks: Int(manifestCounts["notebooks"]?.numberValue ?? -1),
                notebookPages: Int(manifestCounts["notebookPages"]?.numberValue ?? -1),
                restorePoints: Int(manifestCounts["restorePoints"]?.numberValue ?? -1),
                modulePrintPages: Int(manifestCounts["modulePrintPages"]?.numberValue ?? -1))
            if claimed != actual {
                warnings.append("The file's manifest counts don't match its contents; "
                    + "showing the real counts.")
            }
        }
        if state["settings"]?["potatoMode"] != nil {
            warnings.append("This backup carries a Potato Mode flag from another device; "
                + "it is ignored — Potato Mode is device-local.")
        }
        let preview = Preview(
            version: version,
            appVersion: manifest?["appVersion"]?.stringValue ?? "unknown",
            createdAt: manifest?["createdAt"]?.stringValue ?? "",
            owner: manifest?["owner"]?.stringValue ?? "",
            counts: actual,
            byteSize: data.count,
            warnings: warnings)
        return .success(Parsed(bundle: parsed, preview: preview))
    }

    /// D-STRICT-1 internal validation: IDs present and unique, notebook
    /// page references resolve. Returns human-readable problems.
    static func validateInternals(state: JSONValue, notes: JSONValue,
                                  localContent: JSONValue) -> [String] {
        var problems: [String] = []
        func checkIDs(_ items: [JSONValue], _ label: String) -> Set<String> {
            var seen = Set<String>()
            for (index, item) in items.enumerated() {
                guard let id = item["id"]?.stringValue, !id.isEmpty else {
                    problems.append("\(label)[\(index)] has no id.")
                    continue
                }
                if !seen.insert(id).inserted {
                    problems.append("Duplicate \(label) id \"\(id)\".")
                }
            }
            return seen
        }
        let decks = state["decks"]?.arrayValue ?? []
        _ = checkIDs(decks, "decks")
        for deck in decks {
            guard deck["title"]?.stringValue != nil else {
                problems.append("A deck is missing its title.")
                continue
            }
            _ = checkIDs(deck["questions"]?.arrayValue ?? [], "questions")
        }
        _ = checkIDs(state["courses"]?.arrayValue ?? [], "courses")
        _ = checkIDs(state["modules"]?.arrayValue ?? [], "modules")
        let notebooks = notes["notebooks"]?.arrayValue ?? []
        let notebookIDs = checkIDs(notebooks, "notebooks")
        let pages = notes["pages"]?.arrayValue ?? []
        _ = checkIDs(pages, "pages")
        for page in pages {
            if let owner = page["notebookId"]?.stringValue, !notebookIDs.contains(owner) {
                problems.append("Notebook page \"\(page["id"]?.stringValue ?? "?")\" "
                    + "belongs to a missing notebook.")
            }
        }
        _ = checkIDs(localContent["restorePoints"]?.arrayValue ?? [], "restorePoints")
        return problems
    }

    /// Build a v2 bundle. Manifest/byteSize semantics match web
    /// `buildBackupBundle` (byteSize = compact JSON length). Potato is
    /// stripped from state and restore points (D-POTATO-1).
    static func encode(state: JSONValue, notes: JSONValue, localContent: JSONValue,
                       avatar: String?, wallpaper: String?, appVersion: String,
                       createdAt: Date = Date()) throws -> Data {
        var cleanState = state
        if var settings = cleanState["settings"] {
            settings.set("potatoMode", nil)
            cleanState.set("settings", settings)
        }
        var cleanLocal = localContent
        cleanLocal.set("skippedEntries", nil)
        if let points = cleanLocal["restorePoints"]?.arrayValue {
            cleanLocal.set("restorePoints", .array(points.map(stripRestorePointPotato)))
        }
        let counts = counts(state: cleanState, notes: notes, localContent: cleanLocal)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var bundle = JSONValue.object([
            "kind": .string(kind),
            "version": .number(Double(bundleVersion)),
            "manifest": .object([
                "version": .number(Double(bundleVersion)),
                "appVersion": .string(appVersion),
                "createdAt": .string(formatter.string(from: createdAt)),
                "owner": .string(cleanState["settings"]?["displayName"]?.stringValue ?? ""),
                "counts": .object([
                    "decks": .number(Double(counts.decks)),
                    "cards": .number(Double(counts.cards)),
                    "courses": .number(Double(counts.courses)),
                    "modules": .number(Double(counts.modules)),
                    "sessions": .number(Double(counts.sessions)),
                    "notebooks": .number(Double(counts.notebooks)),
                    "notebookPages": .number(Double(counts.notebookPages)),
                    "restorePoints": .number(Double(counts.restorePoints)),
                    "modulePrintPages": .number(Double(counts.modulePrintPages)),
                ]),
                "byteSize": .number(0),
            ]),
            "state": cleanState,
            "notes": notes,
            "localContent": cleanLocal,
            "avatar": avatar.map(JSONValue.string) ?? .null,
            "wallpaper": wallpaper.map(JSONValue.string) ?? .null,
        ])
        // Web quirk, pinned by fixtures: byteSize is the compact length
        // with the final digit count included (placeholder-aware).
        var size = try bundle.serializedData().count
        for _ in 0..<4 {
            var manifest = bundle["manifest"] ?? .object([:])
            manifest.set("byteSize", .number(Double(size)))
            bundle.set("manifest", manifest)
            let next = try bundle.serializedData().count
            if next == size { break }
            size = next
        }
        return try bundle.serializedData(pretty: true) + Data("\n".utf8)
    }

    static func stripRestorePointPotato(_ point: JSONValue) -> JSONValue {
        var point = point
        if var data = point["data"], var settings = data["settings"] {
            settings.set("potatoMode", nil)
            data.set("settings", settings)
            point.set("data", data)
        }
        return point
    }
}
