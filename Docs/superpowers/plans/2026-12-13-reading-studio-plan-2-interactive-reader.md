# Reading Studio — План 2: интерактивный читатель

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** В читателе пользователь нажимает любое слово, видит компактную карточку (WordNet + значение от ИИ с пометкой), сохраняет слово в словарь с исходным предложением, слушает рассказ с подсветкой текущего фрагмента, меняет шрифт/интервал/тему и возвращается к месту, где остановился.

**Architecture:** Чистая логика — в пакетах, где её можно тестировать: токенизация абзаца (`StoryTokenizer`, NaturalLanguage) — в `WordwellAICore`; правила сохранения слова в рассказ и разметка абзаца (`StoryReading`) — в `WordwellDomain`; поиск записи по лемме и части речи — новый метод `DictionaryRepository`. Экраны, `ReaderWordModel` и связка с `PronunciationPlayer` — в app target. Новых репозиториев и SwiftData-моделей нет: позиция чтения и «сохранено при чтении» — опциональные поля в JSON `Story`.

**Tech Stack:** Swift 6, SwiftUI (`AttributedString` links + `OpenURLAction`, `scrollPosition(id:)`, `@AppStorage`), AVFoundation (`AVSpeechSynthesizer`), NaturalLanguage (`NLTagger` `.lemma`/`.lexicalClass`), Swift Testing (WordwellKit), XCTest (Docs).

**Spec:** `Docs/superpowers/specs/2026-12-10-reading-studio-retention-loop-design.md` (§5.4, §7.6, §7.8) + `Docs/Verbalex_Reading_Studio_TZ.docx` п. 3 (экраны), п. 9 (Interactive Reader), п. 15 (критерии приёмки). Исполнители читают оба.

**Серия.** План 1 — готов (ветка `reading-studio`). План 2 (этот) — ТЗ MVP 2. План 3 — тест (понимание + проверка слов), правило «первый ответ на слово», `checkedAt`, итоги, статистика. Тест на понимание сознательно остаётся в плане 3: обе части теста живут на одном экране и в одном `QuizAttempt` (спека §5.7).

## Global Constraints

- Все ограничения плана 1 действуют (iOS 26+, без облака, слои, `Unavailable…` не выдумывают, цвета/шрифты только из `WordwellDesign`).
- Чтение, аудио, карточка и сохранение слов **не тратят** ни `.ai`, ни `.practice` (ТЗ п. 13). Новых вызовов ИИ в этом плане нет.
- Значение от ИИ (`StoryWord.contextMeaning`) всегда подписано «AI explanation» и показано отдельно от определения WordNet — никогда не выдаётся за словарный факт (ТЗ п. 9, спека анти-цель 4).
- Нет данных → поле скрыто (транскрипция, определение) или подписано «Not in the dictionary» (ТЗ п. 9).
- Сохранение: `WordLibraryRepository.save(wordID:)`; исходное предложение пишется в `UserWordState.personalExample`, **только если он пуст** (спека §7.6). Уже сохранённое слово → кнопка «Saved», повторно не сохраняется (дубли «по значению» сводятся к «уже сохранено», спека §5.4).
- Запись WordNet: лемма + часть речи из контекста; нет такой — первая запись по лемме, карточка показывает часть речи найденной записи (спека §7.8).
- Скорость аудио 0.75×, 1.0×, 1.25× от базовой `0.45` (`PronunciationPlayer`); голоса — только установленные английские (`language` начинается с `en`).
- Новые поля моделей — только `Optional`, чтобы рассказы, сохранённые планом 1, читались без миграции.
- Настройки читателя — `@AppStorage`, ключи `reader.fontScale` (Double, 0.85…1.5, по умолчанию 1.0), `reader.lineSpacing` (`compact`/`regular`/`relaxed`), `reader.theme` (`system`/`light`/`dark`), `reader.voiceID` (String, пусто = лучший голос варианта), `reader.rate` (0.75/1.0/1.25).

## Review Focus

1. Нажатие на слово с пунктуацией или апострофом (*"home."*, *don't*, *children's*) → карточка для *home*, *do*, *child*; пунктуация не кликабельна. Тест `test_tokens_skipPunctuationAndLemmatize` (Task 2).
2. Нажатие на часть многословного целевого слова (*gave* в *gave up*) → карточка *give up* с её значением от ИИ, а не *give*. Тест `tapInsideMultiWordTargetResolvesToTarget` (Task 3).
3. Рассказ, сохранённый планом 1 (JSON без новых полей) → открывается, позиция = начало. Тест `storyDecodesWithoutPlan2Fields` (Task 1).
4. Нет установленного английского голоса / звонок во время чтения → кнопка Play показывает «No English voice installed», аудио корректно встаёт на паузу. Ручная проверка, Task 5 шаг 5.
5. Слово сохранено, у которого уже есть свой `personalExample` → пример пользователя не перезаписан. Тест `exampleWrittenOnlyWhenEmpty` (Task 3).

