import Foundation

extension LanguageModule {
    public static let korean = LanguageModule(
        id: "ko", name: "Korean", nativeName: "한국어", variety: "South Korea", locale: "ko-KR", usesPlatformWordSegmentation: true,
        greeting: "안녕하세요!", greetingWord: "안녕하세요",
        speechGuidance: "Use clear, natural contemporary South Korean Korean, with standard Seoul usage as a default. Pay attention to 받침, sound changes, vowel distinctions, spacing and speech level. Accept valid regional accents, dialects and vocabulary without treating them as errors; do not imitate a regional caricature.",
        writingGuidance: "Write natural modern Korean in Hangul, with standard spacing and punctuation. Use friendly polite 해요체 by default, adjusting speech level naturally to context. Do not append romanization or translations to ordinary replies.",
        lemmaGuidance: "Give vocabulary in natural Korean dictionary form. Use the dictionary form for verbs and adjectives, usually ending in 다; preserve useful particles, endings or fixed expressions when they form the meaningful chunk. Keep the exact observed form and quote. Do not infer pronunciation accuracy from text alone.",
        teachingFocus: [
            "Greetings, introductions, names, polite endings and useful everyday chunks such as 주세요 and 하고 싶어요.",
            "Everyday questions, particles, counters, numbers, food and short present-time exchanges.",
            "Connected stories, past events, verb endings, honorifics and familiar situations.",
            "Reasons and opinions, comparisons, conditionals and natural linking phrases.",
            "Nuance, speech levels, indirectness, idioms and regional variation.",
            "Flexible advanced discussion with precise, natural Korean and context-appropriate speech levels."
        ],
        topicPlaceholder: "Food, travel, films, everyday life…",
        lookupUnavailableReply: "지금은 확인하기 어려워요. 괜찮다면 이 주제에 대해 일반적인 이야기를 나눠 봐요.",
        themeOverrides: [
            "coffee": .init("coffee", "커피 한잔할까요?", "Something warm, please", "cup.and.saucer", "Everyday", "한국의 동네 카페에서 만나 음료를 주문하고 학습자의 관심사에 대해 자연스럽게 이야기한다.", 0),
            "groceries": .init("groceries", "장 보러 가요", "Find something good", "basket", "Everyday", "한국의 시장이나 마트에서 식재료를 산다. 수량, 가격, 공손한 질문을 연습하고 지역별 음식 표현을 존중한다.", 2),
            "travel": .init("travel", "다음 목적지는?", "A ticket to somewhere", "tram", "Everyday", "한국 여행을 계획하며 교통, 길 찾기, 표 사기에 대해 이야기한다. 현재 시간표를 지어내지 않는다.", 1),
            "cabin": .init("cabin", "주말 나들이", "A change of scene", "mountain.2", "Local life", "주말 여행을 상상해 도시, 바닷가, 시골 중 목적지를 함께 정하고 실용적인 계획과 좋아하는 활동을 이야기한다.", 2),
            "traditions": .init("traditions", "일상의 문화", "Small customs, big stories", "flag", "Local life", "일상적인 풍습과 명절에 대해 한국어로 이야기한다. 서로의 경험을 비교하되 모두가 같은 관습을 가진다고 단정하지 않는다.", 2)
        ]
    )
}
