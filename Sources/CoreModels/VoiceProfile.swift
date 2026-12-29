import Foundation

public enum VoiceEngineKind: String, Codable, CaseIterable, Sendable {
    case neuralKokoro
    case systemMacOS
    case localDSP
    case customPreset

    public var displayName: String {
        switch self {
        case .neuralKokoro: return "Neural (Kokoro)"
        case .systemMacOS: return "macOS System"
        case .localDSP: return "Local Studio DSP"
        case .customPreset: return "Custom Preset"
        }
    }
}

public enum VoiceCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case narrative = "Narrative"
    case clarity = "Clarity"
    case voiceShift = "Voice Shift"
    case characters = "Characters"
    case comms = "Comms & FX"
    case custom = "Custom"

    public var id: String { rawValue }
}

public enum LocalDSPPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case studioNarrator = "studio_narrator"
    case deepBroadcast = "deep_broadcast"
    case movieTrailer = "movie_trailer"
    case warmAudiobook = "warm_audiobook"
    case brightCrisp = "bright_crisp"
    case conversationalClean = "conversational_clean"
    case whisperIntimate = "whisper_intimate"
    case deeperMaleShift = "deeper_male_shift"
    case higherFemaleShift = "higher_female_shift"
    case animatedCharacter = "animated_character"
    case deepVillain = "deep_villain"
    case radioTelephone = "radio_telephone"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .studioNarrator: return "Studio Narrator"
        case .deepBroadcast: return "Deep Broadcast"
        case .movieTrailer: return "Movie Trailer"
        case .warmAudiobook: return "Warm Audiobook"
        case .brightCrisp: return "Bright & Crisp"
        case .conversationalClean: return "Conversational Clean"
        case .whisperIntimate: return "Whisper / Intimate"
        case .deeperMaleShift: return "Deeper Male Shift"
        case .higherFemaleShift: return "Higher Female Shift"
        case .animatedCharacter: return "Animated Character"
        case .deepVillain: return "Deep Giant / Villain"
        case .radioTelephone: return "Radio / Telephone"
        }
    }

    public var category: VoiceCategory {
        switch self {
        case .studioNarrator, .deepBroadcast, .movieTrailer, .warmAudiobook:
            return .narrative
        case .brightCrisp, .conversationalClean, .whisperIntimate:
            return .clarity
        case .deeperMaleShift, .higherFemaleShift:
            return .voiceShift
        case .animatedCharacter, .deepVillain:
            return .characters
        case .radioTelephone:
            return .comms
        }
    }

    public var subtitle: String {
        switch self {
        case .studioNarrator: return "Clean HPF, vocal presence, smooth leveling"
        case .deepBroadcast: return "Rich baritone body, radio compression"
        case .movieTrailer: return "Cinematic low-end, dramatic room, authoritative"
        case .warmAudiobook: return "Gentle warmth, relaxed highs, easy listening"
        case .brightCrisp: return "Airy highs, crisp articulation, training clarity"
        case .conversationalClean: return "Transparent noise reduction & balanced dynamics"
        case .whisperIntimate: return "Close-mic breath air boost, subtle chamber"
        case .deeperMaleShift: return "-3.5 semitones with warm chest resonance"
        case .higherFemaleShift: return "+3.5 semitones with light airy formant tilt"
        case .animatedCharacter: return "+5.5 semitones expressive animated shift"
        case .deepVillain: return "-6.0 semitones dark cavernous character voice"
        case .radioTelephone: return "Band-limited 350 Hz–3.2 kHz comms distortion"
        }
    }

    public var defaultPitchSemitones: Double {
        switch self {
        case .studioNarrator: return 0.0
        case .deepBroadcast: return -1.8
        case .movieTrailer: return -2.8
        case .warmAudiobook: return -0.5
        case .brightCrisp: return 0.8
        case .conversationalClean: return 0.0
        case .whisperIntimate: return 0.2
        case .deeperMaleShift: return -3.5
        case .higherFemaleShift: return 3.5
        case .animatedCharacter: return 5.5
        case .deepVillain: return -6.0
        case .radioTelephone: return 0.0
        }
    }
}

