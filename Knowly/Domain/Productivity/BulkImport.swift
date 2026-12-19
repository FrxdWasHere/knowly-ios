import Foundation

/// Bulk JSON import, ported from web `bulk-import.ts` +
/// `import-detect.ts`: classify + validate many files at once, then
/// import one by one so a single bad file never blocks the rest.
/// A full library backup replaces everything, so it is refused here
/// and must go through Settings > Backup and restore on its own.
/// Entries classify once; exact duplicates (same name + content
/// fingerprint) are skipped, never imported twice.
enum BulkImport {
    static let maxFiles = 100
    static let maxFileBytes = 50 * 1024 * 1024
    static let maxTotalBytes = 200 * 1024 * 1024

    enum Kind: String, Equatable {
        case deck, questions, course, module
        case cheatSheet = "cheat-sheet"
        case notebook, backup
        var label: String {
            switch self {
            case .deck: return "Deck"
            case .questions: return "Question pack"
            case .course: return "Course"
            case .module: return "Module"
            case .cheatSheet: return "Cheat sheet"
            case .notebook: return "Notebook"
            case .backup: return "Library backup"
            }
        }
    }

    enum Status: String, Equatable {
        case ready, invalid, importing, imported, failed, skipped
    }

    struct Entry: Identifiable, Equatable {
        var id: String = UUID().uuidString
        var fileName: String
        var kind: Kind?
        var title: String
        var detail: String = ""
        var errors: [String] = []
        var warnings: [String] = []
        var status: Status = .invalid
        /// Raw JSON kept only for ready entries awaiting import;
        /// cleared after the run so a batch never retains libraries.
        var raw: String?
        var fingerprint: String
        var sizeBytes: Int
    }

    struct Summary: Equatable {
        var imported = 0
        var skipped = 0
        var failed = 0
        var invalid = 0
        var cancelled = false
    }

    /// cyrb53 fingerprint over name + length + content (web port;
    /// two independent 53-bit hashes, base36). Raw text is never
    /// retained for duplicate detection.
    static func fingerprint(name: String, raw: String) -> String {
        func hash(seed: UInt32) -> String {
            var h1: UInt32 = 0xdeadbeef ^ seed
            var h2: UInt32 = 0x41c6ce57 ^ seed
            let text = "\(name)\n\(raw.utf16.count)\n\(raw)"
            for unit in text.utf16 {
                let ch = UInt32(unit)
                h1 = (h1 ^ ch) &* 2654435761
                h2 = (h2 ^ ch) &* 1597334677
            }
            h1 = (h1 ^ (h1 >> 16)) &* 2246822507
                ^ ((h2 ^ (h2 >> 13)) &* 3266489909)
            h2 = (h2 ^ (h2 >> 16)) &* 2246822507
                ^ ((h1 ^ (h1 >> 13)) &* 3266489909)
            return String(h2, radix: 36) + String(h1, radix: 36)
        }
        return "\(hash(seed: 1)).\(hash(seed: 2))"
    }

    /// Web detectImportKind.
    static func detectKind(_ data: JSONValue) -> Kind? {
        if let array = data.arrayValue {
            let isQuestionList = !array.isEmpty && array.allSatisfy {
                $0.objectValue != nil && $0["type"] != nil
            }
            return isQuestionList ? .questions : nil
        }
        guard data.objectValue != nil else { return nil }
        if data["decks"]?.arrayValue != nil { return .backup }
        if data["format"]?.stringValue == "knowly-notebook"
            || (data["notebook"]?.objectValue != nil
                && data["pages"]?.arrayValue != nil) {
            return .notebook
        }
        let course = data["course"] ?? data
        if let modules = course["modules"]?.arrayValue,
           modules.contains(where: { $0["lessons"]?.arrayValue != nil }) {
            return .course
        }
        let module = data["module"] ?? data
        if module["blocks"]?.arrayValue != nil,
           module["title"] != nil {
            return .module
        }
        let sheet = data["cheatSheet"] ?? data
        if sheet["title"] != nil,
           let sections = sheet["sections"]?.arrayValue,
           sections.allSatisfy({ $0["points"]?.arrayValue != nil }) {
            return .cheatSheet
        }
        let deck = data["deck"] ?? data
        if deck["questions"]?.arrayValue != nil {
            let title = deck["title"]?.stringValue ?? ""
            return title.trimmingCharacters(in: .whitespaces).isEmpty
                ? .questions : .deck
        }
        if data["questions"]?.arrayValue != nil { return .questions }
        if data["settings"]?.objectValue != nil
            || data["courses"]?.arrayValue != nil
            || data["modules"]?.arrayValue != nil {
            return .backup
        }
        return nil
    }

