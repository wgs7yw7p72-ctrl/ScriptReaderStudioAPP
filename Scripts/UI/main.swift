import AppKit
import AudioEngine
import AVFoundation
import CoreModels
import Services
import SwiftUI

@testable import StudioUI

let app = NSApplication.shared
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StudioUI-" + UUID().uuidString)
print("Temporary renders:", dir.path)
UserDefaults.standard.register(defaults: ["startupTab": "Script Reader", "recoverDrafts": false])
let state = AppState(historyStore: HistoryStore(baseDirectory: dir.appendingPathComponent("store")))
let vm = state.scriptReaderVM
@MainActor func capture<V: View>(_ view: V, _ name: String, _ width: Int, _ height: Int) {
    let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered,
        defer: false)
    window.contentView = host
    window.appearance = NSAppearance(named: name.contains("dark") ? .darkAqua : .aqua)
    window.setContentSize(NSSize(width: width, height: height))
    window.layoutIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.45))
    let bounds = host.bounds
    print(name, bounds, host.fittingSize)
    if let bitmap = host.bitmapImageRepForCachingDisplay(in: bounds) {
        host.cacheDisplay(in: bounds, to: bitmap)
        try! bitmap.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name + ".png"))
    }
    if name == "reader" {
        @MainActor func search(_ v: NSView) -> NSTextView? {
            if let t = v as? NSTextView, t.isEditable { return t }
            return v.subviews.compactMap(search).first
        }
        guard let editor = search(host) else { preconditionFailure("No script editor") }
        do {
            editor.setSelectedRange(NSRange(location: 7, length: 0))
            let old = vm.scriptText
            vm.insertTag("[pause 1s]")
            precondition(vm.scriptText.hasPrefix("Welcome [pause 1s] "))
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            vm.clearScript()
            precondition(vm.scriptText.isEmpty)
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            print("undo", editor.undoManager?.canUndo as Any)
            editor.undoManager?.undo()
            precondition(vm.scriptText.contains("[pause 1s]"))
            vm.scriptText = "Hello. Second sentence."
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            vm.assignSpeaker("Bella", to: 1)
            precondition(vm.parsedSegments.last?.voiceNameOverride == "Bella")
            vm.assignSpeaker("default", to: 1)
            precondition(vm.parsedSegments.last?.voiceNameOverride == nil)
            vm.scriptText = "[tone: broken] Try again."
            precondition(!vm.cueWarnings.isEmpty)
            vm.scriptText = old
            print("Editor insertion and undo passed")
        }
    }
    window.orderOut(nil)
}
capture(RootStudioView(appState: state), "reader", 1080, 720)
capture(RootStudioView(appState: state), "readerdark", 920, 650)
vm.showCuePreview = true
capture(RootStudioView(appState: state), "cues", 920, 650)
state.selectedTab = .voiceChanger
capture(RootStudioView(appState: state), "changer", 1080, 720)
capture(RootStudioView(appState: state), "changerdark", 920, 650)
let wav = dir.appendingPathComponent("Example.wav")
let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 120000)!
buffer.frameLength = buffer.frameCapacity
for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = sin(Float(i) * 0.03) * 0.3 }
try AVAudioFile(forWriting: wav, settings: format.settings).write(from: buffer)
let changer = state.voiceChangerVM
changer.sourceURL = wav
changer.sourceDisplayName = "Example.wav"
changer.originalPeaks = (0..<220).map { i in Float(abs(sin(Double(i) * 0.15))) }
changer.originalLoudness = .init(peakDBFS: -1, rmsDBFS: -18)
try changer.playbackEngine.load(originalURL: wav, transformedURL: nil)
changer.playbackEngine.seek(to: 0.2)
precondition(abs(changer.playbackEngine.currentTime - 1) < 0.01)
changer.playbackEngine.isRegionLoopEnabled = true
changer.playbackEngine.loopStartFraction = 0.2
changer.playbackEngine.loopEndFraction = 0.75
capture(RootStudioView(appState: state), "waveform", 920, 650)
changer.trimToLoopRegion()
let timeout = Date().addingTimeInterval(5)
while changer.isProcessing && Date() < timeout { RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
precondition(changer.canUndoTrim && changer.sourceURL != wav)
changer.undoTrim()
RunLoop.current.run(until: Date().addingTimeInterval(0.4))
precondition(changer.sourceURL == wav)
print("Seek, trim and undo passed")
capture(SettingsSheetView(appState: state), "prefs", 590, 596)
capture(ReaderPanelView(vm: vm, panel: .voices), "library", 680, 520)
capture(ReaderPanelView(vm: vm, panel: .sections), "sections", 680, 520)
capture(ReaderPanelView(vm: vm, panel: .export), "export", 680, 520)
capture(DictionarySheet(vm: vm, rules: vm.pronunciationRules), "rules", 720, 510)
vm.newScript("Hello there.\n\nHello again.")
vm.newScript("New.")
precondition(vm.otherDocuments.first?.file.current.text == "Hello there.\n\nHello again.")
vm.switchTo(vm.otherDocuments[0])
vm.documentURL = dir.appendingPathComponent("Sample.srstudio")
vm.saveProject()
vm.scriptText += " More."
vm.saveProject()
let saved = try! ProjectFile.read(Data(contentsOf: vm.documentURL!))
precondition(saved.versions.count == 2 && saved.current.text.hasSuffix(" More."))
vm.renderSections()
vm.stopPlayback()
precondition(!vm.isExporting)
print("Project, revision, tab, cancellation checks passed")
