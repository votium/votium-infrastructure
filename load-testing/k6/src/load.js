import http from "k6/http";
import exec from "k6/execution";
import {SharedArray} from "k6/data";
import {check, fail, sleep} from "k6";
import {Trend} from "k6/metrics";
import {RSABSSA} from "@cloudflare/blindrsa-ts";
import {b64ToBytes, bytesToB64, pemToDer} from "./lib/encoding.js";
import {keepSessionCookie} from "./lib/session.js";

const BASE_URL = __ENV.BASE_URL || "http://localhost:3000";
const ELECTION_ID = __ENV.ELECTION_ID || "eleccion-2026";
const VOTERS_FILE = __ENV.VOTERS_FILE || "../../data/voters.json";
const VOTER_OFFSET = parseInt(__ENV.VOTER_OFFSET || "0", 10);

const PEAK_RATE = parseInt(__ENV.PEAK_RATE || "6", 10); // votantes por segundo en la meseta
const RAMP = __ENV.RAMP || "20s";
const HOLD = __ENV.HOLD || "40s";
const READERS = parseInt(__ENV.READERS || "5", 10); // usuarios consultando /results

const API = `${BASE_URL}/api/v1`;
const VP = `${API}/vote-processing/elections/${ELECTION_ID}`;
const JSON_HEADERS = {"Content-Type": "application/json"};

const suite = RSABSSA.SHA384.PSS.Deterministic();
const KEY_ALG = {name: "RSA-PSS", hash: "SHA-384"};

const voters = new SharedArray(
  "voters",
  () => JSON.parse(open(VOTERS_FILE)).voters,
);

const cryptoFinalize = new Trend("crypto_finalize_ms", true);
const flowDuration = new Trend("vote_flow_ms", true);

export const options = {
  noCookiesReset: true,
  scenarios: {
    voting: {
      executor: "ramping-arrival-rate",
      exec: "voteFlow",
      startRate: 1,
      timeUnit: "1s",
      preAllocatedVUs: Math.max(PEAK_RATE * 3, 10),
      maxVUs: Math.max(PEAK_RATE * 6, 20),
      stages: [
        {target: PEAK_RATE, duration: RAMP},
        {target: PEAK_RATE, duration: HOLD},
        {target: 0, duration: "10s"},
      ],
    },
    results_readers: {
      executor: "ramping-vus",
      exec: "readResults",
      startVUs: 0,
      stages: [
        {target: READERS, duration: RAMP},
        {target: READERS, duration: HOLD},
        {target: 0, duration: "10s"},
      ],
      gracefulRampDown: "5s",
    },
  },
  thresholds: {
    checks: ["rate>0.99"],
    http_req_failed: ["rate<0.01"],
    dropped_iterations: ["count==0"], // si falla, el generador no sostuvo la tasa
    vote_flow_ms: ["p(95)<5000"],
    "http_req_duration{name:POST signature}": ["p(95)<2000"],
    "http_req_duration{name:POST votes}": ["p(95)<2000"],
    "http_req_duration{name:GET results}": ["p(95)<1000"],
  },
};

async function timed(trend, fn) {
  const start = Date.now();
  const result = await fn();
  trend.add(Date.now() - start);
  return result;
}

export async function voteFlow() {
  const idx = VOTER_OFFSET + exec.scenario.iterationInTest;
  if (idx >= voters.length) {
    exec.test.abort(
      `Se agotaron los votantes (${voters.length}). Genera más con COUNT=... o baja PEAK_RATE/HOLD`,
    );
  }
  const voter = voters[idx];
  const flowStart = Date.now();

  const login = http.post(
    `${API}/auth/electors/login-direct`,
    JSON.stringify({email: voter.email, password: voter.password}),
    {headers: JSON_HEADERS, tags: {name: "POST login-direct"}},
  );
  if (!check(login, {"login 200": (r) => r.status === 200})) {
    fail(`login falló: ${login.status} ${login.body}`);
  }
  if (!keepSessionCookie(BASE_URL, login)) {
    fail("el login no devolvió la cookie de sesión");
  }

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
  const candidateId =
    ballotData.candidates[idx % ballotData.candidates.length].candidateId;

  const status = http.get(`${VP}/signature/status`, {
    tags: {name: "GET signature/status"},
  });
  check(status, {
    "status 200": (r) => r.status === 200,
    "status CAN_REQUEST": (r) => r.json("state") === "CAN_REQUEST",
  });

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

  const pub = await crypto.subtle.importKey(
    "spki",
    pemToDer(ballotData.signingPublicKey),
    KEY_ALG,
    true,
    ["verify"],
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
    fail("la firma final no verifica (¿voters.json es de otra clave?)");
  }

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

  const voted = http.post(`${VP}/voted`, null, {tags: {name: "POST voted"}});
  check(voted, {"voted 204": (r) => r.status === 204});

  flowDuration.add(Date.now() - flowStart);
}

// Cada VU tiene su propio ámbito de módulo: inicia sesión una sola vez
let readerLoggedIn = false;

export function readResults() {
  if (!readerLoggedIn) {
    const reader = voters[__VU % voters.length];
    const login = http.post(
      `${API}/auth/electors/login-direct`,
      JSON.stringify({email: reader.email, password: reader.password}),
      {headers: JSON_HEADERS, tags: {name: "POST login-direct (reader)"}},
    );
    if (!check(login, {"reader login 200": (r) => r.status === 200})) {
      sleep(1);
      return;
    }
    if (!keepSessionCookie(BASE_URL, login)) {
      sleep(1);
      return;
    }
    readerLoggedIn = true;
  }

  const res = http.get(`${API}/elections/${ELECTION_ID}/results`, {
    tags: {name: "GET results"},
  });
  check(res, {
    "results 200": (r) => r.status === 200,
    "results trae candidacies": (r) => Array.isArray(r.json("candidacies")),
  });
  sleep(1);
}
