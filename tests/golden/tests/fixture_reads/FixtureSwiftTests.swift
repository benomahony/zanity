import XCTest

final class FixtureSwiftTests: XCTestCase {
    func testReadsRepoFixture() {
        _ = FileManager.default.contents(atPath: "fixtures/case.json")
        _ = fopen("testdata/case.json", "rb")
        _ = FileManager.default.contents(atPath: "settings.toml")
        _ = fopen("fixtures/case.json", "w")
    }
}
