import AVFoundation
import AudioEngine
import CoreModels
import SwiftUI
import UniformTypeIdentifiers

enum ReaderPanel: String, Identifiable {
    case voices, sections, queue, export
    var id: String { rawValue }
}

struct OpenScript: Identifiable {
    let id = UUID()
    let file: ProjectFile
    let url: URL?
    var title: String { url?.deletingPathExtension().lastPathComponent ?? String(file.current.text.prefix(28)) }
}

@MainActor
func exportDestination(_ title: String, _ format: ExportFormat) -> URL? {
    let panel = NSSavePanel()
    panel.allowedContentTypes = [format == .wav ? .wav : .mpeg4Audio]
    panel.nameFieldStringValue = "\(title.replacingOccurrences(of: "/", with: "-")).\(format.rawValue)"
    if let path = UserDefaults.standard.string(forKey: "lastOutput") { panel.directoryURL = URL(fileURLWithPath: path) }
    guard panel.runModal() == .OK, let url = panel.url else { return nil }
    UserDefaults.standard.set(url.deletingLastPathComponent().path, forKey: "lastOutput")
    return url
}

extension ScriptReaderViewModel {
    var title: String { documentURL?.deletingPathExtension().lastPathComponent ?? "Untitled Script" }
    var project: StudioProject {
        StudioProject(
            text: scriptText, voice: selectedVoiceID, parameters: params, preset: selectedPreset,
            format: exportFormat, loudness: loudnessTarget, rules: pronunciationRules, reference: reference)
    }
    var activeFile: ProjectFile { ProjectFile(project, versions: versions) }
    var selection: String {
        guard let editor, let range = Range(editor.selectedRange(), in: scriptText) else { return "" }
        return String(scriptText[range])
    }
    func replaceScript(_ text: String) {
        guard let editor else {
            scriptText = text
            return
        }
        editor.window?.makeFirstResponder(editor)
        editor.breakUndoCoalescing()
        editor.insertText(text, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        editor.breakUndoCoalescing()
    }
    func insertAtSelection(_ tag: String) {
        guard let editor else {
            scriptText += " \(tag) "
            return
        }
        let range = editor.selectedRange()
        let value = tag == "*key point*" && !selection.isEmpty ? "*\(selection)*" : tag
        editor.window?.makeFirstResponder(editor)
        let current = editor.string as NSString
        let left = range.location > 0 && current.substring(to: range.location).last?.isWhitespace == false ? " " : ""
        let right =
            NSMaxRange(range) == current.length
                || current.substring(from: NSMaxRange(range)).first?.isWhitespace == false ? " " : ""
        editor.insertText(left + value + right, replacementRange: range)
    }
    func locate(_ index: Int) {
        guard let range = sourceRange(index), let editor else { return }
        editor.setSelectedRange(range)
        editor.scrollRangeToVisible(range)
    }

    func assignSpeaker(_ name: String, to index: Int) {
        guard let range = sourceRange(index), let editor else {
            statusText = "Select the line in the editor and insert a voice cue."
            return
        }
        let before = (scriptText as NSString).substring(to: range.location)
        let existing = before.range(of: #"(?i)\[voice[:\s]+[^\]]+\]\s*(?=(?:\[(?:tone|rate)[:\s]+[^\]]+\]\s*)*$)"#, options: .regularExpression)
        let replace = existing.map { NSRange($0, in: before) } ?? NSRange(location: range.location, length: 0)
        editor.insertText("[voice: \(name)] ", replacementRange: replace)
    }

    func sourceRange(_ index: Int) -> NSRange? {
        guard parsedSegments.indices.contains(index) else { return nil }
        let source = scriptText as NSString
        var next = 0
        for segment in parsedSegments.prefix(index + 1) {
            let range = source.range(
                of: segment.display, options: [], range: NSRange(location: next, length: source.length - next))
            if range.location == NSNotFound { continue }
            next = NSMaxRange(range)
            if segment.index == index { return range }
        }
        return nil
    }
    func invalidateAudio() {
        if isPlaying || isMasteredPreviewPlaying || (isExporting && operation != "Exporting narration") {
            stopPlayback()
            statusText = "Settings or script changed. Play again to refresh."
        }
        sectionAudio = nil
        captions = []
        scheduleRecovery()
    }
    func scheduleRecovery() {
        draftTask?.cancel()
        guard UserDefaults.standard.bool(forKey: "recoverDrafts") else { return }
        draftTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 750_000_000)
            if !Task.isCancelled { self?.saveDrafts() }
        }
    }
    public func saveDrafts() {
        guard UserDefaults.standard.bool(forKey: "recoverDrafts") else { return }
        do { try historyStore.saveDrafts([activeFile] + otherDocuments.map(\.file)) } catch {
            statusText = "Recovery failed. \(error.localizedDescription)"
        }
    }
    func recoverDrafts() {
        guard UserDefaults.standard.bool(forKey: "recoverDrafts") else { return }
        do {
            guard let drafts = try historyStore.readDrafts(), let first = drafts.first else { return }
            otherDocuments = drafts.dropFirst().map { OpenScript(file: $0, url: nil) }
            activate(first, url: nil)
            statusText = "Recovered \(drafts.count) local drafts"
        } catch {
            UserDefaults.standard.set(false, forKey: "recoverDrafts")
            statusText = "Recovery paused. \(error.localizedDescription)"
        }
    }
    func activate(_ file: ProjectFile, url: URL?) {
        stopPlayback()
        statusText = "Ready"
        let value = file.current
        documentURL = url
        versions = file.versions
        reference = value.reference
        params = value.parameters
        selectedPreset = value.preset
        exportFormat = value.format
        loudnessTarget = value.loudness
        pronunciationRules = value.rules
        scriptText = value.text
        if let editor {
            editor.string = file.current.text
            editor.undoManager?.removeAllActions()
        }
        if systemVoices.contains(where: { $0.id == value.voice }) {
            selectedVoiceID = value.voice
        } else {
            statusText = "Saved voice unavailable. Choose a replacement before export."
        }
    }
    func switchTo(_ item: OpenScript) {
        otherDocuments.removeAll { $0.id == item.id }
        otherDocuments.insert(OpenScript(file: activeFile, url: documentURL), at: 0)
        activate(item.file, url: item.url)
    }
    func newScript(_ text: String = "") {
        var value = project
        value.text = text
        value.reference = nil
        switchTo(OpenScript(file: ProjectFile(value), url: nil))
    }
    public func openDocument(_ url: URL) {
        if url == documentURL { return }
        if let tab = otherDocuments.first(where: { $0.url == url }) {
            switchTo(tab)
            return
        }
        do {
            let file: ProjectFile
            if ["srstudio", "json"].contains(url.pathExtension.lowercased()) {
                file = try ProjectFile.read(Data(contentsOf: url))
            } else {
                var value = project
                value.text = try BatchExportQueue.readScriptText(from: url)
                value.reference = url.lastPathComponent
                file = ProjectFile(value)
            }
            switchTo(OpenScript(file: file, url: url))
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch { statusText = "Could not open \(url.lastPathComponent). \(error.localizedDescription)" }
    }
    public func saveProject(asNew: Bool = false) {
        var destination = documentURL
        if asNew || destination?.pathExtension != "srstudio" {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "\(title).srstudio"
            panel.allowedContentTypes = [UTType(filenameExtension: "srstudio") ?? .data]
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }
        guard let url = destination else { return }
        guard url.pathExtension.lowercased() == "srstudio", !otherDocuments.contains(where: { $0.url == url }) else {
            statusText = "Choose an .srstudio file that is not open in another tab."
            return
        }
        do {
            try project.validate()
            var file = activeFile
            if versions.first?.project != project { file.versions.insert(Revision(project), at: 0) }
            file.versions = Array(file.versions.prefix(20))
            try JSONEncoder().encode(file).write(to: url, options: .atomic)
            versions = file.versions
            documentURL = url
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            statusText = "Saved \(url.lastPathComponent)"
            saveDrafts()
        } catch { statusText = "Save failed. \(error.localizedDescription)" }
    }
    func playFile(_ url: URL) {
        stopPlayback()
        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.delegate = self
            guard player.play() else { throw CocoaError(.fileReadUnknown) }
            masteredPlayer = player
            isPlaying = true
            statusText = "Playing rendered audio"
        } catch { statusText = error.localizedDescription }
    }
    func renderSections(_ index: Int? = nil) {
        stopPlayback()
        isExporting = true
        operation = "Rendering sections"
        let value = project
        let segments = parsedSegments
        neuralPlayTask = Task {
            defer { if !Task.isCancelled { isExporting = false } }
            do {
                let result = try await renderer.render(
                    segments, voice: value.voice, params: value.parameters,
                    regenerate: index
                ) { fraction in
                    Task { @MainActor in self.progress = fraction }
                }
                try Task.checkCancellation()
                sectionAudio = result.0
                captions = result.1
                statusText = "Timed narration ready · \(result.1.count) sections"
            } catch { if !Task.isCancelled { statusText = error.localizedDescription } }
        }
    }
    func saveSubtitles(_ vtt: Bool) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = title + (vtt ? ".vtt" : ".srt")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Caption.subtitles(captions, webVTT: vtt).write(to: url, atomically: true, encoding: .utf8) } catch {
            statusText = error.localizedDescription
        }
    }
    func useVoice(_ voice: VoiceProfile) {
        selectedVoiceID = voice.id
        recentVoices = [voice.id] + recentVoices.filter { $0 != voice.id }.prefix(4)
    }
    func audition(_ voice: VoiceProfile, text: String) {
        auditionText(text, with: voice)
    }
}
