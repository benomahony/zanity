class Invoice { private clientId: string = ""; constructor(private clientName: string, other: number) {} }
interface Row { client: string; "client-x": number }
type T = { clientRef: string };
enum Kind { Client, Other = 2 }
