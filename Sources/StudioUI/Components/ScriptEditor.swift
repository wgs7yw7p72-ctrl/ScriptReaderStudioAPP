import CoreModels
import SwiftUI

final class LineGutter: NSRulerView {
    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let view = clientView as? NSTextView, let layout = view.layoutManager,
            let container = view.textContainer
        else { return }
        let range = layout.glyphRange(forBoundingRect: view.visibleRect, in: container)
        guard range.length > 0 else { return }
        let string = view.string as NSString
        let first = layout.characterIndexForGlyph(at: range.location)
        var line = string.substring(to: first).filter { $0 == "\n" }.count + 1
        layout.enumerateLineFragments(forGlyphRange: range) { fragment, _, _, glyphs, _ in
            let i = layout.characterIndexForGlyph(at: glyphs.location)
            guard i == 0 || string.character(at: i - 1) == 10 else { return }
            let y = fragment.minY + view.textContainerInset.height - view.visibleRect.minY
            ("\(line)" as NSString).draw(
                at: NSPoint(x: 4, y: y),
                withAttributes: [
                    .foregroundColor: NSColor.secondaryLabelColor,
                    .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular),
                ])
            line += 1
        }
    }
}

struct ScriptEditor: NSViewRepresentable {
    @ObservedObject var vm: ScriptReaderViewModel
    @AppStorage("fontSize") var size = 16.0
    @AppStorage("lineNumbers") var numbers = false
    @AppStorage("cueColor") var color = true

    func makeCoordinator() -> Coordinator { Coordinator(vm) }
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let view = scroll.documentView as! NSTextView
        view.isRichText = false
        view.allowsUndo = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.usesFindBar = true
        view.isIncrementalSearchingEnabled = true
        view.textContainerInset = NSSize(width: 16, height: 16)
        view.setAccessibilityLabel("Narration script")
        view.delegate = context.coordinator
        vm.editor = view
        let ruler = LineGutter(scrollView: scroll, orientation: .verticalRuler)
        ruler.clientView = view
        ruler.ruleThickness = 44
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        let doubleClick = NSClickGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.editCue(_:)))
        doubleClick.numberOfClicksRequired = 2
        doubleClick.delaysPrimaryMouseButtonEvents = false
        view.addGestureRecognizer(doubleClick)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        if view.string != vm.scriptText { view.string = vm.scriptText }
        if view.font?.pointSize != CGFloat(size) { view.font = .systemFont(ofSize: size) }
        scroll.rulersVisible = numbers
        scroll.verticalRulerView?.needsDisplay = true
        let coordinator = context.coordinator
        if coordinator.last != view.string || coordinator.color != color {
            coordinator.last = view.string
            coordinator.color = color
            let range = NSRange(location: 0, length: (view.string as NSString).length)
            view.layoutManager?.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
            if color {
                for match in Coordinator.cues.matches(in: view.string, range: range) {
                    view.layoutManager?.addTemporaryAttribute(
                        .foregroundColor, value: NSColor.controlAccentColor, forCharacterRange: match.range)
                }
            }
        }
    }
    @MainActor final class Coordinator: NSObject, NSTextViewDelegate {
        let vm: ScriptReaderViewModel
        var last = ""
        var color = false
        static let cues = try! NSRegularExpression(pattern: #"\[[^\]\n]+\]"#)
        init(_ vm: ScriptReaderViewModel) { self.vm = vm }
        func textDidChange(_ notification: Notification) {
            if let view = notification.object as? NSTextView { vm.scriptText = view.string }
        }
        @objc func editCue(_ gesture: NSClickGestureRecognizer) {
            guard let view = gesture.view as? NSTextView else { return }
            let index = view.characterIndexForInsertion(at: gesture.location(in: view))
            let text = view.string as NSString
            guard
                let match = Self.cues.matches(in: view.string, range: NSRange(location: 0, length: text.length))
                    .first(where: { NSLocationInRange(index, $0.range) })
            else { return }
            let alert = NSAlert()
            alert.messageText = "Edit cue"
            let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
            input.stringValue = text.substring(with: match.range)
            alert.accessoryView = input
            alert.addButton(withTitle: "Update")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() == .alertFirstButtonReturn {
                view.insertText(input.stringValue, replacementRange: match.range)
            }
        }
    }
}

