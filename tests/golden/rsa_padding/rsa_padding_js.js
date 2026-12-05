const crypto = require("crypto");

function seal(key, data) {
  return crypto.publicEncrypt({ key, padding: crypto.constants.RSA_PKCS1_PADDING }, data);
}

function sealSafely(key, data) {
  return crypto.publicEncrypt({ key, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING }, data);
}

module.exports = { seal, sealSafely };
