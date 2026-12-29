import AVFoundation
import AudioEngine
import CoreModels
import SwiftUI

struct ReaderTools: View {
    @ObservedObject var vm: ScriptReaderViewModel
    @Binding var focus: Bool
    @AppStorage("fontSize") var size = 16.0
    @AppStorage("lineNumbers") var numbers = false
    @AppStorage("cueColor") var color = true
    @AppStorage("playKey") var key = "p"
    @AppStorage("exportKey") var exportKey = "e"
    var body: some View {
        HStack {
            Menu {
                Button("New script") { vm.newScript() }.keyboardShortcut("n")
                Button("Open…") { vm.openScriptFile() }
                Menu("Recent scripts") {
                    ForEach(NSDocumentController.shared.recentDocumentURLs, id: \.self) { url in
                        Button(url.lastPathComponent) { vm.openDocument(url) }
                    }
                    Button("Clear list") { NSDocumentController.shared.clearRecentDocuments(nil) }
                }
                Button("Save project") { vm.saveProject() }
                Button("Save project as…") { vm.saveProject(asNew: true) }
                Button("Save text…") {
                    let panel = NSSavePanel()
                    panel.nameFieldStringValue = vm.title + ".txt"
                    if panel.runModal() == .OK, let url = panel.url {
                        do { try vm.scriptText.write(to: url, atomically: true, encoding: .utf8) } catch {
                            vm.statusText = error.localizedDescription
                        }
                    }
                }
                Menu("Templates") {
                    Button("Training introduction") {
                        vm.newScript(
                            "[tone: warm] Welcome to today's training. [pause 1.0s]\n\nBy the end of this module, you will be able to…"
                        )
                    }
                    Button("Guided demonstration") {
                        vm.newScript(
                            "Follow along with this example. [pause 1.5s]\n\n[rate: 0.85] Step one. [pause 1s]\n\n[rate: 1.0] Let's review."
                        )
                    }
                    Button("Closing") {
                        vm.newScript("Let's recap the key points. [pause 1s]\n\nThank you for completing this module.")
                    }
                    Button("Studio introduction") { vm.newScript(SampleScripts.ashTraining) }
                }
                Menu("Saved versions") {
                    ForEach(vm.versions) { version in
                        Button(version.saved.formatted(date: .abbreviated, time: .standard)) {
                            vm.switchTo(OpenScript(file: ProjectFile(version.project), url: nil))
                        }
                    }
                }.disabled(vm.versions.isEmpty)
                Divider()
                Button("Paste entire script") { vm.pasteScriptFromClipboard() }
                Button("Copy script") { vm.copyScriptToClipboard() }
                Button("Clear script") { vm.clearScript() }
            } label: {
                Label(vm.title, systemImage: "doc.text").lineLimit(1)
            }
            .menuStyle(.borderlessButton).frame(maxWidth: 195)
            if !vm.otherDocuments.isEmpty {
                Menu("Tabs (\(vm.otherDocuments.count + 1))") {
                    ForEach(vm.otherDocuments) { tab in
                        Button(tab.title.isEmpty ? "Untitled" : tab.title) { vm.switchTo(tab) }
                    }
                    Button("Close current tab…") {
                        let alert = NSAlert()
                        alert.messageText = "Close this script and discard unsaved changes?"
                        alert.addButton(withTitle: "Cancel")
                        alert.addButton(withTitle: "Close")
                        if alert.runModal() == .alertSecondButtonReturn {
                            let tab = vm.otherDocuments.removeFirst()
                            vm.activate(tab.file, url: tab.url)
                        }
                    }
                }.fixedSize()
            }
            Spacer()
            Button("Voices") { vm.panel = .voices }
            Button("Sections") { vm.panel = .sections }
            Menu {
                Button("Find and replace") {
                    guard let editor = vm.editor else { return }
                    editor.window?.makeFirstResponder(editor)
                    let item = NSMenuItem()
                    item.tag = NSTextFinder.Action.showReplaceInterface.rawValue
                    editor.performTextFinderAction(item)
                }.keyboardShortcut("f")
                Button("Read selection") { vm.readSelection(fromCursor: false) }
                Button("Read from cursor") { vm.readSelection(fromCursor: true) }
                Button("Play or pause") { vm.togglePlayPause() }.keyboardShortcut(
                    KeyEquivalent(key.first ?? "p"), modifiers: [.command, .option])
                Button("Review export…") { vm.panel = .export }.keyboardShortcut(
                    KeyEquivalent(exportKey.first ?? "e"), modifiers: [.command, .option])
                Toggle("Line numbers", isOn: $numbers)
                Toggle("Color cues", isOn: $color)
                Button("Larger text") { size = min(36, size + 1) }
                Button("Smaller text") { size = max(12, size - 1) }
                Button("Export queue") { vm.panel = .queue }
            } label: {
                Label("Editor tools", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }.fixedSize()
            Button {
                focus.toggle()
            } label: {
                Label(
                    focus ? "Exit focus" : "Focus",
                    systemImage: focus ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                ).labelStyle(.iconOnly)
            }
        }
    }
}

struct ReaderPanelView: View {
    @ObservedObject var vm: ScriptReaderViewModel
    let panel: ReaderPanel
    @State private var query = ""
    @State private var sample = ""
    @State private var onlyStars = false
    @State private var compare: VoiceProfile?
    @State private var chapter = 0
    @Environment(\.dismiss) var dismiss
    private var voices: [VoiceProfile] {
        let preferred = vm.favorites + vm.recentVoices
        return vm.systemVoices.filter {
            (!onlyStars || vm.favorites.contains($0.id))
                && (query.isEmpty
                    || "\($0.name) \($0.category ?? "") \($0.engine.displayName)".localizedCaseInsensitiveContains(
                        query))
        }.sorted { (preferred.firstIndex(of: $0.id) ?? 999) < (preferred.firstIndex(of: $1.id) ?? 999) }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch panel {
            case .voices: voiceList
            case .sections: sectionList
            case .queue: queue
            case .export:
                ExportOptions(
                    title: vm.title, source: vm.selectedVoice?.name ?? "Narration",
                    seconds: Double(vm.stats.estimatedSeconds), format: $vm.exportFormat, target: $vm.loudnessTarget)
                Toggle("Studio finish", isOn: $vm.params.studioEQEnabled)
                Picker("Finish", selection: $vm.params.masteringProfile) {
                    ForEach(TTSMasteringProfile.allCases) { Text($0.rawValue).tag($0) }
                }.disabled(!vm.params.studioEQEnabled)
                TextField(
                    "Reference or production notes",
                    text: Binding(
                        get: { vm.reference ?? "" },
                        set: {
                            vm.reference = $0
                            vm.saveDrafts()
                        }))
                review
                Button("Choose destination…") {
                    dismiss()
                    vm.exportAudio()
                }.buttonStyle(.borderedProminent)
            }
            Divider()
            HStack {
                Text(vm.statusText).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if vm.isExporting {
                    ProgressView(value: vm.progress).frame(width: 90)
                    Button("Cancel") { vm.stopPlayback() }
                }
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }.padding(20).frame(width: 680, height: 520)
    }
    private var voiceList: some View {
        Group {
            Text("Voice library").font(.title2.bold())
            HStack {
                TextField("Search voice or engine", text: $query)
                Toggle("Favorites", isOn: $onlyStars)
                Button("Refresh") { vm.refreshVoices() }
            }
            TextField("Audition sentence", text: $sample).onAppear {
                sample =
                    vm.selection.isEmpty
                    ? "Welcome to Austin State Hospital. Clear, natural studio narration." : vm.selection
            }
            HStack {
                Button("A · \(vm.selectedVoice?.name ?? "Selected")") { vm.auditionText(sample) }
                if let compare { Button("B · \(compare.name)") { vm.audition(compare, text: sample) } }
                Button("Stop") { vm.stopPlayback() }
            }
            if voices.isEmpty {
                Text("No voices match. Change the search or turn off Favorites.").foregroundStyle(.secondary)
            }
            List(voices) { voice in
                HStack {
                    let favorite = vm.favorites.contains(voice.id)
                    Button {
                        if favorite { vm.favorites.removeAll { $0 == voice.id } } else { vm.favorites.append(voice.id) }
                    } label: {
                        Label(favorite ? "Remove favorite" : "Favorite", systemImage: favorite ? "star.fill" : "star")
                            .labelStyle(.iconOnly)
                    }
                    VStack(alignment: .leading) {
                        Text(voice.name).fontWeight(.medium)
                        Text(
                            (voice.category == "Personal Voice" ? "Personal · playback only" : voice.engine.displayName)
                                + (vm.recentVoices.contains(voice.id) ? " · Recent" : "")
                        ).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Test") {
                        compare = voice
                        vm.audition(voice, text: sample)
                    }
                    Button("Use") {
                        vm.useVoice(voice)
                        dismiss()
                    }
                }
            }
        }
    }
    private var review: some View {
        Group {
            if !vm.cueWarnings.isEmpty {
                Label(vm.cueWarnings.joined(separator: ", "), systemImage: "exclamationmark.triangle").foregroundStyle(
                    .orange)
            }
            Text("Pronunciation review · \(vm.parsedSegments.filter { $0.display != $0.spoken }.count) affected cues")
                .font(.headline)
            if !vm.parsedSegments.contains(where: { $0.display != $0.spoken }) {
                Text(
                    vm.params.usePronunciationRules
                        ? "No dictionary replacements in this script." : "Pronunciation rules are off."
                ).foregroundStyle(.secondary)
                Spacer()
            } else {
                List(vm.parsedSegments.filter { $0.display != $0.spoken }) { item in
                    VStack(alignment: .leading) {
                        Text(item.display)
                        Text(item.spoken).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
    private var sectionList: some View {
        Group {
            Text("Narration sections").font(.title2.bold())
            Text(
                "Choose a narrator from any cue onward. Rebuild to reuse unchanged audio. Captions match the timed WAV."
            ).foregroundStyle(.secondary)
            if !vm.cueWarnings.isEmpty { Text(vm.cueWarnings.joined(separator: ", ")).foregroundStyle(.orange) }
            let starts = vm.parsedSegments.indices.filter { i in
                i == 0 || vm.parsedSegments[i - 1].paragraph != vm.parsedSegments[i].paragraph
            }
            Picker("Jump to paragraph", selection: $chapter) {
                ForEach(starts, id: \.self) { i in
                    Text(String(vm.parsedSegments[i].display.prefix(65))).tag(i)
                }
            }.disabled(starts.isEmpty)
            ScrollViewReader { scroll in
                List(vm.parsedSegments) { item in
                    HStack {
                        Text("\(item.index + 1)").monospacedDigit()
                        VStack(alignment: .leading) {
                            Text(item.display)
                            if item.display != item.spoken { Text(item.spoken).foregroundStyle(.secondary) }
                            Menu(item.voiceNameOverride ?? vm.selectedVoice?.name ?? "Default") {
                                Button("Default narrator") { vm.assignSpeaker("default", to: item.index) }
                                ForEach(
                                    vm.systemVoices.filter {
                                        $0.engine == vm.selectedVoice?.engine && $0.category != "Personal Voice"
                                    }
                                ) { voice in
                                    Button(voice.name) { vm.assignSpeaker(voice.name, to: item.index) }
                                }
                            }.menuStyle(.borderlessButton).help("Change narrator from this cue onward")
                        }
                        Spacer()
                        Button("Edit") {
                            vm.locate(item.index)
                            dismiss()
                        }
                        Button("Regenerate") { vm.renderSections(item.index) }.disabled(vm.isExporting)
                    }.id(item.index)
                }.onChange(of: chapter) { scroll.scrollTo($0, anchor: .top) }
            }
            HStack {
                Button("Build timed audio") { vm.renderSections() }.disabled(vm.isExporting)
                if let url = vm.sectionAudio, !vm.isExporting {
                    Button(vm.isPlaying ? "Stop" : "Play") {
                        if vm.isPlaying { vm.stopPlayback() } else { vm.playFile(url) }
                    }
                    Button("Save WAV…") {
                        guard let destination = exportDestination(vm.title + " Timed", .wav) else { return }
                        Task {
                            do {
                                _ = try await AudioExporter().export(sourceURL: url, to: destination, format: .wav)
                            } catch { vm.statusText = error.localizedDescription }
                        }
                    }
                    Button("SRT…") { vm.saveSubtitles(false) }
                    Button("WebVTT…") { vm.saveSubtitles(true) }
                }
            }
        }
    }
    private var queue: some View {
        Group {
            Text("Batch export").font(.title2.bold())
            ProgressView(value: Double(vm.batchResults.count), total: Double(max(1, vm.batchFiles.count)))
            List(vm.batchFiles, id: \.self) { url in
                HStack {
                    Text(url.lastPathComponent)
                    Spacer()
                    if let item = vm.batchResults.first(where: { $0.sourceURL == url }) {
                        Text(item.errorMessage ?? "Exported")
                        if !item.succeeded { Button("Retry") { vm.runBatch([url]) }.disabled(vm.batchRunning) }
                    } else {
                        if vm.batchRunning && vm.batchFiles.firstIndex(of: url) == vm.batchIndex {
                            ProgressView(value: vm.fileProgress).frame(width: 110)
                            Text("\(Int(vm.fileProgress * 100))%")
                        } else {
                            Text(vm.batchRunning ? "Waiting" : "Cancelled")
                        }
                    }
                }
            }
            HStack {
                if vm.batchRunning {
                    Button("Cancel remaining") { vm.batchTask?.cancel() }
                } else {
                    Button("Choose scripts…") { vm.exportBatchScripts() }
                    let failed = vm.batchFiles.filter { url in
                        !vm.batchResults.contains { $0.sourceURL == url && $0.succeeded }
                    }
                    Button("Retry unfinished") { vm.runBatch(failed) }.disabled(failed.isEmpty)
                }
                if let folder = vm.batchFolder { Button("Show folder") { NSWorkspace.shared.open(folder) } }
            }
        }
    }
}

struct ExportOptions: View {
    let title: String
    let source: String
    let seconds: Double
    @Binding var format: ExportFormat
    @Binding var target: LoudnessTarget
    var body: some View {
        Text("Export \(title)").font(.title2.bold()).lineLimit(1)
        Text(
            "\(source) · About \(Int(seconds)) seconds · ~\(ByteCountFormatter.string(fromByteCount: Int64(seconds * (format == .wav ? 48000 : 16000)), countStyle: .file))"
        )
        Picker("Format", selection: $format) {
            ForEach(ExportFormat.allCases) { Text($0.displayName).tag($0) }
        }.pickerStyle(.segmented)
        Text(
            format == .wav
                ? "Uncompressed audio for editing. Estimate assumes mono 24 kHz PCM."
                : "Smaller file for sharing. Estimate assumes 128 kbps."
        ).foregroundStyle(.secondary)
        Picker("Loudness", selection: $target) { ForEach(LoudnessTarget.allCases) { Text($0.label).tag($0) } }
        if target != .off { Text("Speech normalization uses an RMS approximation.").font(.caption) }
    }
}

extension ScriptReaderViewModel {
    var cueWarnings: [String] {
        let regex = try! NSRegularExpression(pattern: #"\[[^\]\n]*(?:\]|$)"#, options: [.anchorsMatchLines])
        let text = scriptText as NSString
        return regex.matches(in: scriptText, range: NSRange(location: 0, length: text.length)).compactMap {
            let token = text.substring(with: $0.range)
            if token.range(
                of:
                    #"(?i)^\[(pause( +\d+(\.\d+)? *(ms|s)?)?|rate[: ]+(\d+(\.\d+)?|\.\d+)|tone[: ]+(neutral|warm|calm|urgent|emphasis)|voice[: ]+default)\]$"#,
                options: .regularExpression) != nil
            {
                return nil
            }
            if token.lowercased().hasPrefix("[voice:"), token.hasSuffix("]") {
                let name = String(token.dropFirst(7).dropLast()).trimmingCharacters(in: .whitespaces)
                if systemVoices.contains(where: {
                    $0.engine == selectedVoice?.engine && $0.name.localizedCaseInsensitiveContains(name)
                }) {
                    return nil
                }
            }
            return "Check \(token)"
        }
    }
}

struct InspectorHandle: View {
    @Binding var width: Double
    @State private var initial: Double?
    var body: some View {
        Divider().frame(width: 5).contentShape(Rectangle())
            .gesture(
                DragGesture(coordinateSpace: .global).onChanged { drag in
                    if initial == nil { initial = width }
                    width = min(390, max(295, (initial ?? width) - drag.translation.width))
                }.onEnded { _ in initial = nil }
            )
            .onHover { over in if over { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
            .accessibilityLabel("Inspector width")
            .accessibilityAdjustableAction { step in width = min(390, max(295, width + (step == .increment ? 10 : -10)))
            }
    }
}

struct ReaderTimeline: View {
    @ObservedObject var vm: ScriptReaderViewModel
    @State private var position = 0.0
    private func time(_ value: Double) -> String { String(format: "%d:%02d", Int(value) / 60, Int(value) % 60) }
    var body: some View {
        if let player = vm.masteredPlayer, player.duration > 0 {
            HStack {
                Button {
                    player.currentTime = max(0, player.currentTime - 5)
                } label: {
                    Image(systemName: "gobackward.5")
                }.accessibilityLabel("Back five seconds")
                Text(time(position))
                Slider(
                    value: Binding(
                        get: { position },
                        set: {
                            player.currentTime = $0
                            position = $0
                        }), in: 0...player.duration
                ).accessibilityLabel("Narration position")
                Text("−" + time(max(0, player.duration - position)))
                Button {
                    player.currentTime = min(player.duration, player.currentTime + 5)
                } label: {
                    Image(systemName: "goforward.5")
                }.accessibilityLabel("Forward five seconds")
            }.monospacedDigit().onReceive(Timer.publish(every: 0.2, on: .main, in: .common).autoconnect()) { _ in
                position = player.currentTime
                if player.url == vm.sectionAudio,
                    let i = vm.captions.firstIndex(where: { $0.start <= position && $0.end > position }),
                    vm.activeSegmentIndex != i
                {
                    vm.activeSegmentIndex = i
                    vm.locate(i)
                }
            }
        } else if vm.isPlaying || vm.isExporting {
            ProgressView(value: vm.progress)
        } else {
            HStack {
                Text(vm.selectedVoice?.name ?? "Choose a voice").lineLimit(1)
                Spacer()
                Text(String(format: "%.2f×", vm.params.rate / 0.5))
                Text(vm.params.studioEQEnabled ? vm.params.masteringProfile.rawValue : "Raw")
            }.font(.callout).foregroundStyle(.secondary)
        }
    }
}

struct ExportStatus: View {
    let status: String
    let url: URL?
    @State private var report = false
    @State private var summary = "Measuring audio…"
    var body: some View {
        HStack {
            Text(status).lineLimit(2).textSelection(.enabled)
            Spacer()
            if let url {
                Button("Last export") { report = true }.popover(isPresented: $report) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Audio quality report").font(.headline)
                        Text(url.lastPathComponent).lineLimit(2)
                        Text(summary).monospacedDigit().textSelection(.enabled)
                        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }.padding(18).frame(width: 330)
                    .task(id: url) {
                        do {
                            let analyzer = WaveformAnalyzer()
                            let seconds = try await analyzer.durationSeconds(of: url)
                            let metrics = try await analyzer.loudnessMetrics(of: url)
                            summary = String(format: "%.2f seconds\nPeak %.2f dBFS\nRMS %.2f dBFS\n", seconds, metrics.peakDBFS, metrics.rmsDBFS)
                                + (metrics.peakDBFS >= -0.01 ? "Possible clipping at full scale" : "Peak below full scale")
                        } catch { summary = error.localizedDescription }
                    }
                }.controlSize(.small)
            }
        }
    }
}