---

### Task 1: Поля модели и поиск записи по части речи

**Files:**
- Modify: `Packages/WordwellKit/Sources/WordwellDomain/ReadingModels.swift`
- Modify: `Packages/WordwellKit/Sources/WordwellDomain/RepositoryContracts.swift`
- Modify: `Packages/WordwellKit/Sources/WordwellData/LocalDictionaryRepository.swift`
- Test: `Packages/WordwellKit/Tests/WordwellArchitectureTests/ReadingTests.swift`, `DictionaryTests.swift`

**Interfaces:**
- Produces:
  - `Story.readingParagraph: Int?` — индекс абзаца, на котором остановился читатель (nil = начало).
  - `StoryWord.savedAt: Date?` — когда пользователь сохранил слово, читая этот рассказ (nil = не сохранял). План 3 берёт в проверку слова, у которых `isTarget || savedAt != nil`.
  - `DictionaryRepository.entry(lemma: String, partOfSpeech: PartOfSpeech) async throws -> WordEntry?` — с реализацией по умолчанию в extension протокола (`entry(lemma:)`), чтобы фейки и `Unavailable…` не менялись. `LocalDictionaryRepository` переопределяет: `WHERE word_key = ? AND pos = ?`, при nil — `entry(lemma:)`.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func storyDecodesWithoutPlan2Fields() throws {
    var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Story.fixture(words: [
        StoryWord(lemma: "go", paragraphIndex: 0, sentence: "She went home.", surfaceForm: "went", isTarget: true)])))) as! [String: Any]
    json.removeValue(forKey: "readingParagraph")
    var words = json["words"] as! [[String: Any]]
    for i in words.indices { words[i].removeValue(forKey: "savedAt") }
    json["words"] = words
    let story = try JSONDecoder().decode(Story.self, from: JSONSerialization.data(withJSONObject: json))
    #expect(story.readingParagraph == nil)
    #expect(story.words.allSatisfy { $0.savedAt == nil })
}

@Test func entryByLemmaAndPartOfSpeech() async throws {
    let repository = try LocalDictionaryRepository()
    #expect(try await repository.entry(lemma: "run", partOfSpeech: .verb)?.partOfSpeech == .verb)
    #expect(try await repository.entry(lemma: "run", partOfSpeech: .noun)?.partOfSpeech == .noun)
    // No interjection "run" → falls back to the lemma's first entry.
    #expect(try await repository.entry(lemma: "run", partOfSpeech: .interjection) != nil)
}
```


- [ ] **Step 2: Run** `cd Packages/WordwellKit && swift test --filter ReadingTests` и `--filter DictionaryTests` — FAIL (нет членов).
- [ ] **Step 3: Implement** поля (в `init` — параметры с дефолтом `nil` в конце) и метод.
- [ ] **Step 4: Run** `swift test` — новые PASS; падает только старый `missingIllustrationBindingIsNil`.
- [ ] **Step 5: Commit** `Add reading position, saved-while-reading flag and part-of-speech lookup`

---

### Task 2: Токенизация абзаца для нажатий

**Files:**
- Create: `Docs/Sources/WordwellAICore/Pipeline/StoryTokenizer.swift`
- Test: `Docs/Tests/WordwellAICoreTests/StoryTokenizerTests.swift`

**Interfaces:**
- Produces:
  - `public struct StoryToken: Equatable, Sendable { public let offset: Int; public let length: Int; public let surface: String; public let lemma: String; public let lexicalClass: String? }` — `offset`/`length` в UTF-16 (совместимо с `NSRange` и `AVSpeechSynthesizer`); `lemma` в нижнем регистре, при отсутствии тега — `surface.lowercased()`; `lexicalClass` — `NLTag.rawValue` (`"Noun"`, `"Verb"`, `"Adjective"`, `"Adverb"`, …).
  - `public enum StoryTokenizer { public static func tokens(in paragraph: String) -> [StoryToken] }` — только словные токены (`NLTokenizer(unit: .word)`), без пунктуации и пробелов. Теги — `NLTagger(tagSchemes: [.lemma, .lexicalClass])`, `options: [.omitPunctuation, .omitWhitespace, .joinContractions]`, язык `.english`.

- [ ] **Step 1: Write the failing tests**

```swift
func test_tokens_skipPunctuationAndLemmatize() {
    let tokens = StoryTokenizer.tokens(in: "She went home. The children's dog barked!")
    XCTAssertEqual(tokens.map(\.surface), ["She", "went", "home", "The", "children's", "dog", "barked"])
    XCTAssertEqual(tokens[1].lemma, "go")
    XCTAssertEqual(tokens[1].lexicalClass, "Verb")
    XCTAssertEqual(tokens[6].lemma, "bark")
}