struct DictionarySheet: View {
    @ObservedObject var vm: ScriptReaderViewModel
    @State var rules: [PronunciationRule]
    @State private var search = ""
    @State private var lines = ""
    @State private var plain = false
    @State private var notice = ""
    @State private var incoming: [PronunciationRule]?
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Pronunciation dictionary").font(.title2.bold())
                Spacer()
                Button(plain ? "Review table" : "Plain text") {
                    if plain {
                        let parsed = PronunciationRule.parseLines(lines)
                        let count = lines.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter
                        { !$0.isEmpty && !$0.hasPrefix("#") }.count
                        guard parsed.count == count else {
                            notice = "Use Written term = Spoken form on each line."
                            return
                        }
                        rules = parsed.map { item in
                            var result = item
                            result.disabled = rules.first { $0.written == item.written }?.disabled
                            return result
                        }
                    } else {
                        lines = PronunciationRule.formatLines(rules)
                    }
                    plain.toggle()
                }
            }
            if plain {
                TextEditor(text: $lines).font(.body.monospaced())
            } else {
                TextField("Search written or spoken terms", text: $search)
                List {
                    ForEach($rules) { $rule in
                        if search.isEmpty || (rule.written + " " + rule.spoken).localizedCaseInsensitiveContains(search)
                        {
                            HStack {
                                Toggle(
                                    "Enabled",
                                    isOn: Binding(get: { rule.disabled != true }, set: { rule.disabled = !$0 })
                                ).labelsHidden()
                                TextField("Written term", text: $rule.written)
                                TextField("Spoken form", text: $rule.spoken)
                                if let original = PronunciationRule.defaultASHRules.first(where: {
                                    $0.written == rule.written
                                }) {
                                    Button("Reset") {
                                        rule.spoken = original.spoken
                                        rule.disabled = false
                                    }.help("Built-in rule")
                                } else {
                                    Text("Custom").foregroundStyle(.secondary)
                                }
                                if !rule.written.isEmpty && vm.scriptText.contains(rule.written) {
                                    Image(systemName: "doc.text").help("Found in script")
                                }
                                Button("Listen") { vm.auditionText(rule.spoken) }
                                Button(role: .destructive) {
                                    rules.removeAll { $0.id == rule.id }
                                } label: {
                                    Label("Delete rule", systemImage: "trash").labelStyle(.iconOnly)
                                }
                            }
                        }
                    }
                }
                HStack {
                    Button("Add rule") {
                        search = ""
                        rules.insert(PronunciationRule(written: "", spoken: ""), at: 0)
                    }
                    Button("Restore defaults") { incoming = PronunciationRule.defaultASHRules }
                    Button("Import JSON…") {
                        let panel = NSOpenPanel()
                        panel.allowedContentTypes = [.json]
                        guard panel.runModal() == .OK, let url = panel.url else { return }
                        do {
                            let items = try JSONDecoder().decode([PronunciationRule].self, from: Data(contentsOf: url))
                            guard StudioProject.validRules(items) else { throw CocoaError(.fileReadCorruptFile) }
                            incoming = items
                        } catch { notice = error.localizedDescription }
                    }
                    Button("Export saved JSON…") { vm.exportPronunciationRulesJSON() }
                }
            }
            if let incoming {
                Text(
                    "Replace \(rules.count) draft rules with \(incoming.count)? \(incoming.prefix(3).map(\.written).joined(separator: ", "))"
                )
                HStack {
                    Button("Review replacement") {
                        rules = incoming
                        search = ""
                        self.incoming = nil
                    }
                    Button("Keep current") { self.incoming = nil }
                }
            }
            HStack {
                Text(StudioProject.validRules(rules) ? notice : "Check blank fields and duplicate terms.")
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save rules") {
                    if vm.savePronunciationRules(rules) { dismiss() } else { notice = vm.statusText }
                }.disabled(plain || incoming != nil || !StudioProject.validRules(rules)).keyboardShortcut(
                    .defaultAction)
            }
        }.padding(20).frame(width: 720, height: 510)
    }
}
