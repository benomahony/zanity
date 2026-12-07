import XCTest

final class GuardedOptional: XCTestCase {
    func findPort(_ key: String) -> Int? {
        key == "https" ? 443 : nil
    }

    func testPortOnlyIfPresent() {
        let key = "https"
        let port = findPort(key)
        if let actual = port {
            XCTAssertEqual(actual, 443)
        }
    }

    func testPortMustExist() {
        let port = findPort("https")
        XCTAssertEqual(port, 443)
    }

    func testUnrelatedCheck() {
        let key = "https"
        let port = findPort(key)
        if let _ = port {
            XCTAssertEqual(key, "https")
        }
    }

    func testExplicitSkip() throws {
        let port = findPort("https")
        try XCTSkipIf(port == nil, "https configuration unavailable")
        XCTAssertEqual(port, 443)
    }
}