func test_tokens_offsetsAreUTF16AndRoundTrip() {
    let text = "Café — “quiet” streets."
    for token in StoryTokenizer.tokens(in: text) {
        let range = Range(NSRange(location: token.offset, length: token.length), in: text)!
        XCTAssertEqual(String(text[range]), token.surface)
    }
}

func test_tokens_emptyParagraph() { XCTAssertTrue(StoryTokenizer.tokens(in: "  ").isEmpty) }
```

Если на машине `children's` разбивается иначе — поправить ожидание под фактическое поведение `NLTokenizer` и записать это в отчёт; важно лишь, что апостроф не даёт отдельного токена-пунктуации.

- [ ] **Step 2: Run** `cd Docs && swift test --filter StoryTokenizerTests` — FAIL.
- [ ] **Step 3: Implement** `StoryTokenizer`.
- [ ] **Step 4: Run** `swift test` — все PASS.
- [ ] **Step 5: Commit** `Add story tokenizer for tappable words`

---

### Task 3: Правила чтения (чистая логика в Domain)

**Files:**
- Create: `Packages/WordwellKit/Sources/WordwellDomain/StoryReading.swift`
- Test: `Packages/WordwellKit/Tests/WordwellArchitectureTests/ReadingTests.swift`

**Interfaces:**
- Consumes: `Story`, `StoryWord.savedAt`, `UserWordState` (Task 1).
- Produces (`public enum StoryReading`):
  - `static func storyWord(at offset: Int, paragraphIndex: Int, in story: Story) -> StoryWord?` — слово рассказа (целевое/из vocabulary/сохранённое), чей `surfaceForm` в своём `sentence` покрывает UTF-16-смещение `offset` абзаца. Поиск — как в `StoryReaderScreen.paragraph`: сначала `\b`-regex, затем подстрока. Многословные формы (*gave up*) покрывают оба токена.
  - `static func sentence(containing offset: Int, in paragraph: String) -> String` — предложение (`NLTokenizer(unit: .sentence)` — **нельзя**, Domain только Foundation; использовать `String.enumerateSubstrings(in:options: .bySentences)`), обрезанное по краям.
  - `static func markSaved(in story: Story, lemma: String, wordID: String, paragraphIndex: Int, sentence: String, surfaceForm: String, now: Date) -> Story` — если в `story.words` есть слово с тем же `lemma` (без учёта регистра) → ставит ему `wordID` (если был nil) и `savedAt = now` (если был nil); иначе добавляет `StoryWord(isTarget: false, savedAt: now)`. `updatedAt = now`.
  - `static func withExampleIfEmpty(_ state: UserWordState, sentence: String) -> UserWordState` — пишет `personalExample`, только если он nil или пустой после trim.
  - `static func locate(spoken range: NSRange, in paragraphs: [String]) -> (paragraph: Int, range: NSRange)?` — переводит диапазон из озвучиваемого текста `paragraphs.joined(separator: "\n\n")` в (абзац, локальный диапазон); nil, если попал в разделитель или за пределы.

- [ ] **Step 1: Write the failing tests**

