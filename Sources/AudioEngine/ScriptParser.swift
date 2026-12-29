import Foundation
import CoreModels

public struct ScriptParser: ScriptParsing {
    public init() {}

    public func parse(
        _ rawText: String,
        defaultSentencePauseMs: Int = 420,
        defaultParagraphPauseMs: Int = 900,
        pronunciationRules: [PronunciationRule] = []
    ) -> [ScriptSegment] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let paragraphs = normalized
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !paragraphs.isEmpty else { return [] }

        let pauseRegex = try? NSRegularExpression(
            pattern: #"\[pause(?:\s+([\d.]+)\s*(ms|s)?)?\]"#,
            options: [.caseInsensitive]
        )
        let rateRegex = try? NSRegularExpression(
            pattern: #"\[rate[:\s]+([\d.]+)\]"#,
            options: [.caseInsensitive]
        )
        let voiceRegex = try? NSRegularExpression(
            pattern: #"\[voice[:\s]+([^\]]+)\]"#,
            options: [.caseInsensitive]
        )
        let toneRegex = try? NSRegularExpression(
            pattern: #"\[tone[:\s]+(neutral|warm|calm|urgent|emphasis)\]"#,
            options: [.caseInsensitive]
        )

        var segments: [ScriptSegment] = []
        var nextIndex = 0
        var activeRateMultiplier: Float? = nil
        var activeVoiceOverride: String? = nil
        var activeTone: DeliveryTone = .neutral

        for (pIdx, paragraph) in paragraphs.enumerated() {
            let lines = paragraph
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            let joinedParagraph = lines.joined(separator: " ")
            let chunks = splitByPauseTags(joinedParagraph, regex: pauseRegex)

            for (cIdx, chunk) in chunks.enumerated() {
                let isLastChunkInParagraph = (cIdx == chunks.count - 1)
                let isLastParagraph = (pIdx == paragraphs.count - 1)

                let sentences = splitIntoSentences(chunk.text)
                for (sIdx, rawSentence) in sentences.enumerated() {
                    let (afterRate, parsedRate) = extractRateTag(from: rawSentence, regex: rateRegex)
                    if let parsedRate { activeRateMultiplier = parsedRate }

                    let (afterVoice, parsedVoice) = extractVoiceTag(from: afterRate, regex: voiceRegex)
                    if let parsedVoice {
                        activeVoiceOverride = parsedVoice.lowercased() == "default" ? nil : parsedVoice
                    }

                    let (cleanSentence, parsedTone) = extractToneTag(from: afterVoice, regex: toneRegex)
                    if let parsedTone { activeTone = parsedTone }

                    guard !cleanSentence.isEmpty else { continue }

                    let isLastSentenceInChunk = (sIdx == sentences.count - 1)
                    var pauseMs = defaultSentencePauseMs

                    if isLastSentenceInChunk {
                        if let explicitMs = chunk.explicitPauseMs {
                            pauseMs = explicitMs
                        } else if isLastChunkInParagraph {
                            pauseMs = isLastParagraph ? 0 : defaultParagraphPauseMs
                        }
                    }

                    let spoken = applyPronunciationRules(cleanSentence, rules: pronunciationRules)
                    segments.append(
                        ScriptSegment(
                            paragraph: pIdx,
                            index: nextIndex,
                            display: cleanSentence,
                            spoken: spoken,
                            pauseAfterMs: pauseMs,
                            rateMultiplier: activeRateMultiplier,
                            voiceNameOverride: activeVoiceOverride,
                            tone: activeTone
                        )
                    )
                    nextIndex += 1
                }
            }
        }

