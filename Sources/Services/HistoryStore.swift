import Foundation
import CoreModels

public struct LocalDataExportBundle: Codable, Sendable {
    public let exportedAt: Date
    public let appName: String
    public let policyVersion: String
    public let conversionHistory: [ConversionRecord]
    public let pronunciationRules: [PronunciationRule]
    public let customPresets: [CustomVoicePreset]
    public let recoveryProjects: [ProjectFile]?
    public let savedTakeFilenames: [String]
}

public struct DataDeletionSummary: Sendable {
    public let removedHistoryFile: Bool
    public let removedRulesFile: Bool
    public let removedPresetsFile: Bool
    public let removedTakeFilesCount: Int
    public let removedTempFilesCount: Int
}

public final class HistoryStore: HistoryStoring, PresetStoring, @unchecked Sendable {
    public let baseDirectory: URL
    private let historyFileURL: URL
    private let rulesFileURL: URL
    private let presetsFileURL: URL
    private let lock = NSLock()

    public init(baseDirectory: URL? = nil) {
        if let baseDirectory {
            self.baseDirectory = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.baseDirectory = appSupport.appendingPathComponent("ScriptReaderStudio", isDirectory: true)
        }
        self.historyFileURL = self.baseDirectory.appendingPathComponent("conversion_history.json")
        self.rulesFileURL = self.baseDirectory.appendingPathComponent("pronunciation_rules.json")
        self.presetsFileURL = self.baseDirectory.appendingPathComponent("custom_presets.json")
        try? Self.ensurePrivateDirectory(self.baseDirectory)
    }

    public var audioCacheDirectory: URL {
        let dir = baseDirectory.appendingPathComponent("Takes", isDirectory: true)
        try? Self.ensurePrivateDirectory(dir)
        return dir
    }

    public var previewDirectory: URL {
        let location = baseDirectory.appendingPathComponent("Previews", isDirectory: true)
        try? Self.ensurePrivateDirectory(location)
        return location
    }

