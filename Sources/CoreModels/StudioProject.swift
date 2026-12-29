import Foundation

public struct StudioProject: Codable, Equatable, Sendable {
    public var text: String
    public var voice: String
    public var parameters: SpeechParameters
    public var preset: ScriptPreset
    public var format: ExportFormat
    public var loudness: LoudnessTarget
    public var rules: [PronunciationRule]
    public var reference: String?

    public init(
        text: String, voice: String, parameters: SpeechParameters, preset: ScriptPreset,
        format: ExportFormat, loudness: LoudnessTarget, rules: [PronunciationRule], reference: String?
    ) {
        self.text = text
        self.voice = voice
        self.parameters = parameters
        self.preset = preset
        self.format = format
        self.loudness = loudness
        self.rules = rules
        self.reference = reference
    }

    public func validate() throws {
        guard (0.05...2).contains(parameters.rate), (0.1...3).contains(parameters.pitchMultiplier),
            (0...600_000).contains(parameters.sentencePauseMs), (0...600_000).contains(parameters.paragraphPauseMs),
            Self.validRules(rules)
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    public static func validRules(_ rules: [PronunciationRule]) -> Bool {
        let keys = rules.map { $0.written.trimmingCharacters(in: .whitespacesAndNewlines) }
        return !keys.contains("") && Set(keys).count == keys.count && Set(rules.map(\.id)).count == rules.count
            && rules.allSatisfy { !$0.spoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

public struct Revision: Codable, Identifiable, Sendable {
    public let id: UUID
    public let saved: Date
    public var project: StudioProject
    public init(_ project: StudioProject) {
        id = UUID()
        saved = Date()
        self.project = project
    }
}

public struct ProjectFile: Codable, Sendable {
    public var current: StudioProject
    public var versions: [Revision]
    public init(_ current: StudioProject, versions: [Revision] = []) {
        self.current = current
        self.versions = versions
    }
    public static func read(_ data: Data) throws -> Self {
        let file = try JSONDecoder().decode(Self.self, from: data)
        try file.current.validate()
        for version in file.versions { try version.project.validate() }
        return file
    }
}
