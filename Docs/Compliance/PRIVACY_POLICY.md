# Privacy Policy — Script Reader Studio

- **Policy Version:** 1.0.1
- **Effective Date:** December 28, 2026
- **Applies To:** Script Reader Studio for macOS (`Script Reader.app` v4.0.0), Script Reader Studio for iOS (`ScriptReaderiOS` v1.2.0), and the optional Local Companion (`iPhonePWA/`).

## 1. Who We Are (Centralized Business Information)
- **Legal Entity / Developer:** Alejandro Lopez (Individual Developer)
- **Trading Name:** Script Reader Studio
- **Mailing Address:** Austin, Texas, USA
- **Support Contact:** alexsmarthelp@gmail.com
- **Privacy & Accessibility Contact:** alexsmarthelp@gmail.com

## 2. Core Privacy Architecture — Zero Cloud Collection
Script Reader Studio is engineered as a **100% on-device** application:
- **Zero Outbound Internet Requests (Native macOS & iOS):** Verified statically (`0` `URLSession`, `NWConnection`, `CFNetwork`, or `WKWebView` calls) and dynamically (zero network entitlements).
- **Zero Developer Servers, Accounts, or Telemetry:** We do not collect, receive, store, sell, or share your scripts, audio recordings, voice presets, IP addresses, device identifiers, crash logs, or usage analytics.
- **Optional Local Companion (`iPhonePWA/`):** Runs locally on your Mac (`127.0.0.1` by default; local Wi-Fi only when explicitly started with `--lan` and a generated pairing token). No data is transmitted to external cloud servers.

## 3. Information Processed Locally on Your Device
- **Scripts and projects.** Mac project files can contain full scripts, notes, rules and up to 20 save snapshots. Optional draft recovery is off by default. When enabled, it stores scripts and revisions in `Recovery.json` in the Mac application support folder. Turn it off to remove that file.
- **Companion.** Synthesis sends text to the configured local server. LAN mode uses plain HTTP. Download names can include the first five script words and voice.
- **Apple Personal Voice (Optional On-Device User Voice):** On macOS 14+ and iOS 17+, you may optionally grant Script Reader Studio permission (`AVSpeechSynthesizer.requestPersonalVoiceAuthorization`) to speak your scripts aloud using the Personal Voice you created in Apple Accessibility Settings. Your Personal Voice model stays encrypted and managed solely by macOS/iOS, is used strictly for live on-device playback, and is never extracted, stored, or transmitted by Script Reader Studio.
- **Microphone Recordings & Imported Audio/Video:** Accessed only when you explicitly initiate recording, live monitoring, or file import. Processed locally using Apple `AVAudioEngine`.
- **Bluetooth Audio Devices:** Bluetooth permission (`NSBluetoothAlwaysUsageDescription`) is used solely to route local playback and microphone recording through your paired Bluetooth headphones, AirPods, speakers, or headsets. No Bluetooth scan or device data is logged or transmitted.
- **Clipboard (Copy & Paste):** Reading from or writing to the system clipboard occurs strictly when you tap **Paste** / **Copy** or use standard keyboard shortcuts (`Cmd+V` / `Cmd+C`).
- **Local App Storage (macOS):** Conversion history (capped at 100 entries), custom pronunciation rules, custom voice presets, and saved takes are stored in `~/Library/Application Support/ScriptReaderStudio/` with owner-only POSIX permissions (`0700` directories, `0600` files).
- **Local App Storage (iOS):** Custom pronunciation rules are saved locally in app `UserDefaults`; temporary audio renders and recordings are stored in the iOS app sandbox temporary directory with `FileProtectionType.completeUnlessOpen`.

## 4. Purpose & Legal Basis for Processing
Because the developer does not collect or process personal data on external servers, the developer does not act as a data controller under GDPR, UK GDPR, CCPA/CPRA, or Texas TDPSA. All on-device processing occurs solely at your direct instruction to synthesize narration or apply audio DSP effects.

## 5. Clinical Training & Non-PHI Notice
Script Reader Studio is designed for general narration and **non-PHI** clinical training scripts. **Do not enter Protected Health Information (PHI) or real patient identifiers** unless your healthcare organization has independently evaluated, authorized, and configured institutional device encryption and security controls. In particular, do not transmit PHI over unencrypted LAN HTTP via `iPhonePWA`.

## 6. Third-Party Sharing & International Data Transfers
- **Third-Party Sharing:** None. Zero third-party analytics, advertising, or cloud SDKs are integrated.
- **International Data Transfers:** None. All processing occurs locally on your device.

## 7. Security Practices
- Owner-only local directory (`0700`) and file (`0600`) permissions on macOS; `FileProtectionType.completeUnlessOpen` on iOS.
- Automatic 24-hour sweep of stale temporary audio files on macOS startup.
- Hardened local companion server (`127.0.0.1` default, `--lan` CSPRNG pairing token, static file allowlist, CSP & OWASP headers, 64 KiB payload cap, concurrency/rate limits, and sanitized non-content logs).

## 8. Your Privacy Rights — Access, Export & Permanent Deletion
On Mac, Export Local Data can include recovery drafts, history, rules, presets and take inventory. Protect exported files like the original material. Delete All Local Data clears managed recovery, previews, takes, favorites, history and custom settings for rules and presets. Close open scripts separately. Saved projects, exports, downloaded files, backups and synced copies require separate deletion. On iOS, use Privacy to clear temporary audio. In the companion, clear each workspace separately.

## 9. Children's Privacy
Script Reader Studio is a general/professional audio utility not directed to children under 13 (or 16 in applicable jurisdictions) and collects zero personal information online from users of any age.

## 10. Revision History
| Version | Date | Summary of Changes |
|---|---|---|
| 1.0.1 | 2026-12-28 | Initial application-specific Privacy Policy reflecting verified on-device architecture, local storage hardening, and self-service JSON export/deletion. |
