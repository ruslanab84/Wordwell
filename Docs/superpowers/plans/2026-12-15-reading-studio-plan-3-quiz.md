# Reading Studio — План 3: тест по рассказу

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** После рассказа пользователь проходит тест из двух частей (понимание и слова), первый ответ на каждое слово сдвигает расписание повторений, а итог показывает результат и даты следующих повторений.

**Architecture:** Правила теста (отбор слов, вопросы с пропуском, «первый ответ», итог, статистика) — чистый код в `WordwellDomain`, где их можно тестировать. `StoryRepository` получает атомарное `update`, чтобы читатель, библиотека и тест не затирали изменения друг друга. Экран и `StoryQuizModel` — в app target и получают только контракты.

**Tech Stack:** Swift 6, SwiftUI, SwiftData (существующий `StoryRecord`), Swift Testing (WordwellKit).

**Spec:** `Docs/superpowers/specs/2026-12-10-reading-studio-retention-loop-design.md` (§2 анти-цели, §5.5, §5.6, §5.7, §6, §7.3–7.4) и `Docs/Verbalex_Reading_Studio_TZ.docx` (п. 3, 10, 12, 13, 15). Исполнители читают оба. При расхождении права спека, кроме пунктов раздела «Отступления от спеки».

**Серия.** Планы 1 и 2 готовы (ветка `reading-studio`). Этот план закрывает петлю «чтение ↔ словарь».

## Global Constraints

- iOS 26+, без облака. Тест не вызывает ИИ и не тратит ни `.ai`, ни `.practice` (спека §5.6); работает без интернета и на устройстве без Apple Intelligence.
- Вопросы на понимание не пишутся в `QuizAnswerRecord` и не влияют на расписание (спека §5.5).
- Засчитывается только первый ответ на слово в этом рассказе: `StoryWord.checkedAt == nil` → ответ пишется, иначе это тренировка (спека §5.5, §7.4).
- Объяснение к вопросу на понимание подписано «AI explanation» и не выдаётся за словарный факт (спека, анти-цель 4).
- 4 варианта ответа в каждом вопросе. Если честных 4 вариантов нет, вопрос не создаётся, и слово остаётся к повторению.
- Новые поля моделей — только `Optional`: уже сохранённые рассказы читаются без миграции.
- Удаление рассказа удаляет его попытки, но не `QuizAnswerRecord` (спека §5.7). Попытки хранятся внутри `Story`, поэтому отдельного кода не нужно.
- ViewModel получает только контракты. Цвета, шрифты и кнопки — только из `WordwellDesign`. Тексты интерфейса — на английском, как в остальном приложении.

## Отступления от спеки (подтвердить до начала)

1. **Варианты ответа — в начальной форме.** Спека §5.5 ставит верный вариант в форме из текста, а остальные разрешает не согласовывать. Тогда в «At the corner she _____ a lantern» среди *saw / run / eat / speak* ответ виден по форме, без знания слова, — это анти-цель «угадать». План показывает *see / run / eat / speak*, а после ответа — полное предложение с *saw*. Так же устроен существующий `QuizAssembler`.
2. **Под предложением есть подсказка — определение из WordNet** (само слово в нём скрыто). Без неё в «She bought a _____» подходят несколько вариантов, а неоднозначный вопрос не должен сбрасывать слово.
3. **Отдельная функция вместо режима `.cloze`.** Вопросу нужны предложение и подсказка, которых нет в `DeterministicPractice.questions`. Общей остаётся маскировка слова в определении.
4. **Ошибочное слово вернётся сразу, а не завтра.** Спека говорит «вернутся завтра», но `mastery(for:)` после ошибки даёт 0 дней. Алгоритм интервалов менять нельзя (спека §2), поэтому итог показывает фактическую дату: «Due again today».

## Review Focus

