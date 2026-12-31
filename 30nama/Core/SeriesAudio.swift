import Foundation

struct PlaybackTrack: Identifiable, Hashable {
    let id: Int
    let subtitle: Bool
    let name: String
    var selected = false
    var language: String?
}

/// Track numbers belong to one file. The series keeps only a language code.
struct SeriesAudio {
    let key: String
    var defaults: UserDefaults = .standard

    var language: String? {
        Self.code(defaults.dictionary(forKey: key)?["audioLanguage"] as? String)
    }

    func remember(_ language: String?) {
        guard let code = Self.code(language) else { return }
        var choices = defaults.dictionary(forKey: key) ?? [:]
        choices["audioLanguage"] = code
        defaults.set(choices, forKey: key)
    }

    /// Keep the decoder's choice among several mixes of the same language.
    func preferred(in tracks: [PlaybackTrack]) -> Int? {
        guard let language else { return nil }
        let matches = tracks.filter { !$0.subtitle && $0.language == language }
        return (matches.first(where: \.selected) ?? matches.first)?.id
    }

    /// AVFoundation uses BCP 47, QuickTime and Matroska often use ISO 639-2.
    static func code(_ tag: String?, label: String? = nil) -> String? {
        if let tag, let base = tag.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first,
           (2...3).contains(base.count), base.allSatisfy({ $0.isASCII && $0.isLetter }) {
            let aliases = ["per": "fa", "ger": "de", "fre": "fr", "chi": "zh", "dut": "nl"]
            let raw = String(base)
            if let code = Locale.Language(identifier: aliases[raw] ?? raw).languageCode,
               code.isISOLanguage, !["und", "mis", "mul", "zxx"].contains(code.identifier) {
                return code.identifier
            }
        }
        // Some releases have a title but no machine-readable language.
        switch label?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "english", "english dub", "english dubbed", "انگلیسی", "دوبله انگلیسی": return "en"
        case "persian", "farsi", "persian dub", "farsi dub", "فارسی", "دوبله فارسی": return "fa"
        case "japanese", "japanese dub", "日本語", "ژاپنی": return "ja"
        case "korean", "한국어", "کره‌ای": return "ko"
        case "arabic", "العربية", "عربی": return "ar"
        default: return nil
        }
    }
}

extension StreamItem {
    var versionLanguage: String? {
        SeriesAudio.code(nil, label: titleEnglish) ?? SeriesAudio.code(nil, label: titleLocal)
    }
}