    private static func baseTitle(_ fileName: String) -> String {
        var name = fileName
        if name.lowercased().hasSuffix(".json") {
            name = String(name.dropLast(5))
        }
        let cleaned = name
            .replacingOccurrences(of: "[-_]+", with: " ",
                                  options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Imported questions" : cleaned
    }

    private static func plural(_ count: Int, _ noun: String) -> String {
        "\(count) \(noun)\(count == 1 ? "" : "s")"
    }

    /// Validate one file's text; never throws. The same Phase 2
    /// schema validators the single-file Prompt Forge paste uses.
    static func classify(fileName: String, raw: String,
                         sizeBytes: Int? = nil) -> Entry {
        var entry = Entry(
            fileName: fileName, kind: nil, title: baseTitle(fileName),
            fingerprint: fingerprint(name: fileName, raw: raw),
            sizeBytes: sizeBytes ?? raw.utf8.count)
        guard fileName.lowercased().hasSuffix(".json") else {
            entry.errors = ["Only .json files can be bulk imported."]
            return entry
        }
        if entry.sizeBytes > maxFileBytes {
            entry.errors = ["That file is over the 50 MB per-file limit."]
            return entry
        }
        guard let data = try? JSONValue.parse(Data(raw.utf8)) else {
            entry.errors = ["This isn't valid JSON. Check that you "
                            + "copied the whole reply."]
            return entry
        }
        guard let kind = detectKind(data) else {
            entry.errors = ["Couldn't tell what kind of Knowly file "
                            + "this is."]
            return entry
        }
        entry.kind = kind
        switch kind {
        case .backup:
            entry.errors = ["A full library backup replaces everything, "
                            + "so it can't be bulk imported. Import it "
                            + "on its own in Settings > Backup and "
                            + "restore."]
            return entry
        case .notebook:
            return classifyNotebook(entry: entry, data: data, raw: raw)
        case .deck, .questions:
            let validation = kind == .deck
                ? SchemaValidation.validateDeckJSON(raw)
                : SchemaValidation.validateQuestionPackJSON(raw)
            entry.errors = validation.errors
            entry.warnings = validation.warnings
            let deck = data["deck"] ?? data
            entry.title = deck["title"]?.stringValue ?? entry.title
            let count = deck["questions"]?.arrayValue?.count
                ?? data.arrayValue?.count ?? 0
            entry.detail = plural(count, "question")
        case .course:
            let validation = SchemaValidation.validateCourseJSON(raw)
            entry.errors = validation.errors
            entry.warnings = validation.warnings
            let course = data["course"] ?? data
            entry.title = course["title"]?.stringValue ?? entry.title
            let modules = course["modules"]?.arrayValue ?? []
            let lessons = modules.reduce(0) {
                $0 + ($1["lessons"]?.arrayValue?.count ?? 0)
            }
            entry.detail = "\(plural(modules.count, "module")) · "
                + plural(lessons, "lesson")
        case .module:
            let validation = SchemaValidation.validateModuleJSON(raw)
            entry.errors = validation.errors
            entry.warnings = validation.warnings
            let module = data["module"] ?? data
            entry.title = module["title"]?.stringValue ?? entry.title
            entry.detail = plural(
                module["blocks"]?.arrayValue?.count ?? 0, "block")
        case .cheatSheet:
            let sheet = data["cheatSheet"] ?? data
            entry.title = sheet["title"]?.stringValue ?? entry.title
            let sections = sheet["sections"]?.arrayValue ?? []
            if sections.isEmpty {
                entry.errors = ["sections: A cheat sheet needs at "
                                + "least one section"]
            }
            entry.detail = plural(sections.count, "section")
        }
        if entry.errors.isEmpty {
            entry.status = .ready
            entry.raw = raw
        }
        return entry
    }

    private static func classifyNotebook(
        entry: Entry, data: JSONValue, raw: String) -> Entry {
        var entry = entry
        var errors: [String] = []
        if data["format"]?.stringValue != "knowly-notebook" {
            errors.append("Notebook files need "
                          + "\"format\": \"knowly-notebook\".")
        }
        let notebook = data["notebook"]
        if notebook?.objectValue == nil {
            errors.append("Notebook files need a \"notebook\" object.")
        } else if (notebook?["title"]?.stringValue ?? "")
            .trimmingCharacters(in: .whitespaces).isEmpty {
            errors.append("The notebook needs a title — "
                          + "\"notebook.title\" must be non-empty text.")
        }
        let pages = data["pages"]?.arrayValue
        if pages == nil {
            errors.append("Notebook files need a \"pages\" list.")
        } else if !pages!.allSatisfy({ $0.objectValue != nil }) {
            errors.append("Every entry in \"pages\" must be a page object.")
        }
        guard errors.isEmpty, let pages else {
            entry.errors = errors
            return entry
        }
        entry.status = .ready
        entry.title = (notebook?["title"]?.stringValue ?? entry.title)
            .trimmingCharacters(in: .whitespaces)
        entry.detail = "\(plural(pages.count, "page")) of notes"
        entry.warnings = ["The copy is renamed “(imported)” so your "
                          + "original notebook stays untouched."]
        entry.raw = raw
        return entry
    }

    /// Merge newly classified files into an existing batch (web
    /// mergeBulkEntries): existing entries are kept exactly as-is
    /// (an imported/failed entry can never be resurrected), exact
    /// duplicates are skipped, the 100-file and 200 MB caps refuse
    /// the overflow with a named reason.
    static func merge(existing: [Entry],
                      incoming: [Entry]) -> [Entry] {
        var result = existing
        var seen: [String: String] = [:]
        var totalBytes = 0
        for entry in existing {
            if seen[entry.fingerprint] == nil {
                seen[entry.fingerprint] = entry.fileName
            }
            if entry.status == .ready || entry.status == .imported {
                totalBytes += min(entry.sizeBytes, maxFileBytes)
            }
        }
        for var entry in incoming {
            if result.count >= maxFiles {
                entry.status = .invalid
                entry.raw = nil
                entry.errors = ["You chose more than \(maxFiles) files. "
                                + "The limit is \(maxFiles). Choose "
                                + "fewer files."]
                result.append(entry)
                continue
            }
            if totalBytes + min(entry.sizeBytes, maxFileBytes)
                > maxTotalBytes {
                entry.status = .invalid
                entry.raw = nil
                entry.errors = ["This batch is over the 200 MB total "
                                + "limit."]
                result.append(entry)
                continue
            }
            if let first = seen[entry.fingerprint],
               entry.status == .ready {
                entry.status = .skipped
                entry.raw = nil
                entry.warnings = ["Exact duplicate of \(first) — "
                                  + "skipped."]
                result.append(entry)
                continue
            }
            seen[entry.fingerprint] = entry.fileName
            if entry.status == .ready {
                totalBytes += min(entry.sizeBytes, maxFileBytes)
            }
            result.append(entry)
        }
        return result
    }

    static func processedCount(_ entries: [Entry]) -> Int {
        entries.filter {
            [.imported, .failed, .invalid, .skipped].contains($0.status)
        }.count
    }

    /// Import every ready entry in order, reporting each status
    /// change. Cancel stops after the current file: remaining ready
    /// entries become skipped with the reason named (web parity).
    /// The importer returns nil on success or an error message.
    @MainActor
    static func run(
        entries: [Entry],
        isCancelled: () -> Bool,
        onUpdate: ([Entry]) -> Void,
        importer: (Entry) async -> String?) async
        -> (entries: [Entry], summary: Summary) {
        var entries = entries
        var summary = Summary()
        for index in entries.indices {
            guard entries[index].status == .ready,
                  entries[index].raw != nil else {
                if entries[index].status == .skipped {
                    summary.skipped += 1
                } else if entries[index].status == .invalid {
                    summary.invalid += 1
                }
                continue
            }
            if isCancelled() {
                summary.cancelled = true
                entries[index].status = .skipped
                entries[index].raw = nil
                entries[index].warnings.append(
                    "Cancelled before this file was imported.")
                summary.skipped += 1
                onUpdate(entries)
                continue
            }
            entries[index].status = .importing
            onUpdate(entries)
            // Yield so progress paints and Cancel stays reachable;
            // no new write starts after a cancel lands here.
            await Task.yield()
            if isCancelled() {
                summary.cancelled = true
                entries[index].status = .skipped
                entries[index].raw = nil
                entries[index].warnings.append(
                    "Cancelled before this file was imported.")
                summary.skipped += 1
                onUpdate(entries)
                continue
            }
            if let failure = await importer(entries[index]) {
                entries[index].status = .failed
                entries[index].errors = [failure]
                summary.failed += 1
            } else {
                entries[index].status = .imported
                summary.imported += 1
            }
            entries[index].raw = nil
            onUpdate(entries)
        }
        return (entries, summary)
    }
}
