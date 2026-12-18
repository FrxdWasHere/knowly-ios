import CoreData
import Foundation

/// Core Data repositories (Phase 2). Each entity stores its verbatim JSON
/// payload plus extracted query columns (id/title/sortIndex/dates), so
/// backup-v2 round-trips preserve unknown fields exactly while lists stay
/// fetchable without decoding the whole library. All writes run on a
/// background context; import replace-all is a single save (transaction).
struct EntityRecord: Equatable {
    var id: String
    var title: String
    var sortIndex: Int
    var payload: JSONValue
}

final class CoreDataLibraryStore {
    let persistence: PersistenceController

    init(persistence: PersistenceController) {
        self.persistence = persistence
    }

    // MARK: Generic payload CRUD

    private func fetchRecords(entity: String) async throws -> [EntityRecord] {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
            return try context.fetch(request).compactMap { object in
                guard let id = object.value(forKey: "id") as? String,
                      let data = object.value(forKey: "payloadJSON") as? Data,
                      let payload = try? JSONValue.parse(data) else { return nil }
                return EntityRecord(
                    id: id,
                    title: object.value(forKey: "title") as? String ?? "",
                    sortIndex: (object.value(forKey: "sortIndex") as? NSNumber)?.intValue ?? 0,
                    payload: payload)
            }
        }
    }

    private func upsert(entity: String, record: EntityRecord) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            request.predicate = NSPredicate(format: "id == %@", record.id)
            request.fetchLimit = 1
            let object = try context.fetch(request).first
                ?? NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
            object.setValue(record.id, forKey: "id")
            if object.entity.attributesByName["title"] != nil {
                object.setValue(record.title, forKey: "title")
            }
            if object.entity.attributesByName["sortIndex"] != nil {
                object.setValue(NSNumber(value: record.sortIndex), forKey: "sortIndex")
            }
            object.setValue(try record.payload.serializedData(), forKey: "payloadJSON")
            try context.save()
        }
    }

    private func delete(entity: String, id: String) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: entity)
            request.predicate = NSPredicate(format: "id == %@", id)
            for object in try context.fetch(request) { context.delete(object) }
            try context.save()
        }
    }

    func decks() async throws -> [EntityRecord] { try await fetchRecords(entity: "DeckEntity") }
    func courses() async throws -> [EntityRecord] { try await fetchRecords(entity: "CourseEntity") }
    func modules() async throws -> [EntityRecord] { try await fetchRecords(entity: "ModuleEntity") }
    func notebooks() async throws -> [EntityRecord] { try await fetchRecords(entity: "NotebookEntity") }
    func cheatSheets() async throws -> [EntityRecord] { try await fetchRecords(entity: "CheatSheetEntity") }
    /// Save a deck payload and re-sync its extracted QuestionEntity rows
    /// (Phase 3 editing; snapshot/export read the payload, queries read rows).
    func saveDeck(_ record: EntityRecord) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "DeckEntity")
            request.predicate = NSPredicate(format: "id == %@", record.id)
            request.fetchLimit = 1
            let deckObject = try context.fetch(request).first
                ?? NSEntityDescription.insertNewObject(
                    forEntityName: "DeckEntity", into: context)
            deckObject.setValue(record.id, forKey: "id")
            deckObject.setValue(record.title, forKey: "title")
            deckObject.setValue(NSNumber(value: record.sortIndex), forKey: "sortIndex")
            deckObject.setValue(try record.payload.serializedData(),
                                forKey: "payloadJSON")
            if deckObject.entity.attributesByName["subject"] != nil {
                deckObject.setValue(record.payload["subject"]?.stringValue,
                                    forKey: "subject")
            }
            if deckObject.entity.attributesByName["deckDescription"] != nil {
                deckObject.setValue(record.payload["description"]?.stringValue,
                                    forKey: "deckDescription")
            }
            if deckObject.entity.attributesByName["isFavorite"] != nil {
                deckObject.setValue(
                    NSNumber(value: record.payload["favorite"]?.boolValue ?? false),
                    forKey: "isFavorite")
            }
            let questionRequest = NSFetchRequest<NSManagedObject>(
                entityName: "QuestionEntity")
            questionRequest.predicate = NSPredicate(format: "deck.id == %@",
                                                    record.id)
            for stale in try context.fetch(questionRequest) {
                context.delete(stale)
            }
            for (index, question) in (record.payload["questions"]?.arrayValue
                                      ?? []).enumerated() {
                let object = NSEntityDescription.insertNewObject(
                    forEntityName: "QuestionEntity", into: context)
                object.setValue(question["id"]?.stringValue ?? UUID().uuidString,
                                forKey: "id")
                if object.entity.attributesByName["sortIndex"] != nil {
                    object.setValue(NSNumber(value: index), forKey: "sortIndex")
                }
                if object.entity.attributesByName["payloadJSON"] != nil {
                    object.setValue(try question.serializedData(),
                                    forKey: "payloadJSON")
                }
                object.setValue(question["type"]?.stringValue, forKey: "typeRawValue")
                object.setValue(question["question"]?.stringValue, forKey: "question")
                object.setValue(question["answer"]?.stringValue, forKey: "answer")
                object.setValue(question["explanation"]?.stringValue,
                                forKey: "explanation")
                object.setValue(question["difficulty"]?.stringValue,
                                forKey: "difficulty")
                object.setValue(question["concept"]?.stringValue, forKey: "concept")
                object.setValue(deckObject, forKey: "deck")
            }
            try context.save()
        }
    }
    func saveCourse(_ record: EntityRecord) async throws { try await upsert(entity: "CourseEntity", record: record) }
    func saveModule(_ record: EntityRecord) async throws { try await upsert(entity: "ModuleEntity", record: record) }
    func saveNotebook(_ record: EntityRecord) async throws { try await upsert(entity: "NotebookEntity", record: record) }
    func saveCheatSheet(_ record: EntityRecord) async throws { try await upsert(entity: "CheatSheetEntity", record: record) }
    func deleteDeck(id: String) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            for entity in ["QuestionEntity", "DeckEntity"] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = entity == "DeckEntity"
                    ? NSPredicate(format: "id == %@", id)
                    : NSPredicate(format: "deck.id == %@", id)
                for object in try context.fetch(request) { context.delete(object) }
            }
            try context.save()
        }
    }

    /// AppState residual (settings/progress/savedQuizSessions/quizResults…).
    /// Decks/courses/modules/cheatSheets live in their entities; the
    /// residual keeps empty arrays for those keys (Phase 2 replaceAll).
    func libraryState() async throws -> JSONValue {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(
                entityName: "LibraryStateEntity")
            request.fetchLimit = 1
            guard let object = try context.fetch(request).first,
                  let data = object.value(forKey: "stateJSON") as? Data,
                  let state = try? JSONValue.parse(data) else {
                return .object([:])
            }
            return state
        }
    }

    /// Update only stateJSON; localContent/avatar/wallpaper are preserved.
    func saveLibraryState(_ state: JSONValue) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(
                entityName: "LibraryStateEntity")
            request.fetchLimit = 1
            let object = try context.fetch(request).first
                ?? NSEntityDescription.insertNewObject(
                    forEntityName: "LibraryStateEntity", into: context)
            object.setValue("library", forKey: "id")
            var residual = state
            for key in ["decks", "courses", "modules", "cheatSheets"]
            where residual[key] != nil {
                residual.set(key, .array([]))
            }
            // Potato is device-local: never persist it in AppState.
            if var settings = residual["settings"] {
                settings.set("potatoMode", nil)
                residual.set("settings", settings)
            }
            object.setValue(try residual.serializedData(), forKey: "stateJSON")
            object.setValue(Date(), forKey: "updatedAt")
            try context.save()
        }
    }
    func deleteCourse(id: String) async throws { try await delete(entity: "CourseEntity", id: id) }
    func deleteModule(id: String) async throws { try await delete(entity: "ModuleEntity", id: id) }
    func deleteCheatSheet(id: String) async throws { try await delete(entity: "CheatSheetEntity", id: id) }
    func deleteNotebook(id: String) async throws {
        // Pages/sections cascade via notebook relationship when linked;
        // payload-only pages are removed explicitly by notebookId.
        let context = persistence.newBackgroundContext()
        try await context.perform {
            for entity in ["NotebookPageEntity", "NotebookSectionEntity", "NotebookEntity"] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.predicate = entity == "NotebookEntity"
                    ? NSPredicate(format: "id == %@", id)
                    : NSPredicate(format: "notebook.id == %@", id)
                for object in try context.fetch(request) { context.delete(object) }
            }
            try context.save()
        }
    }

    /// Notebook pages in canonical sortIndex display order (Option A).
    func orderedPages(notebookID: String) async throws -> [OrderedNotebookPage] {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(entityName: "NotebookPageEntity")
            request.predicate = NSPredicate(format: "notebook.id == %@", notebookID)
            request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
            return try context.fetch(request).compactMap { object in
                guard let id = object.value(forKey: "id") as? String else { return nil }
                let created = (object.value(forKey: "createdAt") as? Date)?
                    .timeIntervalSince1970 ?? 0
                return OrderedNotebookPage(
                    id: id, createdAt: Int64(created * 1000),
                    sortIndex: (object.value(forKey: "sortIndex") as? NSNumber)?.intValue ?? 0)
            }
        }
    }

    // MARK: Whole-library snapshot (backup export / import apply)

    struct Snapshot {
        var state: JSONValue
        var notes: JSONValue
        var localContent: JSONValue
        var avatar: String?
        var wallpaper: String?
    }

    /// Reconstruct backup parts from the store. Notebook `pageIds` and
    /// notes `pages[]` are written in sortIndex display order (Option A
    /// intentional bug fix vs web bundle export; createdAt untouched).
    func snapshot() async throws -> Snapshot {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            func payloads(_ entity: String) throws -> [JSONValue] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                request.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
                return try context.fetch(request).compactMap {
                    ($0.value(forKey: "payloadJSON") as? Data)
                        .flatMap { try? JSONValue.parse($0) }
                }
            }
            let libraryRequest = NSFetchRequest<NSManagedObject>(entityName: "LibraryStateEntity")
            libraryRequest.fetchLimit = 1
            let library = try context.fetch(libraryRequest).first
            var state = (library?.value(forKey: "stateJSON") as? Data)
                .flatMap { try? JSONValue.parse($0) } ?? .object([:])
            // Presence-aware: don't invent keys the source state lacked.
            for (key, entity) in [("decks", "DeckEntity"), ("courses", "CourseEntity"),
                                  ("modules", "ModuleEntity"), ("cheatSheets", "CheatSheetEntity")] {
                let values = try payloads(entity)
                if state[key] != nil || !values.isEmpty {
                    state.set(key, .array(values))
                }
            }

            // Pages grouped by notebook, each in display order.
            let pageRequest = NSFetchRequest<NSManagedObject>(entityName: "NotebookPageEntity")
            pageRequest.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
            var pagesByNotebook: [String: [JSONValue]] = [:]
            for object in try context.fetch(pageRequest) {
                guard let data = object.value(forKey: "payloadJSON") as? Data,
                      let payload = try? JSONValue.parse(data),
                      let owner = payload["notebookId"]?.stringValue else { continue }
                pagesByNotebook[owner, default: []].append(payload)
            }
            var notebooks = try payloads("NotebookEntity")
            var allPages: [JSONValue] = []
            for index in notebooks.indices {
                guard let id = notebooks[index]["id"]?.stringValue else { continue }
                let pages = pagesByNotebook[id] ?? []
                notebooks[index].set("pageIds",
                    .array(pages.compactMap { $0["id"]?.stringValue }.map(JSONValue.string)))
                allPages.append(contentsOf: pages)
            }
            let local = (library?.value(forKey: "localContentJSON") as? Data)
                .flatMap { try? JSONValue.parse($0) }
                ?? .object(["restorePoints": .array([]),
                            "modulePrintPages": .object([:])])
            return Snapshot(
                state: state,
                notes: .object(["notebooks": .array(notebooks), "pages": .array(allPages)]),
                localContent: local,
                avatar: library?.value(forKey: "avatar") as? String,
                wallpaper: library?.value(forKey: "wallpaper") as? String)
        }
    }

    /// Replace the entire library in ONE background-context save. If the
    /// save throws, nothing is committed (Core Data transaction) and the
    /// caller still holds the pre-import recovery point.
    func replaceAll(with parsed: BackupV2.Parsed) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            for entity in ["DeckEntity", "QuestionEntity", "CourseEntity", "CourseModuleEntity",
                           "CourseLessonEntity", "ModuleEntity", "CheatSheetEntity",
                           "NotebookEntity", "NotebookSectionEntity", "NotebookPageEntity",
                           "RestorePointEntity", "LibraryStateEntity"] {
                let request = NSFetchRequest<NSManagedObject>(entityName: entity)
                for object in try context.fetch(request) { context.delete(object) }
            }
            func insert(_ entity: String, _ payload: JSONValue, sortIndex: Int,
                        configure: (NSManagedObject) -> Void = { _ in }) throws -> NSManagedObject {
                let object = NSEntityDescription.insertNewObject(forEntityName: entity, into: context)
                object.setValue(payload["id"]?.stringValue ?? UUID().uuidString, forKey: "id")
                if object.entity.attributesByName["title"] != nil {
                    object.setValue(payload["title"]?.stringValue ?? "", forKey: "title")
                }
                if object.entity.attributesByName["sortIndex"] != nil {
                    object.setValue(NSNumber(value: sortIndex), forKey: "sortIndex")
                }
                if object.entity.attributesByName["payloadJSON"] != nil {
                    object.setValue(try payload.serializedData(), forKey: "payloadJSON")
                }
                configure(object)
                return object
            }
            func date(_ value: JSONValue?) -> Date? {
                value?.numberValue.map { Date(timeIntervalSince1970: $0 / 1000) }
            }

            let state = parsed.state
            for (index, deck) in (state["decks"]?.arrayValue ?? []).enumerated() {
                let deckObject = try insert("DeckEntity", deck, sortIndex: index) { object in
                    object.setValue(deck["subject"]?.stringValue, forKey: "subject")
                    object.setValue(deck["description"]?.stringValue, forKey: "deckDescription")
                    object.setValue(date(deck["createdAt"]), forKey: "createdAt")
                    object.setValue(date(deck["updatedAt"]), forKey: "updatedAt")
                    object.setValue(NSNumber(value: deck["favorite"]?.boolValue ?? false),
                                    forKey: "isFavorite")
                }
                for (qi, question) in (deck["questions"]?.arrayValue ?? []).enumerated() {
                    _ = try insert("QuestionEntity", question, sortIndex: qi) { object in
                        object.setValue(question["type"]?.stringValue, forKey: "typeRawValue")
                        object.setValue(question["question"]?.stringValue, forKey: "question")
                        object.setValue(question["answer"]?.stringValue, forKey: "answer")
                        object.setValue(question["explanation"]?.stringValue, forKey: "explanation")
                        object.setValue(question["difficulty"]?.stringValue, forKey: "difficulty")
                        object.setValue(question["concept"]?.stringValue, forKey: "concept")
                        object.setValue(deckObject, forKey: "deck")
                    }
                }
            }
            for (index, course) in (state["courses"]?.arrayValue ?? []).enumerated() {
                let courseObject = try insert("CourseEntity", course, sortIndex: index) { object in
                    object.setValue(course["subject"]?.stringValue, forKey: "subject")
                    object.setValue(date(course["createdAt"]), forKey: "createdAt")
                    object.setValue(date(course["updatedAt"]), forKey: "updatedAt")
                }
                for (mi, module) in (course["modules"]?.arrayValue ?? []).enumerated() {
                    let moduleObject = try insert("CourseModuleEntity", module, sortIndex: mi) {
                        $0.setValue(courseObject, forKey: "course")
                    }
                    for (li, lesson) in (module["lessons"]?.arrayValue ?? []).enumerated() {
                        _ = try insert("CourseLessonEntity", lesson, sortIndex: li) {
                            $0.setValue(moduleObject, forKey: "module")
                        }
                    }
                }
            }
            for (index, module) in (state["modules"]?.arrayValue ?? []).enumerated() {
                _ = try insert("ModuleEntity", module, sortIndex: index) { object in
                    object.setValue(module["subject"]?.stringValue, forKey: "subject")
                    object.setValue(date(module["createdAt"]), forKey: "createdAt")
                    object.setValue(date(module["updatedAt"]), forKey: "updatedAt")
                }
            }
            for (index, sheet) in (state["cheatSheets"]?.arrayValue ?? []).enumerated() {
                _ = try insert("CheatSheetEntity", sheet, sortIndex: index) { object in
                    object.setValue(date(sheet["createdAt"]), forKey: "createdAt")
                    object.setValue(date(sheet["updatedAt"]), forKey: "updatedAt")
                }
            }

            // Notebooks: seed sortIndex from pageIds (Option A).
            let pages = parsed.notes["pages"]?.arrayValue ?? []
            let pagesByID = Dictionary(pages.compactMap { page in
                page["id"]?.stringValue.map { ($0, page) }
            }, uniquingKeysWith: { first, _ in first })
            for (index, notebook) in (parsed.notes["notebooks"]?.arrayValue ?? []).enumerated() {
                let notebookObject = try insert("NotebookEntity", notebook, sortIndex: index) { object in
                    object.setValue(date(notebook["createdAt"]), forKey: "createdAt")
                    object.setValue(date(notebook["updatedAt"]), forKey: "updatedAt")
                }
                var sectionObjects: [String: NSManagedObject] = [:]
                for (si, section) in (notebook["sections"]?.arrayValue ?? []).enumerated() {
                    let sectionObject = try insert("NotebookSectionEntity", section, sortIndex: si) {
                        $0.setValue(section["name"]?.stringValue ?? "", forKey: "title")
                        $0.setValue(notebookObject, forKey: "notebook")
                    }
                    if let id = section["id"]?.stringValue { sectionObjects[id] = sectionObject }
                }
                let owned = pages.filter { $0["notebookId"]?.stringValue == notebook["id"]?.stringValue }
                let refs = owned.compactMap { page -> NotebookPageRef? in
                    guard let id = page["id"]?.stringValue else { return nil }
                    return NotebookPageRef(id: id,
                        createdAt: Int64(page["createdAt"]?.numberValue ?? 0))
                }
                let ordered = NotebookPageOrdering.seed(
                    pageIds: (notebook["pageIds"]?.arrayValue ?? []).compactMap(\.stringValue),
                    pages: refs)
                for pageRef in ordered {
                    guard let page = pagesByID[pageRef.id] else { continue }
                    _ = try insert("NotebookPageEntity", page, sortIndex: pageRef.sortIndex) { object in
                        object.setValue(Date(timeIntervalSince1970: Double(pageRef.createdAt) / 1000),
                                        forKey: "createdAt")
                        object.setValue(date(page["updatedAt"]), forKey: "updatedAt")
                        object.setValue(notebookObject, forKey: "notebook")
                        if let sectionID = page["sectionId"]?.stringValue {
                            object.setValue(sectionObjects[sectionID], forKey: "section")
                        }
                    }
                }
            }

            for (index, point) in (parsed.localContent["restorePoints"]?.arrayValue ?? []).enumerated() {
                _ = try insert("RestorePointEntity", point, sortIndex: index) { object in
                    object.setValue(point["label"]?.stringValue ?? "", forKey: "label")
                    object.setValue(date(point["createdAt"]), forKey: "createdAt")
                }
            }

            var residualState = state
            for key in ["decks", "courses", "modules", "cheatSheets"]
            where residualState[key] != nil {
                residualState.set(key, .array([]))
            }
            // Potato is device-local: never persist an imported flag.
            if var settings = residualState["settings"] {
                settings.set("potatoMode", nil)
                residualState.set("settings", settings)
            }
            let library = NSEntityDescription.insertNewObject(
                forEntityName: "LibraryStateEntity", into: context)
            library.setValue("library", forKey: "id")
            library.setValue(try residualState.serializedData(), forKey: "stateJSON")
            library.setValue(try parsed.localContent.serializedData(), forKey: "localContentJSON")
            library.setValue(parsed.avatar, forKey: "avatar")
            library.setValue(parsed.wallpaper, forKey: "wallpaper")
            library.setValue(Date(), forKey: "updatedAt")

            try context.save()
        }
    }
}
