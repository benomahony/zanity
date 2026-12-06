package checks

import "testing"

func TestChecksReadyOnlyWhenTrue(t *testing.T) {
    result := ready()
    if result {
        if result != true { t.Fatalf("ready: got %v", result) }
    }
}

func TestChecksReadyUnconditionally(t *testing.T) {
    result := ready()
    if result != true { t.Fatalf("ready: got %v", result) }
}

func TestChecksBothPaths(t *testing.T) {
    result := ready()
    if result {
        if result != true { t.Fatalf("ready: got %v", result) }
    } else {
        t.Fatal("not ready")
    }
}

func TestChecksAfterBranch(t *testing.T) {
    result := ready()
    if result {
        if result != true { t.Fatalf("ready: got %v", result) }
    }
    if result != true { t.Fatalf("ready: got %v", result) }
}

func TestChecksDifferentGuard(t *testing.T) {
    result := ready()
    if enabled {
        if enabled != true { t.Fatalf("ready: got %v", result) }
    }
}

func TestChecksDifferentValue(t *testing.T) {
    result := ready()
    if result {
        if other != true { t.Fatalf("ready: got %v", other) }
    }
}
