import Foundation

/// Centralized, single-source-of-truth compliance, business, and legal metadata
/// shared across Script Reader Studio.
public enum ComplianceInfo {
    public static let appName = "Script Reader Studio"
    public static let policyVersion = "1.0.1"
    public static let effectiveDate = "2026-12-28"

    // MARK: - Centralized Developer & Contact Information
    public static let legalEntityName = "Alejandro Lopez (Individual Developer)"
    public static let tradingName = "Script Reader Studio"
    public static let businessAddress = "Austin, Texas, USA"
    public static let supportEmail = "alexsmarthelp@gmail.com"
    public static let privacyContact = "alexsmarthelp@gmail.com"
    public static let distributionModel = "Apple App Store & Direct Download — Free Permanently (Zero IAPs, Zero Subscriptions, Zero Ads)"
    public static let governingLaw = "State of Texas, USA (Venue & Dispute Terms Pending Legal Review)"

    // MARK: - Core Architecture & Safety Notices
    public static let architectureSummary =
        "Script Reader Studio (macOS and iOS native apps) operates 100% on-device with zero outbound internet requests, zero analytics, zero telemetry, zero advertising trackers, and zero cloud uploads. The optional Local Companion (iPhonePWA) runs on your local machine (localhost by default, or local LAN only when explicitly enabled with a pairing token) and does not transmit data to external servers."

    public static let nonPHINotice =
        "Training & Non-PHI Notice: This software is intended for general narration, educational, and non-PHI clinical training scripts. Do not enter Protected Health Information (PHI) or real patient identifiers unless your organization has formally assessed, approved, and configured device encryption and institutional controls."

    public static let privacySummary = """
    • Data Collected by Developer: None. We do not operate servers, user accounts, crash reporting, analytics, or telemetry.
    • Local On-Device Storage (macOS): Conversion history (capped at 100 entries), custom pronunciation rules, custom voice presets, and saved audio takes are stored strictly on your Mac in ~/Library/Application Support/ScriptReaderStudio/ with owner-only (0700/0600) permissions.
    • Optional recovery keeps open scripts and revisions in Recovery.json. Local data export includes these drafts. Disabling recovery clears that file. User-saved projects include up to 20 revisions and remain wherever saved, including any synchronized folder you choose.
    • Microphone & Audio Access: Used solely when you explicitly start recording or live monitoring. Audio is processed locally via Apple AVAudioEngine and never leaves your device.
    • Retention & Deletion: Previews over 24 hours old are cleared at startup. Export includes metadata, settings for saved presets, rules, recovery drafts and take filenames. Use this center to delete app-managed data. Open scripts and separately saved projects and exports remain.
    • Children's Privacy: This utility is designed for adult professional and general use and collects no personal information online from any age group.
    """

    public static let termsSummary = """
    • Pricing & Distribution: Provided free permanently via Apple App Store and direct download, with zero in-app purchases, zero subscriptions, and zero advertisements.
    • License & Permitted Use: Provided for local text-to-speech narration and audio voice processing. You retain ownership of all scripts you author and audio you record.
    • Prohibited Use: Do not use voice transformation features for impersonation, fraud, unlawful surveillance, non-consensual voice cloning, or unauthorized handling of regulated personal data (including PHI without institutional approval).
    • Local Responsibility: Because all data stays on your device, you are responsible for device security, backups, and compliance with applicable workplace or privacy policies.
    • Warranty, Liability & Governing Law [Legal Review Required]: Provided "as is" without warranties of any kind, to the maximum extent permitted by applicable law. Governed by the laws of the State of Texas, USA (venue and dispute resolution clauses require counsel review prior to public release).
    """

    public static let nonApplicableDisclosures = """
    • Refund & Billing Policy: Not applicable — Script Reader Studio is free permanently with zero in-app purchases, subscriptions, payment processors, or fees.
    • Cookie & Tracking Policy: Not applicable to native macOS/iOS apps (zero cookies, zero third-party trackers, zero advertising SDKs; declared in PrivacyInfo.xcprivacy). The optional Local Companion uses zero cookies, zero localStorage, and zero external scripts.
    • Email Marketing & Unsubscribe: Not applicable — the application collects no email addresses and sends no marketing or transactional emails.
    • Reviews & Endorsements: Zero third-party reviews, ratings, or testimonials are embedded in the application.
    """

    public static let accessibilityStatement = """
    Target Standard: WCAG 2.2 Level AA (and Apple Human Interface Guidelines for macOS/iOS accessibility).

    Implemented Measures:
    • Screen Reader Support: Meaningful accessibility labels, hints, and values on controls, icon buttons, and waveform views.
    • Visual & Contrast Support: Full support for System/Light/Dark appearance, Increase Contrast (high-contrast opaque surfaces and stronger borders), Reduce Transparency, and Reduce Motion.
    • Keyboard & Single-Pointer Access: Full keyboard navigation, documented shortcuts (Cmd+1/2, Cmd+O, Cmd+Opt+I, Cmd+,, Cmd+?), and single-pointer seek/nudge controls as alternatives to waveform dragging.

    Known Limitations & Feedback:
    • Waveform visual rendering is supplemented with numeric time, loudness metrics, and step controls. To report an accessibility barrier, contact: \(privacyContact).
    """

    public static let thirdPartyNotices = """
    1. sherpa-onnx (v2.0.4) — Apache License 2.0 (k2-fsa/sherpa-onnx).
       GPL-free build (espeak-ng removed; CVE-2026-108954 resolved in >= 2.0.1). PrivacyInfo.xcprivacy is bundled for macOS and iOS; verify upstream binary provenance and legal review before external distribution.
    2. ONNX Runtime (v1.28.2) — MIT License (Microsoft Corporation / csukuangfj/onnxruntime-libs).
    3. Kokoro-82M v1.0 / kokoro-multi-lang-v1_0 — Apache License 2.0 model weights (hexgrad/Kokoro-82M).
       Voice Embedding Attributions: Certain multilingual voice embeddings in voices.bin require attribution under CC BY 3.0 / CC BY 4.0 (including Koniwa tnc and ff_siwis).
    4. Apple Frameworks (SwiftUI, AVFoundation, AppKit, Foundation) & SF Symbols — Apple Xcode & Apple SDKs Agreement (SF Symbols used strictly in Apple-platform UI; app icons are original artwork).
    """
}