1. Возврат из теста в читатель и прокрутка → `checkedAt` и попытка не затёрты, слово не засчитывается повторно. Тест `updateKeepsChangesFromOtherScreens` (Task 1).
2. Слово встречается в предложении дважды (*"The lantern lit the other lantern."*) → скрыты оба, ответ не виден в тексте. Тест `gapHidesEveryOccurrence` (Task 2).
3. Ответ не удалось записать в историю → отметка снята, показана ошибка, можно ответить ещё раз. Тест `releaseAllowsAnotherFirstAnswer` (Task 2), проверка порядка вызовов на ревью (Task 3).
4. Пользователь удалил слово из словаря до теста → вопроса о нём нет. Тест `wordsSkipRemovedUnlinkedAndDuplicates` (Task 2).
5. Рассказ, сохранённый до этого плана (JSON без `attempts`) → открывается, тест доступен. Тест `storyDecodesWithoutAttempts` (Task 1).

---

### Task 1: Атомарное обновление рассказа и попытки

**Files:**
- Modify: `Packages/WordwellKit/Sources/WordwellDomain/ReadingModels.swift`, `StoryReading.swift`
- Modify: `Packages/WordwellKit/Sources/WordwellData/LocalStoryRepository.swift`
- Modify: `Wordwell/Features/StoryReaderScreen.swift`, `Wordwell/Features/ReadingStudioScreen.swift`
- Test: `Packages/WordwellKit/Tests/WordwellArchitectureTests/ReadingTests.swift`

**Interfaces:**
- Produces:
  - `StoryRepository.update<T: Sendable>(id: UUID, _ change: @Sendable (inout Story) -> T) async throws -> T?` — читает, меняет и сохраняет за один шаг актора; `nil`, если рассказа нет. `UnavailableStoryRepository` бросает `.unavailable`.
  - `struct StoryQuizAttempt: Identifiable, Codable, Hashable, Sendable { id: UUID; completedAt: Date; comprehensionCorrect: Int; comprehensionTotal: Int; words: [StoryWordResult] }`
  - `struct StoryWordResult: Codable, Hashable, Sendable { wordID: String; lemma: String; isCorrect: Bool; isCounted: Bool }` — `isCounted == false` означает тренировку.
  - У обеих структур публичный `init` по всем полям в порядке объявления.
  - `Story.attempts: [StoryQuizAttempt]?` (последний параметр `init`, по умолчанию `nil`).
  - `StoryReading.markSaved` не меняет сигнатуру. Слово рассказа считается тем же, если совпала лемма **и** его `wordID` равен `nil` или сохраняемому; иначе добавляется отдельное слово.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func updateKeepsChangesFromOtherScreens() async throws {
    let stories = try LocalStoryRepository(inMemory: true)
    let story = Story.fixture(words: [StoryWord(lemma: "go", wordID: "go-v", paragraphIndex: 0,
        sentence: "She went home.", surfaceForm: "went", isTarget: true)])
    try await stories.save(story)
    _ = try await stories.update(id: story.id) { $0.words[0].checkedAt = Date(timeIntervalSince1970: 5) }
    _ = try await stories.update(id: story.id) { $0.readingParagraph = 0 }
    let saved = try #require(try await stories.story(id: story.id))
    #expect(saved.words[0].checkedAt == Date(timeIntervalSince1970: 5) && saved.readingParagraph == 0)
}

@Test func updateReturnsNilForMissingStory() async throws {
    let stories = try LocalStoryRepository(inMemory: true)
    #expect(try await stories.update(id: UUID()) { $0.title } == nil)
    #expect(try await stories.all().isEmpty)
}

@Test func storyDecodesWithoutAttempts() throws {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Story.fixture())) as! [String: Any]
    json.removeValue(forKey: "attempts")
    let story = try JSONDecoder().decode(Story.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(story.attempts == nil)
}

