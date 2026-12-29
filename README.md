# Script Reader Studio (macOS v4.0.0 · iOS v1.2.0 · Local Companion)

A modular, native Swift/SwiftUI studio application combining **Script Reader** (offline Kokoro-82M v1.0 Neural voices + macOS/iOS system voices, inline cues, multi-voice tags, batch export, and ASH pronunciation rules) and an **on-device Voice Changer & Voice Isolator** built with Apple `AVAudioEngine` DSP.

- **Native macOS & iOS Apps**: 100% on-device with zero outbound internet requests, zero cloud APIs, zero analytics, and zero cookies. Audio duration is bounded only by available local disk space and device memory.
- **Optional Local Companion (`iPhonePWA/`)**: Local Python companion server bound to `127.0.0.1` by default (opt-in `--lan` mode requires a generated pairing token) for local-network access without cloud uploads.
- **Training & Non-PHI Scope**: Intended for general narration and non-PHI clinical training scripts. Do not enter Protected Health Information (PHI) or real patient identifiers unless your organization has formally assessed and authorized device and network controls.

## Working in Studio 4

The new Mac build lives in `build/Studio-4.0/Script Reader.app`. It uses the same local data and preferences as the previous app. Quit one version before opening the other.

1. **Start a project.** Open text, choose a sample or template, or switch scripts with Tabs. Save with ⌘S or Save As with ⇧⌘S. A `.srstudio` file contains script text, pronunciation rules, voice and processing settings, export options, production notes and up to 20 save snapshots. Restoring a revision opens a copy. Save audio separately.
2. **Edit and listen.** Adjust the dividers, hide the inspector in Focus, change text size, and toggle line numbers or cue colors. Use Find and Replace, insert cues at the cursor, check invalid tags and read from the cursor or selection. Play reads the script and Preview applies the finish. Rendered audio supports seeking and five-second jumps. Settings includes appearance, startup, editing, audio, storage, export defaults and customizable play and export shortcuts.
3. **Choose voices.** Search and filter voices, mark favorites, revisit recent choices and compare two auditions using the same passage. Search, disable, audition or reset individual pronunciation rules. Check conflicts and review JSON edits before applying.
4. **Produce timed narration.** In Sections, jump by paragraph or cue and choose speakers. A speaker cue remains active until changed or reset. Build timed audio, regenerate individual sections and save the matching WAV and SRT or WebVTT captions. Timings follow rendered section lengths. Voices need compatible sample rates. A separate full-script render can sound different and may drift against these captions.
5. **Review and export.** Compare written and spoken text, check estimated size and select the source, format and target. Review duration, peak, RMS and clipping warnings after export. Loudness targeting uses an RMS approximation. For batch exports, keep the app open while editing other scripts. Jobs use captured settings, protect existing filenames and allow failed items to be retried.
6. **Process a take.** Send narration to Voice Changer or select an input and record with an optional countdown. Watch for clipping and use headphones for monitoring. Zoom, seek, trim by time or nudge, and undo trims. Enter effect values directly, reset or bypass effects, confirm isolation and choose original or processed audio for export. Search or rename history entries and compare two processed takes with Set A and Compare B.
7. **Manage storage.** Recovery is off by default. Enabling it stores full drafts and revisions locally and reopens recovered work as unsaved copies. Disabling it removes the recovery file. Temporary preview cleanup leaves saved takes intact. Local data exports may contain scripts. Manage saved projects, captions, exports and synced copies separately.

### On smaller screens

The iPhone app adds full-screen editing, undo for paste and clear, voice search, collapsible delivery controls, fixed playback controls, separate auditions, recording time and protection against sharing outdated results. The browser companion adds connection retry, keyboard navigation, appearance options and independent clearing of the reader and changer. Download names can include the first five words and voice. Use non-PHI text only. Optional LAN access uses plain HTTP.

## Key Capabilities

