import Foundation
import Observation
import WordwellData

enum AppTab: Hashable, CaseIterable {
    case home, grammar, library, practice, profile
}

enum AppRoute: Hashable {
    case search
    case topic(id: String)
    case dictionaryEntry(wordID: String)
    case vocabularyReview
    case speaking
    case listening
    case quiz
    case skillsCheck
    case conversation
    case improveSentence
    case quizMe
    case pictureQuiz
    case grammarLesson(id: String)
    case grammarReview
    case grammarMistakes
    case grammarCategory(GrammarCategory, level: GrammarCEFR?)
    case collocations
    case collocationGroup(String)
    case progress
    case settings
    case readingStudio
    case storySetup(useDueWords: Bool)
    case story(id: UUID)
    case storyQuiz(id: UUID)
}

@MainActor
@Observable
final class AppRouter {
    var selection: AppTab = .home
    var homePath: [AppRoute] = []
    var grammarPath: [AppRoute] = []
    var libraryPath: [AppRoute] = []
    var practicePath: [AppRoute] = []
    var profilePath: [AppRoute] = []
    /// True when each tab shows its root list beside a detail column (unfolded iPhone Duo, iPad).
    var isSplit = false

    func openWord(id: String, fromRoot: Bool = false) {
        open(.dictionaryEntry(wordID: id), fromRoot: fromRoot)
    }

    /// Pushes onto the selected tab's stack.
    func open(_ route: AppRoute, fromRoot: Bool = false) {
        push(route, onto: currentPath, fromRoot: fromRoot)
    }

    /// Swaps the story setup screen for the finished story, so Back returns to Reading Studio.
    func showStory(id: UUID) {
        let path = currentPath
        if case .storySetup = self[keyPath: path].last { self[keyPath: path].removeLast() }
        self[keyPath: path].append(.story(id: id))
    }

    private var currentPath: ReferenceWritableKeyPath<AppRouter, [AppRoute]> {
        switch selection {
        case .home: \.homePath
        case .grammar: \.grammarPath
        case .library: \.libraryPath
        case .practice: \.practicePath
        case .profile: \.profilePath
        }
    }

    /// In two columns a tap in the root list swaps the detail column instead of stacking on it.
    func push(_ route: AppRoute, onto path: ReferenceWritableKeyPath<AppRouter, [AppRoute]>, fromRoot: Bool = true) {
        if isSplit && fromRoot {
            self[keyPath: path] = [route]
        } else {
            self[keyPath: path].append(route)
        }
    }

    func openGrammarLesson(id: String) {
        selection = .grammar
        push(.grammarLesson(id: id), onto: \.grammarPath)
    }

    func startVocabularyReview() {
        selection = .practice
        push(.vocabularyReview, onto: \.practicePath)
    }

    func startSpeaking() {
        selection = .practice
        push(.speaking, onto: \.practicePath)
    }

    func startListening() {
        selection = .practice
        push(.listening, onto: \.practicePath)
    }

    func startQuiz() {
        selection = .practice
        push(.quiz, onto: \.practicePath)
    }

    func startSkillsCheck() {
        selection = .practice
        push(.skillsCheck, onto: \.practicePath)
    }

    func startConversation() {
        selection = .practice
        push(.conversation, onto: \.practicePath)
    }

    func startImproveSentence() {
        selection = .practice
        push(.improveSentence, onto: \.practicePath)
    }

    func startQuizMe() {
        selection = .practice
        push(.quizMe, onto: \.practicePath)
    }

    func openReadingStudio() {
        selection = .practice
        push(.readingStudio, onto: \.practicePath)
    }
}
