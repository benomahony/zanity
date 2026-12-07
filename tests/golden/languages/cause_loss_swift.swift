import Foundation

enum Failure: Error { case missing }
func load() throws { throw Failure.missing }

func loses() throws {
    do { try load() }
    catch { throw NSError(domain: "records", code: 1, userInfo: nil) }
}

func preserves() throws {
    do { try load() }
    catch { throw NSError(domain: "records", code: 1, userInfo: [NSUnderlyingErrorKey: error]) }
}
