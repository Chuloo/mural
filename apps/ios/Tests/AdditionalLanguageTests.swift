import XCTest
@testable import MuralCore

final class AdditionalLanguageTests: XCTestCase {
    private let ids = ["de", "it", "pt", "zh", "th", "sr", "el", "tl", "nl", "ru", "ja", "ko"]
    private let samples = [
        ("de", "Ich gehe über die Straße.", "die Straße", "Straße", "street"),
        ("it", "Vorrei un caffè.", "un caffè", "caffè", "coffee"),
        ("pt", "Eu gosto de pão e maçã.", "o pão", "pão", "bread"),
        ("zh", "我想去银行。", "银行", "银行", "bank"),
        ("th", "ฉันอยากไปตลาด", "ตลาด", "ตลาด", "market"),
        ("sr", "Može jedna kafa sa mlekom?", "kafa", "kafa", "coffee"),
        ("tl", "Mag-aaral ako araw-araw.", "mag-aral", "Mag-aaral", "study"),
        ("el", "Θα ήθελα έναν καφέ.", "καφές", "καφέ", "coffee"),
        ("nl", "Ik fiets naar huis.", "fietsen", "fiets", "to cycle"),
        ("ru", "Я читаю книгу.", "книга", "книгу", "book"),
        ("ja", "今日は映画を見ました。", "映画", "映画", "movie"),
        ("ko", "오늘은 영화를 봤어요.", "영화", "영화", "movie")
    ]

    private func session(_ id: String, text: String = "radio", lemma: String = "radio", form: String = "radio", meaning: String = "radio", day: Int = 0, supported: Bool = false, typed: Bool = false) -> SessionRecord {
        let date = Date(timeIntervalSince1970: 1_780_000_000 + Double(day) * 86400)
        var result = SessionRecord(languageID: id, themeID: "coffee")
        result.startedAt = date
        result.append(Fragment(speaker: .user, text: text, startMS: 0, endMS: 3000, receivedAt: date, meaningVisible: supported, typed: typed))
        let passage = result.passages[0]
        result.assessments = [Assessment(passageID: passage.id, revisionKey: passage.revisionKey, outcome: .success,
            suggestedLevel: 3, nextGoal: "Goal for \(id)", capability: "Describes a familiar object",
            words: [WordProposal(lemma: lemma, meaning: meaning, form: form, kind: .independent, confidence: 0.95,
                sourceIDs: passage.fragments.map(\.id), quote: text, language: id)], createdAt: date)]
        return result
    }

    func testRegistrationPreservesOldIDsAndSetsRequestedVarieties() {
        XCTAssertEqual(LanguageRegistry.all.map(\.id), ["nb", "es", "en", "fr", "de", "it", "pt", "zh", "th", "sr", "el", "tl", "nl", "ru", "ja", "ko"])
        for (id, locale, greeting) in [("de", "de-DE", "Hallo!"), ("it", "it-IT", "Ciao!"), ("pt", "pt-BR", "Olá!"), ("zh", "zh-CN", "你好！"), ("th", "th-TH", "สวัสดี!"), ("sr", "sr-Latn-RS", "Zdravo!"), ("el", "el-GR", "Γεια σου!"), ("tl", "tl-PH", "Kumusta!"), ("nl", "nl-NL", "Hoi!"), ("ru", "ru-RU", "Привет!"), ("ja", "ja-JP", "こんにちは！"), ("ko", "ko-KR", "안녕하세요!")] {
            XCTAssertEqual(LanguageRegistry.module(for: id)?.locale, locale)
            XCTAssertEqual(LanguageRegistry.module(for: id)?.greeting, greeting)
        }
        XCTAssertTrue(MeaningLanguages.all.contains("Chinese (Simplified)"))
        XCTAssertEqual(MeaningLanguages.greeting(in: "Chinese (Simplified)"), "你好！")
        XCTAssertTrue(MeaningLanguages.all.contains("Thai"))
        XCTAssertEqual(MeaningLanguages.greeting(in: "Thai"), "สวัสดี!")
        XCTAssertTrue(MeaningLanguages.all.contains("Serbian (Latin)"))
        XCTAssertEqual(MeaningLanguages.greeting(in: "Serbian (Latin)"), "Zdravo!")
        XCTAssertTrue(MeaningLanguages.all.contains("Japanese"))
        XCTAssertEqual(MeaningLanguages.greeting(in: "Japanese"), "こんにちは！")
        XCTAssertTrue(MeaningLanguages.all.contains("Korean"))
        XCTAssertEqual(MeaningLanguages.greeting(in: "Korean"), "안녕하세요!")
    }

