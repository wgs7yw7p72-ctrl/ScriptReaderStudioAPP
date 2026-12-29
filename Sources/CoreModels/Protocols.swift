import Foundation

public protocol ScriptParsing: Sendable {
    func parse(
        _ rawText: String,
        defaultSentencePauseMs: Int,
        defaultParagraphPauseMs: Int,
        pronunciationRules: [PronunciationRule]
    ) -> [ScriptSegment]
}

public protocol SpeechSynthesizing: Sendable {
    func availableVoices() -> [VoiceProfile]
    func renderToFile(
        segments: [ScriptSegment],
        voiceID: String,
        params: SpeechParameters,
        outputURL: URL,
        format: ExportFormat,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL
}

public protocol VoiceTransforming: Sendable {
    func transform(
        inputURL: URL,
        voice: VoiceProfile,
        params: VoiceChangerParameters,
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL

    func isolateVoice(
        inputURL: URL,
        outputURL: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> URL
}

public protocol WaveformAnalyzing: Sendable {
    func peaks(from url: URL, targetSampleCount: Int) async throws -> [Float]
    func durationSeconds(of url: URL) async throws -> Double
}

public protocol HistoryStoring: Sendable {
    func loadRecords() throws -> [ConversionRecord]
    func append(_ record: ConversionRecord) throws
    func delete(id: UUID) throws
}

public protocol PresetStoring: Sendable {
    func loadCustomPresets() -> [CustomVoicePreset]
    func saveCustomPresets(_ presets: [CustomVoicePreset]) throws
}
