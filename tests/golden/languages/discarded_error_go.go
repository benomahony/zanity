package discard

import fs "os"

func load() (string, error) { return "", nil }
func tuple() (string, int) { return "", 1 }
func flush() error { return nil }
func group() (first, second int, err error) { return 1, 2, nil }

func ignores(path string) string {
	fromLocal, _ := load()
	_, _ = fs.ReadFile(path)
	_ = flush()
	_, value, _ := group()
	_ = value
	return fromLocal
}

func checked(path string) error {
	_, err := fs.Open(path)
	if err != nil {
		return err
	}
	_, err = load()
	return err
}

func ordinaryTuple() string {
	value, _ := tuple()
	return value
}

func cleanup(path string) {
	// This optional file is never read and the caller can't do anything if cleaning up fails.
	_ = fs.WriteFile(path, nil, 0600) // zanity: ignore[discarded-error]
}

func localShadow() {
	load := tuple
	_, _ = load()
}

type fakeOS struct{}
func (fakeOS) ReadFile(string) (string, int) { return "", 1 }

func importShadow(path string, fs fakeOS) {
	_, _ = fs.ReadFile(path)
}

func innerShadow(path string) {
	{ fs := fakeOS{}; _, _ = fs.ReadFile(path) }
	_, _ = fs.ReadFile(path)
}
