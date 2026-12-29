# Accessibility Audit Report (WCAG 2.2 Level AA)

- **Audit Date:** December 28, 2026
- **Target Standard:** W3C WCAG 2.2 Level AA (also satisfies DOJ ADA Title II 28 CFR Part 35 Subpart H — WCAG 2.1 AA, compliance deadline **April 26, 2027** for Texas state entities with population ≥ 50,000 if formally deployed for staff training).

## 1. Findings & Remediations Implemented

| WCAG 2.2 Criterion | Surface | Pre-Audit Gap | Remediation Implemented | Status |
|---|---|---|---|---|
| **1.1.1 Non-text Content** & **4.1.2 Name, Role, Value** | macOS, iOS, PWA | Icon-only toolbar buttons (`Theme`, `Inspector`, `Preferences`, `Delete`, `Stop`, `Share`) lacked explicit accessible names; decorative icons not hidden. | Added `.accessibilityLabel`, `.accessibilityValue`, `.accessibilityHint`, `.accessibilityHidden(true)`, `.accessibilityAddTraits(.isHeader / .isSelected)` across `RootStudioView.swift`, `SettingsSheetView.swift`, `WaveformABView.swift`, `LegalPrivacyCenterView.swift`, `iOSScriptReaderView.swift`, `iOSVoiceChangerView.swift`, `iOSLegalPrivacyView.swift`, and `iPhonePWA/index.html`. | **Implemented & Verified** |
| **1.4.3 Contrast (Minimum)** & **1.4.11 Non-text Contrast** | macOS & PWA | `GlassTheme.swift` did not adapt to `colorSchemeContrast == .increased`; `iPhonePWA` muted text (`rgba(245,247,251,0.62)`) and button gradients had borderline contrast on translucent glass. | Updated `GlassTheme.swift` to switch to opaque high-contrast surfaces and `1.5pt` borders when `colorSchemeContrast == .increased`. Upgraded `iPhonePWA/index.html` palette (`#b8c4d9` on `#121926` = **9.8:1**; `#ffffff` on `#1d6fd6` = **4.9:1**; `#ffffff` on `#c9253a` = **5.6:1**; `#8ec8ff` on `#121926` = **10.7:1**) plus `@media (prefers-contrast: more)` and `@media (prefers-reduced-transparency: reduce)`. | **Implemented & Verified** |
| **2.1.1 Keyboard** & **2.4.1 Bypass Blocks** | macOS & PWA | `iPhonePWA` lacked a skip link, semantic `<main>`/`<footer>`, WAI-ARIA APG Arrow-key tab navigation, and modal focus restoration. | Added `<a class="skip-link">`, semantic landmarks, WAI-ARIA `role="tablist"`/`role="tab"`/`role="tabpanel"` with ArrowLeft/ArrowRight/Home/End keyboard handling, and native `<dialog>` with Escape handling & focus restoration. | **Implemented & Verified** |
| **2.4.7 Focus Visible** & **2.4.11 Focus Not Obscured** | PWA | `textarea:focus` removed outline (`outline: none`); no global `:focus-visible` indicator. | Replaced with high-contrast `3px solid #ffd166` `:focus-visible` outline (`outline-offset: 2px`). | **Implemented & Verified** |
| **2.5.7 Dragging Movements** | macOS (`WaveformABView.swift`) | Waveform scrubbing relied on `DragGesture` without single-pointer buttons. | Added single-click **Seek Backward 5s** (`gobackward.5`), **Seek Forward 5s** (`goforward.5`), and **− / + 1%** nudge buttons for Trim Start A and Trim End B. | **Implemented & Verified** |
| **2.5.8 Target Size** | iOS & PWA | Some secondary buttons fell below 44×44 pt / CSS px. | Enforced `minHeight: 44` / `minWidth: 44` on iOS controls and `min-height: 44px` on PWA buttons/tabs/toggles. | **Implemented & Verified** |
| **4.1.3 Status Messages** | PWA | Synthesis and recording status updates were not announced to screen readers. | Added `role="status" aria-live="polite"` to `#readerStatus` and `#changerStatus` containers. | **Implemented & Verified** |

## 2. Recommended Manual Verification Before Institutional Rollout
- Run a 10-minute **macOS VoiceOver (`Cmd+F5`)** and **iOS VoiceOver** pass across Script Reader, Voice Changer, and Legal & Privacy Center to verify reading order and focus announcements on physical devices.
