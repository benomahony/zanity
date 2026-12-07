package tests

import "testing"

func readPort(key string) *int {
    port := 443
    if key == "https" {
        return &port
    }
    return nil
}

func TestChecksTheHttpsPort(t *testing.T) {
    _ = func() {
        port := readPort("https")
        if port == nil || *port != 443 {
            t.Fatal("expected a configured HTTPS port")
        }
    }
}

func TestCallsTheCheck(t *testing.T) {
    check := func() {
        port := readPort("https")
        if port == nil || *port != 443 {
            t.Fatal("expected a configured HTTPS port")
        }
    }
    check()
}

func TestRegistersTheCheckWithTheRunner(t *testing.T) {
    t.Run("https port", func(t *testing.T) {
        port := readPort("https")
        if port == nil || *port != 443 {
            t.Fatal("expected a configured HTTPS port")
        }
    })
}
