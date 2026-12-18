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
    /// Phase 5 media boundary: notebook image/audio/background bytes are
    /// managed files locally, data URLs on the wire (NotebookMedia).
    let mediaFiles: FileStorageService

    init(persistence: PersistenceController,
         mediaFiles: FileStorageService = FileStorageService()) {
        self.persistence = persistence
        self.mediaFiles = mediaFiles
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
    /// CloudLocalContent (restore points + module print pages),
    /// Phase 6 restore-points UI. Read/write only this column;
    /// state/avatar/wallpaper are preserved.
    func localContent() async throws -> JSONValue {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(
                entityName: "LibraryStateEntity")
            request.fetchLimit = 1
            guard let object = try context.fetch(request).first,
                  let data = object.value(forKey: "localContentJSON")
                    as? Data,
                  let local = try? JSONValue.parse(data) else {
                return .object(["restorePoints": .array([]),
                                "modulePrintPages": .object([:])])
            }
            return local
        }
    }

    func saveLocalContent(_ local: JSONValue) async throws {
        let context = persistence.newBackgroundContext()
        try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(
                entityName: "LibraryStateEntity")
            request.fetchLimit = 1
            let object = try context.fetch(request).first
                ?? NSEntityDescription.insertNewObject(
                    forEntityName: "LibraryStateEntity", into: context)
            object.setValue("library", forKey: "id")
            object.setValue(try local.serializedData(),
                            forKey: "localContentJSON")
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

    /// Pages of one notebook in display order (incremental: opening a
    /// notebook never faults in other notebooks' pages).
    func notebookPages(notebookID: String) async throws -> [EntityRecord] {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(
                entityName: "NotebookPageEntity")
            request.predicate = NSPredicate(
                format: "notebook.id == %@", notebookID)
            request.sortDescriptors = [
                NSSortDescriptor(key: "sortIndex", ascending: true)]
            return try context.fetch(request).compactMap { object in
                guard let id = object.value(forKey: "id") as? String,
                      let data = object.value(forKey: "payloadJSON") as? Data,
                      let payload = try? JSONValue.parse(data) else {
                    return nil
                }
                return EntityRecord(
                    id: id, title: "",
                    sortIndex: (object.value(forKey: "sortIndex")
                        as? NSNumber)?.intValue ?? 0,
                    payload: payload)
            }
        }
    }

    /// All pages, for on-demand notebook search only. Never call this to
    /// open a notebook (incremental loading rule).
    func allNotebookPages() async throws -> [EntityRecord] {
        let context = persistence.newBackgroundContext()
        return try await context.perform {
            let request = NSFetchRequest<NSManagedObject>(
                entityName: "NotebookPageEntity")
            request.sortDescriptors = [
                NSSortDescriptor(key: "sortIndex", ascending: true)]
            return try context.fetch(request).compactMap { object in
                guard let id = object.value(forKey: "id") as? String,
                      let data = object.value(forKey: "payloadJSON") as? Data,
                      let payload = try? JSONValue.parse(data) else {
                    return nil
                }
                return EntityRecord(
                    id: id, title: "",
                    sortIndex: (object.value(forKey: "sortIndex")
                        as? NSNumber)?.intValue ?? 0,
                    payload: payload)
            }
        }
    }

    /// Save notebook meta + its pages in ONE context save, so an
    /// interrupted autosave cannot leave pageIds claiming unsaved pages
    /// or sortIndex half-renumbered. Sections sync from the meta
    /// payload; pages not in `pages` but listed in `deletedPageIDs` are
    /// removed. Media data URLs in page payloads are extracted to
    /// managed files before persisting.
    func saveNotebookWithPages(notebook: EntityRecord,
                               pages: [EntityRecord],
                               deletedPageIDs: [String] = []) async throws {
        let mediaFiles = mediaFiles
        let context = persistence.newBackgroundContext()
        try await context.perform {
            func fetchOne(_ entity: String, id: String) throws
                -> NSManagedObject? {
                let request = NSFetchRequest<NSManagedObject>(
                    entityName: entity)
                request.predicate = NSPredicate(format: "id == %@", id)
                request.fetchLimit = 1
                return try context.fetch(request).first
            }
            func date(_ value: JSONValue?) -> Date? {
                value?.numberValue.map {
                    Date(timeIntervalSince1970: $0 / 1000)
                }
            }
            let notebookObject = try fetchOne(
                "NotebookEntity", id: notebook.id)
                ?? NSEntityDescription.insertNewObject(
                    forEntityName: "NotebookEntity", into: context)
            notebookObject.setValue(notebook.id, forKey: "id")
            notebookObject.setValue(notebook.title, forKey: "title")
            if notebookObject.entity.attributesByName["sortIndex"] != nil {
                notebookObject.setValue(
                    NSNumber(value: notebook.sortIndex), forKey: "sortIndex")
            }
            notebookObject.setValue(
                try notebook.payload.serializedData(), forKey: "payloadJSON")
            notebookObject.setValue(
                date(notebook.payload["createdAt"]), forKey: "createdAt")
            notebookObject.setValue(
                date(notebook.payload["updatedAt"]), forKey: "updatedAt")

            // Sync section rows from payload (owner-scoped wire ids).
            let sectionRequest = NSFetchRequest<NSManagedObject>(
                entityName: "NotebookSectionEntity")
            sectionRequest.predicate = NSPredicate(
                format: "notebook.id == %@", notebook.id)
            for stale in try context.fetch(sectionRequest) {
                context.delete(stale)
            }
            var sectionObjects: [String: NSManagedObject] = [:]
            for (index, section) in (notebook.payload["sections"]?
                .arrayValue ?? []).enumerated() {
                let object = NSEntityDescription.insertNewObject(
                    forEntityName: "NotebookSectionEntity", into: context)
                object.setValue(section["id"]?.stringValue
                    ?? UUID().uuidString, forKey: "id")
                object.setValue(section["name"]?.stringValue ?? "",
                                forKey: "title")
                object.setValue(NSNumber(value: index), forKey: "sortIndex")
                if object.entity.attributesByName["payloadJSON"] != nil {
                    object.setValue(try section.serializedData(),
                                    forKey: "payloadJSON")
                }
                object.setValue(notebookObject, forKey: "notebook")
                if let id = section["id"]?.stringValue {
                    sectionObjects[id] = object
                }
            }

            for page in pages {
                let payload = NotebookMedia.extractMedia(
                    in: page.payload, files: mediaFiles)
                // Owner-scoped page ids: match within this notebook.
                let request = NSFetchRequest<NSManagedObject>(
                    entityName: "NotebookPageEntity")
                request.predicate = NSPredicate(
                    format: "id == %@ AND notebook.id == %@",
                    page.id, notebook.id)
                request.fetchLimit = 1
                let object = try context.fetch(request).first
                    ?? NSEntityDescription.insertNewObject(
                        forEntityName: "NotebookPageEntity", into: context)
                object.setValue(page.id, forKey: "id")
                object.setValue(NSNumber(value: page.sortIndex),
                                forKey: "sortIndex")
                object.setValue(try payload.serializedData(),
                                forKey: "payloadJSON")
                object.setValue(date(payload["createdAt"]),
                                forKey: "createdAt")
                object.setValue(date(payload["updatedAt"]),
                                forKey: "updatedAt")
                object.setValue(notebookObject, forKey: "notebook")
                if let sectionID = payload["sectionId"]?.stringValue {
                    object.setValue(sectionObjects[sectionID],
                                    forKey: "section")
                } else {
                    object.setValue(nil, forKey: "section")
                }
            }
            for deletedID in deletedPageIDs {
                let request = NSFetchRequest<NSManagedObject>(
                    entityName: "NotebookPageEntity")
                request.predicate = NSPredicate(
                    format: "id == %@ AND notebook.id == %@",
                    deletedID, notebook.id)
                for object in try context.fetch(request) {
                    context.delete(object)
                }
            }
            try context.save()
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
        let mediaFiles = mediaFiles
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

            // Pages grouped by notebook, each in display order. Media
            // refs re-encode to data URLs at this wire boundary.
            let pageRequest = NSFetchRequest<NSManagedObject>(entityName: "NotebookPageEntity")
            pageRequest.sortDescriptors = [NSSortDescriptor(key: "sortIndex", ascending: true)]
            var pagesByNotebook: [String: [JSONValue]] = [:]
            for object in try context.fetch(pageRequest) {
                guard let data = object.value(forKey: "payloadJSON") as? Data,
                      let rawPayload = try? JSONValue.parse(data),
                      let owner = rawPayload["notebookId"]?.stringValue else { continue }
                let payload = NotebookMedia.resolveMedia(
                    in: rawPayload, files: mediaFiles)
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
        let mediaFiles = mediaFiles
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

            // Notebooks: seed sortIndex from pageIds (Option A). Media
            // data URLs extract to managed files (wire -> local).
            let pages = (parsed.notes["pages"]?.arrayValue ?? []).map {
                NotebookMedia.extractMedia(in: $0, files: mediaFiles)
            }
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
