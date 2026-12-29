import Foundation
import Testing
@testable import Services
@testable import CoreModels

@Test func historyStoreRoundTrip() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("HistoryTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = HistoryStore(baseDirectory: tempDir)
    let record = ConversionRecord(
        sourceName: "take1.wav",
        voiceName: "Deep Broadcast",
        engine: .localDSP,
        durationSeconds: 12.5,
        originalFilePath: "/tmp/orig.wav",
        transformedFilePath: "/tmp/out.wav"
    )
    try store.append(record)
    let loaded = try store.loadRecords()
    #expect(loaded.count == 1)
    #expect(loaded.first?.voiceName == "Deep Broadcast")
    #expect(loaded.first?.engine == .localDSP)

    try store.delete(id: record.id)
    #expect((try store.loadRecords()).isEmpty)
}

@Test func pronunciationRulesPersistence() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("RulesTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = HistoryStore(baseDirectory: tempDir)
    let defaults = store.loadPronunciationRules()
    #expect(!defaults.isEmpty)

    let customRules = [
        PronunciationRule(written: "ACNE", spoken: "Assistant Chief Nurse Executive"),
        PronunciationRule(written: "ASH", spoken: "Austin State Hospital")
    ]
    try store.savePronunciationRules(customRules)
    let reloaded = store.loadPronunciationRules()
    #expect(reloaded.count == 2)
    #expect(reloaded[0].written == "ACNE")
    #expect(reloaded[1].spoken == "Austin State Hospital")
}

@Test func customVoicePresetPersistenceWith6BandEQ() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("PresetTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = HistoryStore(baseDirectory: tempDir)
    #expect(store.loadCustomPresets().isEmpty)

    let eq = CustomEQBands(
        isEnabled: true,
        band95Hz: 3.5,
        band180Hz: 1.0,
        band320Hz: -2.5,
        band2800Hz: 4.0,
        band5500Hz: 1.5,
        band8500Hz: -1.0
    )
    let params = VoiceChangerParameters(
        mode: .expressive,
        stability: 0.72,
        clarityPresence: 0.80,
        styleIntensity: 0.35,
        timbreTilt: -0.4,
        pitchShiftSemitones: -2.5,
        rateMultiplier: 0.95,
        speakerBoost: true,
        removeBackgroundNoise: true,
        customEQ: eq
    )
    let preset = CustomVoicePreset(
        name: "Executive Training Voice",
        basePreset: .deepBroadcast,
        parameters: params
    )
    try store.saveCustomPresets([preset])

    let reloaded = store.loadCustomPresets()
    #expect(reloaded.count == 1)
    #expect(reloaded.first?.name == "Executive Training Voice")
    #expect(reloaded.first?.parameters.customEQ == eq)

    let profile = reloaded[0].asVoiceProfile
    #expect(profile.engine == .customPreset)
    #expect(profile.voiceCategory == .custom)
    #expect(profile.localPreset == .deepBroadcast)
    #expect(profile.customParameters?.customEQ.band2800Hz == 4.0)
}

@Test func privacyPermissionsExportAndPermanentDeletion() throws {
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("PrivacyTest-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let store = HistoryStore(baseDirectory: tempDir)
    let record = ConversionRecord(
        sourceName: "module1.wav",
        voiceName: "Studio Narrator",
        engine: .localDSP,
        durationSeconds: 4.2,
        originalFilePath: "/tmp/orig.wav",
        transformedFilePath: "/tmp/out.wav"
    )
    try store.append(record)
    try store.savePronunciationRules([PronunciationRule(written: "ASH", spoken: "Austin State Hospital")])

    let takeFile = store.audioCacheDirectory.appendingPathComponent("Take_1.wav")
    try Data("RIFF".utf8).write(to: takeFile)

    // Verify owner-only POSIX 0700 directory permissions
    let attrs = try FileManager.default.attributesOfItem(atPath: tempDir.path)
    let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
    #expect(perms == 0o700)

    // Verify JSON data portability export
    let exportURL = tempDir.appendingPathComponent("export.json")
    try store.exportAllUserDataJSON(to: exportURL)
    let exportData = try Data(contentsOf: exportURL)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let bundle = try decoder.decode(LocalDataExportBundle.self, from: exportData)
    #expect(bundle.conversionHistory.count == 1)
    #expect(bundle.savedTakeFilenames.contains("Take_1.wav"))
    #expect(bundle.policyVersion == ComplianceInfo.policyVersion)

    // Verify permanent deletion clears history, rules, presets, and Takes
    let summary = try store.deleteAllLocalData()
    #expect(summary.removedHistoryFile == true)
    #expect(summary.removedRulesFile == true)
    #expect(summary.removedTakeFilesCount == 1)
    #expect((try store.loadRecords()).isEmpty)
    #expect(store.loadCustomPresets().isEmpty)
}

@Test func projectsAndRecoveryArePrivateAndDeletable() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = HistoryStore(baseDirectory: folder)
    var project = StudioProject(text: "Welcome [pause 1s]", voice: "test", parameters: ScriptPreset.calmTraining.parameters,
                                preset: .calmTraining, format: .wav, loudness: .podcast16, rules: PronunciationRule.defaultASHRules, reference: "Lesson 1")
    let version = Revision(project)
    project.text = "Revised"
    let file = ProjectFile(project, versions: [version])
    let decoded = try ProjectFile.read(JSONEncoder().encode(file))
    #expect(decoded.current == project)
    #expect(decoded.versions.first?.project.text == "Welcome [pause 1s]")
    try store.saveDrafts([file])
    #expect(try store.readDrafts()?.first?.current == project)
    let mode = try FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("Recovery.json").path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    let temp = store.previewDirectory.appendingPathComponent("preview.wav")
    try Data().write(to: temp)
    let take = store.audioCacheDirectory.appendingPathComponent("take.wav")
    try Data().write(to: take)
    try store.clearPreviews()
    #expect(!FileManager.default.fileExists(atPath: temp.path))
    #expect(FileManager.default.fileExists(atPath: take.path))
    try store.clearDrafts()
    #expect(try store.readDrafts() == nil)
    project.rules.append(project.rules[0])
    #expect(throws: CocoaError.self) { try project.validate() }
}

