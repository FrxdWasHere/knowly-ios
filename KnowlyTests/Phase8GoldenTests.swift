import CoreData
import XCTest
@testable import Knowly

/// Phase 8 release hardening: appearance application, pagination and
/// cache bounds, crash/recovery, Core Data v1 -> current migration,
/// quarantine and interrupted-write behaviour. Simulator evidence
/// only — A10 timings and device accessibility remain outstanding
/// (docs/phase8/02-release-checklist.md).
final class Phase8GoldenTests: XCTestCase {

    // MARK: Appearance policy

    func testDensityNeverShrinksTouchTargetsBelow44() {
        for density in [AppearancePolicy.Density.compact, .cozy,
                        .spacious] {
            let policy = AppearancePolicy(
                density: density, fontScale: 1, highContrast: false,
                colorblindSafe: false, focusIndicators: true)
            XCTAssertGreaterThanOrEqual(policy.rowMinHeight, 44)
        }
        XCTAssertLessThan(AppearancePolicy.Density.compact.spacingScale,
                          AppearancePolicy.Density.cozy.spacingScale)
        XCTAssertGreaterThan(
            AppearancePolicy.Density.spacious.spacingScale,
            AppearancePolicy.Density.cozy.spacingScale)
        XCTAssertEqual(AppearancePolicy.Density(accountValue: "bogus"),
                       .cozy, "unknown account density falls back")
    }

    func testFontScaleClampsAndShiftsRelativeToOSSize() {
        let big = AppearancePolicy(
            density: .cozy, fontScale: 9, highContrast: false,
            colorblindSafe: false, focusIndicators: true)
        XCTAssertEqual(big.fontScale, 1.6)
        let small = AppearancePolicy(
            density: .cozy, fontScale: 0.1, highContrast: false,
            colorblindSafe: false, focusIndicators: true)
        XCTAssertEqual(small.fontScale, 0.8)
        // 100% is identity at every OS size, including accessibility.
        XCTAssertEqual(AppearancePolicy.standard
            .shiftedDynamicTypeSize(from: .accessibility3),
            .accessibility3)
        XCTAssertEqual(big.shiftedDynamicTypeSize(from: .large),
                       .xxxLarge)
        XCTAssertEqual(big.shiftedDynamicTypeSize(
            from: .accessibility5), .accessibility5, "clamped at top")
        XCTAssertEqual(small.shiftedDynamicTypeSize(from: .large),
                       .medium)
        XCTAssertEqual(small.shiftedDynamicTypeSize(from: .xSmall),
                       .xSmall, "clamped at bottom")
    }

