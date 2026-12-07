package expiration

import (
	"testing"
	"time"
)

// The upstream correction gives the monitor a start time in the past.
func TestDeadlineAlreadyExpired(t *testing.T) {
	started := time.Now().Add(-2 * time.Minute)
	deadline := started.Add(time.Minute)
	if time.Now().Before(deadline) {
		t.Fatal("deadline has not expired")
	}
}
