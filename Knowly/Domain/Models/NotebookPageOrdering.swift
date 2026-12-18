import Foundation

/// Notebook page ordering Option A — APPROVED by Fred, 18 Dec 2026.
/// Explicit `sortIndex` seeded from existing `pageIds` is canonical display
/// order. `createdAt` is preserved as historical metadata, never used for
/// order after seeding. Bundles export in display order; this differs from
/// web bundle export (createdAt order) as an intentional bug fix — web
/// bundle round-trip loses user reordering (Phase 0 follow-up doc 05).
/// Backup-v2/cloud compatibility: `pageIds` is written in sortIndex order,
/// so web reads the same displayed order; createdAt values are untouched.
struct NotebookPageRef: Equatable, Codable {
    let id: String
    /// Milliseconds since epoch, exactly as web stores it. Historical only.
    let createdAt: Int64
}

struct OrderedNotebookPage: Equatable {
    let id: String
    let createdAt: Int64
    var sortIndex: Int
}

enum NotebookPageOrdering {

    /// Seed canonical order from web data: pageIds order first (duplicates
    /// keep first occurrence, dangling ids dropped), then orphan pages
    /// appended in createdAt order with id tie-break. Mirrors web display
    /// reconstruction; deviations (dedupe, import-time dangling drop) are
    /// named in docs/phase1/03.
    static func seed(pageIds: [String], pages: [NotebookPageRef]) -> [OrderedNotebookPage] {
        let byID = Dictionary(pages.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<String>()
        var ordered: [NotebookPageRef] = []
        for id in pageIds where !seen.contains(id) {
            if let page = byID[id] {
                ordered.append(page)
                seen.insert(id)
            }
        }
        let orphans = pages
            .filter { !seen.contains($0.id) }
            .sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        ordered.append(contentsOf: orphans)
        return renormalize(ordered)
    }

    /// Display order is sortIndex order, always.
    static func displayOrder(_ pages: [OrderedNotebookPage]) -> [OrderedNotebookPage] {
        pages.sorted { $0.sortIndex < $1.sortIndex }
    }

    /// Export: pageIds and bundle pages[] both in display order.
    static func exportPageIds(_ pages: [OrderedNotebookPage]) -> [String] {
        displayOrder(pages).map(\.id)
    }

    static func exportBundlePages(_ pages: [OrderedNotebookPage]) -> [NotebookPageRef] {
        displayOrder(pages).map { NotebookPageRef(id: $0.id, createdAt: $0.createdAt) }
    }

    // MARK: Mutations — all renormalize sortIndex 0..<count, createdAt intact.

    static func inserting(_ page: NotebookPageRef, at index: Int,
                          into pages: [OrderedNotebookPage]) -> [OrderedNotebookPage] {
        var refs = displayOrder(pages).map { NotebookPageRef(id: $0.id, createdAt: $0.createdAt) }
        refs.insert(page, at: max(0, min(index, refs.count)))
        return renormalize(refs)
    }

    static func duplicating(id: String, newID: String,
                            in pages: [OrderedNotebookPage]) -> [OrderedNotebookPage] {
        let ordered = displayOrder(pages)
        guard let source = ordered.firstIndex(where: { $0.id == id }) else { return ordered }
        // Duplicate keeps the source createdAt as historical metadata of the
        // copy event is a Phase 5 ruling; ordering never depends on it.
        let copy = NotebookPageRef(id: newID, createdAt: ordered[source].createdAt)
        return inserting(copy, at: source + 1, into: ordered)
    }

    static func deleting(id: String,
                         from pages: [OrderedNotebookPage]) -> [OrderedNotebookPage] {
        renormalize(displayOrder(pages)
            .filter { $0.id != id }
            .map { NotebookPageRef(id: $0.id, createdAt: $0.createdAt) })
    }

    static func moving(id: String, to index: Int,
                       in pages: [OrderedNotebookPage]) -> [OrderedNotebookPage] {
        var refs = displayOrder(pages).map { NotebookPageRef(id: $0.id, createdAt: $0.createdAt) }
        guard let from = refs.firstIndex(where: { $0.id == id }) else {
            return renormalize(refs)
        }
        let page = refs.remove(at: from)
        refs.insert(page, at: max(0, min(index, refs.count)))
        return renormalize(refs)
    }

    private static func renormalize(_ refs: [NotebookPageRef]) -> [OrderedNotebookPage] {
        refs.enumerated().map {
            OrderedNotebookPage(id: $0.element.id, createdAt: $0.element.createdAt,
                                sortIndex: $0.offset)
        }
    }
}
