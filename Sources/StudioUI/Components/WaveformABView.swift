import SwiftUI
import AudioEngine

public struct WaveformABView: View {
    public let originalPeaks: [Float]
    public let transformedPeaks: [Float]
    public let liveMicPeaks: [Float]
    public let isRecording: Bool
    public let originalLoudness: LoudnessMetrics?
    public let transformedLoudness: LoudnessMetrics?
    @Binding public var zoom: Double
    @Binding public var fadeInMs: Double
    @Binding public var fadeOutMs: Double
    public let canUndoTrim: Bool
    public let onTrimToRegion: () -> Void
    public let onUndoTrim: () -> Void
    @ObservedObject public var playback: ABPlaybackEngine

    public init(
        originalPeaks: [Float],
        transformedPeaks: [Float],
        liveMicPeaks: [Float] = [],
        isRecording: Bool = false,
        originalLoudness: LoudnessMetrics? = nil,
        transformedLoudness: LoudnessMetrics? = nil,
        zoom: Binding<Double>,
        fadeInMs: Binding<Double>,
        fadeOutMs: Binding<Double>,
        canUndoTrim: Bool = false,
        onTrimToRegion: @escaping () -> Void = {},
        onUndoTrim: @escaping () -> Void = {},
        comparing: Bool = false,
        playback: ABPlaybackEngine
    ) {
        self.comparing = comparing
        self.originalPeaks = originalPeaks
        self.transformedPeaks = transformedPeaks
        self.liveMicPeaks = liveMicPeaks
        self.isRecording = isRecording
        self.originalLoudness = originalLoudness
        self.transformedLoudness = transformedLoudness
        self._zoom = zoom
        self._fadeInMs = fadeInMs
        self._fadeOutMs = fadeOutMs
        self.canUndoTrim = canUndoTrim
        self.onTrimToRegion = onTrimToRegion
        self.onUndoTrim = onUndoTrim
        self.playback = playback
    }

    private var activePeaks: [Float] {
        if isRecording {
            return liveMicPeaks
        }
        if playback.activeChannel == .transformed, !transformedPeaks.isEmpty {
            return transformedPeaks
        }
        return originalPeaks
    }

    private var activeLoudness: LoudnessMetrics? {
        if playback.activeChannel == .transformed, transformedLoudness != nil {
            return transformedLoudness
        }
        return originalLoudness
    }

    private var progressFraction: Double {
        guard playback.duration > 0 else { return 0 }
        return max(0, min(1, playback.currentTime / playback.duration))
    }

    var comparing = false
    public var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Picker("Monitor", selection: $playback.activeChannel) {
                    Text(comparing ? "Take A" : "Original").tag(ABChannel.original)
                    Text(comparing ? "Take B" : "Processed").tag(ABChannel.transformed)
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 200)
                .accessibilityLabel("Monitor channel")
                .disabled(originalPeaks.isEmpty || transformedPeaks.isEmpty || isRecording)

                if let loudness = activeLoudness, !isRecording {
                    Text(loudness.formattedSummary)
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(Capsule())
                }

                Spacer()

