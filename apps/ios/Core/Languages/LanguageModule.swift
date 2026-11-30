import Foundation

/// A target language's content and teaching policy. IDs are stable storage keys.
public struct LanguageModule: Identifiable, Sendable {
    public let id: String
    public let name: String
    public let nativeName: String
    public let variety: String
    public let locale: String
    public let usesPlatformWordSegmentation: Bool
    public let greeting: String
    public let greetingWord: String
    public let speechGuidance: String
    public let writingGuidance: String
    public let lemmaGuidance: String
    public let teachingFocus: [String]
    public let topicPlaceholder: String
    public let lookupUnavailableReply: String
    public let themeOverrides: [String: ConversationTheme]

    public var themes: [ConversationTheme] {
        ConversationTheme.shared.map { themeOverrides[$0.id] ?? $0 }
    }
    public var defaultTitle: String { "A little \(name)" }
    public var talkTitle: String { "A little everyday \(name)" }
    public var settingsTitle: String { "\(name) · \(variety)" }
}

public enum LanguageRegistry {
    public static let defaultID = "nb"
    public static let all: [LanguageModule] = [.norwegian, .spanish, .english, .french, .german, .italian, .portuguese, .mandarin, .thai, .serbian, .greek, .tagalog, .dutch, .russian, .japanese, .korean]
    public static func module(for id: String) -> LanguageModule? { all.first { $0.id == id } }
}

public enum MeaningLanguages {
    public static let all = ["English", "French", "German", "Spanish", "Norwegian", "Portuguese", "Italian", "Chinese (Simplified)", "Thai", "Polish", "Arabic", "Ukrainian", "Serbian (Latin)", "Greek", "Tagalog (Filipino)", "Dutch", "Russian", "Japanese", "Korean"]
    public static func liveTranslationCode(for language: String) -> String? {
        ["English": "en", "French": "fr", "German": "de", "Spanish": "es", "Norwegian": "no",
         "Portuguese": "pt-BR", "Italian": "it", "Chinese (Simplified)": "zh-Hans", "Thai": "th",
         "Polish": "pl", "Arabic": "ar", "Ukrainian": "uk", "Serbian (Latin)": "sr", "Greek": "el",
         "Tagalog (Filipino)": "fil", "Dutch": "nl", "Russian": "ru", "Japanese": "ja", "Korean": "ko"][language]
    }
    public static func greeting(in language: String) -> String {
        ["English": "Hi!", "French": "Salut !", "German": "Hallo!", "Spanish": "¡Hola!", "Norwegian": "Hei!", "Portuguese": "Olá!", "Italian": "Ciao!", "Chinese (Simplified)": "你好！", "Chinese": "你好！", "Thai": "สวัสดี!", "Polish": "Cześć!", "Arabic": "مرحبًا!", "Ukrainian": "Привіт!", "Serbian (Latin)": "Zdravo!", "Greek": "Γεια σου!", "Tagalog (Filipino)": "Kumusta!", "Dutch": "Hoi!", "Russian": "Привет!", "Japanese": "こんにちは！", "Korean": "안녕하세요!"][language] ?? "Hi!"
    }
}