@Test func markSavedKeepsAnotherPartOfSpeechSeparate() {
    let base = Story.fixture(paragraphs: ["They run. A run is fun."], words: [
        StoryWord(lemma: "run", wordID: "run-v", paragraphIndex: 0, sentence: "They run.", surfaceForm: "run", isTarget: true)])
    let saved = StoryReading.markSaved(in: base, lemma: "run", wordID: "run-n", paragraphIndex: 0,
                                       sentence: "A run is fun.", surfaceForm: "run", now: .now)
    #expect(saved.words.map(\.wordID) == ["run-v", "run-n"])
    #expect(saved.words[0].savedAt == nil && saved.words[1].savedAt != nil)
}
```

В существующем `markSavedPreservesExistingFields` сохраняется `run-v` поверх `run-n`. Заменить в вызове `wordID` на `"run-n"`; проверки оставить как есть.

- [ ] **Step 2: Run** `cd Packages/WordwellKit && swift test --filter ReadingTests` — не компилируется: нет `update` и `attempts`.
- [ ] **Step 3: Implement** модели, `update` и правило `markSaved`.
- [ ] **Step 4: Перевести экраны на `update`.**
  - Читатель: `persist()` заменить на `change(_ edit: @escaping @Sendable (inout Story) -> Void)`, который применяет `edit` к локальному `story` и ставит `stories.update(id:)` с тем же `edit` в очередь `saveTask`. Через него идут позиция, `status` и `markSaved`. Переход `.new → .inProgress` в `load()` тоже через `update`. Вызовов `stories.save` в читателе не остаётся.
  - Библиотека: `toggleFavorite` меняет только `isFavorite` и `updatedAt`.
- [ ] **Step 5: Run** `swift test` — PASS, кроме известного `missingIllustrationBindingIsNil`. Затем `xcodebuild -project Wordwell.xcodeproj -scheme Wordwell -destination 'platform=iOS Simulator,id=1C4B6C99-6240-4914-9D20-0D8FE65A9866' build` → `** BUILD SUCCEEDED **`.
- [ ] **Step 6: Commit** `Update stories atomically and store quiz attempts`

---

### Task 2: Правила теста

**Files:**
- Create: `Packages/WordwellKit/Sources/WordwellDomain/StoryQuiz.swift`
- Modify: `Packages/WordwellKit/Sources/WordwellDomain/DeterministicPractice.swift` (`maskingHeadword` из `private` в internal)
- Test: `Packages/WordwellKit/Tests/WordwellArchitectureTests/StoryQuizTests.swift`

**Interfaces:**
- Consumes: Task 1.
- Produces:
  - `struct StoryWordOption: Hashable, Sendable { word: String; partOfSpeech: PartOfSpeech }` — кандидат в неверные варианты.
  - `struct StoryWordQuestion: Identifiable, Hashable, Sendable { wordID, lemma, prompt, hint: String; options: [String]; correctIndex: Int; sentence: String }`, `id == wordID`.
  - `enum StoryQuiz`:
    - `static let gap = "_____"`
    - `static func comprehension(in story: Story) -> [StoryComprehensionQuestion]` — только вопросы с 4 разными вариантами и допустимым `correctIndex`.
    - `static func words(in story: Story, savedIDs: Set<String>) -> [StoryWord]` — `isTarget || savedAt != nil`, `wordID` есть в `savedIDs`, без повторов `wordID`, порядок текста сохранён.
    - `static func question(for word: StoryWord, entry: WordEntry, pool: [StoryWordOption]) -> StoryWordQuestion?`
    - `static func claim(wordID: String, in story: inout Story, now: Date) -> Bool` — ставит `checkedAt` всем словам с этим `wordID`; `true`, только если ни одно ещё не проверено.
    - `static func release(wordID: String, in story: inout Story)` — снимает `checkedAt`.
  - `struct StoryStats: Equatable, Sendable { storiesCompleted: Int; wordsRead: Int; comprehensionPercent: Int? }`, `init(stories: [Story])` и публичный `init` по всем полям. Слова считаются по завершённым рассказам, понимание — по первой попытке каждого рассказа; без попыток `nil`.

Правила `question(for:entry:pool:)`:
- `prompt` — `word.sentence`, где каждое целое вхождение `surfaceForm` (без учёта регистра) заменено на `gap`. Вхождений нет → `nil`.
- `hint` — определение первого значения с маской для `entry.word`. Пустое или отсутствует → `nil`.
- Неверные варианты: та же часть речи, порядок `pool` сохраняется (вызывающий ставит сохранённые слова первыми), без повторов. Исключить само слово, `entry.synonyms` и слова, чья форма есть в предложении; всё без учёта регистра. Меньше трёх → `nil`.
- Верный вариант — `entry.word`, место случайное.

- [ ] **Step 1: Write the failing tests**

```swift
import Foundation
import Testing
import WordwellDomain

