import XCTest
@testable import SzkolnyUsos

final class UsosPlaceholderTests: XCTestCase {
    func testLoginType() {
        XCTAssertEqual(UsosEdziennik.loginType, .usos)
    }
}
