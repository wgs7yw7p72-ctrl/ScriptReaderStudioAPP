import Foundation
import Testing
@preconcurrency import AVFoundation
import AudioToolbox
@testable import AudioEngine
@testable import CoreModels

@Test func scriptParserHandlesPauseRateVoiceTagsAndPronunciation() {
    let parser = ScriptParser()
    let script = """
    Welcome to ASH. [pause 1.5s] [rate: 0.85] [tone: warm] [voice: Samantha] Please open eMAR.

    [voice: default] [tone: urgent] Next slide starts here!
    """
    let segments = parser.parse(
        script,
        defaultSentencePauseMs: 400,
        defaultParagraphPauseMs: 900,
        pronunciationRules: PronunciationRule.defaultASHRules
    )

    #expect(segments.count == 3)
    #expect(segments[0].spoken == "Welcome to Austin State Hospital.")
    #expect(segments[0].pauseAfterMs == 1500)
    #expect(segments[0].rateMultiplier == nil)
    #expect(segments[0].voiceNameOverride == nil)
    #expect(segments[0].tone == .neutral)
    #expect(segments[1].spoken == "Please open E M A R.")
    #expect(segments[1].pauseAfterMs == 900)
    #expect(segments[1].rateMultiplier == 0.85)
    #expect(segments[1].voiceNameOverride == "Samantha")
    #expect(segments[1].tone == .warm)
    #expect(segments[2].spoken == "Next slide starts here!")
    #expect(segments[2].pauseAfterMs == 0)
    #expect(segments[2].rateMultiplier == 0.85)
    #expect(segments[2].voiceNameOverride == nil)
    #expect(segments[2].tone == .urgent)
}

