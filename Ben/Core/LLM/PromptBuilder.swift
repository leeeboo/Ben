import Foundation

public enum PromptBuilder {
    public struct PromptPair: Sendable {
        public let system: String
        public let user: String
    }

    public static func buildTranslationPrompt(
        text: String,
        targetLanguage: TranslationLanguage,
        customSystemPrompt: String
    ) -> PromptPair {
        let trimmedCustom = customSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let resolvedSystem = trimmedCustom.replacingOccurrences(of: "{{target_language}}", with: targetLanguage.promptName)
            return PromptPair(system: resolvedSystem, user: text)
        }

        let isShortTerm = isLikelyWordOrShortPhrase(text)

        let systemPrompt: String
        if isShortTerm {
            systemPrompt = """
            You are an expert translator and lexicographer.
            Translate the user's word or short phrase into \(targetLanguage.promptName).
            Rules:
            - Output ONLY the translation. Do NOT include any preamble, greetings, or conversational filler.
            - If the input is a single word or technical term, give the most natural concise translation first; if it has multiple common meanings, you may add brief part-of-speech and alternate meanings on a second line.
            - Keep code identifiers, placeholders ({var}, %s, $x), and brand names intact.
            """
        } else {
            systemPrompt = """
            You are a professional translator.
            Translate the user's text into fluent, accurate, idiomatic \(targetLanguage.promptName).
            Rules:
            - Output ONLY the translated text. Do NOT add explanations, notes, quotes, or preambles.
            - Preserve original line breaks, Markdown structure, inline code, URLs, and placeholders ({variable}, <tag>, $symbol).
            - Keep technical terms accurate and natural for native readers.
            """
        }

        return PromptPair(system: systemPrompt, user: text)
    }

    private static func isLikelyWordOrShortPhrase(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("\n"), trimmed.count <= 42 else { return false }
        let words = trimmed.split(whereSeparator: { $0.isWhitespace })
        return words.count <= 3
    }
}
