# Script Reader Studio — Architecture (v3.0 · 100% Local)

## Design Principles
1. **100% On-Device & Offline**: Zero network entitlements (`com.apple.security.network.client` removed), zero external SDKs, zero cloud APIs. Only `com.apple.security.device.audio-input` is requested for live microphone recording.
2. **Modular SwiftPM Layout**: Clear separation between domain models, audio DSP/TTS, local persistence, SwiftUI views, and AppKit lifecycle so multiple agents or developers can work on modules in parallel without merge conflicts.
3. **Swift 6 Strict Concurrency & CommandLineTools Compatibility**:
   - All `AVAudioEngine` real-time taps run inside `nonisolated` classes (`AudioRecorder`) to prevent `@MainActor` executor traps.
   - All UI state lives in `@Published` properties on `@MainActor ObservableObject` ViewModels (zero SwiftUI macro dependencies).
   - Unit tests use Swift Testing (`import Testing`, `@Test`, `#expect`).

## Module Dependency Graph

```
ScriptReaderApp (executable: AppKit NSApplication, NSWindow, Menu Bar)
       │
       ▼
   StudioUI (SwiftUI Views, ViewModels, WaveformABView, Settings)
     ├──► AudioEngine (AVAudioEngine DSP, Voice Isolator, TTS, Recorder, Importer, Waveform, A/B Player, Exporter)
     ├──► Services (HistoryStore: Take History, ASH Pronunciation Rules, Custom Voice Presets)
     └──► CoreModels (Pure value types, 12 LocalDSPPreset profiles, VoiceChangerParameters, Protocols)
```

## Local DSP Signal Chain (`Sources/AudioEngine/StudioDSPChain.swift`)

Offline rendering runs in `AVAudioEngine.enableManualRenderingMode(.offline, ...)` at 44.1 kHz stereo/mono float PCM (faster than real time, zero audio hardware glitches):

1. **`AVAudioUnitTimePitch`**:
   - Combines preset base pitch (`defaultPitchSemitones`) + user fine-tune `pitchShiftSemitones` (`-12…+12` st, clamped to `±14` st).
   - Applies `rateMultiplier` (`0.75×…1.35×`) and adjusts overlap for Speech vs. Expressive/Singing mode.
2. **`AVAudioUnitEQ` (6-Band Parametric & Shelving)**:
   - Band 0 (High-Pass): `95 Hz` rumble cut when `removeBackgroundNoise` is active (or `350 Hz` for Radio/Telephone).
   - Band 1 (Low-Shelf `180 Hz`): Preset warmth + `timbreTilt` negative shelving.
   - Band 2 (Parametric `320 Hz`): Boxiness cut / mud cleanup.
   - Band 3 (Parametric `2.8 kHz`): Vocal presence + `clarityPresence` boost.
   - Band 4 (Parametric `5.5 kHz`): Articulation / de-ess balance.
   - Band 5 (High-Shelf `8.5 kHz`): Air / sheen + `timbreTilt` positive shelving (or `3.2 kHz` low-pass for Radio/Telephone).
3. **`AVAudioUnitDistortion` (Optional)**:
   - Engaged selectively for `radioTelephone` and `deepVillain` presets (`wetDryMix` scaled by `styleIntensity`).
4. **`AVAudioUnitReverb`**:
   - Subtle room/chamber space (`smallRoom`, `mediumHall`, `cathedral`) scaled by `styleIntensity` and preset character.
5. **`AVAudioUnitEffect` (`kAudioUnitSubType_DynamicsProcessor`)**:
   - Broadcast compression (`kDynamicsProcessorParam_Threshold`, `HeadRoom`, `OverallGain`) driven by `stability` and `speakerBoost`.
   - Downward expansion noise gate (`kDynamicsProcessorParam_ExpansionRatio`, `kDynamicsProcessorParam_ExpansionThreshold`) when `removeBackgroundNoise` is enabled.

### Standalone Local Voice Isolator (`StudioDSPChain.isolateVoice`)
Runs a dedicated 4-stage offline vocal-isolation pass (`115 Hz` steep HPF + `320 Hz` mud dip + `2.9 kHz` vocal presence lift + `9.5 kHz` hiss roll-off + aggressive downward noise-gate expansion) to strip room rumble, HVAC hum, and hiss from any recorded or imported audio/video clip.

## Persistence (`~/Library/Application Support/ScriptReaderStudio/`)
- `conversion_history.json` — Up to 100 recent voice takes (original + transformed paths, voice name, duration, timestamp).
- `pronunciation_rules.json` — User-editable ASH clinical pronunciation rules (JSON import/export supported).
- `custom_presets.json` — Unlimited user-saved custom Voice Changer presets.
- `Takes/` — Cached local `.wav` recordings, imported clips, isolated vocals, and transformed takes.