@Test func waveformLoudnessChunkerAndTrimmerWorkOffline() async throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("ScriptReaderWaveTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let inputURL = tempDir.appendingPathComponent("sine.wav")
    let sampleRate = 44100.0
    let frameCount: AVAudioFrameCount = 44100 // 1.0s
    let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)!
    buffer.frameLength = frameCount
    let data = buffer.floatChannelData![0]
    for i in 0..<Int(frameCount) {
        data[i] = sin(2.0 * .pi * 440.0 * Float(i) / Float(sampleRate)) * 0.5
    }
    var inFile: AVAudioFile? = try AVAudioFile(forWriting: inputURL, settings: format.settings)
    try inFile?.write(from: buffer)
    inFile = nil

    let analyzer = WaveformAnalyzer()
    let peaks = try await analyzer.peaks(from: inputURL, targetSampleCount: 32)
    let duration = try await analyzer.durationSeconds(of: inputURL)
    let loudness = try await analyzer.loudnessMetrics(of: inputURL)

    #expect(peaks.count > 10)
    #expect((peaks.max() ?? 0) > 0.45)
    #expect(duration > 0.99 && duration < 1.01)
    #expect(loudness.peakDBFS > -7.0 && loudness.peakDBFS < -5.5) // 0.5 amp ~= -6.02 dBFS
    #expect(loudness.rmsDBFS > -10.5 && loudness.rmsDBFS < -8.0)

    // Test AudioChunker splitting 1.0s file into 0.4s chunks -> expects 3 chunks
    let chunker = AudioChunker()
    let chunks = try await chunker.splitIntoChunks(
        sourceURL: inputURL,
        maxChunkSeconds: 0.4,
        workingDirectory: tempDir.appendingPathComponent("chunks")
    )
    #expect(chunks.count == 3)

    // WP-3C: Test AudioTrimmer trimming 25%..75% (0.5s) with 100ms fade-in & 100ms fade-out
    let trimmer = AudioTrimmer()
    let trimmedURL = tempDir.appendingPathComponent("trimmed.wav")
    _ = try await trimmer.trim(
        sourceURL: inputURL,
        startFraction: 0.25,
        endFraction: 0.75,
        fadeInMs: 100,
        fadeOutMs: 100,
        outputURL: trimmedURL
    )
    let trimmedDuration = try await analyzer.durationSeconds(of: trimmedURL)
    #expect(trimmedDuration > 0.49 && trimmedDuration < 0.51)

    // Verify click-free start & end samples are near zero while center stays near full 0.5 amplitude
    let verifyFile = try AVAudioFile(forReading: trimmedURL)
    let verifyBuf = AVAudioPCMBuffer(pcmFormat: verifyFile.processingFormat, frameCapacity: AVAudioFrameCount(verifyFile.length))!
    try verifyFile.read(into: verifyBuf)
    let samples = verifyBuf.floatChannelData![0]
    let n = Int(verifyBuf.frameLength)
    #expect(abs(samples[0]) < 0.005)
    #expect(abs(samples[n - 1]) < 0.005)
    var centerPeak: Float = 0
    for i in (n / 3)..<(2 * n / 3) {
        centerPeak = max(centerPeak, abs(samples[i]))
    }
    #expect(centerPeak > 0.45)

    // WP-4C: Test LoudnessNormalizer brings quiet sine wave close to -16 dBFS target without clipping above -1.0 dBFS
    let normalizer = LoudnessNormalizer()
    let normURL = tempDir.appendingPathComponent("normalized.wav")
    _ = try await normalizer.normalize(sourceURL: inputURL, target: .podcast16, outputURL: normURL)
    let normMetrics = try await analyzer.loudnessMetrics(of: normURL)
    #expect(normMetrics.rmsDBFS > -17.5 && normMetrics.rmsDBFS < -14.5)
    #expect(normMetrics.peakDBFS <= -0.9)

    // Run full offline AVAudioEngine DSP render + Custom 6-Band EQ + Voice Isolator when AudioComponent registry is available
    var desc = AudioComponentDescription(
        componentType: kAudioUnitType_Generator,
        componentSubType: kAudioUnitSubType_ScheduledSoundPlayer,
        componentManufacturer: kAudioUnitManufacturer_Apple,
        componentFlags: 0,
        componentFlagsMask: 0
    )
    if AudioComponentFindNext(nil, &desc) != nil {
        let dsp = StudioDSPChain()
        let params = VoiceChangerParameters(
            timbreTilt: -0.25,
            pitchShiftSemitones: -2.0,
            removeBackgroundNoise: true,
            customEQ: CustomEQBands(isEnabled: true, band95Hz: 3.0, band2800Hz: 2.5, band8500Hz: -1.5)
        )

        // Verify all 12 local DSP presets (including reverb & distortion profiles) render mono audio cleanly
        for voice in VoiceProfile.localDSPVoices {
            let outputURL = tempDir.appendingPathComponent("processed_\(voice.id).wav")
            let rendered = try await dsp.transform(
                inputURL: inputURL,
                voice: voice,
                params: params,
                outputURL: outputURL
            ) { _ in }
            #expect(FileManager.default.fileExists(atPath: rendered.path))
            let renderedFile = try AVAudioFile(forReading: rendered)
            #expect(renderedFile.length > 0)
        }

        let isolatedURL = tempDir.appendingPathComponent("isolated.wav")
        let isolated = try await dsp.isolateVoice(
            inputURL: inputURL,
            outputURL: isolatedURL
        ) { _ in }
        #expect(FileManager.default.fileExists(atPath: isolated.path))

        // Verify all 4 TTS Vocal Warmth & De-Sibilance mastering profiles render mono TTS cleanly
        for profile in TTSMasteringProfile.allCases {
            let masteredURL = tempDir.appendingPathComponent("tts_\(profile.rawValue.replacingOccurrences(of: " ", with: "_")).wav")
            let mastered = try dsp.applyStudioMastering(inputURL: inputURL, outputURL: masteredURL, profile: profile)
            #expect(FileManager.default.fileExists(atPath: mastered.path))
        }
    }
}

@Test func failedExportKeepsExistingFile() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    let original = Data("original".utf8)
    try original.write(to: url)
    do {
        _ = try await AudioExporter().export(sourceURL: url.appendingPathExtension("missing.wav"), to: url, format: .wav)
        Issue.record("Missing input should fail")
    } catch { }
    #expect(try Data(contentsOf: url) == original)
}