        return segments
    }

    private struct PauseChunk {
        let text: String
        let explicitPauseMs: Int?
    }

    private func extractToneTag(from text: String, regex: NSRegularExpression?) -> (String, DeliveryTone?) {
        guard let regex else { return (text, nil) }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, range: range),
              match.range(at: 1).location != NSNotFound else {
            return (text, nil)
        }
        let toneName = nsText.substring(with: match.range(at: 1)).lowercased()
        let stripped = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stripped, DeliveryTone(rawValue: toneName))
    }

    private func extractRateTag(from text: String, regex: NSRegularExpression?) -> (String, Float?) {
        guard let regex else { return (text, nil) }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, range: range),
              match.range(at: 1).location != NSNotFound else {
            return (text, nil)
        }
        let numStr = nsText.substring(with: match.range(at: 1))
        let rateValue = Float(numStr).map { max(0.6, min(1.5, $0)) }
        let stripped = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stripped, rateValue)
    }

    private func extractVoiceTag(from text: String, regex: NSRegularExpression?) -> (String, String?) {
        guard let regex else { return (text, nil) }
        let nsText = text as NSString
        let range = NSRange(location: 0, length: nsText.length)
        guard let match = regex.firstMatch(in: text, range: range),
              match.range(at: 1).location != NSNotFound else {
            return (text, nil)
        }
        let voiceName = nsText.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (stripped, voiceName.isEmpty ? nil : voiceName)
    }

    private func splitByPauseTags(_ text: String, regex: NSRegularExpression?) -> [PauseChunk] {
        guard let regex else {
            return [PauseChunk(text: text, explicitPauseMs: nil)]
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else {
            return [PauseChunk(text: text, explicitPauseMs: nil)]
        }

        var result: [PauseChunk] = []
        var cursor = 0

        for match in matches {
            let textRange = NSRange(location: cursor, length: match.range.location - cursor)
            let before = nsText.substring(with: textRange).trimmingCharacters(in: .whitespacesAndNewlines)

            var pauseMs = 1000
            if match.range(at: 1).location != NSNotFound {
                let numStr = nsText.substring(with: match.range(at: 1))
                let unitStr = match.range(at: 2).location != NSNotFound
                    ? nsText.substring(with: match.range(at: 2)).lowercased()
                    : "s"
                if let value = Double(numStr) {
                    pauseMs = Int(min(600_000, unitStr == "ms" ? value : value * 1000).rounded())
                }
            }

            if !before.isEmpty {
                result.append(PauseChunk(text: before, explicitPauseMs: pauseMs))
            }
            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let trailing = nsText.substring(from: cursor).trimmingCharacters(in: .whitespacesAndNewlines)
            if !trailing.isEmpty {
                result.append(PauseChunk(text: trailing, explicitPauseMs: nil))
            }
        }

        return result
    }

    private func splitIntoSentences(_ text: String) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        var results: [String] = []
        // Foundation can merge sentences when the next one starts with a bracketed cue.
        let parts = trimmed.replacingOccurrences(
            of: #"(?i)(?<=[.!?])\s*(?=\[(?:voice|tone|rate)[:\s])"#,
            with: "\n", options: .regularExpression
        ).split(separator: "\n")
        for part in parts {
            let sentence = String(part)
            sentence.enumerateSubstrings(in: sentence.startIndex..<sentence.endIndex, options: .bySentences) { sub, _, _, _ in
                if let s = sub?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    results.append(s)
                }
            }
        }
        return results.isEmpty ? [trimmed] : results
    }

    public func applyPronunciationRules(_ text: String, rules: [PronunciationRule]) -> String {
        guard !rules.isEmpty else { return text }
        var output = text
        for rule in rules where rule.disabled != true {
            let escaped = NSRegularExpression.escapedPattern(for: rule.written)
            let pattern = #"(?<![A-Za-z0-9])\#(escaped)(?![A-Za-z0-9])"#
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(location: 0, length: (output as NSString).length)
                output = regex.stringByReplacingMatches(
                    in: output,
                    options: [],
                    range: range,
                    withTemplate: NSRegularExpression.escapedTemplate(for: rule.spoken)
                )
            }
        }
        return output
    }
}
