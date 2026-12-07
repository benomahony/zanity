import XCTest

final class FixtureSwiftTests: XCTestCase {
    func testRunsFixtureProcess() {
        _ = posix_spawn(&pid, "./fixtures/helper", nil, nil, argv, environment)
        _ = posix_spawn(&pid, "/tmp/helper", nil, nil, argv, environment)
        _ = posix_spawn(&pid, command, nil, nil, argv, environment)
    }
}
