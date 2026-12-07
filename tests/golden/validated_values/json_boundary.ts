type User = { id: string };
declare const raw: string;
declare function isUser(value: unknown): value is User;
const asserted = JSON.parse(raw) as User;
const decoded: unknown = JSON.parse(raw);
const narrowed = isUser(decoded) ? decoded : null;