```swift
@Test func tapInsideMultiWordTargetResolvesToTarget() {
    let paragraph = "He gave up the plan quickly."
    let story = Story.fixture(paragraphs: [paragraph], words: [
        StoryWord(lemma: "give up", contextMeaning: "перестал", paragraphIndex: 0,
                  sentence: paragraph, surfaceForm: "gave up", isTarget: true)])
    let gave = (paragraph as NSString).range(of: "gave").location
    let up = (paragraph as NSString).range(of: "up").location
    #expect(StoryReading.storyWord(at: gave, paragraphIndex: 0, in: story)?.lemma == "give up")
    #expect(StoryReading.storyWord(at: up, paragraphIndex: 0, in: story)?.lemma == "give up")
    #expect(StoryReading.storyWord(at: 0, paragraphIndex: 0, in: story) == nil)   // "He"
}

@Test func tapDoesNotMatchInsideAnotherWord() {
    let paragraph = "It was a great day to eat outside."
    let story = Story.fixture(paragraphs: [paragraph], words: [
        StoryWord(lemma: "eat", paragraphIndex: 0, sentence: paragraph, surfaceForm: "eat", isTarget: true)])
    let great = (paragraph as NSString).range(of: "great").location + 2
    #expect(StoryReading.storyWord(at: great, paragraphIndex: 0, in: story) == nil)
}

@Test func sentenceContainingOffset() {
    let paragraph = "First one. Second one here! Third?"
    let offset = (paragraph as NSString).range(of: "here").location
    #expect(StoryReading.sentence(containing: offset, in: paragraph) == "Second one here!")
}

@Test func markSavedUpdatesExistingOrAppends() {
    let now = Date(timeIntervalSince1970: 100)
    let base = Story.fixture(paragraphs: ["A dog ran."], words: [
        StoryWord(lemma: "Run", paragraphIndex: 0, sentence: "A dog ran.", surfaceForm: "ran", isTarget: true)])
    let updated = StoryReading.markSaved(in: base, lemma: "run", wordID: "run-v", paragraphIndex: 0,
                                         sentence: "A dog ran.", surfaceForm: "ran", now: now)
    #expect(updated.words.count == 1)
    #expect(updated.words[0].wordID == "run-v" && updated.words[0].savedAt == now && updated.words[0].isTarget)
    let appended = StoryReading.markSaved(in: base, lemma: "dog", wordID: "dog-n", paragraphIndex: 0,
                                          sentence: "A dog ran.", surfaceForm: "dog", now: now)
    #expect(appended.words.count == 2)
    #expect(appended.words[1].isTarget == false && appended.words[1].savedAt == now)
}

@Test func exampleWrittenOnlyWhenEmpty() {
    let own = UserWordState(wordID: "x", personalExample: "My own.")
    #expect(StoryReading.withExampleIfEmpty(own, sentence: "From story.").personalExample == "My own.")
    let blank = UserWordState(wordID: "x", personalExample: "  ")
    #expect(StoryReading.withExampleIfEmpty(blank, sentence: "From story.").personalExample == "From story.")
}

@Test func spokenRangeMapsToParagraph() {
    let paragraphs = ["Hello there.", "Second para."]
    let joined = paragraphs.joined(separator: "\n\n") as NSString
    let r = StoryReading.locate(spoken: joined.range(of: "Second"), in: paragraphs)
    #expect(r?.paragraph == 1 && r?.range == NSRange(location: 0, length: 6))
    #expect(StoryReading.locate(spoken: NSRange(location: 12, length: 2), in: paragraphs) == nil)
}
```

- [ ] **Step 2: Run** `swift test --filter ReadingTests` — FAIL.
- [ ] **Step 3: Implement** `StoryReading`. `StoryReaderScreen.paragraph` (план 1) и `storyWord(at:)` должны искать одинаково — вынести общий поиск диапазона формы в `static func range(of word: StoryWord, in paragraph: String) -> NSRange?` и использовать в обоих местах (читатель переводится на него в Task 4).
- [ ] **Step 4: Run** `swift test` — PASS (кроме известного старого падения).
- [ ] **Step 5: Commit** `Add story reading rules: tap lookup, save marking, spoken range mapping`

---

### Task 4: Нажимаемый текст, карточка слова, сохранение, позиция, настройки

**Files:**
- Create: `Wordwell/Features/ReaderWordModel.swift`, `Wordwell/Features/ReaderWordCard.swift`, `Wordwell/Features/ReaderSettingsSheet.swift`
- Modify: `Wordwell/Features/StoryReaderScreen.swift`, `Wordwell/Features/ReadingStudioScreen.swift`, `Wordwell/App/ContentView.swift`
- Modify: `Packages/WordwellKit/Sources/WordwellDesign/WordwellDesign.swift` — токен `WordwellType.storyBody(scale: Double) -> Font` (Work Sans 18 `relativeTo: .body` × scale; `ponytail:` о Libre Baskerville переезжает сюда)

