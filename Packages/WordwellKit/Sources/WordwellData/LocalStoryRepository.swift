import Foundation
import SwiftData
import WordwellDomain

public enum StoryRepositoryError: Error, Sendable {
    case unavailable
}

// ponytail: whole Story as JSON; split into columns if library queries need SQL-side filtering.
@Model
private final class StoryRecord {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var payload: Data

    init(id: UUID, createdAt: Date, payload: Data) {
        self.id = id
        self.createdAt = createdAt
        self.payload = payload
    }
}

public actor LocalStoryRepository: StoryRepository {
    private var context: ModelContext

    private static let schema = Schema([StoryRecord.self])

    public init(inMemory: Bool = false) throws {
        try self.init(configuration: ModelConfiguration("Reading", schema: Self.schema, isStoredInMemoryOnly: inMemory))
    }

    /// Lets tests open a store at their own URL.
    init(configuration: ModelConfiguration) throws {
        context = ModelContext(try ModelContainer(for: Self.schema, configurations: configuration))
    }

    public func save(_ story: Story) throws {
        let payload = try JSONEncoder().encode(story)
        if let record = try record(id: story.id) {
            record.payload = payload
        } else {
            context.insert(StoryRecord(id: story.id, createdAt: story.createdAt, payload: payload))
        }
        try saveOrReset(&context)
    }

    public func all() throws -> [Story] {
        let records = try context.fetch(FetchDescriptor<StoryRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
        // One undecodable record must not empty the library.
        return records.compactMap { try? JSONDecoder().decode(Story.self, from: $0.payload) }
    }

    public func story(id: UUID) throws -> Story? {
        try record(id: id).map { try JSONDecoder().decode(Story.self, from: $0.payload) }
    }

    public func update<T: Sendable>(id: UUID, _ change: @Sendable (inout Story) -> T) throws -> T? {
        guard let record = try record(id: id) else { return nil }
        var story = try JSONDecoder().decode(Story.self, from: record.payload)
        let result = change(&story)
        record.payload = try JSONEncoder().encode(story)
        try saveOrReset(&context)
        return result
    }

    public func delete(id: UUID) throws {
        if let record = try record(id: id) {
            context.delete(record)
            try saveOrReset(&context)
        }
    }

    private func record(id: UUID) throws -> StoryRecord? {
        var descriptor = FetchDescriptor<StoryRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}

public struct UnavailableStoryRepository: StoryRepository {
    public init() {}
    public func save(_ story: Story) throws { throw StoryRepositoryError.unavailable }
    public func all() throws -> [Story] { throw StoryRepositoryError.unavailable }
    public func story(id: UUID) throws -> Story? { throw StoryRepositoryError.unavailable }
    public func delete(id: UUID) throws { throw StoryRepositoryError.unavailable }
    public func update<T: Sendable>(id: UUID, _ change: @Sendable (inout Story) -> T) throws -> T? {
        throw StoryRepositoryError.unavailable
    }
}