### 1. Script Reader (Offline Kokoro-82M v1.0 Neural + System Voices)
- **28 Bundled Kokoro-82M v1.0 English Neural Voices** (including custom Orus-Style blend) plus local macOS/iOS system voices.
- **Inline Script Cues**: `[pause]`, `[pause 1.5s]`, `[rate: 0.85]`, and multi-voice dialogue tags `[voice: Samantha]` / `[voice: default]`.
- **Pronunciation Dictionary**: Built-in Austin State Hospital (ASH) clinical acronyms (`ASH`, `eMAR`, `HHSC`, `PRN`, `RN`, etc.) with JSON import/export and custom rule editing.
- **Script Import, Batch Export & Mastering**: Load `.txt`, `.md`, or `.rtf` files, inspect parsed cues in the Cue Preview drawer, batch-export multiple scripts sequentially, and export `.m4a` (AAC) or `.wav` (PCM) with optional Studio EQ mastering and `-16 / -14 LUFS` loudness normalization.

### 2. Local Voice Changer & Voice Isolator (On-Device DSP)
- **Local Media Input**: Record live with a real-time mic level waveform, or import local audio (`MP3`, `M4A`, `WAV`, `FLAC`, `OGG`, `OGA`) and video (`MP4`, `MOV`, `MKV`, `WEBM`)—audio tracks are extracted locally via `AVAssetExportSession`.
- **12 Built-In Studio Voice Profiles** & **Custom Saved Presets** with a 6-band visual EQ (`95 Hz`–`8.5 kHz`), stored locally with owner-only (`0700`/`0600`) permissions in `~/Library/Application Support/ScriptReaderStudio/`.
- **Standalone Local Voice Isolator & Live Headphone Monitor**: Offline vocal cleanup and low-latency monitoring with automatic pause on audio-device route changes.
- **Interactive Waveform, Trim & A/B Deck**: `1×–4×` zoom, A–B loop/trim with single-click seek and nudge controls (WCAG 2.2 SC 2.5.7), Undo Trim, Original vs. Transformed A/B switching, and Peak/RMS dBFS loudness badges.

### 3. Privacy, Accessibility & Compliance
- **Integrated Legal & Privacy Center** across macOS, iOS, and the Local Companion with one-click **Export Local Data (JSON)** and **Permanent Local Data Deletion**.
- **WCAG 2.2 AA Target**: VoiceOver labels/hints, Increase Contrast, Reduce Transparency, Reduce Motion, keyboard navigation, and single-pointer waveform controls.
- **Compliance & Legal Documentation**: Full editable compliance suite in [`Docs/Compliance/`](Docs/Compliance/COMPLIANCE_MATRIX.md), including licensing and distribution notices (`sherpa-onnx` v2.0.4 GPL-free binaries with `espeak-ng` removed and `PrivacyInfo.xcprivacy` are verified in both macOS and iOS bundles; keep external distribution on hold pending provenance and legal counsel review).

## Build & Verify

```bash
# Run unit tests (including privacy permissions, JSON export, and deletion tests)
swift test --disable-sandbox --cache-path /tmp/swiftpm-cache --config-path /tmp/swiftpm-config --security-path /tmp/swiftpm-security

# Build, sign, and smoke-test macOS app
export STUDIO_BUILD_FOLDER=Studio-4.0
./Scripts/build_app.sh && STUDIO_AUDIO_TEST=1 ./Scripts/smoke_test.sh

# Browser checks require Playwright and Chrome
node Scripts/test_companion.cjs
```

The local Mac build is ad hoc signed. Both macOS and iOS bundles contain verified GPL-free `sherpa-onnx v2.0.4` binaries (zero `espeak-ng` files/links) and `PrivacyInfo.xcprivacy`; keep external release on hold pending upstream provenance and legal counsel review. The iOS device build is unsigned. Use Xcode for device signing. Before release, test microphone routing, Bluetooth, live monitoring, Personal Voice, VoiceOver, physical iPhone layouts and LAN pairing on the intended equipment.