**Interfaces:**
- Consumes: Task 1–3; `DictionaryRepository`, `WordLibraryRepository`, `StoryRepository`, `LearningSettingsRepository` (вариант UK/US для IPA и озвучки), `PronunciationPlayer`.
- Produces:
  - `@MainActor @Observable final class ReaderWordModel` — `init(dictionary: any DictionaryRepository, library: any WordLibraryRepository, stories: any StoryRepository)`; `func open(token: StoryToken, paragraphIndex: Int, story: Story) async`; `private(set) var card: ReaderWordCardState?`; `func save() async -> Story?` (возвращает обновлённый рассказ для читателя).
  - `struct ReaderWordCardState { surface, lemma: String; entry: WordEntry?; contextMeaning: String?; sentence: String; paragraphIndex: Int; isSaved: Bool }`.
  - `StoryReaderScreen(id: UUID, stories:, dictionary:, library:, settings:, player:)` — маршрут `.story(id:)` в `ContentView` передаёт `container`-зависимости.

Поведение (то, что тесты не определяют):
- **Текст.** Каждый токен абзаца (`StoryTokenizer.tokens`) — ссылка в `AttributedString` с URL `wordwell-reader://word?p=<абзац>&o=<offset>`; обработка через `.environment(\.openURL, OpenURLAction { … .handled })`. Цвет ссылок — `WordwellColor.ink` (`.tint`), без подчёркивания; подчёркнуты только слова с `isTarget || savedAt != nil` (через `StoryReading.range(of:in:)`). Токенизация — один раз на загрузку рассказа, не в `body`.
- **Карточка** — `.sheet` с `.presentationDetents([.medium, .large])`; позиция прокрутки под ней не меняется. Поиск записи: сначала `StoryReading.storyWord(at:)` (лемма и `contextMeaning` слова рассказа, если есть; `wordID` слова рассказа, если есть → `entry(id:)`), иначе `entry(lemma: token.lemma, partOfSpeech: map(token.lexicalClass))`, затем `entry(lemma: token.surface.lowercased())`. Маппинг тега: Noun→noun, Verb→verb, Adjective→adjective, Adverb→adverb, Pronoun→pronoun, Preposition→preposition, Conjunction→conjunction, Interjection→interjection, Determiner→determiner, иначе — `entry(lemma:)` без части речи.
- **Поля карточки (порядок):** слово; часть речи записи; IPA выбранного варианта (скрыть, если nil); первое определение WordNet (если записи нет — «Not in the dictionary»); блок «AI explanation» с `contextMeaning` (скрыт, если nil); исходное предложение; кнопка озвучивания слова (`player.speak(lemma, variant:)`); кнопка «Save to Vocabulary» / «Saved» (недоступна без записи WordNet).
- **Save:** `library.save(wordID:)` → `library.state(for:)` → `update(StoryReading.withExampleIfEmpty(...))` → `stories.save(StoryReading.markSaved(...))`. Ошибка — короткое сообщение в карточке, не молчаливый `try?`. Затрата квот — нет.
- **«Your words: …»** — строка над текстом со списком лемм `isTarget` (для VoiceOver и зрячих), скрыта, если целевых нет.
- **Позиция:** `ScrollView` + `.scrollPosition(id:)` по индексам абзацев; при открытии прокрутить к `story.readingParagraph`; при смене абзаца сохранять `readingParagraph` (не чаще смены абзаца) и при `onDisappear`. Достигнут последний абзац → `status = .completed`.
- **Прогресс** (ТЗ п. 3): в навбаре «n / m» — текущий абзац из общего числа.
- **«Continue reading»** на `ReadingStudioScreen` — над библиотекой, если есть рассказ со `status == .inProgress`; ведёт к самому свежему по `updatedAt`.
- **Настройки** (`ReaderSettingsSheet`, кнопка `textformat.size` в тулбаре): размер шрифта (слайдер 0.85…1.5), интервал (`compact` 4 / `regular` 8 / `relaxed` 12 pt, через `@ScaledMetric`), тема (`.preferredColorScheme(nil/.light/.dark)` на читателе). Ключи — Global Constraints.

