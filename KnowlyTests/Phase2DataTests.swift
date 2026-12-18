import CoreData
import XCTest
@testable import Knowly

/// Phase 2: backup-v2 fixtures (Class A2/B/C), round-trip semantic
/// preservation, transactional import, repositories, schema validation,
/// file storage, corruption quarantine.
final class Phase2DataTests: XCTestCase {

    // MARK: Fixture loading (recursive: Xcode may flatten resources)

    private func fixtureData(_ name: String) throws -> Data {
        let bundle = Bundle(for: Phase2DataTests.self)
        if let url = bundle.url(forResource: name, withExtension: "json") {
            return try Data(contentsOf: url)
        }
        let root = try XCTUnwrap(bundle.resourceURL)
        let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            if url.lastPathComponent == "\(name).json" { return try Data(contentsOf: url) }
        }
        throw XCTSkip("Fixture \(name) not in test bundle")
    }

    private func makeStore() -> (PersistenceController, CoreDataLibraryStore) {
        let persistence = PersistenceController(inMemory: true)
        return (persistence, CoreDataLibraryStore(persistence: persistence))
    }

    /// Semantic diff yardstick (fixture plan 7.4): volatile manifest
    /// fields ignored; everything else must match. Notebook pageIds /
    /// pages order is display order by design (Option A).
    private func assertSemanticPreservation(original: Data, exported: Data,
                                            file: StaticString = #filePath,
                                            line: UInt = #line) throws {
        var lhs = try JSONValue.parse(original)
        var rhs = try JSONValue.parse(exported)
        for key in ["manifest"] { lhs.set(key, nil); rhs.set(key, nil) }
        // D-POTATO-1: native export strips the device-local flag.
        if var settings = lhs["state"]?["settings"] {
            settings.set("potatoMode", nil)
            var state = lhs["state"] ?? .object([:])
            state.set("settings", settings)
            lhs.set("state", state)
        }
        // Option A: notes.pages[] exports in display order, which may
        // differ from web createdAt order; compare pages as an ID set.
        for side in [0, 1] {
            var root = side == 0 ? lhs : rhs
            if var notes = root["notes"],
               let pages = notes["pages"]?.arrayValue {
                notes.set("pages", .array(pages.sorted {
                    ($0["id"]?.stringValue ?? "") < ($1["id"]?.stringValue ?? "")
                }))
                root.set("notes", notes)
            }
            if side == 0 { lhs = root } else { rhs = root }
        }
        let diffs = Self.diffPaths(lhs, rhs)
        XCTAssertTrue(diffs.isEmpty,
                      "semantic round-trip diff at: \(diffs.prefix(20).joined(separator: ", "))",
                      file: file, line: line)
    }

    static func diffPaths(_ lhs: JSONValue, _ rhs: JSONValue, path: String = "$") -> [String] {
        switch (lhs, rhs) {
        case (.object(let a), .object(let b)):
            var out: [String] = []
            for key in Set(a.keys).union(b.keys).sorted() {
                guard let av = a[key], let bv = b[key] else {
                    out.append("\(path).\(key) (missing one side)")
                    continue
                }
                out += diffPaths(av, bv, path: "\(path).\(key)")
                if out.count > 40 { return out }
            }
            return out
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return ["\(path) count \(a.count) vs \(b.count)"] }
            var out: [String] = []
            for index in a.indices {
                out += diffPaths(a[index], b[index], path: "\(path)[\(index)]")
                if out.count > 40 { return out }
            }
            return out
        default:
            return lhs == rhs ? [] : ["\(path): \(lhs) vs \(rhs)"]
        }
    }

    // MARK: Fixture parse expectations

    func testSourceFixturesParseWithManifestCounts() throws {
        for name in ["f01a-full-trimmed.knowly-backup", "f02-signed-out.knowly-backup",
                     "f03-notebook-attachments.knowly-backup",
                     "f13-empty-library.knowly-backup", "f14a-potato-leak.knowly-backup"] {
            let data = try fixtureData(name)
            guard case .success(let parsed) = BackupV2.parse(data) else {
                return XCTFail("\(name) should parse")
            }
            let manifest = try JSONValue.parse(data)["manifest"]
            XCTAssertEqual(parsed.preview.counts.decks,
                           Int(manifest?["counts"]?["decks"]?.numberValue ?? -1), name)
            XCTAssertEqual(parsed.preview.counts.cards,
                           Int(manifest?["counts"]?["cards"]?.numberValue ?? -1), name)
        }
    }

    func testPotatoLeakFixtureDocumentsWebBehavior() throws {
        let data = try fixtureData("f14a-potato-leak.knowly-backup")
        let bundle = try JSONValue.parse(data)
        XCTAssertEqual(bundle["state"]?["settings"]?["potatoMode"]?.boolValue, true,
                       "F-14a contains the leak by design")
        for point in bundle["localContent"]?["restorePoints"]?.arrayValue ?? [] {
            XCTAssertNil(point["data"]?["settings"]?["potatoMode"],
                         "restore points are stripped even on web")
        }
        guard case .success(let parsed) = BackupV2.parse(data) else {
            return XCTFail("F-14a should parse")
        }
        XCTAssertTrue(parsed.preview.warnings.contains { $0.contains("Potato") })
    }

    func testNegativeFixturesRejected() throws {
        let expectations: [(String, String)] = [
            ("f07a-truncated.knowly-backup", "can't read"),
            ("f07b-non-object.knowly-backup", "doesn't look like"),
            ("f07c-empty.knowly-backup", "can't read"),
            ("f08-future-version.knowly-backup", "newer Knowly (v3)"),
            ("f10a-missing-state-decks.knowly-backup", "missing its library"),
            ("f10b-missing-notes-pages.knowly-backup", "missing its notebooks"),
            ("f10c-missing-restore-points.knowly-backup", "missing its restore points"),
            ("f10d-missing-version.knowly-backup", "missing its version"),
            ("f10e-wrong-kind.knowly-backup", "doesn't look like"),
            ("f12-v1-raw-state.knowly-backup", "older (v1) backup"),
            ("f17a-garbage-deck.knowly-backup", "damaged"),
            ("f17b-orphan-page.knowly-backup", "missing notebook"),
            ("f17c-duplicate-deck-ids.knowly-backup", "Duplicate"),
        ]
        for (name, fragment) in expectations {
            let data = try fixtureData(name)
            guard case .failure(let message) = BackupV2.parse(data) else {
                return XCTFail("\(name) should be rejected")
            }
            XCTAssertTrue(message.contains(fragment), "\(name): \(message)")
        }
    }

    func testUnknownFieldsAndLyingManifest() throws {
        guard case .success(let unknown) = BackupV2.parse(
            try fixtureData("f09-unknown-fields.knowly-backup")) else {
            return XCTFail("F-09 should parse (forward compatible)")
        }
        XCTAssertEqual(unknown.state["decks"]?.arrayValue?.first?["futureDeckField"]?.stringValue,
                       "keep-me")
        guard case .success(let lying) = BackupV2.parse(
            try fixtureData("f11c-lying-manifest.knowly-backup")) else {
            return XCTFail("F-11c should parse with warning")
        }
        XCTAssertNotEqual(lying.preview.counts.decks, 999, "D-PREVIEW-1: recomputed counts")
        XCTAssertTrue(lying.preview.warnings.contains { $0.contains("manifest") })
        guard case .success = BackupV2.parse(
            try fixtureData("f11a-missing-manifest.knowly-backup")) else {
            return XCTFail("F-11a should parse with payload counts")
        }
    }

    // MARK: Round trips

    func testFullFixtureRoundTripThroughCoreData() async throws {
        let (_, store) = makeStore()
        let files = FileStorageService(root: FileManager.default.temporaryDirectory
            .appendingPathComponent("knowly-phase2-\(UUID().uuidString)"))
        let service = BackupImportService(store: store, files: files, appVersion: "5.3.0")
        let original = try fixtureData("f01a-full-trimmed.knowly-backup")
        _ = try await service.apply(data: original)
        let exported = try await service.exportData()
        try assertSemanticPreservation(original: original, exported: exported)
        // Exported bundle must itself parse (TS leg uses same rules).
        guard case .success = BackupV2.parse(exported) else {
            return XCTFail("native export should re-parse")
        }
        // Reordered notebook: pageIds display order preserved.
        let notes = try JSONValue.parse(exported)["notes"]
        let first = notes?["notebooks"]?.arrayValue?.first
        let originalFirst = try JSONValue.parse(original)["notes"]?["notebooks"]?.arrayValue?.first
        XCTAssertEqual(first?["pageIds"], originalFirst?["pageIds"])
        let ordered = try await store.orderedPages(
            notebookID: first?["id"]?.stringValue ?? "")
        XCTAssertEqual(ordered.map(\.id),
                       (first?["pageIds"]?.arrayValue ?? []).compactMap(\.stringValue))
        XCTAssertEqual(ordered.map(\.sortIndex), Array(0..<ordered.count))
    }

    func testAttachmentsFixtureRoundTrip() async throws {
        let (_, store) = makeStore()
        let service = BackupImportService(
            store: store,
            files: FileStorageService(root: FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-phase2-\(UUID().uuidString)")),
            appVersion: "5.3.0")
        let original = try fixtureData("f03-notebook-attachments.knowly-backup")
        _ = try await service.apply(data: original)
        try assertSemanticPreservation(original: original,
                                       exported: try await service.exportData())
    }

    func testCorruptImportLeavesLibraryUntouched() async throws {
        let (_, store) = makeStore()
        let service = BackupImportService(
            store: store,
            files: FileStorageService(root: FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-phase2-\(UUID().uuidString)")),
            appVersion: "5.3.0")
        _ = try await service.apply(data: try fixtureData("f01a-full-trimmed.knowly-backup"))
        let before = try await store.snapshot()
        do {
            _ = try await service.apply(data: try fixtureData("f17a-garbage-deck.knowly-backup"))
            XCTFail("corrupt import must throw")
        } catch { /* expected */ }
        let after = try await store.snapshot()
        XCTAssertEqual(before.state, after.state)
        XCTAssertEqual(before.notes, after.notes)
        XCTAssertFalse(service.recoveryPoints().isEmpty,
                       "recovery point written before apply")
    }

    func testNativeExportStripsPotato() async throws {
        let (_, store) = makeStore()
        let service = BackupImportService(
            store: store,
            files: FileStorageService(root: FileManager.default.temporaryDirectory
                .appendingPathComponent("knowly-phase2-\(UUID().uuidString)")),
            appVersion: "5.3.0")
        _ = try await service.apply(data: try fixtureData("f14a-potato-leak.knowly-backup"))
        let exported = try JSONValue.parse(try await service.exportData())
        XCTAssertNil(exported["state"]?["settings"]?["potatoMode"],
                     "D-POTATO-1: device-local flag never exported")
    }

    // MARK: Repositories

    func testRepositoryCRUD() async throws {
        let (_, store) = makeStore()
        let deck = EntityRecord(id: "deck-x", title: "X", sortIndex: 0,
                                payload: .object(["id": .string("deck-x"),
                                                  "title": .string("X"),
                                                  "questions": .array([])]))
        try await store.saveDeck(deck)
        var decks = try await store.decks()
        XCTAssertEqual(decks.map(\.id), ["deck-x"])
        try await store.saveDeck(EntityRecord(id: "deck-x", title: "X2", sortIndex: 0,
                                              payload: deck.payload))
        decks = try await store.decks()
        XCTAssertEqual(decks.count, 1, "upsert, not duplicate")
        XCTAssertEqual(decks.first?.title, "X2")
        try await store.deleteDeck(id: "deck-x")
        let remaining = try await store.decks()
        XCTAssertTrue(remaining.isEmpty)
    }

    // MARK: Schema validation

    func testSchemaValidationFixtures() throws {
        let deck = SchemaValidation.validateDeckJSON(
            String(decoding: try fixtureData("deck-valid"), as: UTF8.self))
        XCTAssertTrue(deck.ok, "\(deck.errors)")
        let bad = SchemaValidation.validateDeckJSON(
            String(decoding: try fixtureData("deck-invalid"), as: UTF8.self))
        XCTAssertFalse(bad.ok)
        XCTAssertTrue(SchemaValidation.validateCourseJSON(
            String(decoding: try fixtureData("course-valid"), as: UTF8.self)).ok)
        XCTAssertTrue(SchemaValidation.validateModuleJSON(
            String(decoding: try fixtureData("module-valid"), as: UTF8.self)).ok)
        XCTAssertTrue(SchemaValidation.validateQuestionPackJSON(
            String(decoding: try fixtureData("question-pack-valid"), as: UTF8.self)).ok)
        XCTAssertFalse(SchemaValidation.validateDeckJSON("not json").ok)
        XCTAssertFalse(SchemaValidation.validateQuestionPackJSON(
            #"{"questions":[{"type":"word-bank","question":"one ___ two ___","blanks":["a"]}]}"#).ok)
    }

    // MARK: File storage + quarantine

    func testFileStorageAtomicWriteAndTraversalGuard() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("knowly-phase2-\(UUID().uuidString)")
        let files = FileStorageService(root: root)
        let url = try files.write(Data("hello".utf8), area: .media, name: "a.txt")
        XCTAssertEqual(try Data(contentsOf: url), Data("hello".utf8))
        _ = try files.write(Data("world".utf8), area: .media, name: "a.txt")
        XCTAssertEqual(try files.read(area: .media, name: "a.txt"), Data("world".utf8))
        XCTAssertThrowsError(try files.write(Data(), area: .media, name: "../escape.txt"))
        let decoded = FileStorageService.decodeDataURL(
            "data:image/png;base64,iVBORw0KGgo=")
        XCTAssertEqual(decoded?.mimeType, "image/png")
        XCTAssertNil(FileStorageService.decodeDataURL("https://example.com/x.png"))
    }

    func testCorruptStoreQuarantinedNotDeleted() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("knowly-phase2-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let storeURL = dir.appendingPathComponent("Knowly.sqlite")
        try Data("not a sqlite database".utf8).write(to: storeURL)
        let files = FileStorageService(root: dir.appendingPathComponent("files"))
        let quarantined = PersistenceController.quarantineStore(at: storeURL, files: files)
        let destination = try XCTUnwrap(quarantined)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storeURL.path))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: destination.appendingPathComponent("Knowly.sqlite").path),
            "corrupt store preserved intact for recovery")
    }

    func testModelV2EntitiesPresent() {
        let (persistence, _) = makeStore()
        let names = Set(persistence.container.managedObjectModel.entities.compactMap(\.name))
        XCTAssertTrue(names.contains("LibraryStateEntity"))
        XCTAssertTrue(names.contains("RestorePointEntity"))
        XCTAssertNil(persistence.loadError)
    }
}
