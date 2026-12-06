import encoding from "k6/encoding";

const toArrayBuffer = (u8) =>
  u8.buffer.slice(u8.byteOffset, u8.byteOffset + u8.byteLength);

export const bytesToB64 = (u8) => encoding.b64encode(toArrayBuffer(u8), "std");

export const b64ToBytes = (b64) =>
  new Uint8Array(encoding.b64decode(b64, "std"));

export const bytesToHex = (u8) => {
  let out = "";
  for (let i = 0; i < u8.length; i++) {
    out += u8[i].toString(16).padStart(2, "0");
  }
  return out;
};

export const randomHex = (nBytes) =>
  bytesToHex(crypto.getRandomValues(new Uint8Array(nBytes)));

export const pemToDer = (pem) =>
  b64ToBytes(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""));
