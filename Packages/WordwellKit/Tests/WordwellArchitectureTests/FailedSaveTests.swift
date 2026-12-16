import Foundation
import SQLite3
import SwiftData
import Testing
@testable import WordwellData
import WordwellDomain

/// A failed save must leave nothing behind: a retry writes once, and reads don't show the failed change.
@Suite struct FailedSaveTests {
    /// An on-disk store whose writes can be made to fail through SQLite triggers.
    private final class Store {
        let url = FileManager.default.temporaryDirectory.appending(path: "failed-save-\(UUID().uuidString).store")
        var configuration: ModelConfiguration { ModelConfiguration(url: url) }

        deinit {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }

        func failing(_ table: String, _ write: () async throws -> Void) async throws {
            // Integer overflow, a plain SQLite error: RAISE would look like a uniqueness conflict, which Core Data resolves.
            let operations = ["INSERT", "UPDATE", "DELETE"]
            for operation in operations {
                try execute("CREATE TRIGGER fail_\(operation) BEFORE \(operation) ON \(table) BEGIN SELECT abs(-9223372036854775807 - 1); END")
            }
            await #expect(throws: (any Error).self) { try await write() }
            for operation in operations { try execute("DROP TRIGGER fail_\(operation)") }
        }

        private func execute(_ sql: String) throws {
            var database: OpaquePointer?
            defer { sqlite3_close(database) }
            try #require(sqlite3_open(url.path, &database) == SQLITE_OK)
            sqlite3_busy_timeout(database, 2000)
            try #require(sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK, "\(sql)")
        }
    }

    private func review() -> ReviewEvent {
        ReviewEvent(id: UUID(), wordID: "w", reviewedAt: .now, answerQuality: 4, durationSeconds: 60)
    }

    @Test func retriedPracticeIsCountedOnce() async throws {
        let store = Store()
        let progress = try LocalProgressRepository(configuration: store.configuration)
        func speaking() -> SpeakingEvent { SpeakingEvent(id: UUID(), topicID: "t", completedAt: .now, durationSeconds: 60) }
        func quiz() -> QuizAnswerEvent { QuizAnswerEvent(wordID: "w", isCorrect: true, durationSeconds: 60) }

        try await store.failing("ZREVIEWRECORD") { try await progress.recordReview(review()) }
        try await store.failing("ZSPEAKINGRECORD") { try await progress.recordSpeaking(speaking()) }
        try await store.failing("ZLISTENINGRECORD") { try await progress.recordListening(ListeningEvent(durationSeconds: 60)) }
        try await store.failing("ZREADINGRECORD") { try await progress.recordReading(ReadingEvent(durationSeconds: 60)) }
        try await store.failing("ZQUIZANSWERRECORD") { try await progress.recordQuizAnswer(quiz()) }
        #expect(try await progress.practiceSummary().minutesToday == 0)

        try await progress.recordReview(review())
        try await progress.recordSpeaking(speaking())
        try await progress.recordListening(ListeningEvent(durationSeconds: 60))
        try await progress.recordReading(ReadingEvent(durationSeconds: 60))
        try await progress.recordQuizAnswer(quiz())
        #expect(try await progress.practiceSummary().minutesToday == 5)
        let reopened = try LocalProgressRepository(configuration: store.configuration)
        #expect(try await reopened.practiceSummary().minutesToday == 5)
    }

    @Test func failedGoalAndSkillsCheckKeepStoredValues() async throws {
        let store = Store()
        let progress = try LocalProgressRepository(configuration: store.configuration)
        func check(_ correct: Int, id: UUID) -> SkillsCheckResult {
            SkillsCheckResult(id: id, completedAt: .now, durationSeconds: 60, readingCorrect: correct,
                              listeningCorrect: 0, writingLevel: nil, speakingLevel: nil)
        }
        let id = UUID()
        try await progress.setDailyGoalMinutes(20)
        try await progress.recordSkillsCheck(check(1, id: id))

        try await store.failing("ZDAILYGOALRECORD") { try await progress.setDailyGoalMinutes(30) }
        try await store.failing("ZSKILLSCHECKRECORD") { try await progress.recordSkillsCheck(check(2, id: id)) }
        #expect(try await progress.dailyGoalMinutes() == 20)
        #expect(try await progress.latestSkillsCheck()?.readingCorrect == 1)
    }

    @Test func failedStoryWritesLeaveLibraryUnchanged() async throws {
        let store = Store()
        let stories = try LocalStoryRepository(configuration: store.configuration)
        let kept = Story.fixture(), failed = Story.fixture()
        try await stories.save(kept)

        try await store.failing("ZSTORYRECORD") { try await stories.save(failed) }
        try await store.failing("ZSTORYRECORD") { try await stories.delete(id: kept.id) }
        try await store.failing("ZSTORYRECORD") { _ = try await stories.update(id: kept.id) { $0.isFavorite.toggle() } }
        #expect(try await stories.all() == [kept])
    }

    @Test func failedWordSaveCanBeRetried() async throws {
        let store = Store()
        let library = try LocalWordLibraryRepository(configuration: store.configuration)
        try await store.failing("ZLIBRARYRECORD") { try await library.save(wordID: "w") }
        #expect(try await library.state(for: "w") == nil)
        try await library.save(wordID: "w")
        let reopened = try LocalWordLibraryRepository(configuration: store.configuration)
        #expect(try await reopened.state(for: "w") != nil)

        try await store.failing("ZLIBRARYRECORD") { try await library.remove(wordID: "w") }
        #expect(try await library.state(for: "w") != nil)
        try await store.failing("ZCOLLECTIONRECORD") { _ = try await library.createCollection(named: "Travel") }
        _ = try await library.createCollection(named: "Travel")
        #expect(try await library.collections().count == 1)
    }
}
