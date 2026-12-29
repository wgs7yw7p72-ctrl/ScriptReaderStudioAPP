import Foundation
import Testing
@testable import CoreModels

@Test func kokoroTextNormalizerExpandsNumbersAndUnitsForLexiconOnlyTTS() {
    #expect(KokoroTextNormalizer.normalize("Module 1") == "Module one")
    #expect(KokoroTextNormalizer.normalize("FY 2027 plan") == "FY twenty twenty seven plan")
    #expect(KokoroTextNormalizer.normalize("Give 15 mg and 98.6% oxygen") == "Give fifteen milligram and ninety eight point six percent oxygen")
    #expect(KokoroTextNormalizer.normalize("Cost is $50 or $12.50") == "Cost is fifty dollars or twelve dollars and fifty cents")
    #expect(KokoroTextNormalizer.normalize("1st shift and 3rd floor") == "first shift and third floor")
}
