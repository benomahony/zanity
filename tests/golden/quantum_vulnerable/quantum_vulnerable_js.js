import { generateKeyPairSync, randomBytes } from "node:crypto";

export function legacyKey() {
  return generateKeyPairSync("rsa", { modulusLength: 3072 });
}

export function migratedKey() {
  return generateKeyPairSync("ml-kem-768");
}

export function randomSeed() {
  return randomBytes(32);
}
