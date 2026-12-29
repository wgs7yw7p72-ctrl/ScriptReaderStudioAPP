import Foundation
import AppKit
import CoreModels

public struct BatchExportItemResult: Sendable {
    public let sourceURL: URL
    public let outputURL: URL?
    public let errorMessage: String?

    public var succeeded: Bool { outputURL != nil && errorMessage == nil }
}

/// Sequential batch script-to-audio exporter for .txt, .md, and .rtf files (WP-1C).
public struct BatchExportQueue: Sendable {
    private let parser = ScriptParser()
    private let tts = SystemTTSSynthesizer()
    private let exporter = AudioExporter()

    public init() {}

    public func exportBatch(
        scriptURLs: [URL],
        outputDirectory: URL,
        voiceID: String,
        params: SpeechParameters,
        pronunciationRules: [PronunciationRule],
        format: ExportFormat,
        loudnessTarget: LoudnessTarget = .off,
        fileProgress: @escaping @Sendable (Int, Double) -> Void = { _,_ in },
        onResult: @escaping @Sendable (BatchExportItemResult) -> Void = { _ in },
        onProgress: @escaping @Sendable (Int, Int, String) -> Void
    ) async -> [BatchExportItemResult] {
        var results: [BatchExportItemResult] = []
        let rules = params.usePronunciationRules ? pronunciationRules : []

        for (index, url) in scriptURLs.enumerated() {
            if Task.isCancelled { break }
            defer { if let last = results.last, last.sourceURL == url { onResult(last) } }
            let name = url.lastPathComponent
            onProgress(index, scriptURLs.count, name)

            do {
                let text = try Self.readScriptText(from: url)
                let segments = parser.parse(
                    text,
                    defaultSentencePauseMs: params.sentencePauseMs,
                    defaultParagraphPauseMs: params.paragraphPauseMs,
                    pronunciationRules: rules
                )
                guard !segments.isEmpty else {
                    results.append(BatchExportItemResult(sourceURL: url, outputURL: nil, errorMessage: "Empty script"))
                    continue
                }

                let baseName = url.deletingPathExtension().lastPathComponent
                var finalURL = outputDirectory.appendingPathComponent("\(baseName).\(format.rawValue)")
                var suffix = 2
                while FileManager.default.fileExists(atPath: finalURL.path) {
                    finalURL = outputDirectory.appendingPathComponent("\(baseName) \(suffix).\(format.rawValue)")
                    suffix += 1
                }

                if loudnessTarget == .off {
                    _ = try await tts.renderToFile(
                        segments: segments,
                        voiceID: voiceID,
                        params: params,
                        outputURL: finalURL,
                        format: format
                    ) { fileProgress(index, $0) }
                } else {
                    let tempWav = FileManager.default.temporaryDirectory
                        .appendingPathComponent("BatchRaw_\(UUID().uuidString).wav")
                    defer { try? FileManager.default.removeItem(at: tempWav) }
                    _ = try await tts.renderToFile(
                        segments: segments,
                        voiceID: voiceID,
                        params: params,
                        outputURL: tempWav,
                        format: .wav
                    ) { fileProgress(index, $0 * 0.85) }
                    _ = try await exporter.export(
                        sourceURL: tempWav,
                        to: finalURL,
                        format: format,
                        loudnessTarget: loudnessTarget
                    )
                }

                results.append(BatchExportItemResult(sourceURL: url, outputURL: finalURL, errorMessage: nil))
            } catch {
                if Task.isCancelled { break }
                results.append(BatchExportItemResult(sourceURL: url, outputURL: nil, errorMessage: error.localizedDescription))
            }
        }

        onProgress(results.count, scriptURLs.count, Task.isCancelled ? "Cancelled" : "Done")
        return results
    }

    public static func readScriptText(from url: URL) throws -> String {
        if url.pathExtension.lowercased() == "rtf" {
            let attr = try NSAttributedString(
                url: url,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            )
            return attr.string
        }
        return try String(contentsOf: url, encoding: .utf8)
    }
}
