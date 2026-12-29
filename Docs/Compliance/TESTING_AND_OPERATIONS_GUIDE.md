# Testing, Outstanding Decisions, Maintenance & Deployment Guide

- **Updated:** December 28, 2026
- **Version:** 1.0.1

## 1. Testing & Validation Report (Deliverable 9)
Executed and verified across all three targets (see live test output in final handoff):
1. **macOS Swift Unit Tests (`swift test`)**: Verified `HistoryStore` POSIX `0700` directory permissions, JSON data-portability export (`LocalDataExportBundle`), permanent local deletion (`deleteAllLocalData()`), pronunciation rules, and custom 6-band EQ preset persistence.
2. **macOS Build, Codesign & Zero-Network Verification (`./Scripts/build_app.sh && ./Scripts/smoke_test.sh`)**: Verified signed `build/Script Reader.app` v3.4.2 with zero network entitlements and passing test suite.
3. **iOS Xcode Build (`xcodebuild`)**: Verified `ScriptReaderiOS` v1.1.0 with `iOSLegalPrivacyView.swift`, `FileProtectionType.completeUnlessOpen`, JSON export, local audio deletion, and WCAG 2.2 AA accessibility compiles cleanly with **0 errors and 0 warnings**.
4. **Local Companion (`iPhonePWA/server.py`) Security & Contrast Test Suite**: Automated Python verification of:
   - Default `127.0.0.1` binding vs. `--lan` CSPRNG `X-SR-Token` enforcement (`401` without token, `200` with token);
   - Static file allowlist blocking path traversal (`/../README.md` → `404`) and disallowed methods (`PUT`/`DELETE` → `405`);
   - OWASP security headers (`Content-Security-Policy`, `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, `Permissions-Policy`, `Cache-Control: no-store`);
   - Payload size cap (`> 64 KiB` → `413`), empty text rejection (`400`), and log hygiene (zero script text written to stdout);
   - Exact WCAG 2.2 AA contrast ratio math on every `index.html` foreground/background pair.

## 2. Prioritized Outstanding Decisions & Questions (Deliverable 10)
1. **[Resolved — Binary Verified Dec 29, 2026] `sherpa-onnx` v2.0.4 GPL-Free Upgrade & `PrivacyInfo.xcprivacy`:** Verified both packaged macOS (`Resources/NeuralTTS/runtime/lib/libsherpa-onnx-c-api.dylib`, `build/Studio-4.0/Script Reader.app`) and iOS (`SherpaOnnxC.framework`) binaries report `2.0.4` with `espeak-ng` removed (`otool -L` and resource tree checks show zero `espeak` libraries or data files), `onnxruntime` v1.28.2, and `PrivacyInfo.xcprivacy` bundled in both targets. Keep external distribution on hold until upstream binary provenance and legal counsel review are finalized.
2. **[Resolved — Populated] Business Info:** Developer identity and contact details (`Alejandro Lopez (Individual Developer)`, `Austin, Texas, USA`, `alexsmarthelp@gmail.com`) are populated across `ComplianceInfo.swift`, `iOSLegalPrivacyView.swift`, `iPhonePWA/index.html`, and `Docs/Compliance/`.
3. **[P1 — Legal Counsel & Provenance Review]** Have qualified counsel review `TERMS_OF_SERVICE.md` (warranty disclaimer, limitation of liability, governing law, venue/dispute resolution), verify upstream binary provenance for `onnxruntime` / `sherpa-onnx`, and confirm whether the app will remain strictly personal/internal or be formally deployed by Austin State Hospital / HHSC (which triggers ADA Title II WCAG 2.1/2.2 AA deadline of **April 26, 2027** and institutional IT/HIPAA review).
4. **[P2 — Future Biometric / Voice-Cloning Guardrail]** Keep voice processing strictly as local DSP effects; if speaker identification or voice cloning is ever added, conduct a Texas CUBI (Tex. Bus. & Com. Code § 503.001, as amended by H.B. 149) legal review before building.

## 3. Ongoing Compliance Maintenance Guide (Deliverable 11)
- **Single Source of Truth:** Update `Sources/CoreModels/ComplianceInfo.swift` first when business contacts or policy versions change, then sync the same version number into `iOSLegalPrivacyView.swift`, `iPhonePWA/index.html`, and `Docs/Compliance/`.
- **Dependency Cadence:** Quarterly check of `sherpa-onnx`, `onnxruntime`, and `Kokoro-82M` releases/CVEs.
- **Pre-Release Checklist:** Re-run `swift test`, `./Scripts/smoke_test.sh`, `xcodebuild`, and the `iPhonePWA` security/contrast test script before every release.

## 4. Deployment & Security Configuration Guide (Deliverable 12)
- **macOS (`Script Reader.app`):** Sign with Developer ID (`CODESIGN_IDENTITY="..." ./Scripts/build_app.sh`) for persistent mic permissions; keep zero network entitlements.
- **iOS (`ScriptReaderiOS`):** Deploy via Xcode for personal/internal use (`sherpa-onnx v2.0.4` GPL-free and `PrivacyInfo.xcprivacy` are bundled); keep App Store submission on hold pending legal counsel and upstream provenance review.
- **Local Companion (`iPhonePWA/server.py`):**
  - Default safe mode (Mac localhost only): `python3 iPhonePWA/server.py`
  - Opt-in local Wi-Fi mode (requires CSPRNG pairing token): `python3 iPhonePWA/server.py --lan`
  - **Never** expose `server.py` to the public internet or untrusted clinical Wi-Fi with PHI.