    func testAllPromptPathsUseEachNewTargetAndItsRegionalGuidance() throws {
        for id in ids {
            let language = try XCTUnwrap(LanguageRegistry.module(for: id))
            let learner = LearningEngine.project([], languageID: id)
            let voice = TeachingPolicy.voice(language: language, learner: learner, theme: language.themes[0], interests: "", meaningLanguage: "English")
            let assessment = TeachingPolicy.assessment(language: language)
            let prompts = [voice, assessment, TeachingPolicy.greeting(language: language), TeachingPolicy.help(language: language),
                TeachingPolicy.redirect(language: language), TeachingPolicy.translation(language: language, meaningLanguage: "English"),
                TeachingPolicy.delegation(language: language), TeachingPolicy.typedReply(language: language),
                TeachingPolicy.lookup(language: language, meaningLanguage: "English"), TeachingPolicy.currentTopic(language: language)]
            for prompt in prompts {
                XCTAssertTrue(prompt.contains(language.name), id)
                XCTAssertFalse(prompt.contains("Norwegian"), id)
                XCTAssertFalse(prompt.contains("Bokmål"), id)
            }
            XCTAssertTrue(voice.contains("Speak ONLY \(language.name)."))
            XCTAssertTrue(voice.contains(language.speechGuidance))
            XCTAssertTrue(voice.contains(language.writingGuidance))
            XCTAssertTrue(assessment.contains(language.lemmaGuidance))
            XCTAssertTrue(assessment.contains("Use language \(id) for target-language evidence"))
            XCTAssertTrue(language.themes.allSatisfy { !$0.situation.contains("Norway") })
        }
    }

    func testAllRegisteredLanguagesRoundTripWithIsolatedProgressAndHiddenWords() throws {
        var archive = Archive()
        archive.sessions = LanguageRegistry.all.flatMap { [session($0.id), session($0.id, day: 2)] }
        archive.preferences.meaningLanguage = "Chinese (Simplified)"
        archive.preferences.hiddenWords = ["pt|radio|radio"]
        for id in ids {
            archive.preferences.learningLanguageID = id
            let restored = try Archive.decode(archive.encoded())
            XCTAssertEqual(restored.preferences.learningLanguageID, id)
            XCTAssertEqual(restored.preferences.meaningLanguage, "Chinese (Simplified)")
            XCTAssertEqual(restored.sessions.map(\.id), archive.sessions.map(\.id))
            var keys = Set<String>()
            for language in LanguageRegistry.all {
                let state = LearningEngine.project(restored.sessions, languageID: language.id, now: restored.sessions.last!.startedAt)
                XCTAssertEqual(state.observationCount, 2, language.id)
                XCTAssertEqual(state.words.count, 1, language.id)
                XCTAssertEqual(state.words.first?.independentCount, 2)
                XCTAssertEqual(state.words.first?.bars, 2)
                keys.formUnion(state.words.map(\.id))
                let hidden = LearningEngine.project(restored.sessions, languageID: language.id, hiddenWords: restored.preferences.hiddenWords)
                XCTAssertEqual(hidden.words.count, language.id == "pt" ? 0 : 1)
            }
            XCTAssertEqual(keys.count, LanguageRegistry.all.count)
        }
    }

    func testNativeScriptsAccentsAndExactEvidenceSurviveExportImport() throws {
        for (id, text, lemma, form, meaning) in samples {
            var archive = Archive()
            archive.preferences.learningLanguageID = id
            archive.sessions = [session(id, text: text, lemma: lemma, form: form, meaning: meaning)]
            let restored = try Archive.decode(archive.encoded())
            let record = restored.sessions[0]
            let word = try XCTUnwrap(LearningEngine.validate(record.assessments[0], session: record)?.words.first)
            XCTAssertEqual(word.lemma, lemma)
            XCTAssertEqual(word.quote, text)
            XCTAssertEqual(word.kind, .independent)
            XCTAssertEqual(record.passages[0].text, text)
        }
    }