@Test func preservationAcrossTabsRevisionsRecoveryAndCleanup() throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("PreservationTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }

    let store = HistoryStore(baseDirectory: root.appendingPathComponent("store", isDirectory: true))

    // 1. Seed earlier rules, custom presets, and audio history (disposable copies)
    try store.savePronunciationRules([
        PronunciationRule(written: "ASH", spoken: "Austin State Hospital"),
        PronunciationRule(written: "eMAR", spoken: "E M A R")
    ])
    let savedPreset = CustomVoicePreset(
        name: "Legacy Studio Warm",
        basePreset: .studioNarrator,
        parameters: VoiceChangerParameters(pitchShiftSemitones: -1.0, speakerBoost: true)
    )
    try store.saveCustomPresets([savedPreset])
    let savedTake = store.audioCacheDirectory.appendingPathComponent("SavedTake.wav")
    try Data("RIFFTAKE".utf8).write(to: savedTake)
    try store.append(ConversionRecord(
        sourceName: "SavedTake.wav",
        voiceName: "Legacy Studio Warm",
        engine: .customPreset,
        durationSeconds: 3.5,
        originalFilePath: savedTake.path,
        transformedFilePath: savedTake.path
    ))

    #expect(store.loadPronunciationRules().count == 2)
    #expect(store.loadCustomPresets().first?.name == "Legacy Studio Warm")
    #expect((try store.loadRecords()).count == 1)

    // 2. Save two project tabs with revision history (verifying 20-snapshot cap)
    let tab1URL = root.appendingPathComponent("Tab1.srstudio")
    let tab2URL = root.appendingPathComponent("Tab2.srstudio")
    let baseProject = StudioProject(
        text: "Tab 1 initial draft.",
        voice: "kokoro_19",
        parameters: ScriptPreset.calmTraining.parameters,
        preset: .calmTraining,
        format: .wav,
        loudness: .podcast16,
        rules: store.loadPronunciationRules(),
        reference: "Unit 1"
    )
    var revisions: [Revision] = []
    for i in 1...22 {
        var snap = baseProject
        snap.text = "Tab 1 revision \(i)."
        revisions.insert(Revision(snap), at: 0)
    }
    var currentTab1 = baseProject
    currentTab1.text = "Tab 1 latest."
    let tab1File = ProjectFile(currentTab1, versions: Array(revisions.prefix(20)))
    try JSONEncoder().encode(tab1File).write(to: tab1URL, options: .atomic)

    var tab2Project = baseProject
    tab2Project.text = "Tab 2 independent script."
    let tab2File = ProjectFile(tab2Project, versions: [Revision(tab2Project)])
    try JSONEncoder().encode(tab2File).write(to: tab2URL, options: .atomic)

    let reloadedTab1 = try ProjectFile.read(Data(contentsOf: tab1URL))
    #expect(reloadedTab1.versions.count == 20)
    #expect(reloadedTab1.current.text == "Tab 1 latest.")

    // 3. Restore an older revision as an unsaved copy without mutating the saved file
    let older = try #require(reloadedTab1.versions.last)
    let restoredCopy = ProjectFile(older.project)
    #expect(restoredCopy.current.text == "Tab 1 revision 3.")
    #expect(try ProjectFile.read(Data(contentsOf: tab1URL)).current.text == "Tab 1 latest.")

    // 4. Enable recovery, simulate relaunch reload of both tabs, then disable recovery & verify cleanup
    try store.saveDrafts([reloadedTab1, tab2File, restoredCopy])
    let recoveryPath = root.appendingPathComponent("store/Recovery.json").path
    let recoveryPerms = try FileManager.default.attributesOfItem(atPath: recoveryPath)[.posixPermissions] as? Int
    #expect(recoveryPerms == 0o600)

    let recovered = try #require(try store.readDrafts())
    #expect(recovered.count == 3)
    #expect(recovered[0].current.text == "Tab 1 latest.")
    #expect(recovered[1].current.text == "Tab 2 independent script.")
    #expect(recovered[2].current.text == "Tab 1 revision 3.")

    // Disabling recovery removes Recovery.json while leaving saved projects and saved takes intact
    try store.clearDrafts()
    #expect(!FileManager.default.fileExists(atPath: recoveryPath))
    #expect(FileManager.default.fileExists(atPath: tab1URL.path))
    #expect(FileManager.default.fileExists(atPath: tab2URL.path))
    #expect(FileManager.default.fileExists(atPath: savedTake.path))

    // Preview cleanup sweeps temp previews while preserving saved takes
    let stalePreview = store.previewDirectory.appendingPathComponent("old_preview.wav")
    try Data("PREVIEW".utf8).write(to: stalePreview)
    try store.clearPreviews()
    #expect(!FileManager.default.fileExists(atPath: stalePreview.path))
    #expect(FileManager.default.fileExists(atPath: savedTake.path))
}
