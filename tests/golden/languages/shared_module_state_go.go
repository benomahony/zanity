package cache

var seen = map[string]int{}
var snapshot = []int{1}
var shadowed = []int{}
const immutable = 42

func remember(key string, value int) { seen[key] = value }
func discard(key string) { delete(seen, key) }
func local(shadowed []int) { shadowed[0] = 1 }
func alsoLocal() { shadowed := []int{0}; shadowed[0] = 1 }
func read() int { return snapshot[0] + immutable }

var (
    pending = make(map[string]int)
    lookup = make([]int, 1)
)

func schedule(key string) { pending[key] = lookup[0] }
