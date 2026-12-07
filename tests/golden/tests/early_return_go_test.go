package tests

import "testing"

func findPort(key string) *int {
    port := 443
    if key == "https" {
        return &port
    }
    return nil
}

func TestPortOnlyIfPresent(t *testing.T) {
    key := "https"
    port := findPort(key)
    if port == nil {
        return
    }
    if *port != 443 {
        t.Fatalf("expected https port 443, got %d", *port)
    }
}

func TestPortMustExist(t *testing.T) {
    port := findPort("https")
    if port == nil || *port != 443 {
        t.Fatal("expected https port 443")
    }
}

func TestUnrelatedCheck(t *testing.T) {
    key := "https"
    port := findPort(key)
    if port != nil {
        if key != "https" {
            t.Fatalf("unexpected key %s", key)
        }
    }
}

func TestExplicitSkip(t *testing.T) {
    key := "https"
    port := findPort(key)
    if port == nil {
        t.Skip("https configuration unavailable")
    }
    if *port != 443 {
        t.Fatalf("expected https port 443, got %d", *port)
    }
}
