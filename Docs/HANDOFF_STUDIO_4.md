# Script Reader Studio 4 · Agent handoff

## Start here

Work in `/Users/alexlopez/Documents/My app/ScriptReaderStudio`. The user approved the Impeccable redesign including Section 15, with preservation of existing functionality and incremental testing. The implementation pass is complete. The latest request was to prepare this handoff. Continue with verification and targeted fixes when asked. No release, replacement of older apps or new redesign was requested.

Read [README](../README.md) for the current workflow. [AGENT_PLAN](AGENT_PLAN.md) describes v3.2. Its device verification predates this build. The original numbered proposal is absent from the project records reviewed here. The scope below records delivered behavior, without assuming exact parity with every item in the original wording.

### Protect existing work

- This directory has no Git history. Make a fresh source backup including the iOS Xcode project before editing. The earlier temporary archive at `/private/tmp/studio.6sNBEe/baseline.tgz` excludes the Xcode project and may disappear.
- Leave `../Script Reader.app` (1.2 build 3), `build/Script Reader.app` (3.4.2 build 16) and `build/Studio-4.0/Script Reader.app` (4.0.0 build 17, ad hoc signed) intact. Use a fresh build folder below. The default build script targets the 3.4.2 path.
- All three Mac apps use `org.ash.scriptreader.local` and share preferences and local data. Quit other versions first. Use synthetic non-PHI scripts. Use an isolated store or separate test account for migration, recovery and deletion checks. Never run a destructive data reset against the user's store.
- `build/Studio-4.0/Unsigned-iOS/ScriptReaderiOS.app` is 1.2.0 build 3, a generic unsigned device build. The source project is `ScriptReaderiOS/ScriptReaderiOS.xcodeproj`. Nothing was deployed.

## What to do next, in order

1. **Check the actual Mac window.** Test both themes at 1080×720 and 920×650. The offscreen harness reported ideal heights of 669.5 for Reader and 841 for Changer at a 650-point window. Confirm scrolling, trim controls, transport, inspector, keyboard focus and VoiceOver access. These measurements alone do not establish clipping.
2. **Exercise preservation with disposable copies.** Load earlier rules, presets and audio history. Save two tabs, restore an older revision as a copy, toggle recovery, relaunch and verify draft contents and cleanup. Cancel a render after edits and retry a failed batch into a folder with an existing filename. Expect no stale outputs, lost edits or overwritten files. Check ordinary WAV/M4A and timed WAV plus captions separately.
3. **Run hardware checks.** Test mic permission granted and denied, countdown, input switching, headphones, Bluetooth disconnect, live monitor safety, Personal Voice and audible output. On a signed test iPhone verify compact and landscape layouts, keyboard, recording, audition versus share, cancellation and stale output protection. No simulator runtime or physical device was available during implementation. Test optional LAN pairing on a trusted test network with synthetic text only. The companion uses plain HTTP and its download names can reveal the first five script words and voice.
4. **Reconcile release records before distribution.** [ComplianceInfo.swift](../Sources/CoreModels/ComplianceInfo.swift) and [operations guide](Compliance/TESTING_AND_OPERATIONS_GUIDE.md) describe a 1.13.8 upgrade gate. The [matrix](Compliance/COMPLIANCE_MATRIX.md) and [inventory](Compliance/THIRD_PARTY_SDK_AND_ASSETS.md) say 2.0.4 and eSpeak removed. During handoff both packaged Mac C API and iOS SherpaOnnxC binaries contained the string `2.0.4`. No eSpeak-named files surfaced in the inspected resource and bundle trees. Verify linked and embedded components, provenance and notices before deciding whether any upgrade is needed. Do not blindly execute `Scripts/upgrade_sherpa_v2.sh`. Keep distribution on hold pending review.
5. After any fix, add a focused regression check, repeat relevant tests below, update README and relevant privacy docs for behavior changes, and report device gaps separately.

## Implementation map and limits

