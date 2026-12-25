import XCTest
@testable import Forgely

final class WorkoutInputTests: XCTestCase {
    func testZeroPlaceholdersClearOnFocus() {
        XCTAssertTrue(Logic.isZeroPlaceholder(""))
        XCTAssertTrue(Logic.isZeroPlaceholder("0"))
        XCTAssertTrue(Logic.isZeroPlaceholder("0.0"))
        XCTAssertTrue(Logic.isZeroPlaceholder("0."))
        XCTAssertTrue(Logic.isZeroPlaceholder(" 0 "))
        XCTAssertFalse(Logic.isZeroPlaceholder("0.5"))
        XCTAssertFalse(Logic.isZeroPlaceholder("2.5"))
        XCTAssertFalse(Logic.isZeroPlaceholder("135"))
        XCTAssertFalse(Logic.isZeroPlaceholder("8"))

        XCTAssertEqual(Logic.draftOnFocus("0"), "")
        XCTAssertEqual(Logic.draftOnFocus("0.0"), "")
        XCTAssertEqual(Logic.draftOnFocus(""), "")
        XCTAssertEqual(Logic.draftOnFocus("135"), "135")
        XCTAssertEqual(Logic.draftOnFocus("2.5"), "2.5")
        XCTAssertEqual(Logic.draftOnFocus("8"), "8")
    }

    func testWeightDraftStripsLeadingZerosAndKeepsDecimals() {
        XCTAssertEqual(Logic.sanitizeWeightDraft("0135"), "135")
        XCTAssertEqual(Logic.sanitizeWeightDraft("01"), "1")
        XCTAssertEqual(Logic.sanitizeWeightDraft("00"), "0")
        XCTAssertEqual(Logic.sanitizeWeightDraft("0"), "0")
        XCTAssertEqual(Logic.sanitizeWeightDraft("0.5"), "0.5")
        XCTAssertEqual(Logic.sanitizeWeightDraft("0."), "0.")
        XCTAssertEqual(Logic.sanitizeWeightDraft(".5"), "0.5")
        XCTAssertEqual(Logic.sanitizeWeightDraft("00.5"), "0.5")
        XCTAssertEqual(Logic.sanitizeWeightDraft("2.5"), "2.5")
        XCTAssertEqual(Logic.sanitizeWeightDraft("135"), "135")
        XCTAssertEqual(Logic.sanitizeWeightDraft("62,5"), "62.5")
        XCTAssertEqual(Logic.sanitizeWeightDraft("12.3.4"), "12.34")
        XCTAssertEqual(Logic.sanitizeWeightDraft("13a5"), "135")
        XCTAssertEqual(Logic.sanitizeWeightDraft(""), "")
    }

    func testRepsDraftStripsLeadingZeros() {
        XCTAssertEqual(Logic.sanitizeRepsDraft("08"), "8")
        XCTAssertEqual(Logic.sanitizeRepsDraft("0"), "0")
        XCTAssertEqual(Logic.sanitizeRepsDraft("00"), "0")
        XCTAssertEqual(Logic.sanitizeRepsDraft("10"), "10")
        XCTAssertEqual(Logic.sanitizeRepsDraft("12"), "12")
        XCTAssertEqual(Logic.sanitizeRepsDraft("1.5"), "15")
        XCTAssertEqual(Logic.sanitizeRepsDraft(""), "")
        XCTAssertEqual(Logic.sanitizeRepsDraft("08a"), "8")
    }

    func testParseWeightAndRepsAfterSanitizing() {
        XCTAssertEqual(Logic.parseWeight("135"), 135)
        XCTAssertEqual(Logic.parseWeight("0135"), 135)
        XCTAssertEqual(Logic.parseWeight("0.5"), 0.5)
        XCTAssertEqual(Logic.parseWeight("2.5"), 2.5)
        XCTAssertEqual(Logic.parseWeight(" 62.5 "), 62.5)
        XCTAssertEqual(Logic.parseWeight("62,5"), 62.5)
        XCTAssertEqual(Logic.parseWeight("0"), 0)
        XCTAssertNil(Logic.parseWeight(""))
        XCTAssertNil(Logic.parseWeight("."))
        XCTAssertNil(Logic.parseWeight("heavy"))
        XCTAssertNil(Logic.parseWeight("-10"))
        XCTAssertNil(Logic.parseWeight("2001"))

        XCTAssertEqual(Logic.parseReps("8"), 8)
        XCTAssertEqual(Logic.parseReps("08"), 8)
        XCTAssertEqual(Logic.parseReps("0"), 0)
        XCTAssertEqual(Logic.parseReps("12"), 12)
        XCTAssertNil(Logic.parseReps(""))
        XCTAssertNil(Logic.parseReps("abc"))
        XCTAssertNil(Logic.parseReps("1000"))
    }

    func testEmptyBlurRestoresPreviousValidValue() {
        XCTAssertEqual(Logic.committedWeight(draft: "", fallback: 135), 135)
        XCTAssertEqual(Logic.committedWeight(draft: "", fallback: 0), 0)
        XCTAssertEqual(Logic.committedWeight(draft: "0.5", fallback: 135), 0.5)
        XCTAssertEqual(Logic.committedWeight(draft: "heavy", fallback: 95), 95)
        XCTAssertEqual(Logic.trimNumber(Logic.committedWeight(draft: "", fallback: 0)), "0")

        XCTAssertEqual(Logic.committedReps(draft: "", fallback: 8), 8)
        XCTAssertEqual(Logic.committedReps(draft: "", fallback: 0), 0)
        XCTAssertEqual(Logic.committedReps(draft: "08", fallback: 5), 8)
        XCTAssertEqual(Logic.committedReps(draft: "nope", fallback: 10), 10)
    }
}
