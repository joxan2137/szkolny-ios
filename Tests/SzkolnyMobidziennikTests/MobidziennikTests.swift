import XCTest
@testable import SzkolnyMobidziennik

final class MobidziennikPlaceholderTests: XCTestCase {
    func testLoginType() {
        XCTAssertEqual(MobidziennikEdziennik.loginType, .mobidziennik)
    }
}
