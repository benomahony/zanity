package discard

type error = int

func load() (string, error) { return "not an error", 2 }

func ordinaryValue() string {
	value, _ := load()
	return value
}
