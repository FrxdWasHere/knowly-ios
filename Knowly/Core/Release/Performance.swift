import Foundation
import UIKit
import os

/// Phase 8 performance budgets for the A10 / 3 GB iPhone 8 Plus
/// (spec 3.4). These are engineering targets to validate on the
/// physical device, NOT measured results: CI runs on an iOS 18.6
/// simulator on a standard macOS runner and cannot establish A10
/// timings. What CI does enforce is the shape of the work: bounded
/// caches, paginated lists, lazy stacks, and budget constants that
/// device validation (docs/phase1/04) measures against.
enum PerformanceBudgets {
    /// Cold launch to usable dashboard after initial setup (spec 3.4).
    static let coldLaunchSeconds: Double = 3
    /// Local deck list for a typical library (spec 3.4).
    static let deckListSeconds: Double = 1
    /// Opening a normal flashcard session after data is loaded.
    static let studyOpenSeconds: Double = 1
    /// Rows materialised before "Show more" in long lists. Keeps the
    /// first frame bounded however large the library grows; the rest
    /// pages in on demand (spec 3.3 incremental fetching).
    static let listPageSize = 50
    /// Decoded-image cache ceiling. Cost is charged as decoded bitmap
    /// bytes (width x height x 4), not compressed file bytes.
    static let imageCacheCostLimit = 48 * 1024 * 1024
    static let imageCacheCountLimit = 40
    /// Longest edge a decoded notebook image is kept at; storage is
    /// already capped at 1600px, display never needs more on A10.
    static let maxDecodedImageDimension = 1600

    /// Pure gate used by tests and the device checklist: a measured
    /// duration passes only inside its budget. No measurement is
    /// fabricated here; callers supply real timings.
    static func withinBudget(_ seconds: Double, budget: Double) -> Bool {
        seconds >= 0 && seconds <= budget
    }
}

/// Pure pagination window for long lists (deck library first; reusable
/// for courses/notebooks/chat). Visible count only ever grows by whole
/// pages and never exceeds the total; shrinking totals (search/filter)
/// clamp instead of showing phantom rows.
struct PagedWindow: Equatable {
    let pageSize: Int
    private(set) var visibleCount: Int

    init(pageSize: Int = PerformanceBudgets.listPageSize) {
        self.pageSize = max(1, pageSize)
        self.visibleCount = max(1, pageSize)
    }

    func visible<Element>(of items: [Element]) -> [Element] {
        Array(items.prefix(min(visibleCount, items.count)))
    }

    func hasMore(total: Int) -> Bool { visibleCount < total }
    func remaining(total: Int) -> Int { max(0, total - visibleCount) }

    mutating func showMore(total: Int) {
        visibleCount = min(total, visibleCount + pageSize)
    }

    mutating func reset() { visibleCount = pageSize }
}

/// Bounded cache with explicit count/cost ceilings and memory-warning
/// purge. NSCache's totalCostLimit is an eviction threshold, not a
/// hard cap (PR #10), so the wrapper tracks summed cost itself and
/// evicts oldest-first before inserting: the aggregate bound is a
/// tested contract (spec 3.4: no unbounded image/audio/PDF caching).
final class BoundedCache<Key: Hashable, Value: AnyObject> {
    private let cache = NSCache<WrappedKey, Value>()
    let countLimit: Int
    let costLimit: Int
    private var observer: NSObjectProtocol?
    /// Tracked entries in insertion order for aggregate accounting.
    private var tracked: [(key: Key, cost: Int)] = []
    private(set) var trackedCost = 0

    private final class WrappedKey: NSObject {
        let key: Key
        init(_ key: Key) { self.key = key }
        override var hash: Int { key.hashValue }
        override func isEqual(_ object: Any?) -> Bool {
            (object as? WrappedKey)?.key == key
        }
    }

    init(countLimit: Int, costLimit: Int,
         purgeOnMemoryWarning: Bool = true) {
        self.countLimit = max(1, countLimit)
        self.costLimit = max(1, costLimit)
        cache.countLimit = self.countLimit
        cache.totalCostLimit = self.costLimit
        if purgeOnMemoryWarning {
            observer = NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil, queue: .main) { [weak self] _ in
                    self?.removeAll()
                }
        }
    }

    deinit {
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func value(forKey key: Key) -> Value? {
        cache.object(forKey: WrappedKey(key))
    }

    /// Cost is the caller's honest byte estimate (decoded bitmap size
    /// for images). Items larger than the whole budget are not
    /// cached. Oldest entries evict first so tracked aggregate cost
    /// and count never exceed the ceilings after an insert.
    func set(_ value: Value, forKey key: Key, cost: Int) {
        let cost = max(1, cost)
        guard cost <= costLimit else { return }
        if let existing = tracked.firstIndex(where: { $0.key == key }) {
            trackedCost -= tracked[existing].cost
            tracked.remove(at: existing)
        }
        while tracked.count >= countLimit
                || trackedCost + cost > costLimit,
              let oldest = tracked.first {
            tracked.removeFirst()
            trackedCost -= oldest.cost
            cache.removeObject(forKey: WrappedKey(oldest.key))
        }
        tracked.append((key: key, cost: cost))
        trackedCost += cost
        cache.setObject(value, forKey: WrappedKey(key), cost: cost)
    }

    func removeAll() {
        cache.removeAllObjects()
        tracked.removeAll()
        trackedCost = 0
    }
}

/// Launch/session timing signposts for Instruments on device. Local
/// only: nothing is uploaded, there is no analytics (privacy docs).
enum LaunchMetrics {
    private static let signposter = OSSignposter(
        subsystem: "com.FrxdWasHere.knowly", category: "launch")
    private static var launchStart: ContinuousClock.Instant?

    static func markLaunchStart() {
        launchStart = ContinuousClock.now
        signposter.emitEvent("launch-start")
    }

    /// Seconds since `markLaunchStart`, or nil if never marked.
    /// Compared against `PerformanceBudgets.coldLaunchSeconds` only
    /// on the physical device; simulator numbers are not A10 evidence.
    static func secondsSinceLaunchStart() -> Double? {
        guard let launchStart else { return nil }
        let elapsed = ContinuousClock.now - launchStart
        return Double(elapsed.components.seconds)
            + Double(elapsed.components.attoseconds) / 1e18
    }

    static func markFirstFrame() {
        signposter.emitEvent("first-frame")
    }
}
