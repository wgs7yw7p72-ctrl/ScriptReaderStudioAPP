# Personal Data Inventory, Flow Map & Retention Schedule

- **Effective Date:** December 28, 2026
- **Version:** 1.0.1

## 1. Personal Data Inventory & Flow Map
All data flows remain strictly local (zero cloud endpoints, zero third-party telemetry).

```mermaid
flowchart LR
  User["User Input (Scripts / Mic Audio)"] --> MacApp["macOS App (Offline Kokoro + AVAudioEngine)"]
  User --> iOSApp["iOS App (Offline Kokoro + AVAudioEngine)"]
  User --> PWA["Local Companion (iPhonePWA)"]
  MacApp --> MacStore["~/Library/Application Support/ScriptReaderStudio (0700/0600)"]
  iOSApp --> iOSTemp["iOS App Sandbox temporaryDirectory (CompleteUnlessOpen)"]
  PWA -- "127.0.0.1 (default) or --lan + X-SR-Token" --> MacServer["Local server.py (No script logging, temp dir 0700 purged on return)"]
```

| Data Element | Target | Source | Storage Location | Protection Control | Retention Limit | Deletion Mechanism |
|---|---|---|---|---|---|---|
| Open scripts | All | Typed or imported text | Working memory | Process isolation | While open | Close document or session |
| Saved projects and exports | Mac and user downloads | User save or download | User-selected location | Destination permissions | User managed | Delete files and any synced copies separately |
| Drafts and revisions | Mac | Optional recovery | Application Support/ScriptReaderStudio/Recovery.json | Owner only | While enabled and drafts retained | Disable recovery or delete local data |
| Preview audio | Mac | Auditions and section renders | Application Support/ScriptReaderStudio/Previews/ | Local app storage | Files older than 24 hours removed at launch | Temporary file cleanup or delete local data |
| App Temporary Audio Buffers | macOS | Export / neural preview temp files | System `temporaryDirectory` (`ScriptReader_*`, `kokoro_*`, etc.) | OS per-user temp dir | **24 hours** (auto-swept on app launch) | Auto-sweep, **Clean Temp Files**, or **Delete All Local Data** |
| Synthesized & Recorded Audio | iOS | Kokoro TTS / Mic / DSP | iOS App Sandbox `temporaryDirectory` | `FileProtectionType.completeUnlessOpen` | Until user clears or iOS purges | **Delete All Local Audio & Temp Files** (Privacy tab) |
| Companion Synthesis Temp WAVs | `iPhonePWA` (`server.py`) | `/api/synthesize` request | `tempfile.TemporaryDirectory` (`0700`) | Deleted immediately on response completion | **Seconds (request lifetime)** | Automatic `with TemporaryDirectory()` teardown |
| Companion Access Logs | `iPhonePWA` (`server.py`) | HTTP requests | stdout (structured JSON: ts, client IP, method, path, status) | **Zero** script text, headers, or tokens logged | Ephemeral terminal session | Terminal close |

## 2. Data Minimization Changes Implemented
1. Enforced owner-only POSIX permissions (`0700` directories, `0600` JSON files) in `HistoryStore.swift`.
2. Added automatic 24-hour startup cleanup of app-owned temp audio files (`HistoryStore.cleanupTemporaryFiles`).
3. Added `FileProtectionType.completeUnlessOpen` to iOS synthesized, recorded, processed, and exported files in `iOSAudioEngine.swift`.
4. Added self-service **Export Local Data (JSON)** and **Permanent Local Data Deletion** across macOS, iOS, and `iPhonePWA`.
5. Replaced `server.py` default `SimpleHTTPRequestHandler` logs with sanitized structured JSON logs that never record script contents or auth tokens.
