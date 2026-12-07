enum LoadFailure: Error { case missing }
func load() throws -> [Int] { throw LoadFailure.missing }
func empty() -> [Int] {
    do { return try load() }
    catch { return [] } // expect empty
}
func fabricated() -> [Int] {
    do { return try load() }
    catch { return [2] } // expect fabricated
}
func mixed(_ cached: Int) -> [Int] {
    do { return try load() }
    catch { return [cached, 2] }
}