    private func luminance(hex: String) -> Double {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(
            in: CharacterSet(charactersIn: "#")))
            .scanHexInt64(&value)
        func channel(_ shift: UInt64) -> Double {
            let c = Double((value >> shift) & 0xFF) / 255
            return c <= 0.03928 ? c / 12.92
                : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8)
            + 0.0722 * channel(0)
    }

    private func ratio(_ a: String, _ b: String) -> Double {
        let (hi, lo) = (max(luminance(hex: a), luminance(hex: b)),
                        min(luminance(hex: a), luminance(hex: b)))
        return (hi + 0.05) / (lo + 0.05)
    }

    /// Every applied palette (standard / high-contrast / colorblind /
    /// both) keeps accent + muted text AA on paper, and on-accent
    /// text AA on filled accents, in light and dark.
    func testAllAppearancePalettesMeetAA() {
        typealias C = DesignTokens.ColorToken
        for highContrast in [false, true] {
            for colorblind in [false, true] {
                let policy = AppearancePolicy(
                    density: .cozy, fontScale: 1,
                    highContrast: highContrast,
                    colorblindSafe: colorblind, focusIndicators: true)
                for dark in [false, true] {
                    let paper = C.paper.resolvedHex(
                        policy: policy, dark: dark)
                    for token in [C.coralInk, C.grape, C.mutedInk,
                                  C.ink] {
                        XCTAssertGreaterThanOrEqual(
                            ratio(token.resolvedHex(
                                policy: policy, dark: dark), paper),
                            4.5,
                            "\(token.name) hc=\(highContrast) "
                                + "cb=\(colorblind) dark=\(dark)")
                    }
                    let onAccent = C.onAccent.resolvedHex(
                        policy: policy, dark: dark)
                    for token in [C.coralInk, C.grape] {
                        XCTAssertGreaterThanOrEqual(
                            ratio(onAccent, token.resolvedHex(
                                policy: policy, dark: dark)),
                            4.5,
                            "onAccent/\(token.name) hc=\(highContrast) "
                                + "cb=\(colorblind) dark=\(dark)")
                    }
                }
            }
        }
        // Colorblind-safe actually changes the accent hues; paper
        // tokens never move (light-paper rule).
        let cb = AppearancePolicy(
            density: .cozy, fontScale: 1, highContrast: false,
            colorblindSafe: true, focusIndicators: true)
        XCTAssertNotEqual(C.coralInk.resolvedHex(policy: cb, dark: false),
                          C.coralInk.lightHex)
        XCTAssertEqual(C.paperSheet.resolvedHex(policy: cb, dark: true),
                       "#FFFFFF")
        XCTAssertEqual(C.paperInk.resolvedHex(policy: cb, dark: true),
                       C.paperInk.darkHex)
    }

    // MARK: Performance shape

    func testPagedWindowBoundsAndClamps() {
        var window = PagedWindow(pageSize: 50)
        let items = Array(0..<230)
        XCTAssertEqual(window.visible(of: items).count, 50)
        XCTAssertTrue(window.hasMore(total: items.count))
        XCTAssertEqual(window.remaining(total: items.count), 180)
        window.showMore(total: items.count)
        XCTAssertEqual(window.visible(of: items).count, 100)
        for _ in 0..<10 { window.showMore(total: items.count) }
        XCTAssertEqual(window.visible(of: items).count, 230)
        XCTAssertFalse(window.hasMore(total: items.count))
        // Shrinking total (search) clamps, never phantoms.
        XCTAssertEqual(window.visible(of: Array(0..<3)).count, 3)
        window.reset()
        XCTAssertEqual(window.visibleCount, 50)
    }

    func testBoundedCacheRejectsOversizeAndPurges() {
        final class Box { let value: Int; init(_ v: Int) { value = v } }
        let cache = BoundedCache<String, Box>(
            countLimit: 2, costLimit: 100,
            purgeOnMemoryWarning: false)
        cache.set(Box(1), forKey: "a", cost: 10)
        XCTAssertEqual(cache.value(forKey: "a")?.value, 1)
        cache.set(Box(2), forKey: "huge", cost: 101)
        XCTAssertNil(cache.value(forKey: "huge"),
                     "item larger than the whole budget is not cached")
        // Aggregate hard cap: two 60-cost entries cannot coexist in
        // a 100-cost cache even though each passes alone (PR #10).
        let aggregate = BoundedCache<String, Box>(
            countLimit: 10, costLimit: 100,
            purgeOnMemoryWarning: false)
        aggregate.set(Box(1), forKey: "x", cost: 60)
        aggregate.set(Box(2), forKey: "y", cost: 60)
        XCTAssertLessThanOrEqual(aggregate.trackedCost, 100)
        XCTAssertNil(aggregate.value(forKey: "x"),
                     "oldest evicted to honour the aggregate cap")
        XCTAssertEqual(aggregate.value(forKey: "y")?.value, 2)
        cache.removeAll()
        XCTAssertNil(cache.value(forKey: "a"))
        XCTAssertEqual(PerformanceBudgets.imageCacheCostLimit,
                       48 * 1024 * 1024)
        XCTAssertTrue(PerformanceBudgets.withinBudget(
            2.9, budget: PerformanceBudgets.coldLaunchSeconds))
        XCTAssertFalse(PerformanceBudgets.withinBudget(
            3.1, budget: PerformanceBudgets.coldLaunchSeconds))
    }

    // MARK: Crash / recovery

    private func tempFiles() -> FileStorageService {
        FileStorageService(root: FileManager.default.temporaryDirectory
            .appendingPathComponent("knowly-p8-\(UUID().uuidString)"))
    }

    func testSessionRecoveryMarkerLifecycle() {
        let files = tempFiles()
        let recovery = SessionRecovery(files: files)
        XCTAssertEqual(recovery.previousExit(), .cleanOrFirstLaunch)
        recovery.markActive()
        XCTAssertEqual(recovery.previousExit(), .abnormal,
                       "marker surviving to next launch = abnormal")
        recovery.markCleanBackground()
        XCTAssertEqual(recovery.previousExit(), .cleanOrFirstLaunch,
                       "clean backgrounding is not a crash")
        // Marker must never list/prune as a pre-import backup.
        recovery.markActive()
        let recoveryDir = try? files.directory(.recovery)
        XCTAssertEqual(
            (try? FileManager.default.contentsOfDirectory(
                atPath: recoveryDir?.path ?? "")) ?? [],
            [], "marker lives outside the recovery area")
    }

    func testInterruptedWriteLeavesOldFileAndSweepableTemp() throws {
        let files = tempFiles()
        let recovery = SessionRecovery(files: files)
        try files.write(Data("complete-old".utf8), area: .media,
                        name: "note.txt")
        // Simulate a crash mid-write: orphan temp beside the intact
        // destination (temp-then-rename never tears the final path).
        let dir = try files.directory(.media)
        let orphan = dir.appendingPathComponent(
            ".note.txt.tmp-\(UUID().uuidString)")
        try Data("partial-new".utf8).write(to: orphan)
        XCTAssertEqual(
            try files.read(area: .media, name: "note.txt"),
            Data("complete-old".utf8))
        XCTAssertEqual(recovery.sweepOrphanedTempFiles(), 1)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: orphan.path))
        XCTAssertEqual(
            try files.read(area: .media, name: "note.txt"),
            Data("complete-old".utf8),
            "sweep never touches real library files")
        XCTAssertTrue(SessionRecovery.isOrphanedTempName(
            ".x.tmp-123"))
        XCTAssertFalse(SessionRecovery.isOrphanedTempName("x.txt"))
    }

    func testCorruptStoreIsQuarantinedIntactNotDeleted() throws {
        let files = tempFiles()
        let dir = try files.directory(.media)
        let storeURL = dir.appendingPathComponent("Knowly.sqlite")
        try Data("not a sqlite store".utf8).write(to: storeURL)
        try Data("wal".utf8).write(
            to: URL(fileURLWithPath: storeURL.path + "-wal"))
        let quarantined = PersistenceController.quarantineStore(
            at: storeURL, files: files)
        let destination = try XCTUnwrap(quarantined)
        XCTAssertFalse(FileManager.default.fileExists(
            atPath: storeURL.path))
        XCTAssertEqual(
            try Data(contentsOf: destination
                .appendingPathComponent("Knowly.sqlite")),
            Data("not a sqlite store".utf8),
            "quarantined bytes preserved for recovery")
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: destination
                .appendingPathComponent("Knowly.sqlite-wal").path))
    }

    // MARK: Core Data migration v1 -> current

    /// Build a store with the v1 model, write rows, then open it
    /// through the app's PersistenceController (current model,
    /// lightweight migration) and verify the rows survive with the
    /// new v2 entities available. Backup fixtures round-trip in the
    /// Phase 2 suite; this is the native-schema migration gate.
    func testMigrationFromV1StoreToCurrentModel() throws {
        let bundle = Bundle(for: PersistenceController.self)
        let momd = try XCTUnwrap(bundle.url(
            forResource: "Knowly", withExtension: "momd"))
        let v1URL = momd.appendingPathComponent("Knowly.mom")
        let v1Model = try XCTUnwrap(
            NSManagedObjectModel(contentsOf: v1URL))
        XCTAssertFalse(v1Model.entities.contains {
            $0.name == "LibraryStateEntity"
        }, "v1 predates the v2 library entities")

        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "knowly-migration-\(UUID().uuidString).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] {
                try? FileManager.default.removeItem(
                    at: URL(fileURLWithPath: storeURL.path + suffix))
            }
        }
        // Write with v1.
        do {
            let coordinator = NSPersistentStoreCoordinator(
                managedObjectModel: v1Model)
            try coordinator.addPersistentStore(
                type: .sqlite, configuration: nil, at: storeURL)
            let context = NSManagedObjectContext(
                concurrencyType: .mainQueueConcurrencyType)
            context.persistentStoreCoordinator = coordinator
            let deck = NSEntityDescription.insertNewObject(
                forEntityName: "DeckEntity", into: context)
            deck.setValue("deck-v1", forKey: "id")
            let page = NSEntityDescription.insertNewObject(
                forEntityName: "NotebookPageEntity", into: context)
            page.setValue("page-v1", forKey: "id")
            try context.save()
        }
        // Open through the app stack: lightweight migration to current.
        let persistence = PersistenceController(storeURL: storeURL)
        XCTAssertNil(persistence.loadError,
                     "v1 store must migrate, not quarantine")
        let context = persistence.container.viewContext
        let deckFetch = NSFetchRequest<NSManagedObject>(
            entityName: "DeckEntity")
        let decks = try context.fetch(deckFetch)
        XCTAssertEqual(decks.map { $0.value(forKey: "id") as? String },
                       ["deck-v1"])
        // v2-only entity exists and is writable after migration.
        let library = NSEntityDescription.insertNewObject(
            forEntityName: "LibraryStateEntity", into: context)
        library.setValue("library", forKey: "id")
        try context.save()
        let pageFetch = NSFetchRequest<NSManagedObject>(
            entityName: "NotebookPageEntity")
        XCTAssertEqual(try context.count(for: pageFetch), 1)
    }

    // MARK: Privacy manifest

    func testPrivacyManifestShipsAndDeclaresNoTracking() throws {
        let bundle = Bundle(for: PersistenceController.self)
        let url = try XCTUnwrap(bundle.url(
            forResource: "PrivacyInfo", withExtension: "xcprivacy"),
            "PrivacyInfo.xcprivacy must ship in the app bundle")
        let data = try Data(contentsOf: url)
        let plist = try XCTUnwrap(PropertyListSerialization
            .propertyList(from: data, format: nil) as? [String: Any])
        XCTAssertEqual(plist["NSPrivacyTracking"] as? Bool, false)
        XCTAssertEqual(
            (plist["NSPrivacyTrackingDomains"] as? [Any])?.count, 0)
        let accessed = try XCTUnwrap(
            plist["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        let categories = Set(accessed.compactMap {
            $0["NSPrivacyAccessedAPIType"] as? String
        })
        XCTAssertTrue(categories.contains(
            "NSPrivacyAccessedAPICategoryUserDefaults"))
        XCTAssertTrue(categories.contains(
            "NSPrivacyAccessedAPICategoryFileTimestamp"))
        let collected = try XCTUnwrap(
            plist["NSPrivacyCollectedDataTypes"] as? [[String: Any]])
        let collectedTypes = Set(collected.compactMap {
            $0["NSPrivacyCollectedDataType"] as? String
        })
        for expected in [
            "NSPrivacyCollectedDataTypeEmailAddress",
            "NSPrivacyCollectedDataTypeUserID",
            "NSPrivacyCollectedDataTypeEmailsOrTextMessages",
            "NSPrivacyCollectedDataTypePhotosorVideos",
            "NSPrivacyCollectedDataTypeAudioData",
            "NSPrivacyCollectedDataTypeOtherUserContent",
        ] {
            XCTAssertTrue(collectedTypes.contains(expected), expected)
        }
        let timestampReasons = accessed.first {
            $0["NSPrivacyAccessedAPIType"] as? String
                == "NSPrivacyAccessedAPICategoryFileTimestamp"
        }?["NSPrivacyAccessedAPITypeReasons"] as? [String]
        XCTAssertEqual(timestampReasons, ["C617.1"],
                       "app-container metadata reason")
    }
}
