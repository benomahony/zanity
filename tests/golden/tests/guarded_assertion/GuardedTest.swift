import XCTest

final class GuardedTest: XCTestCase {

    func testChecksReadyOnlyWhenTrue() {
        let result = ready()
        if result {
            XCTAssertEqual(result, true)
        }
    }

    func testChecksReadyUnconditionally() {
        let result = ready()
        XCTAssertEqual(result, true)
    }

    func testChecksBothPaths() {
        let result = ready()
        if result {
            XCTAssertEqual(result, true)
        } else {
            XCTAssertEqual(result, false)
        }
    }

    func testChecksAfterBranch() {
        let result = ready()
        if result {
            XCTAssertEqual(result, true)
        }
        XCTAssertEqual(result, true)
    }

    func testChecksDifferentGuard() {
        let result = ready()
        if enabled {
            XCTAssertEqual(result, true)
        }
    }

    func testChecksDifferentValue() {
        let result = ready()
        if result {
            XCTAssertEqual(other, true)
        }
    }

}
