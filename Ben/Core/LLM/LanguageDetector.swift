import Foundation
import NaturalLanguage

public struct LanguageDetectionResult: Sendable, Equatable {
    public let detectedSourceLabel: String
    public let isSourceChinese: Bool
    public let targetLanguage: TranslationLanguage
}

/// Zero-latency local language detection using Apple's `NaturalLanguage` framework.
public enum LanguageDetector {
    public static func detectAndResolveTarget(
        for text: String,
        primary: TranslationLanguage = .zhHans,
        secondary: TranslationLanguage = .en
    ) -> LanguageDetectionResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Heuristic boost for very short CJK strings where NLLanguageRecognizer can be uncertain.
        let cjkCount = trimmed.unicodeScalars.filter { scalar in
            (0x4E00...0x9FFF).contains(scalar.value) ||
            (0x3400...0x4DBF).contains(scalar.value) ||
            (0xF900...0xFAFF).contains(scalar.value)
        }.count

        let japaneseKanaCount = trimmed.unicodeScalars.filter { scalar in
            (0x3040...0x309F).contains(scalar.value) || (0x30A0...0x30FF).contains(scalar.value)
        }.count

        let totalNonSpace = max(1, trimmed.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count)
        let cjkRatio = Double(cjkCount) / Double(totalNonSpace)

        let recognizer = NLLanguageRecognizer()
        recognizer.processString(trimmed)
        let dominant = recognizer.dominantLanguage

        let detectedLanguage: NLLanguage?
        if japaneseKanaCount > 0 {
            detectedLanguage = .japanese
        } else if cjkRatio >= 0.35 && (dominant == nil || dominant == .simplifiedChinese || dominant == .traditionalChinese) {
            detectedLanguage = dominant ?? .simplifiedChinese
        } else {
            detectedLanguage = dominant
        }

        let isSourceChinese = (detectedLanguage == .simplifiedChinese || detectedLanguage == .traditionalChinese)
        let label = localizedLabel(for: detectedLanguage)

        let target: TranslationLanguage
        if matches(nlLanguage: detectedLanguage, translationLanguage: primary) {
            target = secondary
        } else {
            target = primary
        }

        return LanguageDetectionResult(
            detectedSourceLabel: label,
            isSourceChinese: isSourceChinese,
            targetLanguage: target
        )
    }

    private static func matches(nlLanguage: NLLanguage?, translationLanguage: TranslationLanguage) -> Bool {
        guard let nlLanguage else { return false }
        switch translationLanguage {
        case .zhHans, .zhHant:
            return nlLanguage == .simplifiedChinese || nlLanguage == .traditionalChinese
        case .en:
            return nlLanguage == .english
        case .ja:
            return nlLanguage == .japanese
        case .ko:
            return nlLanguage == .korean
        case .fr:
            return nlLanguage == .french
        case .de:
            return nlLanguage == .german
        case .es:
            return nlLanguage == .spanish
        }
    }

    private static func localizedLabel(for language: NLLanguage?) -> String {
        guard let language else { return "自动检测" }
        switch language {
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁體中文"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .french: return "Français"
        case .de, .german: return "Deutsch"
        case .spanish: return "Español"
        default:
            return Locale(identifier: "zh-Hans").localizedString(forLanguageCode: language.rawValue) ?? language.rawValue
        }
    }
}

private extension NLLanguage {
    static let de = NLLanguage.german
}
