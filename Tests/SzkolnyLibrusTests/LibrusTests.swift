import XCTest
@testable import SzkolnyLibrus

final class LibrusPlaceholderTests: XCTestCase {
    func testLoginType() {
        XCTAssertEqual(LibrusEdziennik.loginType, .librus)
    }
}
