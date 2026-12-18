import CoreData
import XCTest
@testable import Knowly

final class PersistenceTests: XCTestCase {
    func testInMemoryStoreLoadsModelAndCascadeDeletes() throws {
        let persistence = PersistenceController(inMemory: true)
        XCTAssertNil(persistence.loadError)
        let context = persistence.container.viewContext

        let entityNames = Set(persistence.container.managedObjectModel.entities.compactMap(\.name))
        XCTAssertTrue(entityNames.contains("NotebookPageEntity"))
        XCTAssertTrue(entityNames.contains("DeckEntity"))

        let deck = NSEntityDescription.insertNewObject(forEntityName: "DeckEntity", into: context)
        deck.setValue("deck-1", forKey: "id")
        let question = NSEntityDescription.insertNewObject(forEntityName: "QuestionEntity", into: context)
        question.setValue("q-1", forKey: "id")
        question.setValue(deck, forKey: "deck")
        try context.save()

        let fetch = NSFetchRequest<NSManagedObject>(entityName: "QuestionEntity")
        XCTAssertEqual(try context.count(for: fetch), 1)
        context.delete(deck)
        try context.save()
        XCTAssertEqual(try context.count(for: fetch), 0, "cascade delete deck -> questions")
    }
}
