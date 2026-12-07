var seen: [String: Int] = [:]
let snapshot = [1]
var shadowed: [Int] = []
let immutable = 42

func remember(_ key: String, _ value: Int) { seen[key] = value }
func discard(_ key: String) { seen.removeValue(forKey: key) }
func local(_ shadowed: inout [Int]) { shadowed.append(1) }
func alsoLocal() { var shadowed: [Int] = []; shadowed.append(1) }
func read() -> Int { snapshot[0] + immutable }

var pending = Set<Int>()

func schedule(_ n: Int) { pending.insert(n) }
