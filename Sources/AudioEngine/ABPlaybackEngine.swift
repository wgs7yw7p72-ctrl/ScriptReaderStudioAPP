import Foundation
@preconcurrency import AVFoundation

public enum ABChannel: String, CaseIterable, Identifiable, Sendable {
    case original = "Original"
    case transformed = "Transformed"

    public var id: String { rawValue }
}

/// Lockstep A/B audio player with instant Original/Transformed switch and A–B region looping.
@MainActor
public final class ABPlaybackEngine: ObservableObject {
    @Published public private(set) var isPlaying: Bool = false
    @Published public private(set) var currentTime: Double = 0
    @Published public private(set) var duration: Double = 0
    @Published public var isLooping: Bool = false {
        didSet {
            originalPlayer?.numberOfLoops = isLooping ? -1 : 0
            transformedPlayer?.numberOfLoops = isLooping ? -1 : 0
        }
    }
    @Published public var isRegionLoopEnabled: Bool = false
    @Published public var loopStartFraction: Double = 0.0
    @Published public var loopEndFraction: Double = 1.0
    @Published public var activeChannel: ABChannel = .original {
        didSet { applyChannelVolumes() }
    }

    private var originalPlayer: AVAudioPlayer?
    private var transformedPlayer: AVAudioPlayer?
    private var progressTimer: Timer?

    public init() {}

    public func load(originalURL: URL?, transformedURL: URL?) throws {
        stop()

        if let originalURL {
            let p = try AVAudioPlayer(contentsOf: originalURL)
            p.numberOfLoops = isLooping ? -1 : 0
            p.prepareToPlay()
            originalPlayer = p
        } else {
            originalPlayer = nil
        }

        if let transformedURL {
            let p = try AVAudioPlayer(contentsOf: transformedURL)
            p.numberOfLoops = isLooping ? -1 : 0
            p.prepareToPlay()
            transformedPlayer = p
        } else {
            transformedPlayer = nil
        }

        duration = max(originalPlayer?.duration ?? 0, transformedPlayer?.duration ?? 0)
        currentTime = 0
        loopStartFraction = 0.0
        loopEndFraction = 1.0
        activeChannel = transformedPlayer != nil ? .transformed : .original
        applyChannelVolumes()
    }

    public func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    public func play() {
        guard originalPlayer != nil || transformedPlayer != nil else { return }

        if isRegionLoopEnabled {
            let startSec = loopStartFraction * duration
            let endSec = loopEndFraction * duration
            if currentTime < startSec || currentTime >= endSec {
                currentTime = startSec
            }
        }

        let now = (originalPlayer?.deviceCurrentTime ?? transformedPlayer?.deviceCurrentTime ?? 0) + 0.03
        applyChannelVolumes()

        if let p = originalPlayer {
            p.currentTime = min(currentTime, p.duration)
            p.play(atTime: now)
        }
        if let p = transformedPlayer {
            p.currentTime = min(currentTime, p.duration)
            p.play(atTime: now)
        }

        isPlaying = true
        startTimer()
    }

    public func pause() {
        originalPlayer?.pause()
        transformedPlayer?.pause()
        isPlaying = false
        stopTimer()
    }

    public func stop() {
        originalPlayer?.stop()
        transformedPlayer?.stop()
        originalPlayer?.currentTime = 0
        transformedPlayer?.currentTime = 0
        currentTime = 0
        isPlaying = false
        stopTimer()
    }

    public func seek(to fraction: Double) {
        let clamped = max(0.0, min(1.0, fraction))
        let target = clamped * duration
        currentTime = target

        if let p = originalPlayer {
            p.currentTime = min(target, max(0, p.duration - 0.01))
        }
        if let p = transformedPlayer {
            p.currentTime = min(target, max(0, p.duration - 0.01))
        }
    }

    private func applyChannelVolumes() {
        switch activeChannel {
        case .original:
            originalPlayer?.volume = 1.0
            transformedPlayer?.volume = 0.0
        case .transformed:
            originalPlayer?.volume = transformedPlayer == nil ? 1.0 : 0.0
            transformedPlayer?.volume = 1.0
        }
    }

    private func startTimer() {
        stopTimer()
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.035, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let primary = self.activeChannel == .transformed
                    ? (self.transformedPlayer ?? self.originalPlayer)
                    : (self.originalPlayer ?? self.transformedPlayer)

                guard let primary else {
                    self.stop()
                    return
                }
                self.currentTime = primary.currentTime

                if self.isRegionLoopEnabled && self.duration > 0 {
                    let endSec = self.loopEndFraction * self.duration
                    if self.currentTime >= endSec - 0.02 {
                        self.seek(to: self.loopStartFraction)
                    }
                }

                if !primary.isPlaying {
                    self.isPlaying = false
                    self.stopTimer()
                }
            }
        }
    }

    private func stopTimer() {
        progressTimer?.invalidate()
        progressTimer = nil
    }
}
