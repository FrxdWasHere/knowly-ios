import XCTest
@testable import Knowly

final class NotebookPageOrderingTests: XCTestCase {

    private struct Fixture: Decodable {
        let pageIds: [String]
        let pages: [NotebookPageRef]
    }

    private func loadFixture() throws -> Fixture {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "reordered-notebook-fixture", withExtension: "json"))
        return try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }

    func testReorderedFixtureSeedsFromPageIdsNotCreatedAt() throws {
        let fixture = try loadFixture()
        let seeded = NotebookPageOrdering.seed(pageIds: fixture.pageIds, pages: fixture.pages)
        XCTAssertEqual(seeded.map(\.id), ["page-c", "page-a", "page-b"])
        XCTAssertEqual(seeded.map(\.sortIndex), [0, 1, 2])
        // createdAt preserved verbatim as historical metadata.
        XCTAssertEqual(seeded.map(\.createdAt), [3000, 1000, 2000])
    }

    func testRoundTripPreservesDisplayOrderAndCreatedAt() throws {
        let fixture = try loadFixture()
        let seeded = NotebookPageOrdering.seed(pageIds: fixture.pageIds, pages: fixture.pages)
        // Export bundle in display order (intentional difference from web).
        let exportedIds = NotebookPageOrdering.exportPageIds(seeded)
        let exportedPages = NotebookPageOrdering.exportBundlePages(seeded)
        XCTAssertEqual(exportedPages.map(\.id), exportedIds)
        // Re-import of the exported bundle is a fixed point.
        let reseeded = NotebookPageOrdering.seed(pageIds: exportedIds, pages: exportedPages)
        XCTAssertEqual(reseeded, seeded)
        // Web-shaped bundle (pages in createdAt order, pageIds reordered)
        // also seeds to the same displayed order.
        let webPages = fixture.pages.sorted { $0.createdAt < $1.createdAt }
        XCTAssertEqual(
            NotebookPageOrdering.seed(pageIds: fixture.pageIds, pages: webPages), seeded)
    }

    func testOrphansDanglingAndDuplicates() {
        let pages = [NotebookPageRef(id: "a", createdAt: 2),
                     NotebookPageRef(id: "b", createdAt: 1),
                     NotebookPageRef(id: "orphan", createdAt: 0)]
        let seeded = NotebookPageOrdering.seed(
            pageIds: ["b", "missing", "b", "a"], pages: pages)
        XCTAssertEqual(seeded.map(\.id), ["b", "a", "orphan"])
        XCTAssertEqual(seeded.map(\.sortIndex), [0, 1, 2])
    }

    func testMutationsKeepSortIndexCanonical() throws {
        let fixture = try loadFixture()
        var pages = NotebookPageOrdering.seed(pageIds: fixture.pageIds, pages: fixture.pages)
        pages = NotebookPageOrdering.inserting(
            NotebookPageRef(id: "page-x", createdAt: 500), at: 1, into: pages)
        XCTAssertEqual(pages.map(\.id), ["page-c", "page-x", "page-a", "page-b"])
        pages = NotebookPageOrdering.duplicating(id: "page-a", newID: "page-a2", in: pages)
        XCTAssertEqual(pages.map(\.id),
                       ["page-c", "page-x", "page-a", "page-a2", "page-b"])
        pages = NotebookPageOrdering.moving(id: "page-b", to: 0, in: pages)
        XCTAssertEqual(pages.map(\.id),
                       ["page-b", "page-c", "page-x", "page-a", "page-a2"])
        pages = NotebookPageOrdering.deleting(id: "page-x", from: pages)
        XCTAssertEqual(pages.map(\.id), ["page-b", "page-c", "page-a", "page-a2"])
        XCTAssertEqual(pages.map(\.sortIndex), [0, 1, 2, 3])
        // No createdAt was rewritten by any mutation.
        XCTAssertEqual(pages.first { $0.id == "page-b" }?.createdAt, 2000)
    }
}