@Test func disabledRulesAndLegacyJSON() throws {
    var rule = PronunciationRule.defaultASHRules[0]
    let old = try JSONEncoder().encode(rule)
    #expect(try JSONDecoder().decode(PronunciationRule.self, from: old).disabled == nil)
    rule.disabled = true
    #expect(ScriptParser().applyPronunciationRules("ASH", rules: [rule]) == "ASH")
}

@Test func measuredCaptions() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let input = root.appendingPathComponent("a.wav")
    let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 30000)!
    buffer.frameLength = 30000
    try AVAudioFile(forWriting: input, settings: format.settings).write(from: buffer)
    let cues = try SectionRenderer.assemble([input, input], segments: ScriptParser().parse("One. Two."), output: root.appendingPathComponent("out.wav"))
    #expect(cues[1].start == 1.25)
    #expect(Caption.subtitles(cues, webVTT: false).contains("00:00:01,250 --> 00:00:02,500"))
    #expect(Caption.subtitles(cues, webVTT: true).hasPrefix("WEBVTT\n\n1\n00:00:00.000"))
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["STUDIO_AUDIO_TEST"] == "1"))
func offlineProductionWorkflow() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let voice = VoiceProfile.kokoroNeuralVoices[0].id
    let params = ScriptPreset.calmTraining.parameters
    let renderer = SectionRenderer(folder: root)
    let segments = ScriptParser().parse("Hello world. [pause 0.5s] [voice: Bella] Next section.")
    let first = try await renderer.render(segments, voice: voice, params: params, regenerate: nil) { _ in }
    #expect(first.1.count == 2)
    let files = try FileManager.default.contentsOfDirectory(atPath: root.path)
    let second = try await renderer.render(segments, voice: voice, params: params, regenerate: 1) { _ in }
    #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == files.count + 2)
    let analyzer = WaveformAnalyzer()
    let duration = try await analyzer.durationSeconds(of: second.0)
    #expect(abs(duration - second.1[1].end) < 0.01)
    let compressed = root.appendingPathComponent("review.m4a")
    _ = try await AudioExporter().export(sourceURL: first.0, to: compressed, format: .m4a, loudnessTarget: .podcast16)
    #expect(try await analyzer.durationSeconds(of: compressed) > 0)
    let valid = root.appendingPathComponent("lesson.txt")
    let empty = root.appendingPathComponent("blank.txt")
    try "Test lesson.".write(to: valid, atomically: true, encoding: .utf8)
    try "".write(to: empty, atomically: true, encoding: .utf8)
    let old = root.appendingPathComponent("lesson.wav")
    try Data([1]).write(to: old)
    let results = await BatchExportQueue().exportBatch(scriptURLs: [valid, empty], outputDirectory: root, voiceID: voice, params: params, pronunciationRules: [], format: .wav) { _,_,_ in }
    #expect(results.map(\.succeeded) == [true,false])
    #expect(try Data(contentsOf: old) == Data([1]))
    let cancel = Task {
        try await renderer.render(segments, voice: voice, params: params, regenerate: 0) { _ in }
    }
    try await Task.sleep(nanoseconds: 100_000_000)
    cancel.cancel()
    do { _ = try await cancel.value; Issue.record("Cancelled rendering returned an audio file") }
    catch is CancellationError { }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["STUDIO_AUDIO_TEST"] == "1"))
