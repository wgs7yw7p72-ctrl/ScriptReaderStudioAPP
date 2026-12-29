# Third-Party SDK Register, Digital Asset Licensing & Claims Register

- **Audit Date:** December 28, 2026

## 1. Third-Party SDK & Dependency Inventory (Requirement 8)

| Component | Version | Purpose | License | Data Collected / Transmitted | External Destinations | Known Security Advisories | Consent Required | Corrective Action / Release Gate |
|---|---|---|---|---|---|---|---|---|
| `sherpa-onnx` (`sherpa-onnx.xcframework` & CLI) | `2.0.4` | Offline Kokoro-82M neural TTS inference | **Apache-2.0** (GPL-free; `espeak-ng` removed) | None (100% local) | None | None (CVE-2026-108954 resolved in `>= 2.0.1`) | No | **Resolved & Verified (Dec 28, 2026):** Upgraded macOS (`universal2`) and iOS (`SherpaOnnxC.framework`) to `v2.0.4`, added `PrivacyInfo.xcprivacy` to both bundles, and added Swift lexicon normalizer. |
| `espeak-ng` / `espeak-ng-data` | Removed | Formerly phonemizer data for Kokoro | Previously GPL-3.0-or-later | None | None | Previously 4 MEDIUM CVEs (eliminated) | No | **Removed completely** from macOS (`Resources/NeuralTTS`), built `Script Reader.app`, and iOS (`ScriptReaderiOS/Resources`). |
| `onnxruntime` (`onnxruntime.xcframework`) | `1.28.2` (via `csukuangfj/onnxruntime-libs`) | Neural inference runtime | MIT | None | None | None verified for current TTS usage | No | Bundle upstream `LICENSE` and `ThirdPartyNotices.txt` (done in Legal Center); verify official upstream provenance prior to public release. |
| `Kokoro-82M` (`kokoro-multi-lang-v1_0`) | `v1.0` (custom Orus-Style blend in slot 19) | 28 English neural voices | Apache-2.0 (`model.onnx`, `tokens.txt`, lexicons); **CC BY 3.0 / 4.0** for 5 multilingual voices in `voices.bin` | None | None | None | No | Retain **CC BY 3.0 / 4.0** attribution (`Koniwa tnc`, `ff_siwis`) in Legal & Privacy Center (implemented). |
| Apple SDKs (`SwiftUI`, `AVFoundation`, `AppKit`, `Foundation`) | Xcode 27.3 / macOS / iOS | Native UI, TTS, DSP audio | Apple Xcode & SDKs Agreement | Local mic only on user action | None | Managed via Apple OS updates | OS Microphone prompt | Compliant. |
| Python 3 Standard Library (`http.server`, `wave`, `subprocess`, etc.) | System Python 3 | Local companion `iPhonePWA/server.py` | PSF-2.0 | Local LAN only when `--lan` enabled | None | Stdlib `http.server` not internet-hardened | No | Hardened with `127.0.0.1` default, `--lan` CSPRNG token, allowlist, CSP/OWASP headers, payload & rate limits. Never expose to public internet. |

## 2. Digital Asset Licensing Register 

| Asset | Path | Origin / License | Compliance Status | Notes |
|---|---|---|---|---|
| macOS App Icon (`AppIcon.icns`) | `Resources/AppIcon.icns` | Original custom waveform artwork | **Verified Compliant** | Zero SF Symbols or third-party trademarks. |
| iOS App Icon (`AppIcon-1024.png`) | `ScriptReaderiOS/Resources/Assets.xcassets/AppIcon.appiconset/` | Original custom waveform artwork | **Verified Compliant** | Full-bleed 1024×1024 PNG; zero SF Symbols. |
| PWA Icon (`icon.svg`) | `iPhonePWA/icon.svg` | Original custom SVG artwork | **Verified Compliant** | Zero SF Symbols (Apple SLA § 2.11 prohibits SF Symbols on non-Apple web surfaces). |
| SF Symbols Icons | macOS & iOS SwiftUI views | Apple Xcode SLA § 2.11 | **Verified Compliant** | Used strictly inside native Apple-platform UI controls. |
| Custom Orus-Style Voice Blend | `voices.bin` slot 19 | Derived from Apache-2.0 Kokoro-82M v1.0 English embeddings | **Verified Compliant** | Apache-2.0 permits derivative blends; notices retained. |
| System Fonts | macOS / iOS / CSS `-apple-system` | OS system fonts | **Verified Compliant** | Zero bundled proprietary web fonts or external font CDNs. |

## 3. Marketing & Feature Claims Substantiation Register 

| Previous Statement | Location | Risk | Updated Substantiated Statement | Verification Evidence |
|---|---|---|---|---|
| "unlimited audio length" / "zero file-size or duration caps" | `SettingsSheetView.swift`, `README.md` | Overbroad claim (FTC § 5) — bounded by device RAM/disk | "Audio duration is bounded only by available local disk space and memory." | Implemented in `SettingsSheetView.swift` & `README.md`. |
| "100% Local Wi-Fi · Kokoro v1.0" (unqualified) | `iPhonePWA/index.html` | Could blur offline native apps vs. unencrypted LAN HTTP | "Local Companion · Zero Cloud · Kokoro v1.0" + prominent Non-PHI LAN HTTP warning banner | Implemented in `iPhonePWA/index.html` & `README.md`. |
| "100% Local · Zero Internet" (native macOS/iOS) | `AppState.swift`, `iOSScriptReaderView.swift` | Requires substantiation | Retained for native macOS/iOS only | Verified: `0` network APIs + `0` network entitlements (`smoke_test.sh`). |
| "HIPAA compliant" | N/A (absent) | Must never be claimed without full BAA/institutional audit | Explicit **"Training & Non-PHI Notice"** added across all 3 targets | Implemented in `ComplianceInfo.swift`, `iOSLegalPrivacyView.swift`, `index.html`. |