public struct VoiceProfile: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let engine: VoiceEngineKind
    public let language: String?
    public let qualityBadge: String?
    public let category: String?
    public let voiceCategory: VoiceCategory
    public let localPreset: LocalDSPPreset?
    public let customParameters: VoiceChangerParameters?

    public init(
        id: String,
        name: String,
        engine: VoiceEngineKind,
        language: String? = nil,
        qualityBadge: String? = nil,
        category: String? = nil,
        voiceCategory: VoiceCategory = .narrative,
        localPreset: LocalDSPPreset? = nil,
        customParameters: VoiceChangerParameters? = nil
    ) {
        self.id = id
        self.name = name
        self.engine = engine
        self.language = language
        self.qualityBadge = qualityBadge
        self.category = category
        self.voiceCategory = voiceCategory
        self.localPreset = localPreset
        self.customParameters = customParameters
    }

    public static func kokoroSpeakerID(for voiceID: String) -> Int? {
        guard voiceID.hasPrefix("kokoro:") else { return nil }
        return Int(voiceID.dropFirst("kokoro:".count))
    }

    /// 28 built-in 24 kHz Kokoro-82M v1.0 English Neural voices (100% local, zero internet).
    /// Ordered with the custom Orus-style blend (45% Michael + 35% Fenrir + 20% Onyx) at the top.
    public static let kokoroNeuralVoices: [VoiceProfile] = [
        // Custom Orus-Style Blend & Closest Firm Narrative Male Voices
        VoiceProfile(id: "kokoro:19", name: "Orus-Style — Firm Narrative US Male (Blend)", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:14", name: "Fenrir — Firm US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:16", name: "Michael — Broadcast US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:17", name: "Onyx — Deep Resonant US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:13", name: "Eric — Steady US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:15", name: "Liam — Calm US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:26", name: "George — Authoritative UK Male", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        VoiceProfile(id: "kokoro:25", name: "Fable — Narrative UK Male", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        // Additional US & UK Male
        VoiceProfile(id: "kokoro:12", name: "Echo — Smooth US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:18", name: "Puck — Upbeat US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:11", name: "Adam — Classic US Male", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:24", name: "Daniel — Clear UK Male", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        VoiceProfile(id: "kokoro:27", name: "Lewis — Crisp UK Male", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        // US Female
        VoiceProfile(id: "kokoro:3", name: "Heart — Expressive US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:2", name: "Bella — Warm US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:9", name: "Sarah — Clear US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:6", name: "Nicole — Soft US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:5", name: "Kore — Firm US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:1", name: "Aoede — Breezy US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:7", name: "Nova — Modern US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:0", name: "Alloy — Neutral US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:8", name: "River — Calm US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:4", name: "Jessica — Natural US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        VoiceProfile(id: "kokoro:10", name: "Sky — Bright US Female", engine: .neuralKokoro, language: "en-US", qualityBadge: "Neural", category: "en-US"),
        // UK Female
        VoiceProfile(id: "kokoro:21", name: "Emma — Polished UK Female", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        VoiceProfile(id: "kokoro:22", name: "Isabella — Warm UK Female", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        VoiceProfile(id: "kokoro:20", name: "Alice — Crisp UK Female", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB"),
        VoiceProfile(id: "kokoro:23", name: "Lily — Soft UK Female", engine: .neuralKokoro, language: "en-GB", qualityBadge: "Neural", category: "en-GB")
    ]

    public static let localDSPVoices: [VoiceProfile] = LocalDSPPreset.allCases.map { preset in
        VoiceProfile(
            id: "local-dsp:\(preset.rawValue)",
            name: preset.displayName,
            engine: .localDSP,
            language: "Any",
            qualityBadge: preset.category.rawValue,
            category: preset.subtitle,
            voiceCategory: preset.category,
            localPreset: preset
        )
    }
}

public struct CustomVoicePreset: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var basePreset: LocalDSPPreset
    public var parameters: VoiceChangerParameters

    public init(
        id: UUID = UUID(),
        name: String,
        basePreset: LocalDSPPreset,
        parameters: VoiceChangerParameters
    ) {
        self.id = id
        self.name = name
        self.basePreset = basePreset
        self.parameters = parameters
    }

    public var asVoiceProfile: VoiceProfile {
        VoiceProfile(
            id: "custom:\(id.uuidString)",
            name: name,
            engine: .customPreset,
            language: "Any",
            qualityBadge: "Custom",
            category: "Custom preset based on \(basePreset.displayName)",
            voiceCategory: .custom,
            localPreset: basePreset,
            customParameters: parameters
        )
    }
}