@Suite struct StoryQuizTests {
    private let pool = ["book", "river", "garden", "lamp", "family"].map { StoryWordOption(word: $0, partOfSpeech: .noun) }
        + [StoryWordOption(word: "run", partOfSpeech: .verb)]

    private func entry(_ word: String, _ pos: PartOfSpeech = .noun, definition: String = "a light in a case",
                       synonyms: [String] = []) -> WordEntry {
        WordEntry(id: "\(word)-id", word: word, lemma: word, partOfSpeech: pos,
                  senses: [DefinitionSense(id: "s", definition: definition, examples: [])], synonyms: synonyms)
    }

    private func word(_ lemma: String, id: String?, sentence: String = "She saw a lantern.", form: String = "lantern",
                      target: Bool = true, savedAt: Date? = nil) -> StoryWord {
        StoryWord(lemma: lemma, wordID: id, paragraphIndex: 0, sentence: sentence, surfaceForm: form,
                  isTarget: target, savedAt: savedAt)
    }

    @Test func questionHasFourOptionsOfTheSameKind() throws {
        let q = try #require(StoryQuiz.question(for: word("lantern", id: "lantern-id"),
                                                entry: entry("lantern", synonyms: ["lamp"]), pool: pool))
        #expect(q.prompt == "She saw a _____.")
        #expect(q.options.count == 4 && Set(q.options).count == 4)
        #expect(q.options[q.correctIndex] == "lantern")
        #expect(!q.options.contains("run") && !q.options.contains("lamp"))
        #expect(q.hint == "a light in a case")
    }

    @Test func optionIsBaseFormWhenTextIsInflected() throws {
        let verbs = ["run", "eat", "speak"].map { StoryWordOption(word: $0, partOfSpeech: .verb) }
        let q = try #require(StoryQuiz.question(for: word("see", id: "see-id", form: "saw"),
                                                entry: entry("see", .verb, definition: "perceive by sight"), pool: verbs))
        #expect(q.prompt == "She _____ a lantern." && q.options[q.correctIndex] == "see")
        #expect(!q.options.contains("saw") && q.sentence == "She saw a lantern.")
    }

    @Test func gapHidesEveryOccurrence() throws {
        let w = word("lantern", id: "lantern-id", sentence: "The lantern lit the other lantern.")
        let q = try #require(StoryQuiz.question(for: w, entry: entry("lantern"), pool: pool))
        #expect(q.prompt == "The _____ lit the other _____.")
    }

    @Test func noQuestionWithoutThreeHonestDistractors() {
        #expect(StoryQuiz.question(for: word("lantern", id: "lantern-id"), entry: entry("lantern"),
                                   pool: Array(pool.prefix(2))) == nil)
    }

    @Test func wordsSkipRemovedUnlinkedAndDuplicates() {
        let story = Story.fixture(words: [
            word("a", id: "a"), word("removed", id: "removed"), word("unlinked", id: nil),
            word("plain", id: "plain", target: false), word("saved", id: "saved", target: false, savedAt: .now),
            word("a", id: "a"),
        ])
        #expect(StoryQuiz.words(in: story, savedIDs: ["a", "plain", "saved"]).map(\.lemma) == ["a", "saved"])
    }

    @Test func onlyFirstAnswerIsClaimed() {
        var story = Story.fixture(words: [word("a", id: "a")])
        #expect(StoryQuiz.claim(wordID: "a", in: &story, now: .now))
        #expect(!StoryQuiz.claim(wordID: "a", in: &story, now: .now))
        #expect(!StoryQuiz.claim(wordID: "missing", in: &story, now: .now))
    }

    @Test func releaseAllowsAnotherFirstAnswer() {
        var story = Story.fixture(words: [word("a", id: "a")])
        _ = StoryQuiz.claim(wordID: "a", in: &story, now: .now)
        StoryQuiz.release(wordID: "a", in: &story)
        #expect(StoryQuiz.claim(wordID: "a", in: &story, now: .now))
    }

    @Test func comprehensionDropsBrokenQuestions() {
        func q(_ options: [String], _ index: Int) -> StoryComprehensionQuestion {
            StoryComprehensionQuestion(question: "Q", options: options, correctIndex: index, explanation: "E")
        }
        var story = Story.fixture()
        story.questions = [q(["a", "b", "c", "d"], 3), q(["a", "b", "c", "d"], 4), q(["a", "a", "c", "d"], 0), q(["a", "b"], 0)]
        #expect(StoryQuiz.comprehension(in: story).count == 1)
    }

    @Test func statsUseFirstAttemptOfCompletedStories() {
        func attempt(_ correct: Int) -> StoryQuizAttempt {
            StoryQuizAttempt(id: UUID(), completedAt: .now, comprehensionCorrect: correct, comprehensionTotal: 4, words: [])
        }
        var done = Story.fixture(paragraphs: ["She went home."])
        done.status = .completed
        done.attempts = [attempt(3), attempt(4)]
        let stats = StoryStats(stories: [done, Story.fixture()])
        #expect(stats == StoryStats(storiesCompleted: 1, wordsRead: 3, comprehensionPercent: 75))
        #expect(StoryStats(stories: []).comprehensionPercent == nil)
    }
}
```

- [ ] **Step 2: Run** `swift test --filter StoryQuizTests` — не компилируется: нет `StoryQuiz`.
- [ ] **Step 3: Implement** `StoryQuiz.swift`.
- [ ] **Step 4: Run** `swift test` — PASS, кроме известного падения.
- [ ] **Step 5: Commit** `Add story quiz rules: gap questions, first-answer credit and stats`

---

### Task 3: Экран теста и итог

**Files:**
- Create: `Wordwell/Features/StoryQuizModel.swift`, `Wordwell/Features/StoryQuizScreen.swift`
- Modify: `Wordwell/App/AppRouter.swift` (`case storyQuiz(id: UUID)`), `Wordwell/App/ContentView.swift`, `Wordwell/Features/StoryReaderScreen.swift`

**Interfaces:**
- Consumes: Task 1–2; `WordLibraryRepository.allSavedWords()`, `DictionaryRepository.entry(id:)`, `ProgressRepository.recordQuizAnswer/mastery(for:)`, `CommonWordsCatalog.load()`.
- Produces:
  - `@MainActor @Observable final class StoryQuizModel` — `init(id: UUID, stories:, progress:, library:, dictionary:, commonWords: [CommonWord])`; `func load() async`; `func answer(_ option: Int) async`; `func next() async`; `func restart() async`.
  - `StoryQuizScreen(model: StoryQuizModel)`.
  - `StoryReaderScreen` получает `onQuiz: () -> Void`.

Поведение модели:
- **Загрузка.** Вопросы: сначала `StoryQuiz.comprehension`, затем слова. `pool` — сохранённые слова пользователя в случайном порядке (не больше 30 записей), за ними `commonWords` в случайном порядке. Ошибка чтения → состояние с «Try again». Нет ни одного вопроса → `ContentUnavailableView("No questions for this story")`.
- **Ответ на слово.** Строго в этом порядке:
  1. `stories.update { StoryQuiz.claim(...) }`.
  2. Если `true` — `progress.recordQuizAnswer`, `durationSeconds` от показа вопроса в пределах 1…120.
  3. Запись не удалась → `stories.update { StoryQuiz.release(...) }`, алерт «Could not save your answer», выбор не фиксируется.

  Отметка ставится раньше записи намеренно: если приложение закроют между шагами, слово просто останется к повторению, но не засчитается дважды.
- **Двойное нажатие.** Пока ответ сохраняется или уже выбран, новые нажатия игнорируются.
- **Конец.** После последнего вопроса попытка добавляется в `attempts` через `update`. Выход посреди теста попытку не создаёт, но засчитанные слова остаются засчитанными.
- **Повтор.** `restart()` строит вопросы заново; уже проверенные слова идут как тренировка.

Поведение экрана:
- **Вход.** В читателе под «Completed» — кнопка «Take the quiz» (`.primary`). Перед переходом дождаться `saveTask`, чтобы тест увидел только что сохранённые слова.
- **Вопрос.** Метка части («Understanding» / «Your words»), «Question n of m», текст, 4 варианта в стиле карточек `ChoicePracticeScreen`. У слова под предложением подсказка «Meaning: …». Уже засчитанное слово подписано «Practice only — already counted».
- **После ответа.** Верный и неверный вариант отмечены значком, а не только цветом. Понимание: «Correct» / «The correct answer is …» и блок «AI explanation». Слово: полное предложение из рассказа.
- **Итог.** «Understanding: X of Y (Z%)». Затем «Moved forward» — засчитанные верные слова с датой следующего повторения, и «Back for review» — засчитанные ошибки. Дата — из `mastery(for:)`; не позже сегодняшней → «Due again today». Тренировочные слова — отдельной строкой «Practiced: …». Пустые блоки скрыты. Строка «This is practice, not a CEFR certificate.» (ТЗ п. 10). Кнопки «Done» (назад в читатель) и «Try again».
- **Доступность.** Текст вопроса — заголовок. Вариант после ответа читается VoiceOver вместе с «correct» или «your answer, incorrect». Пропуск читается словом «blank».

- [ ] **Step 1: Implement** модель, экран, маршрут и кнопку.
- [ ] **Step 2: Build** (команда из Task 1) → `** BUILD SUCCEEDED **`.
- [ ] **Step 3: Simulator.** Временный рассказ с 3 вопросами, 2 целевыми словами из словаря пользователя и 1 сохранённым при чтении положить прямо в `Reading.store`, после проверки удалить. Проверить:
  1. Обе части идут по порядку; итог сходится с ответами.
  2. В `Practice.store` появилось ровно 3 ответа; после «Try again» их по-прежнему 3.
  3. Вернуться в читатель, прокрутить, снова открыть тест → слова помечены «Practice only».
  4. Выйти посреди теста, перезапустить приложение → отвеченное слово засчитано, попытки нет.
- [ ] **Step 4: Commit** `Add story quiz screen with results`

---

### Task 4: Статистика и проверка доступности

**Files:**
- Modify: `Wordwell/Features/ReadingStudioScreen.swift`
- Modify: `ARCHITECTURE.md` (новый короткий раздел Reading Studio, сейчас его нет: слои, `StoryRepository.update`, правило первого ответа)

**Interfaces:**
- Consumes: `StoryStats`, `Story.attempts`.

Поведение:
- Под «My Library» строка `WordwellType.meta`: «3 stories · 412 words read · 75% understood». Часть с процентом скрыта без попыток; вся строка скрыта, пока нет завершённых рассказов. Для одного рассказа — «1 story».
- В строке рассказа после статуса — результат первой попытки: «Completed · 3/4».

- [ ] **Step 1: Implement** и обновить `ARCHITECTURE.md`.
- [ ] **Step 2: Build и тесты** — `swift test` в `Packages/WordwellKit` и `Docs`, сборка приложения; новых падений нет.
- [ ] **Step 3: Simulator.** Тест и итог на размере шрифта AX5 (ничего не обрезано, кнопки доступны прокруткой), в тёмной теме и с VoiceOver-подписями через дерево доступности.
- [ ] **Step 4: Commit** `Show reading stats and quiz results in the library`
- [ ] **Step 5: iPhone** (нужен пользователь и разблокированный телефон): рассказ из своих слов → чтение → тест → слова сдвинулись в Vocabulary review. Генерация в симуляторе не работает, поэтому полную петлю можно проверить только здесь.

---

## Не входит в план

- **Время чтения** (ТЗ п. 12, `readingTime`). Чтение пока не добавляет минут в дневную цель; минуты даёт только проверка слов. Добавить, если понадобится учёт времени.
- **Выбор значения слова по контексту.** Словарь хранит слово, а не отдельное значение (спека §5.4), поэтому подсказка берёт первое значение WordNet.
- **UI-тест** (ТЗ п. 16). В проекте нет UI-тестового таргета; сценарий проверяется в симуляторе вручную.
