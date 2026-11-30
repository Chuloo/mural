import Foundation

extension LanguageModule {
    public static let japanese = LanguageModule(
        id: "ja", name: "Japanese", nativeName: "日本語", variety: "Japan", locale: "ja-JP", usesPlatformWordSegmentation: true,
        greeting: "こんにちは！", greetingWord: "こんにちは",
        speechGuidance: "Use clear, natural Standard Japanese based on contemporary Tokyo usage. Pay attention to vowel length, mora timing, pitch accent when it affects meaning, and distinctions such as し/ち/じ and つ. Accept valid regional accents and dialects without treating them as errors, and do not imitate a regional caricature.",
        writingGuidance: "Write natural modern Japanese using an appropriate mix of kanji, hiragana and katakana. Use natural punctuation and do not add spaces between Japanese words. Match politeness to the conversation; use friendly, polite Japanese by default. Do not append romaji or translations to ordinary replies.",
        lemmaGuidance: "Give vocabulary in natural Japanese dictionary form, with kanji and kana as normally written. Use dictionary forms for verbs; preserve useful particles or fixed expressions when they form the meaningful chunk. Keep the exact observed form and quote. Do not infer pronunciation accuracy from text alone.",
        teachingFocus: [
            "Greetings, introductions, names, は/が/を and useful everyday chunks such as ください and したいです.",
            "Everyday questions, counters, numbers, polite requests and short present-time exchanges.",
            "Connected stories, past events, verb forms, particles and familiar situations.",
            "Reasons and opinions, comparisons, conditionals and natural linking phrases.",
            "Nuance, honorific and humble language, register, idioms and regional variation.",
            "Flexible advanced discussion with precise, natural Japanese and appropriate politeness."
        ],
        topicPlaceholder: "Food, travel, films, everyday life…",
        lookupUnavailableReply: "今は確認できません。よければ、この話題について一般的なことを話しましょう。",
        themeOverrides: [
            "coffee": .init("coffee", "コーヒーでも？", "Something warm, please", "cup.and.saucer", "Everyday", "日本の街にあるカフェで待ち合わせる。飲み物を注文し、学習者の興味について自然に話す。", 0),
            "groceries": .init("groceries", "買い物に行こう", "Find something good", "basket", "Everyday", "日本の市場やスーパーで食材を買う。数量、値段、丁寧な質問を練習し、地域の食文化の違いを尊重する。", 2),
            "travel": .init("travel", "次はどこへ？", "A ticket to somewhere", "tram", "Everyday", "日本旅行の計画を立てる。交通、道順、切符について話し、現在の時刻表を作り上げない。", 1),
            "cabin": .init("cabin", "週末のお出かけ", "A change of scene", "mountain.2", "Local life", "週末旅行を想像して、街、海辺、田舎から行き先を選び、予定や好きなことを話し合う。", 2),
            "traditions": .init("traditions", "日々の習慣", "Small customs, big stories", "flag", "Local life", "日常の習慣や行事について日本語で話す。経験を比べながら、誰もが同じ習慣を持つと決めつけない。", 2)
        ]
    )
}
