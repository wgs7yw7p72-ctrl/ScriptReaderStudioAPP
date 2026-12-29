import Foundation

public struct PronunciationRule: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var disabled: Bool?
    public var written: String
    public var spoken: String

    public init(id: UUID = UUID(), written: String, spoken: String) {
        self.id = id
        self.written = written
        self.spoken = spoken
    }

    public static let defaultASHRules: [PronunciationRule] = [
        PronunciationRule(written: "ASH", spoken: "Austin State Hospital"),
        PronunciationRule(written: "myAvatar NX", spoken: "my Avatar N X"),
        PronunciationRule(written: "eMAR", spoken: "E M A R"),
        PronunciationRule(written: "IAMOnline", spoken: "I A M Online"),
        PronunciationRule(written: "RN", spoken: "R N"),
        PronunciationRule(written: "LVN", spoken: "L V N"),
        PronunciationRule(written: "PRN", spoken: "P R N"),
        PronunciationRule(written: "CNA", spoken: "C N A"),
        PronunciationRule(written: "CNE", spoken: "C N E")
    ]

    public static func parseLines(_ text: String) -> [PronunciationRule] {
        text.components(separatedBy: .newlines).compactMap { rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { return nil }
            let written = parts[0].trimmingCharacters(in: .whitespaces)
            let spoken = parts[1].trimmingCharacters(in: .whitespaces)
            guard !written.isEmpty, !spoken.isEmpty else { return nil }
            return PronunciationRule(written: written, spoken: spoken)
        }
    }

    public static func formatLines(_ rules: [PronunciationRule]) -> String {
        rules.map { "\($0.written) = \($0.spoken)" }.joined(separator: "\n")
    }
}

public enum DeliveryTone: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case neutral
    case warm
    case calm
    case urgent
    case emphasis

    public var rateOffset: Float {
        switch self {
        case .neutral: return 1.0
        case .warm: return 0.96
        case .calm: return 0.91
        case .urgent: return 1.07
        case .emphasis: return 0.92
        }
    }

    public var pitchOffset: Float {
        switch self {
        case .neutral: return 1.0
        case .warm: return 0.96
        case .calm: return 0.95
        case .urgent: return 1.04
        case .emphasis: return 1.03
        }
    }
}

public struct ScriptSegment: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let paragraph: Int?
    public let index: Int
    public let display: String
    public let spoken: String
    public let pauseAfterMs: Int
    public let rateMultiplier: Float?
    public let voiceNameOverride: String?
    public let tone: DeliveryTone

    public init(
        id: UUID = UUID(),
        paragraph: Int? = nil,
        index: Int,
        display: String,
        spoken: String,
        pauseAfterMs: Int,
        rateMultiplier: Float? = nil,
        voiceNameOverride: String? = nil,
        tone: DeliveryTone = .neutral
    ) {
        self.id = id
        self.paragraph = paragraph
        self.index = index
        self.display = display
        self.spoken = spoken
        self.pauseAfterMs = max(0, pauseAfterMs)
        self.rateMultiplier = rateMultiplier
        self.voiceNameOverride = voiceNameOverride
        self.tone = tone
    }
}

public struct ScriptStats: Equatable, Sendable {
    public let wordCount: Int
    public let lineCount: Int
    public let estimatedSeconds: Int

    public init(wordCount: Int, lineCount: Int, estimatedSeconds: Int) {
        self.wordCount = wordCount
        self.lineCount = lineCount
        self.estimatedSeconds = estimatedSeconds
    }

    public var formattedRuntime: String {
        let mins = estimatedSeconds / 60
        let secs = estimatedSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public var formattedHumanRuntime: String {
        guard estimatedSeconds > 0 else { return "0s" }
        let hours = estimatedSeconds / 3600
        let mins = (estimatedSeconds % 3600) / 60
        let secs = estimatedSeconds % 60
        if hours > 0 {
            return mins > 0 ? "\(hours)h \(mins)m" : "\(hours)h"
        } else if mins > 0 {
            return secs > 0 ? "\(mins)m \(secs)s" : "\(mins)m"
        } else {
            return "\(secs)s"
        }
    }

    public static func compute(text: String, wordsPerMinute: Double = 150.0, extraPauseMs: Int = 0) -> ScriptStats {
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let lines = text.isEmpty ? 0 : text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        let speechSec = wordsPerMinute > 0 ? (Double(words) / wordsPerMinute) * 60.0 : 0
        let totalSec = Int((speechSec + Double(extraPauseMs) / 1000.0).rounded())
        return ScriptStats(wordCount: words, lineCount: lines, estimatedSeconds: max(0, totalSec))
    }
}

public enum SampleScripts {
    public static let ashTraining = """
    Welcome to Script Reader Studio, your private, offline voice studio. Everything runs right on your device with zero cloud uploads and no internet required.

    To get started, clear this box and type, paste, or open any text file you want read aloud. Choose from 28 neural voices, macOS system voices, or your own Personal Voice on the right. [pause 0.8s]

    You can adjust speaking rate and pauses, add custom pronunciation rules, route audio to Bluetooth headphones, or export your finished narration as M4A or WAV. Switch to the Voice Changer tab anytime to record and shape your own audio locally. Click Play whenever you're ready to listen.
    """
}
