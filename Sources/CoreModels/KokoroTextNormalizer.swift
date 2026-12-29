import Foundation

/// Pure-Foundation text normalizer for GPL-free, lexicon-only Kokoro synthesis (sherpa-onnx >= 2.0.1).
/// Expands numbers, decimals, percentages, currencies, ordinals, and common clinical units into
/// spoken English words so lexicon-only frontends never drop numeric tokens.
public enum KokoroTextNormalizer {
    private static let spellOutFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "en_US")
        nf.numberStyle = .spellOut
        return nf
    }()

    public static func normalize(_ input: String) -> String {
        var text = input
            .replacingOccurrences(of: "*", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        // 1. Currencies: $12.50 -> "twelve dollars and fifty cents", $50 -> "fifty dollars"
        text = replaceMatches(in: text, pattern: #"\$([0-9]+)(?:\.([0-9]{1,2}))?"#) { groups in
            let dollars = Int(groups[1]) ?? 0
            let dollarWords = spellInteger(dollars)
            let dollarUnit = dollars == 1 ? "dollar" : "dollars"
            if groups.count > 2, !groups[2].isEmpty {
                let centsStr = groups[2].count == 1 ? groups[2] + "0" : groups[2]
                let cents = Int(centsStr) ?? 0
                if cents > 0 {
                    let centUnit = cents == 1 ? "cent" : "cents"
                    return "\(dollarWords) \(dollarUnit) and \(spellInteger(cents)) \(centUnit)"
                }
            }
            return "\(dollarWords) \(dollarUnit)"
        }

        // 2. Percentages: 98.6% -> "ninety-eight point six percent"
        text = replaceMatches(in: text, pattern: #"([0-9]+(?:\.[0-9]+)?)%"#) { groups in
            return "\(spellNumberString(groups[1])) percent"
        }

        // 3. Ordinals: 1st, 2nd, 3rd, 4th...
        text = replaceMatches(in: text, pattern: #"\b([0-9]+)(?:st|nd|rd|th)\b"#, options: .caseInsensitive) { groups in
            let n = Int(groups[1]) ?? 0
            let nf = NumberFormatter()
            nf.locale = Locale(identifier: "en_US")
            nf.numberStyle = .ordinal
            // Spell out common ordinals cleanly
            let smallOrdinals: [Int: String] = [
                1: "first", 2: "second", 3: "third", 4: "fourth", 5: "fifth",
                6: "sixth", 7: "seventh", 8: "eighth", 9: "ninth", 10: "tenth",
                11: "eleventh", 12: "twelfth", 13: "thirteenth", 14: "fourteenth",
                15: "fifteenth", 16: "sixteenth", 17: "seventeenth", 18: "eighteenth",
                19: "nineteenth", 20: "twentieth"
            ]
            if let word = smallOrdinals[n] { return word }
            return spellInteger(n)
        }

        // 4. Common clinical units attached or spaced after numbers (using lexicon-verified forms)
        text = replaceMatches(in: text, pattern: #"\b([0-9]+(?:\.[0-9]+)?)\s*mg\b"#, options: .caseInsensitive) { groups in
            "\(spellNumberString(groups[1])) milligram"
        }
        text = replaceMatches(in: text, pattern: #"\b([0-9]+(?:\.[0-9]+)?)\s*mL\b"#, options: .caseInsensitive) { groups in
            "\(spellNumberString(groups[1])) milliliter"
        }
        text = replaceMatches(in: text, pattern: #"\b([0-9]+(?:\.[0-9]+)?)\s*mcg\b"#, options: .caseInsensitive) { groups in
            "\(spellNumberString(groups[1])) micrograms"
        }

        // 5. Four-digit years (1900–2099): 2027 -> "twenty twenty seven"
        text = replaceMatches(in: text, pattern: #"\b(19|20)([0-9]{2})\b"#) { groups in
            let century = Int(groups[1]) ?? 20
            let yr = Int(groups[2]) ?? 0
            if yr == 0 {
                return century == 20 ? "two thousand" : "\(spellInteger(century)) hundred"
            } else if yr < 10 {
                return century == 20 ? "two thousand \(spellInteger(yr))" : "\(spellInteger(century)) oh \(spellInteger(yr))"
            } else {
                return "\(spellInteger(century)) \(spellInteger(yr))"
            }
        }

        // 6. Remaining decimals and integers: 98.6 -> "ninety eight point six", 1 -> "one"
        text = replaceMatches(in: text, pattern: #"\b([0-9]+(?:\.[0-9]+)?)\b"#) { groups in
            spellNumberString(groups[1])
        }

        // Normalize extra spaces
        text = text.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func spellInteger(_ value: Int) -> String {
        (spellOutFormatter.string(from: NSNumber(value: value)) ?? String(value))
            .replacingOccurrences(of: "-", with: " ")
    }

    private static func spellNumberString(_ raw: String) -> String {
        if raw.contains(".") {
            let parts = raw.split(separator: ".", maxSplits: 1)
            let whole = Int(parts[0]) ?? 0
            let fracDigits = parts[1].compactMap { ch -> String? in
                guard let d = Int(String(ch)) else { return nil }
                return spellInteger(d)
            }.joined(separator: " ")
            return "\(spellInteger(whole)) point \(fracDigits)"
        }
        let cleaned = raw.replacingOccurrences(of: ",", with: "")
        if let n = Int(cleaned) {
            return spellInteger(n)
        }
        return raw
    }

    private static func replaceMatches(
        in text: String,
        pattern: String,
        options: NSRegularExpression.Options = [],
        transform: ([String]) -> String
    ) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return text
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }

        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            var groups: [String] = []
            for idx in 0..<match.numberOfRanges {
                let r = match.range(at: idx)
                groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
            }
            let replacement = transform(groups)
            mutable.replaceCharacters(in: match.range, with: replacement)
        }
        return mutable as String
    }
}
