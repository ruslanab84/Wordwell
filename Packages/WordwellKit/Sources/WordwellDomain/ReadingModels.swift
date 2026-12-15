import Foundation

public enum StoryLength: String, Codable, CaseIterable, Hashable, Sendable {
    case short, medium, long

    /// Target word counts per CEFR level (short / medium / long).
    public func wordRange(for level: CEFRLevel) -> ClosedRange<Int> {
        switch (level, self) {
        case (.a1, .short): 60...90
        case (.a1, .medium): 90...130
        case (.a1, .long): 130...180
        case (.a2, .short): 80...120
        case (.a2, .medium): 120...180
        case (.a2, .long): 180...250
        case (.b1, .short): 120...180
        case (.b1, .medium): 180...250
        case (.b1, .long): 250...350
        case (.b2, .short): 150...220
        case (.b2, .medium): 220...320
        case (.b2, .long): 320...450
        case (.c1, .short): 180...250
        case (.c1, .medium): 250...380
        case (.c1, .long): 380...500
        case (.c2, .short): 200...300
        case (.c2, .medium): 300...450
        case (.c2, .long): 450...600
        }
    }
}

public enum StoryStatus: String, Codable, Hashable, Sendable {
    case new, inProgress, completed
}

public enum StoryTopic {
    public static let catalog = [
        "Travel", "Everyday Life", "Work", "Technology", "Science", "History",
        "Culture", "Food", "Nature", "Business", "Mystery",
    ]
    /// Chosen instead of a catalog topic; the story is saved as "Any" and the model picks the subject.
    public static let any = "Any"
    public static let maxCustomLength = 200
}

public struct StoryWord: Codable, Hashable, Sendable {
    public var lemma: String
    public var wordID: String?
    public var contextMeaning: String?
    public var paragraphIndex: Int
    public var sentence: String
    public var surfaceForm: String
    public var isTarget: Bool
    public var checkedAt: Date?
    /// When the reader saved this word to the dictionary while reading; nil = not saved.
    public var savedAt: Date?

    public init(
        lemma: String, wordID: String? = nil, contextMeaning: String? = nil,
        paragraphIndex: Int, sentence: String, surfaceForm: String,
        isTarget: Bool, checkedAt: Date? = nil, savedAt: Date? = nil
    ) {
        self.lemma = lemma
        self.wordID = wordID
        self.contextMeaning = contextMeaning
        self.paragraphIndex = paragraphIndex
        self.sentence = sentence
        self.surfaceForm = surfaceForm
        self.isTarget = isTarget
        self.checkedAt = checkedAt
        self.savedAt = savedAt
    }
}

public struct StoryComprehensionQuestion: Codable, Hashable, Sendable {
    public var question: String
    public var options: [String]
    public var correctIndex: Int
    public var explanation: String

    public init(question: String, options: [String], correctIndex: Int, explanation: String) {
        self.question = question
        self.options = options
        self.correctIndex = correctIndex
        self.explanation = explanation
    }
}

public struct StoryWordResult: Codable, Hashable, Sendable {
    public var wordID: String
    public var lemma: String
    public var isCorrect: Bool
    /// False = practice: the word had already been checked in this story.
    public var isCounted: Bool

    public init(wordID: String, lemma: String, isCorrect: Bool, isCounted: Bool) {
        self.wordID = wordID
        self.lemma = lemma
        self.isCorrect = isCorrect
        self.isCounted = isCounted
    }
}

public struct StoryQuizAttempt: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var completedAt: Date
    public var comprehensionCorrect: Int
    public var comprehensionTotal: Int
    public var words: [StoryWordResult]

    public init(id: UUID, completedAt: Date, comprehensionCorrect: Int, comprehensionTotal: Int, words: [StoryWordResult]) {
        self.id = id
        self.completedAt = completedAt
        self.comprehensionCorrect = comprehensionCorrect
        self.comprehensionTotal = comprehensionTotal
        self.words = words
    }
}

public struct Story: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var topic: String
    public var level: CEFRLevel
    public var length: StoryLength
    public var paragraphs: [String]
    public var words: [StoryWord]
    public var questions: [StoryComprehensionQuestion]
    public var missingTargetLemmas: [String]
    public var status: StoryStatus
    public var isFavorite: Bool
    public let createdAt: Date
    public var updatedAt: Date
    public var generationVersion: String
    /// Paragraph the reader stopped at; nil = start.
    public var readingParagraph: Int?
    /// Finished quiz runs; nil = none yet.
    public var attempts: [StoryQuizAttempt]?

    public init(
        id: UUID, title: String, topic: String, level: CEFRLevel, length: StoryLength,
        paragraphs: [String], words: [StoryWord], questions: [StoryComprehensionQuestion],
        missingTargetLemmas: [String], status: StoryStatus, isFavorite: Bool,
        createdAt: Date, updatedAt: Date, generationVersion: String,
        readingParagraph: Int? = nil, attempts: [StoryQuizAttempt]? = nil
    ) {
        self.id = id
        self.title = title
        self.topic = topic
        self.level = level
        self.length = length
        self.paragraphs = paragraphs
        self.words = words
        self.questions = questions
        self.missingTargetLemmas = missingTargetLemmas
        self.status = status
        self.isFavorite = isFavorite
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.generationVersion = generationVersion
        self.readingParagraph = readingParagraph
        self.attempts = attempts
    }

    /// Whitespace-separated tokens across all paragraphs.
    public var wordCount: Int {
        paragraphs.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
    }
}

public protocol StoryRepository: Sendable {
    /// Upserts by `id`.
    func save(_ story: Story) async throws
    func all() async throws -> [Story]
    func story(id: UUID) async throws -> Story?
    func delete(id: UUID) async throws
    /// Reads, changes and saves the story in one step, so screens never overwrite each other with stale copies.
    /// Returns nil when the story doesn't exist.
    func update<T: Sendable>(id: UUID, _ change: @Sendable (inout Story) -> T) async throws -> T?
}

public enum DueWordSelector {
    /// Dedups by id (first wins), keeps due words, weak ones first (in `weakIDs` order),
    /// then oldest due first (nil = never reviewed = oldest).
    public static func select(
        candidates: [(wordID: String, nextReviewAt: Date?)],
        weakIDs: [String],
        now: Date,
        limit: Int = 5
    ) -> [String] {
        var seen = Set<String>()
        var due: [(id: String, at: Date)] = []
        for c in candidates where seen.insert(c.wordID).inserted {
            let at = c.nextReviewAt ?? .distantPast
            if at <= now { due.append((c.wordID, at)) }
        }
        let dueIDs = Set(due.map(\.id))
        var seenWeak = Set<String>()
        let weak = weakIDs.filter { dueIDs.contains($0) && seenWeak.insert($0).inserted }
        let rest = due.enumerated()
            .filter { !seenWeak.contains($0.element.id) }
            .sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }
            .map(\.element.id)
        return Array((weak + rest).prefix(max(0, limit)))
    }
}