                Text("\(formatTime(playback.currentTime)) / \(formatTime(playback.duration))")
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            GeometryReader { geo in
                let canvasWidth = max(geo.size.width, geo.size.width * CGFloat(zoom))
                ScrollView(.horizontal, showsIndicators: zoom > 1.01) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color(nsColor: .textBackgroundColor))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(
                                        isRecording ? Color.red.opacity(0.6) : Color.primary.opacity(0.12),
                                        lineWidth: isRecording ? 1.5 : 1
                                    )
                            )

                        if activePeaks.isEmpty {
                            Text(isRecording ? "Listening to microphone..." : "Waveform preview appears here after recording or importing audio")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Canvas { context, size in
                                let count = activePeaks.count
                                guard count > 0 else { return }
                                let usableW = size.width - 16
                                let barWidth = max(2.0, usableW / CGFloat(count))
                                let midY = size.height / 2
                                let playX = 8 + CGFloat(progressFraction) * usableW

                                if playback.isRegionLoopEnabled && !isRecording {
                                    let startX = 8 + CGFloat(playback.loopStartFraction) * usableW
                                    let endX = 8 + CGFloat(playback.loopEndFraction) * usableW
                                    let regionRect = CGRect(
                                        x: min(startX, endX),
                                        y: 4,
                                        width: max(2, abs(endX - startX)),
                                        height: size.height - 8
                                    )
                                    context.fill(Path(roundedRect: regionRect, cornerRadius: 6), with: .color(Color.orange.opacity(0.16)))
                                }

                                for (idx, peak) in activePeaks.enumerated() {
                                    let x = 8 + CGFloat(idx) * barWidth
                                    let height = max(3.0, CGFloat(peak) * (size.height - 20))
                                    let rect = CGRect(
                                        x: x,
                                        y: midY - height / 2,
                                        width: max(1.5, barWidth - 1.5),
                                        height: height
                                    )
                                    if isRecording {
                                        context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(.red.opacity(0.85)))
                                    } else {
                                        let isPlayed = x <= playX
                                        let tint: Color = playback.activeChannel == .transformed ? .accentColor : .teal
                                        let color = isPlayed ? tint : tint.opacity(0.68)
                                        context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
                                    }
                                }

                                if !isRecording {
                                    var playhead = Path()
                                    playhead.move(to: CGPoint(x: playX, y: 6))
                                    playhead.addLine(to: CGPoint(x: playX, y: size.height - 6))
                                    context.stroke(playhead, with: .color(.primary.opacity(0.85)), lineWidth: 1.5)
                                }
                            }
                            .contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { value in
                                        guard !isRecording else { return }
                                        let fraction = (value.location.x - 8) / max(1, canvasWidth - 16)
                                        playback.seek(to: Double(fraction))
                                    }
                            )
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(isRecording ? "Live microphone waveform" : "Audio waveform")
                            .accessibilityValue("\(formatTime(playback.currentTime)) of \(formatTime(playback.duration))")
                            .accessibilityHint("Use the Back 5 seconds or Forward 5 seconds buttons below for single-click seeking")
                        }
                    }
                    .frame(width: canvasWidth, height: max(88, geo.size.height - 26))
                    .overlay(alignment: .top) {
                        if playback.duration > 0 && !isRecording {
                            HStack {
                                ForEach(0...4, id: \.self) { tick in
                                    if tick > 0 { Spacer() }
                                    Text(playback.duration >= 20 ? formatTime(playback.duration * Double(tick) / 4)
                                         : String(format: "%.2fs", playback.duration * Double(tick) / 4)).monospacedDigit()
                                }
                            }.font(.caption).padding(5).background(.bar).allowsHitTesting(false)
                        }
                    }
                }
            }
            .frame(minHeight: 96, idealHeight: 185, maxHeight: .infinity)

            HStack(spacing: 8) {
                Button {
                    playback.togglePlayPause()
                } label: {
                    Label(playback.isPlaying ? "Pause" : "Play", systemImage: playback.isPlaying ? "pause.fill" : "play.fill")
                        .frame(minWidth: 48)
                }
                .buttonStyle(.borderedProminent)
                .disabled((originalPeaks.isEmpty && transformedPeaks.isEmpty) || isRecording)

                Button {
                    playback.stop()
                } label: {
                    Image(systemName: "stop.fill")
                }
                .accessibilityLabel("Stop playback")
                .disabled(!playback.isPlaying && playback.currentTime == 0)

                Button {
                    guard playback.duration > 0 else { return }
                    let target = max(0, playback.currentTime - 5.0) / playback.duration
                    playback.seek(to: target)
                } label: {
                    Image(systemName: "gobackward.5")
                }
                .help("Seek backward 5 seconds")
                .accessibilityLabel("Seek backward 5 seconds")
                .disabled((originalPeaks.isEmpty && transformedPeaks.isEmpty) || isRecording || playback.duration <= 0)

                Button {
                    guard playback.duration > 0 else { return }
                    let target = min(playback.duration, playback.currentTime + 5.0) / playback.duration
                    playback.seek(to: target)
                } label: {
                    Image(systemName: "goforward.5")
                }
                .help("Seek forward 5 seconds")
                .accessibilityLabel("Seek forward 5 seconds")
                .disabled((originalPeaks.isEmpty && transformedPeaks.isEmpty) || isRecording || playback.duration <= 0)

                Toggle(isOn: $playback.isLooping) {
                    Label("Loop", systemImage: "repeat").labelStyle(.iconOnly).help("Loop playback")
                }
                .toggleStyle(.button)
                .disabled((originalPeaks.isEmpty && transformedPeaks.isEmpty) || isRecording)

                Toggle(isOn: $playback.isRegionLoopEnabled) {
                    Label("Trim", systemImage: "scissors").fixedSize()
                }
                .toggleStyle(.button)
                .disabled((originalPeaks.isEmpty && transformedPeaks.isEmpty) || isRecording)

                if canUndoTrim && !isRecording {
                    Button {
                        onUndoTrim()
                    } label: {
                        Label("Undo trim", systemImage: "arrow.uturn.backward").labelStyle(.iconOnly)
                    }
                    .controlSize(.small)
                }

                Spacer()

                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Slider(value: $zoom, in: 1.0...4.0)
                        .frame(minWidth: 44, maxWidth: 76)
                        .accessibilityLabel("Waveform zoom")
                        .accessibilityValue(String(format: "%.1f times", zoom))
                    Text(String(format: "%.1fx", zoom))
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .trailing)
                }
            }

            if playback.isRegionLoopEnabled && !isRecording && playback.duration > 0 {
                let gap = min(0.02, 0.05 / playback.duration)
                VStack(spacing: 8) {
                    HStack {
                        Text("Start (s)")
                        preciseTime("Start", $playback.loopStartFraction, 0...max(0,playback.loopEndFraction - gap))
                        Text("End (s)")
                        preciseTime("End", $playback.loopEndFraction, min(1,playback.loopStartFraction + gap)...1)
                    }
                    HStack(spacing: 8) {
                        Text("A: \(formatTime(playback.loopStartFraction * playback.duration))")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.orange)
                            .frame(width: 48, alignment: .leading)
                        Button("−") {
                            playback.loopStartFraction = max(0, playback.loopStartFraction - 0.01)
                        }
                        .controlSize(.mini)
                        .accessibilityLabel("Decrease trim start A by 1 percent")
                        Slider(value: Binding(
                            get: { playback.loopStartFraction },
                            set: { playback.loopStartFraction = min($0, max(0, playback.loopEndFraction - gap)) }
                        ), in: 0...1)
                        .accessibilityLabel("Trim start A")
                        Button("+") {
                            playback.loopStartFraction = min(playback.loopStartFraction + 0.01, max(0, playback.loopEndFraction - gap))
                        }
                        .controlSize(.mini)
                        .accessibilityLabel("Increase trim start A by 1 percent")

                        Text("B: \(formatTime(playback.loopEndFraction * playback.duration))")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.orange)
                            .frame(width: 48, alignment: .leading)
                        Button("−") {
                            playback.loopEndFraction = max(playback.loopEndFraction - 0.01, min(1.0, playback.loopStartFraction + gap))
                        }
                        .controlSize(.mini)
                        .accessibilityLabel("Decrease trim end B by 1 percent")
                        Slider(value: Binding(
                            get: { playback.loopEndFraction },
                            set: { playback.loopEndFraction = max($0, min(1.0, playback.loopStartFraction + gap)) }
                        ), in: 0...1)
                        .accessibilityLabel("Trim end B")
                        Button("+") {
                            playback.loopEndFraction = min(1.0, playback.loopEndFraction + 0.01)
                        }
                        .controlSize(.mini)
                        .accessibilityLabel("Increase trim end B by 1 percent")
                    }

                    HStack(spacing: 12) {
                        Text("Fade In \(Int(fadeInMs))ms")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 82, alignment: .leading)
                        Slider(value: $fadeInMs, in: 0...1000, step: 10)
                            .accessibilityLabel("Fade in milliseconds")

                        Text("Fade Out \(Int(fadeOutMs))ms")
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 88, alignment: .leading)
                        Slider(value: $fadeOutMs, in: 0...1000, step: 10)
                            .accessibilityLabel("Fade out milliseconds")

                        Button {
                            onTrimToRegion()
                        } label: {
                            Label("Trim", systemImage: "scissors")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.orange)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
    }

    private func preciseTime(_ title: String, _ fraction: Binding<Double>, _ bounds: ClosedRange<Double>) -> some View {
        TextField(title, value: Binding(get: { fraction.wrappedValue * playback.duration }, set: { seconds in
            if seconds.isFinite && playback.duration > 0 {
                fraction.wrappedValue = min(bounds.upperBound, max(bounds.lowerBound, seconds / playback.duration))
            }
        }), format: .number.precision(.fractionLength(3))).frame(width: 85)
    }

    private func formatTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
