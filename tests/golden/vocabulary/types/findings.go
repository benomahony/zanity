package findings

type Finding struct{ Line int }

type Store struct{ Rows int }

func SortFindings(found []Finding) int { return len(found) }

func CountFindings(store Store) int { return store.Rows }

func DropFinding() {}
