type User = { id: string };
function fromDecoder(raw: string, JSON: { parse(s: string): unknown }): User {
  return JSON.parse(raw) as User;
}
