# Refund, Cookie, Consent, Email & Consumer Protection Disclosures

- **Policy Version:** 1.0.1
- **Effective Date:** December 28, 2026

## 1. Refund Policy (Requirement 3 — Not Applicable Currently)
- **Current Status:** Script Reader Studio is free permanently (Apple App Store & direct download) with **zero** payment processors, **zero** in-app purchases, **zero** paid subscriptions, and **zero** automatic renewals.
- **Future Paid Release Readiness:** If the app is ever sold on the Apple App Store or directly, this policy must be updated before launch to specify: (a) App Store refund requests via `reportaproblem.apple.com` (subject to Apple Media Services Terms), (b) statutory consumer withdrawal rights (e.g., EU 14-day digital content rules where applicable), and (c) processing timelines and support contact (alexsmarthelp@gmail.com).

## 2. Cookie & Local Storage Policy (Requirements 4 & 5)
Verified inventory across all three targets (macOS, iOS, and `iPhonePWA`):

| Storage Technology | Target | Name / Path | Provider | Purpose | Category | Duration | Consent Required? |
|---|---|---|---|---|---|---|---|
| HTTP Cookies | All | None (`0` cookies) | N/A | N/A | N/A | N/A | No |
| `localStorage` / `sessionStorage` / `IndexedDB` | `iPhonePWA` | None (`0` keys) | N/A | N/A | N/A | N/A | No |
| Tracking Pixels / Analytics / Ad SDKs | All | None (`0` trackers) | N/A | N/A | N/A | N/A | No |
| Local JSON / Audio Files | macOS | `~/Library/Application Support/ScriptReaderStudio/` | First-party on-device | User history, pronunciation rules, custom presets, saved takes | Strictly necessary local app state | Until user deletes | No (on-device user action) |
| Sandbox Temp Files | iOS | App `temporaryDirectory` (`FileProtectionType.completeUnlessOpen`) | First-party on-device | Temporary TTS WAV and recorded/processed audio | Strictly necessary local app state | Until user clears or OS purges | No (on-device user action) |

- **Cookie Consent Banner (Requirement 5):** **Not applicable** because zero cookies, zero browser storage keys, and zero third-party trackers exist. If any analytics or non-essential storage is ever added to a web surface, an equally prominent Accept All / Reject All / Customize Preferences banner must be implemented before loading non-essential scripts.

## 3. Form Consent, Dark Patterns, Hidden Fees, Reviews & Email Unsubscribe (Requirements 6, 9, 10, 11, 18)
- **Form Consent (Req 6):** Not applicable — zero registration, checkout, newsletter, or personal-data collection forms exist.
- **Dark Patterns (Req 9):** Verified clean — zero deceptive buttons, artificial urgency, confirmshaming, preselected paid options, or obstructive deletion flows. Local data deletion is accessible in two clicks from the Legal & Privacy Center with neutral Cancel / Delete buttons.
- **Hidden Fees (Req 10):** Verified clean — zero fees, trials, or billing flows.
- **Fake Reviews (Req 11):** Verified clean — zero customer testimonials, ratings, or endorsements exist in the app or `README.md`.
- **Email Unsubscribe System (Req 18):** Not applicable — zero email addresses are collected and zero marketing or automated emails are sent.
