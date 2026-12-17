import XCTest
@testable import PrivateDomain

final class ThinkingMochiTests: XCTestCase {
    @MainActor func testRoundMochiLoop() {
        XCTAssertEqual(ThinkingMochi.frames.count, 80)
        XCTAssertTrue(ThinkingMochi.frames.allSatisfy { $0.width == 96 && $0.height == 96 })
        XCTAssertEqual(ThinkingMochi.index(at: 0), 0)
        XCTAssertEqual(ThinkingMochi.index(at: 3.19), 79)
        XCTAssertEqual(ThinkingMochi.index(at: 3.2), 0)
    }
}
