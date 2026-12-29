# Script Reader Studio — Engineering Plan (v3.2 · All Wave 1–3 Complete)

All planned Wave 1, Wave 2, and Wave 3 milestones are now complete, tested, and verified on-device with zero cloud dependencies.

## Completed Milestones

- **v2.0 (Modular Rebuild)**: 5-target SwiftPM architecture (`CoreModels`, `AudioEngine`, `Services`, `StudioUI`, `ScriptReaderApp`) preserving ASH clinical pronunciation rules, `[pause]` cues, Studio EQ mastering, and `.m4a`/`.wav` export.
- **v2.1 (Wave 1)**: `[rate: X]` tags, `.rtf` import, Cue Preview drawer, ASH Rules JSON import/export, `AudioChunker`, `LoudnessMetrics`, live mic waveform, Loop toggle, Theme switcher, collapsible Inspector, Keyboard Shortcuts (`⌘/`), and native `AppIcon.icns`.
- **v3.0 (100% Local Refactor + Wave 2)**: Removed all cloud APIs and network entitlements; built 12 local Studio Voice Profiles, Custom Saved Voice Presets, Standalone Local Voice Isolator, multi-voice `[voice: Name]` tags, `1×–4×` waveform zoom + A–B loop region, Reveal in Finder, and `CODESIGN_IDENTITY` signing support.
- **v3.1 (Wave 3A)**:
  - **WP-3C**: `AudioTrimmer` with click-free raised-cosine fade-in/out (`0–1000 ms`), Trim to A–B, and Undo Trim.
  - **WP-2C**: Custom 6-Band Visual EQ drawer (`95 Hz`–`8.5 kHz`) with live curve preview and preset persistence.
  - **WP-2D**: `LiveMonitorEngine` low-latency real-time headphone monitoring with live Combine parameter sync.
- **v3.2 (Wave 3B + Liquid Glass UI Redesign)**:
  - **WP-1C**: `BatchExportQueue` for sequential multi-script (`.txt`/`.md`/`.rtf`) export to a chosen folder.
  - **WP-4C**: `LoudnessNormalizer` targeting `-16 LUFS` (Training/Podcast) or `-14 LUFS` (Video) with `-1.0 dBFS` true-peak soft ceiling.
  - **WP-6C**: `Scripts/package_dmg.sh` (drag-to-Applications `.dmg` installer) and `Scripts/smoke_test.sh` (automated tests, codesign, and zero-network entitlement gate).
  - **Liquid Glass Interface**: Floating native macOS/iOS-style translucent glass chrome (`GlassTheme.swift`), specular top-edge hairlines, calm studio canvas, critically damped Apple spring transitions, and full Reduce Transparency / Reduce Motion accessibility support.
