import XCTest
@testable import SzkolnyVulcan

final class VulcanPlaceholderTests: XCTestCase {
    func testLoginType() {
        XCTAssertEqual(VulcanEdziennik.loginType, .vulcan)
    }
}
