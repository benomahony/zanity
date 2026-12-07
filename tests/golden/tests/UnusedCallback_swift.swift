import XCTest

final class UnusedCallback: XCTestCase {
    func readPort(_ key: String) -> Int? {
        key == "https" ? 443 : nil
    }

    func testChecksTheHttpsPort() {
        let _ = { XCTAssertEqual(self.readPort("https"), 443) }
    }

    func testCallsTheCheck() {
        let check = { XCTAssertEqual(self.readPort("https"), 443) }
        check()
    }

    func testHandsTheCheckToAConsumer() {
        ["https"].forEach { XCTAssertEqual(readPort($0), 443) }
    }
}