func bundledVoiceAndEffectCatalog() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let tts = KokoroNeuralTTS()
    let analyzer = WaveformAnalyzer()
    let voices = VoiceProfile.kokoroNeuralVoices
    #expect(voices.count == 28)
    for voice in voices {
        let id = try #require(VoiceProfile.kokoroSpeakerID(for: voice.id))
        let url = root.appendingPathComponent("\(id).wav")
        try await tts.synthesizeSegment(text: "Voice check.", speakerID: id, speed: 1, outputURL: url)
        #expect(try await analyzer.loudnessMetrics(of: url).peakDBFS > -80, "\(voice.name) returned no signal")
    }
    let speech = root.appendingPathComponent("19.wav")
    let processor = StudioDSPChain()
    #expect(VoiceProfile.localDSPVoices.count == 12)
    for voice in VoiceProfile.localDSPVoices {
        let out = root.appendingPathComponent("\(UUID()).wav")
        var params = VoiceChangerParameters()
        params.customEQ.isEnabled = true
        params.customEQ.band320Hz = -1.5
        _ = try await processor.transform(inputURL: speech, voice: voice, params: params, outputURL: out) { _ in }
        #expect(try await analyzer.loudnessMetrics(of: out).peakDBFS > -80, "\(voice.name) returned no signal")
    }
    let isolated = root.appendingPathComponent("isolated.wav")
    _ = try await processor.isolateVoice(inputURL: speech, outputURL: isolated) { _ in }
    #expect(try await analyzer.loudnessMetrics(of: isolated).peakDBFS > -80)
}

@Test func dialogueChangesOnlyTheIntendedSpeaker() {
    let parts = ScriptParser().parse("Hello. [voice: Bella] Second sentence. [voice: default] Goodbye.\n\n[tone: calm] New chapter.")
    #expect(parts.map(\.display) == ["Hello.", "Second sentence.", "Goodbye.", "New chapter."])
    #expect(parts.map(\.voiceNameOverride) == [nil,"Bella",nil,nil])
    #expect(parts.map(\.paragraph) == [0,0,0,1])
}

@Test func batchFailureAndTimedCaptionsProtectExistingOutputs() async throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("BatchProtect-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    // Existing file in target folder must not be overwritten when a batch item fails (e.g., empty script)
    let existingWav = root.appendingPathComponent("lesson.wav")
    let sentinel = Data("EXISTING_AUDIO_SENTINEL".utf8)
    try sentinel.write(to: existingWav)

    let emptyScript = root.appendingPathComponent("lesson.txt")
    try "   \n  ".write(to: emptyScript, atomically: true, encoding: .utf8)

    let results = await BatchExportQueue().exportBatch(
        scriptURLs: [emptyScript],
        outputDirectory: root,
        voiceID: VoiceProfile.kokoroNeuralVoices[0].id,
        params: ScriptPreset.calmTraining.parameters,
        pronunciationRules: [],
        format: .wav
    ) { _, _, _ in }

    #expect(results.count == 1)
    #expect(results[0].succeeded == false)
    #expect(try Data(contentsOf: existingWav) == sentinel)

    // Timed WAV + SRT/WebVTT assembly keeps exact section boundaries separate from ordinary WAV export
    let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    let seg1URL = root.appendingPathComponent("seg1.wav")
    let seg2URL = root.appendingPathComponent("seg2.wav")
    let buf1 = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 24000)! // 1.0s
    buf1.frameLength = 24000
    let buf2 = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 36000)! // 1.5s
    buf2.frameLength = 36000
    try AVAudioFile(forWriting: seg1URL, settings: format.settings).write(from: buf1)
    try AVAudioFile(forWriting: seg2URL, settings: format.settings).write(from: buf2)

    let timedWav = root.appendingPathComponent("timed.wav")
    let segs = ScriptParser().parse("First section. Second section.")
    let captions = try SectionRenderer.assemble([seg1URL, seg2URL], segments: segs, output: timedWav)
    #expect(captions.count == 2)
    #expect(abs(captions[0].end - 1.0) < 0.001)
    #expect(abs(captions[1].start - 1.0) < 0.001)
    #expect(abs(captions[1].end - 2.5) < 0.001)
    #expect(Caption.subtitles(captions, webVTT: false).contains("00:00:01,000 --> 00:00:02,500"))
    #expect(Caption.subtitles(captions, webVTT: true).contains("00:00:01.000 --> 00:00:02.500"))

    // Ordinary WAV export produces a valid standalone audio file without mutating timed.wav
    let ordinaryWav = root.appendingPathComponent("ordinary.wav")
    _ = try await AudioExporter().export(sourceURL: seg1URL, to: ordinaryWav, format: .wav)
    #expect(FileManager.default.fileExists(atPath: ordinaryWav.path))
    #expect(FileManager.default.fileExists(atPath: timedWav.path))
}
