import XCTest
@testable import SzkolnyPodlasie

final class PodlasiePlaceholderTests: XCTestCase {
    func testLoginType() {
        XCTAssertEqual(PodlasieEdziennik.loginType, .podlasie)
    }
}