    public func clearPreviews(olderThan cutoff: Date? = nil) throws {
        let folder = previewDirectory
        for item in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            if let cutoff, (try item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? Date()) >= cutoff { continue }
            try FileManager.default.removeItem(at: item)
        }
    }

    private var drafts: URL { baseDirectory.appendingPathComponent("Recovery.json") }

    public func clearDrafts() throws {
        if FileManager.default.fileExists(atPath: drafts.path) { try FileManager.default.removeItem(at: drafts) }
    }

    public func readDrafts() throws -> [ProjectFile]? {
        guard FileManager.default.fileExists(atPath: drafts.path) else { return nil }
        let files = try JSONDecoder().decode([ProjectFile].self, from: Data(contentsOf: drafts))
        for file in files {
            try file.current.validate()
            for revision in file.versions { try revision.project.validate() }
        }
        return files
    }

    public func saveDrafts(_ files: [ProjectFile]) throws {
        try Self.writePrivateFile(JSONEncoder().encode(files), to: drafts)
    }

    public func rename(_ id: UUID, to name: String) throws {
        lock.lock()
        defer { lock.unlock() }
        var records = try loadRecordsUnlocked()
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].sourceName = name
        try saveRecordsUnlocked(records)
    }

    public func loadRecords() throws -> [ConversionRecord] {
        lock.lock()
        defer { lock.unlock() }
        return try loadRecordsUnlocked()
    }

    public func append(_ record: ConversionRecord) throws {
        lock.lock()
        defer { lock.unlock() }

        var records = try loadRecordsUnlocked()
        records.insert(record, at: 0)
        if records.count > 100 {
            records = Array(records.prefix(100))
        }
        try saveRecordsUnlocked(records)
    }

    public func delete(id: UUID) throws {
        lock.lock()
        defer { lock.unlock() }

        var records = try loadRecordsUnlocked()
        records.removeAll { $0.id == id }
        try saveRecordsUnlocked(records)
    }

    public func loadPronunciationRules() -> [PronunciationRule] {
        lock.lock()
        defer { lock.unlock() }
        return loadPronunciationRulesUnlocked()
    }

    public func savePronunciationRules(_ rules: [PronunciationRule]) throws {
        lock.lock()
        defer { lock.unlock() }

        try Self.ensurePrivateDirectory(baseDirectory)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(rules)
        try Self.writePrivateFile(data, to: rulesFileURL)
    }

    public func loadCustomPresets() -> [CustomVoicePreset] {
        lock.lock()
        defer { lock.unlock() }
        return loadCustomPresetsUnlocked()
    }

    public func saveCustomPresets(_ presets: [CustomVoicePreset]) throws {
        lock.lock()
        defer { lock.unlock() }

        try Self.ensurePrivateDirectory(baseDirectory)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(presets)
        try Self.writePrivateFile(data, to: presetsFileURL)
    }

    // MARK: - Privacy: Data Portability (JSON Export) & Permanent Local Deletion

    public func exportAllUserDataJSONData() throws -> Data {
        lock.lock()
        defer { lock.unlock() }

        let records = try loadRecordsUnlocked()
        let rules = loadPronunciationRulesUnlocked()
        let presets = loadCustomPresetsUnlocked()
        let takesDir = baseDirectory.appendingPathComponent("Takes", isDirectory: true)
        let takeNames = ((try? FileManager.default.contentsOfDirectory(atPath: takesDir.path)) ?? []).sorted()

        let bundle = LocalDataExportBundle(
            exportedAt: Date(),
            appName: ComplianceInfo.appName,
            policyVersion: ComplianceInfo.policyVersion,
            conversionHistory: records,
            pronunciationRules: rules,
            customPresets: presets,
            recoveryProjects: try readDrafts(),
            savedTakeFilenames: takeNames
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(bundle)
    }

    @discardableResult
    public func exportAllUserDataJSON(to destinationURL: URL) throws -> URL {
        let data = try exportAllUserDataJSONData()
        try Self.writePrivateFile(data, to: destinationURL)
        return destinationURL
    }

    /// Permanently deletes all local user data managed by Script Reader Studio
    /// (history, custom rules, custom presets, saved Takes, and app-owned temp audio).
    @discardableResult
    public func deleteAllLocalData() throws -> DataDeletionSummary {
        lock.lock()
        defer { lock.unlock() }

        let fm = FileManager.default
        try clearDrafts()
        try clearPreviews()
        let removedHistory = removeIfExists(historyFileURL)
        let removedRules = removeIfExists(rulesFileURL)
        let removedPresets = removeIfExists(presetsFileURL)

        var removedTakes = 0
        let takesDir = baseDirectory.appendingPathComponent("Takes", isDirectory: true)
        if let files = try? fm.contentsOfDirectory(at: takesDir, includingPropertiesForKeys: nil) {
            for file in files {
                if (try? fm.removeItem(at: file)) != nil {
                    removedTakes += 1
                }
            }
        }

        let removedTemps = cleanupTemporaryFilesUnlocked(olderThanSeconds: nil)

        return DataDeletionSummary(
            removedHistoryFile: removedHistory,
            removedRulesFile: removedRules,
            removedPresetsFile: removedPresets,
            removedTakeFilesCount: removedTakes,
            removedTempFilesCount: removedTemps
        )
    }

    /// Cleans app-created temporary audio files in the system temp directory.
    /// Pass `olderThanSeconds: nil` to clear all matching app temp files immediately.
    @discardableResult
    public func cleanupTemporaryFiles(olderThanSeconds: TimeInterval? = 86_400) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return cleanupTemporaryFilesUnlocked(olderThanSeconds: olderThanSeconds)
    }

    // MARK: - Private Helpers

    private func loadRecordsUnlocked() throws -> [ConversionRecord] {
        guard FileManager.default.fileExists(atPath: historyFileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: historyFileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([ConversionRecord].self, from: data)
    }

    private func saveRecordsUnlocked(_ records: [ConversionRecord]) throws {
        try Self.ensurePrivateDirectory(baseDirectory)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(records)
        try Self.writePrivateFile(data, to: historyFileURL)
    }

    private func loadPronunciationRulesUnlocked() -> [PronunciationRule] {
        guard FileManager.default.fileExists(atPath: rulesFileURL.path),
              let data = try? Data(contentsOf: rulesFileURL),
              let decoded = try? JSONDecoder().decode([PronunciationRule].self, from: data) else {
            return PronunciationRule.defaultASHRules
        }
        return decoded
    }

    private func loadCustomPresetsUnlocked() -> [CustomVoicePreset] {
        guard FileManager.default.fileExists(atPath: presetsFileURL.path),
              let data = try? Data(contentsOf: presetsFileURL),
              let decoded = try? JSONDecoder().decode([CustomVoicePreset].self, from: data) else {
            return []
        }
        return decoded
    }

    private func removeIfExists(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    private func cleanupTemporaryFilesUnlocked(olderThanSeconds: TimeInterval?) -> Int {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory
        let prefixes = ["ScriptReader_", "kokoro_", "VoiceChanger_", "sr_preview_", "sr_take_"]
        let now = Date()
        var removed = 0

        guard let items = try? fm.contentsOfDirectory(
            at: tempDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }

        for item in items {
            let name = item.lastPathComponent
            guard prefixes.contains(where: { name.hasPrefix($0) }) else { continue }
            if let threshold = olderThanSeconds {
                let values = try? item.resourceValues(forKeys: [.contentModificationDateKey])
                if let modDate = values?.contentModificationDate,
                   now.timeIntervalSince(modDate) < threshold {
                    continue
                }
            }
            if (try? fm.removeItem(at: item)) != nil {
                removed += 1
            }
        }
        return removed
    }

    private static func ensurePrivateDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private static func writePrivateFile(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
