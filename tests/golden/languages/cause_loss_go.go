package cause

import fail "errors"
import "fmt"

func loses(original error) error {
	if original != nil {
		return fail.New("Loading failed.")
	}
	return nil
}

func preserves(original error) error {
	if original != nil {
		return fmt.Errorf("Loading failed: %w", original)
	}
	return nil
}

func forwards(original error) error {
	if original != nil {
		return original
	}
	return nil
}
