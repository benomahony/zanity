import { first } from "./first";
import { second } from "./second";
import { third } from "./third";

export const value = first + second + third;
export type Value = typeof value;
