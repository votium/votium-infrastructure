import {RSABSSA} from "@cloudflare/blindrsa-ts";
import {mkdirSync, writeFileSync} from "node:fs";
import {dirname} from "node:path";
import {identity} from "./voter-identity.mjs";

const BASE = process.env.BASE_URL || "http://localhost:3000";
const ELECTION = process.env.ELECTION_ID || "eleccion-2026";
const COUNT = parseInt(process.env.COUNT || "200", 10);
const START_INDEX = parseInt(process.env.START_INDEX || "0", 10);
const OUT = process.env.OUT || "../data/voters.json";

const suite = RSABSSA.SHA384.PSS.Deterministic();
const ALG = {name: "RSA-PSS", hash: "SHA-384"};

const toB64 = (u8) => Buffer.from(u8).toString("base64");
const fromB64 = (s) => new Uint8Array(Buffer.from(s, "base64"));
const toHex = (u8) => Buffer.from(u8).toString("hex");
const pemToDer = (pem) =>
  fromB64(pem.replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""));
const voteMessage = (electionId, nullifier) =>
  new TextEncoder().encode(`votium|v1|${electionId}|${nullifier}`);

// Inicia sesión con el primer votante del lote solo para leer la clave pública (no vota)
async function fetchBallot() {
  const first = identity(START_INDEX);
  const login = await fetch(`${BASE}/api/v1/auth/electors/login-direct`, {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify({email: first.email, password: first.password}),
  });
  if (login.status !== 200) {
    throw new Error(`login falló: ${login.status} ${await login.text()}`);
  }
  const cookie = (login.headers.getSetCookie?.()[0] ?? "").split(";")[0];

  const res = await fetch(
    `${BASE}/api/v1/vote-processing/elections/${ELECTION}/ballot`,
    {
      headers: {Cookie: cookie},
    },
  );
  if (res.status !== 200) {
    throw new Error(`ballot falló: ${res.status} ${await res.text()}`);
  }
  return res.json();
}

async function main() {
  const ballot = await fetchBallot();
  const pub = await crypto.subtle.importKey(
    "spki",
    pemToDer(ballot.signingPublicKey),
    ALG,
    true,
    ["verify"],
  );

  const voters = [];
  const start = Date.now();

  for (let i = 0; i < COUNT; i++) {
    const id = identity(START_INDEX + i);
    const nullifier = toHex(crypto.getRandomValues(new Uint8Array(32)));
    const {blindedMsg, inv} = await suite.blind(
      pub,
      voteMessage(ELECTION, nullifier),
    );
    voters.push({
      email: id.email,
      password: id.password,
      nullifier,
      blindedMessage: toB64(blindedMsg),
      inv: toB64(inv),
    });
    if ((i + 1) % 100 === 0 || i + 1 === COUNT) {
      console.log(
        `${i + 1}/${COUNT} (${((Date.now() - start) / 1000).toFixed(1)} s)`,
      );
    }
  }

  mkdirSync(dirname(OUT), {recursive: true});
  writeFileSync(
    OUT,
    JSON.stringify({
      electionId: ELECTION,
      generatedAt: new Date().toISOString(),
      voters,
    }),
  );
  console.log(
    `Escribí ${voters.length} votantes (índices ${START_INDEX} a ${START_INDEX + COUNT - 1}) en ${OUT}`,
  );
  console.log("Regenera este archivo si la elección cambia de clave.");
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