- [ ] **Step 1: Implement** файлы выше; удалить `static func paragraph` из читателя в пользу `StoryReading.range(of:in:)`.
- [ ] **Step 2: Build** `xcodebuild -project Wordwell.xcodeproj -scheme Wordwell -destination 'platform=iOS Simulator,id=1C4B6C99-6240-4914-9D20-0D8FE65A9866' build` → `** BUILD SUCCEEDED **`; `swift test` в обоих пакетах — без новых падений.
- [ ] **Step 3: Simulator** (тестовый рассказ подложить в базу, как в плане 1; генерация в симуляторе не работает): (1) нажатие на обычное слово, на слово с точкой, на *gave* в *gave up* → верные карточки; (2) Save → слово в Vocabulary с предложением в примере; повторное открытие → «Saved»; (3) прокрутить до середины, выйти, перезапустить приложение → читатель открывается на том же абзаце, на Reading Studio есть «Continue reading»; (4) размер шрифта, интервал, тёмная тема применяются и переживают перезапуск; (5) VoiceOver: строка «Your words» читается, слова доступны как ссылки; (6) AX5 Dynamic Type — текст не обрезан.
- [ ] **Step 4: Commit** `Make story words tappable with word card, saving and reader settings`

---

### Task 5: Аудио рассказа с подсветкой

**Files:**
- Modify: `Wordwell/Features/PronunciationPlayer.swift`
- Create: `Wordwell/Features/StoryAudioBar.swift`
- Modify: `Wordwell/Features/StoryReaderScreen.swift`

**Interfaces:**
- Consumes: `StoryReading.locate(spoken:in:)` (Task 3), настройки `reader.voiceID`, `reader.rate`.
- Produces (в `PronunciationPlayer`, существующий `speak(_:variant:)` не меняет поведения):
  - `@discardableResult func speak(_ text: String, variant: EnglishVariant, rateMultiplier: Double, voiceIdentifier: String?) -> Bool` — `utterance.rate = 0.45 × rateMultiplier`; голос по `voiceIdentifier`, если установлен, иначе `bestVoice(language:)`; `false`, если голоса нет.
  - `private(set) var spokenRange: NSRange?` — последний `willSpeakRangeOfSpeechString` текущей реплики; сбрасывается в `stop()`, `didFinish`, `didCancel`.
  - `static func englishVoices() -> [(id: String, name: String, language: String)]` — `speechVoices()` с `language.hasPrefix("en")`, сортировка по языку, затем по имени.

Поведение:
- Панель `StoryAudioBar` внизу читателя (`.safeAreaInset(edge: .bottom)`): Play/Pause/Resume (по `player.state`), прогресс (`player.progress`), меню скорости 0.75×/1.0×/1.25×, меню голоса (список `englishVoices()` + «Default»). Смена скорости/голоса во время чтения — перезапуск с начала текущего абзаца (передать текст с этого абзаца и сдвиг для `locate`).
- Озвучивается `paragraphs.joined(separator: "\n\n")`; текущий фрагмент (`spokenRange` → `StoryReading.locate`) получает фон `WordwellColor.border` (новых цветов не вводить) в `AttributedString` этого абзаца; автопрокрутка к абзацу, который читается.
- `speak` вернул `false` → под кнопкой «No English voice installed. Add one in Settings › Accessibility › Spoken Content.»; панель не падает.
- Уход с экрана → `player.stop()`. Карточка слова, озвучивающая слово, останавливает рассказ (общий плеер) — допустимо, после закрытия карточки Play начинает с текущего абзаца.

- [ ] **Step 1: Implement** изменения плеера и панель.
- [ ] **Step 2: Build** (команда из Task 4) → `** BUILD SUCCEEDED **`.
- [ ] **Step 3: Verify** существующее произношение слова в карточке словаря (Word detail) работает как прежде.
- [ ] **Step 4: Commit** `Add story audio with speed, voice choice and highlighting`
- [ ] **Step 5: Simulator** (Review Focus 4): Play → подсветка движется, автопрокрутка; Pause/Resume; 0.75× и 1.25× слышно отличаются; смена голоса; если на симуляторе нет английского голоса — сообщение вместо краша. Перезапуск приложения во время воспроизведения → читатель на сохранённом абзаце, аудио остановлено. Результаты — в отчёт.

---

## Открытые вопросы к пользователю (не блокируют план)

1. **Libre Baskerville.** Шрифт под лицензией SIL OFL, его можно положить в бандл. Это скачивание файла извне — нужно ваше «да». До тех пор `WordwellType.storyBody` использует Work Sans; замена — одна строка в токене.
2. **Выбор значения по контексту (ТЗ п. 9).** Карточка показывает первое значение WordNet для нужной части речи плюс значение от ИИ из генерации. Отдельный ИИ-запрос «что значит слово здесь» для слов вне списка не делается: он тратил бы квоту `.ai` на чтение, а ТЗ п. 13 говорит, что чтение квоту не тратит.
