import { handle as billing } from "./billing.ts";
import { handle as shipping } from "./shipping.ts";
import { handle as tax } from "./tax.ts";

export const handlers = [billing, shipping, tax];
