package expiration

import (
	"testing"
	"time"
)

// Reduced from a wall-clock wait in runs-fleet's expiration test.
func TestDeadlineExpires(t *testing.T) {
	started := time.Now()
	deadline := started.Add(time.Millisecond)
	time.Sleep(10 * time.Millisecond)
	if time.Now().Before(deadline) {
		t.Fatal("deadline has not expired")
	}
}
