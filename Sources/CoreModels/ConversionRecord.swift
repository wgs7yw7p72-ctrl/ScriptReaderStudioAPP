import Foundation

public struct ConversionRecord: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public var sourceName: String
    public let voiceName: String
    public let engine: VoiceEngineKind
    public let durationSeconds: Double
    public let originalFilePath: String
    public let transformedFilePath: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        sourceName: String,
        voiceName: String,
        engine: VoiceEngineKind,
        durationSeconds: Double,
        originalFilePath: String,
        transformedFilePath: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.sourceName = sourceName
        self.voiceName = voiceName
        self.engine = engine
        self.durationSeconds = durationSeconds
        self.originalFilePath = originalFilePath
        self.transformedFilePath = transformedFilePath
    }

    public var originalURL: URL { URL(fileURLWithPath: originalFilePath) }
    public var transformedURL: URL { URL(fileURLWithPath: transformedFilePath) }
}