    func testSupportedAndTypedPracticeCannotBecomeIndependentRecall() {
        for (id, text, lemma, form, meaning) in samples {
            for (supported, typed) in [(true, false), (false, true), (true, true)] {
                let record = session(id, text: text, lemma: lemma, form: form, meaning: meaning, supported: supported, typed: typed)
                XCTAssertEqual(LearningEngine.validate(record.assessments[0], session: record)?.words.first?.kind, .assisted, id)
                XCTAssertEqual(LearningEngine.project([record], languageID: id).words.first?.independentCount, 0)
            }
        }
    }

    func testForeignEvidenceIsRejectedForEveryNewLanguageAndEvidenceKind() {
        for id in ids {
            for other in LanguageRegistry.all where other.id != id {
                for kind in [EvidenceKind.independent, .assisted, .understanding, .exposure, .lapse] {
                    var record = session(id)
                    record.assessments[0].words[0].language = other.id
                    record.assessments[0].words[0].kind = kind
                    XCTAssertTrue(LearningEngine.validate(record.assessments[0], session: record)!.words.isEmpty, "\(id) / \(other.id)")
                }
            }
        }
    }

    func testChineseScriptAndRegionalDetectorIDsDoNotCauseRedirectLoops() {
        for detected in ["zh", "zh-Hans", "zh-Hant", "zh-CN", "zh_TW"] {
            XCTAssertFalse(TeachingPolicy.shouldRedirectSpeech(language: .mandarin, detectedLanguageID: detected, confidence: 0.99))
        }
        XCTAssertTrue(TeachingPolicy.shouldRedirectSpeech(language: .mandarin, detectedLanguageID: "ja", confidence: 0.99))
        XCTAssertTrue(TeachingPolicy.shouldRedirectSpeech(language: .mandarin, detectedLanguageID: "zhx", confidence: 0.99))
        XCTAssertFalse(TeachingPolicy.shouldRedirectSpeech(language: .portuguese, detectedLanguageID: "pt-PT", confidence: 0.99))
    }

    func testSerbianIsNotRedirectedWhenDetectedAsCroatianOrBosnian() {
        for detected in ["sr", "sr-Latn", "sr_Cyrl", "hr", "bs", "sh", "cnr"] {
            XCTAssertFalse(TeachingPolicy.shouldRedirectSpeech(language: .serbian, detectedLanguageID: detected, confidence: 0.99), detected)
        }
        XCTAssertTrue(TeachingPolicy.shouldRedirectSpeech(language: .serbian, detectedLanguageID: "sl", confidence: 0.99))
        XCTAssertTrue(TeachingPolicy.shouldRedirectSpeech(language: .serbian, detectedLanguageID: "en", confidence: 0.99))
        XCTAssertTrue(TeachingPolicy.shouldRedirectSpeech(language: .spanish, detectedLanguageID: "hr", confidence: 0.99))
    }

    func testSerbianUsesLatinEkavianTargetAndAcceptsOtherScriptInput() throws {
        let serbian = try XCTUnwrap(LanguageRegistry.module(for: "sr"))
        XCTAssertTrue(serbian.writingGuidance.contains("Latin script, never Cyrillic"))
        XCTAssertTrue(serbian.speechGuidance.contains("ekavian"))
        XCTAssertTrue(serbian.lemmaGuidance.contains("Cyrillic, ijekavian or undiacritized input"))
        let words = CaptionWords.segments("Može jedna kafa, molim?", languageID: "sr").compactMap(\.lookup)
        XCTAssertEqual(words, ["Može", "jedna", "kafa", "molim"])
    }

    func testPinyinUsesWordReadingsAndNormalizesUmlautVowels() {
        for (text, reading) in [("银行", "yínháng"), ("旅行", "lǚxíng"), ("音乐", "yīnyuè"), ("快乐", "kuàilè"), ("重新", "chóngxīn"), ("重庆", "chóngqìng"), ("女儿", "nǚér"), ("你好！", "nǐhǎo！")] {
            XCTAssertEqual(MandarinPinyin.reading(text), reading, text)
        }
        XCTAssertEqual(MandarinPinyin.reading("我想去银行，然后去旅行。"), "wǒ xiǎng qù yínháng，ránhòu qù lǚxíng。")
    }

