type User = { id: string };
declare const raw: string;
declare const checkedElsewhere: User | null;
const id = (JSON.parse(raw) as User | null)!.id;
const guarded = (JSON.parse(raw) as User | null)?.id;
const unrelated = checkedElsewhere!.id;
