import { handle as billing } from "./billing.js";
import { handle as shipping } from "./shipping.js";
import { handle as tax } from "./tax.js";

export const handlers = [billing, shipping, tax];