    func testChineseWordLinksPreserveMixedScriptPunctuationAndWhitespace() {
        for text in ["", "你好！", "  我想去银行，然后去旅行。\n", "你好，Mural 2026！☕️\n再见", "𠀀和咖啡", "銀行與音樂", "咖", "café e pão"] {
            XCTAssertEqual(MandarinPinyin.tokens(text).map(\.text).joined(), text)
            XCTAssertEqual(CaptionWords.segments(text, languageID: "zh").map(\.text).joined(), text)
        }
        let links = CaptionWords.segments("我想去银行，然后去旅行。", languageID: "zh").compactMap(\.lookup)
        XCTAssertTrue(links.contains("银行"))
        XCTAssertTrue(links.contains("旅行"))
        XCTAssertFalse(links.contains(where: { $0.contains("，") || $0.contains("。") }))
        XCTAssertNil(MandarinPinyin.reading("Hello, Mural 2026! ☕️"))
    }

    func testJapaneseAndKoreanWordLinksPreserveSourceAndSelectWords() {
        let japanese = "今日は映画を見ました。"
        let japaneseSegments = CaptionWords.segments(japanese, languageID: "ja")
        XCTAssertEqual(japaneseSegments.map(\.text).joined(), japanese)
        XCTAssertGreaterThan(japaneseSegments.compactMap(\.lookup).count, 1)

        let korean = "오늘은 영화를 봤어요."
        let koreanSegments = CaptionWords.segments(korean, languageID: "ko")
        XCTAssertEqual(koreanSegments.map(\.text).joined(), korean)
        XCTAssertGreaterThanOrEqual(koreanSegments.compactMap(\.lookup).count, 3)
    }

    func testJapaneseAndKoreanRemainSelectedWhenTranscriptDetectorConfusesThem() throws {
        for language in [LanguageModule.japanese, .korean] {
            XCTAssertFalse(TeachingPolicy.supportsSpeechLanguageDetection(language: language))
            XCTAssertFalse(TeachingPolicy.shouldRedirectSpeech(
                language: language, detectedLanguageID: language.id == "ja" ? "ko" : "ja", confidence: 0.99
            ))
        }
    }

    func testGeminiLiveTranslateTargetsCoverEveryMeaningLanguage() {
        for language in MeaningLanguages.all {
            XCTAssertFalse(MeaningLanguages.liveTranslationCode(for: language)?.isEmpty ?? true, language)
        }
        XCTAssertEqual(MeaningLanguages.liveTranslationCode(for: "Japanese"), "ja")
        XCTAssertEqual(MeaningLanguages.liveTranslationCode(for: "Korean"), "ko")
        XCTAssertEqual(MeaningLanguages.liveTranslationCode(for: "Chinese (Simplified)"), "zh-Hans")
        XCTAssertNil(MeaningLanguages.liveTranslationCode(for: "Unknown"))
    }

    func testSpacedLanguageWordLinksKeepAccentsApostrophesAndLineBreaks() {
        for (text, expected) in [("  J'ai déjà\nvisité ce marché.  ", ["J'ai", "déjà", "visité", "ce", "marché"]),
                                 ("Olá!\n pão  e maçã.", ["Olá", "pão", "e", "maçã"])] {
            let segments = CaptionWords.segments(text, languageID: "pt")
            XCTAssertEqual(segments.map(\.text).joined(), text)
            XCTAssertEqual(segments.compactMap(\.lookup), expected)
        }
    }

    func testThaiWordLinksUsePlatformWordBoundaries() {
        let text = "ฉันอยากไปตลาด"
        let segments = CaptionWords.segments(text, languageID: "th")
        XCTAssertEqual(segments.map(\.text).joined(), text)
        XCTAssertEqual(segments.compactMap(\.lookup), ["ฉัน", "อยาก", "ไป", "ตลาด"])
    }
}