| Area | Entry points | Behavior to preserve |
|---|---|---|
| Mac shell | `Sources/ScriptReaderApp/`, `Sources/StudioUI/RootStudioView.swift`, `SettingsSheetView.swift`, `State/AppState.swift` | Two workspaces, remembered dividers, inspector, focus, themes, existing shortcuts and two customizable play/export shortcuts. |
| Projects and editor | `Sources/CoreModels/StudioProject.swift`, `Sources/StudioUI/State/Documents.swift`, `Components/ScriptEditor.swift`, `ScriptReaderView.swift` | Tabs menu, TXT/MD/RTF, templates, sample, Save As, undo, find/replace, line numbers, cue insertion and validation, cursor/selection playback. A .srstudio file includes text, settings, rules, notes and up to 20 save snapshots. No embedded audio. |
| Voices and production | `Sources/StudioUI/ReaderPanels.swift`, `State/ScriptReaderViewModel.swift`, `Sources/AudioEngine/ScriptParser.swift`, `SectionRenderer.swift`, `BatchExportQueue.swift` | Favorites, search, A/B auditions, dictionary conflict and JSON review, spoken-text review, preview, seek, progress and cancellation. Section 15 chapters use paragraphs and cues. Speaker persists until changed or reset. Regeneration reuses session audio. SRT/VTT timings follow section lengths in the matching timed WAV, without word alignment. Compatible sample rates required. Batch runs while app stays open. Reports show peak and RMS. Loudness normalization approximates the target using RMS. |
| Voice Changer | `Sources/StudioUI/VoiceChangerView.swift`, `State/VoiceChangerViewModel.swift`, `Components/WaveformABView.swift`, `Sources/AudioEngine/` | Reader transfer, mic controls, clipping meter, zoom, numeric trim and undo, EQ, bypass, isolation, explicit original/processed export and searchable take comparison. Retain fixes for stereo frame duration and speaker boundaries. |
| Storage | `Sources/Services/HistoryStore.swift`, `Sources/StudioUI/State/Documents.swift` | Recovery defaults off. When enabled, full drafts and revisions can enter `~/Library/Application Support/ScriptReaderStudio/Recovery.json` and local data exports. Disabling clears recovery. Preview files older than 24 hours are swept at launch. User-saved files and open documents require separate handling. |
| Mobile | `ScriptReaderiOS/Sources/`, `iPhonePWA/index.html`, `iPhonePWA/server.py` | iOS full-screen editor, searchable voices, collapsible controls, recording timer and separate auditions. Companion pairing, responsive themes, keyboard navigation, downloads and independent clearing. Advanced Mac project workflows are Mac-specific. |

## Evidence and reproduction

Prior run results below were checked against saved logs during handoff. The handoff did not rerun the suites. Logs under /tmp are ephemeral.

- `/tmp/srsfinal.log` recorded 5 + 4 + 8 Swift tests passing with audio enabled, plus bundle, signature and entitlement checks. Coverage included 28 neural voices, 12 DSP profiles, isolation, parsing, timed sections, normalization, export, cancellation and batch retry. Entitlement inspection alone cannot prove all network behavior.
- `/tmp/srsrender.log` recorded 11 offscreen Mac renders and editor, seek, trim, undo, project, revision, tab and cancellation checks. These are offscreen checks only.
- `/tmp/srsweb.log` recorded successful loopback pairing, voice catalog, 16 layout combinations, neural synthesis, audition, download, DSP and independent clearing. No real LAN test.
- `/tmp/srsios.log` recorded a successful unsigned Release build. No on-device validation.

Run from the project root in a Mac session with Xcode and Core Audio access. A restricted sandbox previously prevented audio initialization. Check each command's exit status before continuing.

```bash
export STUDIO_BUILD_FOLDER="Review-$(date +%Y%m%d-%H%M%S)"
./Scripts/build_app.sh && STUDIO_AUDIO_TEST=1 ./Scripts/smoke_test.sh

# After Swift tests build the debug libraries
check_dir="$(mktemp -d)"
swiftc -swift-version 6 -module-cache-path /tmp/swiftpm-cache/ModuleCache \
  -I .build/debug -L .build/debug -lStudioUI -lServices -lAudioEngine -lCoreModels \
  Scripts/UI/main.swift -o "$check_dir/studio-ui-check" && "$check_dir/studio-ui-check"

# Requires Chrome, Playwright and the companion's Python environment
NODE_PATH="$HOME/.cache/codex-runtimes/codex-primary-runtime/dependencies/node/node_modules" \
  node Scripts/test_companion.cjs

xcodebuild -project ScriptReaderiOS/ScriptReaderiOS.xcodeproj -scheme ScriptReaderiOS \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath "$check_dir/ios" CODE_SIGNING_ALLOWED=NO build
```

For a smoke check of the existing 4.0 bundle, omit the build step and run `STUDIO_BUILD_FOLDER=Studio-4.0 STUDIO_AUDIO_TEST=1 ./Scripts/smoke_test.sh`. Swift tests exercise current source while signature and entitlement checks inspect the selected bundle.
