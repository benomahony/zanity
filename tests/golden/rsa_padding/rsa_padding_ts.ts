import * as crypto from "crypto";

export function seal(key: crypto.KeyLike, data: Buffer): Buffer {
  return crypto.publicEncrypt({ key, padding: crypto.constants.RSA_PKCS1_PADDING }, data);
}

export function sealSafely(key: crypto.KeyLike, data: Buffer): Buffer {
  return crypto.publicEncrypt({ key, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING }, data);
}
