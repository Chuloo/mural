import Foundation

extension LanguageModule {
    public static let hebrew = LanguageModule(
        id: "he", name: "Hebrew", nativeName: "עברית", variety: "Modern Israeli", locale: "he-IL",
        greeting: "שלום!", greetingWord: "שלום",
        speechGuidance: "Speak conversational Modern Israeli Hebrew at a pace suited to the learner. Use natural stress and accept valid regional pronunciations. Never diagnose pronunciation from a transcript alone. Follow the learner’s stated or clearly modeled form of address. When it is unknown, open naturally with a question such as מה נשמע? or מה אפשר להזמין?, choosing gender-neutral spoken phrasing when possible.",
        writingGuidance: "Write everyday Hebrew in Hebrew script with ordinary unpointed spelling. Use niqqud sparingly when requested or to explain an ambiguous reading. Accept pointed and unpointed input. Preserve the learner’s exact spelling in quotations. Offer transliteration on request.",
        lemmaGuidance: "Use ordinary unpointed dictionary forms for vocabulary keys: infinitives for verbs and singular nouns where idiomatic. For example, group קניתי under לקנות and בבית under בית when supported by context. Preserve the observed form and exact quote, including niqqud. Distinguish homographs by meaning and keep idiomatic phrases together.",
        teachingFocus: [
            "Greetings, introductions and short requests such as שלום, תודה and אפשר קפה בבקשה?",
            "Everyday questions, present-tense forms and gender and number agreement in familiar situations.",
            "Connect events in the past and plans in the future; practise prepositions with pronoun suffixes.",
            "Explain choices and opinions, practise construct phrases and use common verb patterns in context.",
            "Discuss possibilities and hypothetical situations; adjust register and use idiomatic phrasing.",
            "Sustain nuanced discussions with natural phrasing, precise vocabulary and flexible register."
        ],
        topicPlaceholder: "Food, music, travel, everyday life…",
        lookupUnavailableReply: "כרגע אין לי אפשרות לבדוק את זה. אפשר לדבר על הנושא באופן כללי.",
        themeOverrides: [
            "coffee": .init("coffee", "קפה ביחד?", "Something warm, please", "cup.and.saucer", "Everyday", "Meet at a neighborhood café. Ask about the menu and order a drink in conversational Hebrew.", 0),
            "groceries": .init("groceries", "בשוק", "A little of everything", "basket", "Everyday", "Shop at a produce stall. Practise asking about quantities and prices in shekels.", 2),
            "travel": .init("travel", "איך מגיעים לשם?", "Find your way", "tram", "Everyday", "Plan an imagined train trip. Ask which platform to use and where to change trains.", 1)
        ]
    )
}
