import Testing
@testable import CoreModels

@Test func pronunciationRuleRoundTrip() {
    let text = """
    # Comment line
    ASH = Austin State Hospital
    eMAR = E M A R
    """
    let rules = PronunciationRule.parseLines(text)
    #expect(rules.count == 2)
    #expect(rules[0].written == "ASH")
    #expect(rules[0].spoken == "Austin State Hospital")
    #expect(PronunciationRule.formatLines(rules) == "ASH = Austin State Hospital\neMAR = E M A R")
}

@Test func scriptStatsComputation() {
    let stats = ScriptStats.compute(text: "One two three.\nFour five six.", wordsPerMinute: 120, extraPauseMs: 2000)
    #expect(stats.wordCount == 6)
    #expect(stats.lineCount == 2)
    #expect(stats.estimatedSeconds == 5)
    #expect(stats.formattedRuntime == "0:05")
}

@Test func localDSPVoicesPopulated() {
    #expect(VoiceProfile.localDSPVoices.count == LocalDSPPreset.allCases.count)
}

@Test func complianceNoticesReflectVerifiedSherpaV2AndAttributions() {
    #expect(ComplianceInfo.thirdPartyNotices.contains("sherpa-onnx (v2.0.4)"))
    #expect(!ComplianceInfo.thirdPartyNotices.contains("1.13.8"))
    #expect(ComplianceInfo.thirdPartyNotices.contains("Koniwa tnc"))
    #expect(ComplianceInfo.thirdPartyNotices.contains("ff_siwis"))
    #expect(ComplianceInfo.thirdPartyNotices.contains("ONNX Runtime (v1.28.2)"))
}
