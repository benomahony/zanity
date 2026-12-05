class Finding {}

class Store {
  constructor() {
    this.rows = 0;
  }
}

export function sortFindings(found) {
  return found.map(() => new Finding());
}

export function countFindings(found) {
  return found.length + new Store().rows;
}

export function dropFinding() {}
