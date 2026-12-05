class Finding {
  line = 0;
}

class Store {
  rows = 0;
}

export function sortFindings(found: Finding[]): number {
  return found.length;
}

export function countFindings(store: Store): number {
  return store.rows;
}

export function dropFinding(): void {}
