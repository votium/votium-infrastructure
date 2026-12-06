import http from "k6/http";
import exec from "k6/execution";
import {SharedArray} from "k6/data";
import {check, fail} from "k6";
import {Trend} from "k6/metrics";
import {RSABSSA} from "@cloudflare/blindrsa-ts";
import {b64ToBytes, bytesToB64, pemToDer} from "./lib/encoding.js";

const BASE_URL = __ENV.BASE_URL || "http://localhost:3000";
const ELECTION_ID = __ENV.ELECTION_ID || "eleccion-2026";
const PASSWORD = __ENV.PASSWORD || "SuperSecret123!";
const VOTERS_FILE = __ENV.VOTERS_FILE || "../../data/voters.json";
const VOTER_OFFSET = parseInt(__ENV.VOTER_OFFSET || "0", 10);

const API = `${BASE_URL}/api/v1`;
const VP = `${API}/vote-processing/elections/${ELECTION_ID}`;
const JSON_HEADERS = {"Content-Type": "application/json"};

const suite = RSABSSA.SHA384.PSS.Deterministic();
const KEY_ALG = {name: "RSA-PSS", hash: "SHA-384"};

// Se carga una sola vez y se comparte entre todos los VUs (no se copia por VU)
const voters = new SharedArray(
  "voters",
  () => JSON.parse(open(VOTERS_FILE)).voters,
);

const cryptoImportKey = new Trend("crypto_import_key_ms", true);
const cryptoFinalize = new Trend("crypto_finalize_ms", true);
const flowDuration = new Trend("vote_flow_ms", true);

export const options = {
  vus: 1,
  iterations: 1,
  thresholds: {
    checks: ["rate==1"],
    http_req_failed: ["rate==0"],
  },
};

async function timed(trend, fn) {
  const start = Date.now();
  const result = await fn();
  trend.add(Date.now() - start);
  return result;
}

export default async function () {
  const idx = VOTER_OFFSET + exec.scenario.iterationInTest;
  if (idx >= voters.length) {
    fail(
      `Se agotaron los votantes pregenerados (${voters.length}). Genera más con COUNT=...`,
    );
  }
  const voter = voters[idx];
  const flowStart = Date.now();

  // 1. Login (el cookie jar del VU guarda la cookie HttpOnly)
  const login = http.post(
    `${API}/auth/electors/login-direct`,
    JSON.stringify({email: voter.email, password: PASSWORD}),
    {headers: JSON_HEADERS, tags: {name: "POST login-direct"}},
  );
  if (
    !check(login, {
      "login 200": (r) => r.status === 200,
      "login expiresIn": (r) => r.json("expiresIn") === 3600,
    })
  ) {
    fail(`login falló: ${login.status} ${login.body}`);
  }

  // 2. Ballot
  const ballot = http.get(`${VP}/ballot`, {tags: {name: "GET ballot"}});
  if (
    !check(ballot, {
      "ballot 200": (r) => r.status === 200,
      "ballot ACTIVE": (r) => r.json("status") === "ACTIVE",
    })
  ) {
    fail(`ballot falló: ${ballot.status} ${ballot.body}`);
  }
  const ballotData = ballot.json();
  const candidates = ballotData.candidates;
  const candidateId = candidates[idx % candidates.length].candidateId;

  // 3. Estado de firma
  const status = http.get(`${VP}/signature/status`, {
    tags: {name: "GET signature/status"},
  });
  check(status, {
    "status 200": (r) => r.status === 200,
    "status CAN_REQUEST": (r) => r.json("state") === "CAN_REQUEST",
  });

  // 4. Firma ciega (el mensaje cegado ya viene pregenerado)
  const sign = http.post(
    `${VP}/signature`,
    JSON.stringify({blindedMessage: voter.blindedMessage}),
    {headers: JSON_HEADERS, tags: {name: "POST signature"}},
  );
  if (
    !check(sign, {
      "signature 200": (r) => r.status === 200,
      "signature trae blindSignature": (r) => !!r.json("blindSignature"),
    })
  ) {
    fail(`signature falló: ${sign.status} ${sign.body}`);
  }

  // 5. Finalizar (única operación cripto que queda en K6) y verificar
  const pub = await timed(cryptoImportKey, () =>
    crypto.subtle.importKey(
      "spki",
      pemToDer(ballotData.signingPublicKey),
      KEY_ALG,
      true,
      ["verify"],
    ),
  );
  const msg = new TextEncoder().encode(
    `votium|v1|${ELECTION_ID}|${voter.nullifier}`,
  );
  const sig = await timed(cryptoFinalize, () =>
    suite.finalize(
      pub,
      msg,
      b64ToBytes(sign.json("blindSignature")),
      b64ToBytes(voter.inv),
    ),
  );
  const valid = await suite.verify(pub, sig, msg);
  if (!check(valid, {"firma final verifica localmente": (v) => v === true})) {
    fail(
      "la firma final no verifica (¿el archivo de votantes es de otra clave?)",
    );
  }

  // 6. Voto anónimo: jar vacío para NO enviar la cookie
  const vote = http.post(
    `${VP}/votes`,
    JSON.stringify({
      candidateId,
      nullifier: voter.nullifier,
      signature: bytesToB64(sig),
    }),
    {
      headers: JSON_HEADERS,
      jar: new http.CookieJar(),
      tags: {name: "POST votes"},
    },
  );
  check(vote, {
    "votes 200": (r) => r.status === 200,
    "votes accepted": (r) => r.json("accepted") === true,
  });

  // 7. Reporte "ya voté" (sin espera)
  const voted = http.post(`${VP}/voted`, null, {tags: {name: "POST voted"}});
  check(voted, {"voted 204": (r) => r.status === 204});

  flowDuration.add(Date.now() - flowStart);
}
