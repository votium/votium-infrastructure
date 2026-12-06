import {RSABSSA} from "@cloudflare/blindrsa-ts";

const BASE = process.env.BASE_URL || "http://localhost:3001";
const ELECTION = process.env.ELECTION_ID || "eleccion-2026";

const suite = RSABSSA.SHA384.PSS.Deterministic();
const ALG = {name: "RSA-PSS", hash: "SHA-384"};

const toB64 = (u8) => Buffer.from(u8).toString("base64");
const fromB64 = (s) => new Uint8Array(Buffer.from(s, "base64"));
const toHex = (u8) => Buffer.from(u8).toString("hex");
const pemToDer = (pem) =>
  fromB64((pem || "").replace(/-----[^-]+-----/g, "").replace(/\s+/g, ""));
const voteMessage = (electionId, nullifier) =>
  new TextEncoder().encode(`votium|v1|${electionId}|${nullifier}`);

let failures = 0;
function check(name, ok, extra = "") {
  console.log(`${ok ? "PASS" : "FAIL"}  ${name}${extra ? "  " + extra : ""}`);
  if (!ok) failures++;
}

async function call(method, path, {body, cookie} = {}) {
  const headers = {};
  if (body) headers["Content-Type"] = "application/json";
  if (cookie) headers["Cookie"] = cookie;
  const res = await fetch(`${BASE}${path}`, {
    method,
    headers,
    body: body ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = null;
  }
  return {status: res.status, json, headers: res.headers};
}

const vp = `/api/v1/vote-processing/elections/${ELECTION}`;

async function main() {
  const email = `e2e-${Date.now()}@test.local`;

  // 1. Login (cookie HttpOnly)
  const login = await call("POST", "/api/v1/auth/electors/login-direct", {
    body: {email, password: "SuperSecret123!"},
  });
  const setCookie = login.headers.getSetCookie?.()[0] ?? "";
  const cookie = setCookie.split(";")[0];
  check(
    "login 200 + cookie + expiresIn",
    login.status === 200 &&
      cookie.includes("=") &&
      login.json?.expiresIn === 3600,
    `status=${login.status} body=${JSON.stringify(login.json)}`,
  );
  check("cookie es HttpOnly", /httponly/i.test(setCookie));

  // 2. Estado inicial
  const st1 = await call("GET", `${vp}/signature/status`, {cookie});
  check(
    "estado inicial CAN_REQUEST",
    st1.json?.state === "CAN_REQUEST",
    JSON.stringify(st1.json),
  );

  // 3. Ballot
  const ballot = await call("GET", `${vp}/ballot`, {cookie});
  check(
    "ballot ACTIVE con clave y candidatos",
    ballot.json?.status === "ACTIVE" && ballot.json?.candidates?.length > 0,
  );
  const pub = await crypto.subtle.importKey(
    "spki",
    pemToDer(ballot.json.signingPublicKey),
    ALG,
    true,
    ["verify"],
  );

  // 4. Cegar + firma
  const nullifier = toHex(crypto.getRandomValues(new Uint8Array(32)));
  const msg = voteMessage(ELECTION, nullifier);
  const {blindedMsg, inv} = await suite.blind(pub, msg);
  const blindedB64 = toB64(blindedMsg);

  const sign1 = await call("POST", `${vp}/signature`, {
    cookie,
    body: {blindedMessage: blindedB64},
  });
  check(
    "firma ciega 200",
    sign1.status === 200 && !!sign1.json?.blindSignature,
    `status=${sign1.status}`,
  );

  const sign2 = await call("POST", `${vp}/signature`, {
    cookie,
    body: {blindedMessage: blindedB64},
  });
  check(
    "firma idempotente (misma firma)",
    sign2.json?.blindSignature === sign1.json?.blindSignature,
  );

  const st2 = await call("GET", `${vp}/signature/status`, {cookie});
  check(
    "estado SIGNATURE_DELIVERED",
    st2.json?.state === "SIGNATURE_DELIVERED",
    JSON.stringify(st2.json),
  );

  // 5. Finalizar y verificar localmente
  const sig = await suite.finalize(
    pub,
    msg,
    fromB64(sign1.json.blindSignature),
    inv,
  );
  check("firma final verifica localmente", await suite.verify(pub, sig, msg));
  const sigB64 = toB64(sig);

  // 6. Voto anónimo (sin cookie)
  const vote = await call("POST", `${vp}/votes`, {
    body: {candidateId: "cand-1", nullifier, signature: sigB64},
  });
  check(
    "voto aceptado (200)",
    vote.status === 200 && vote.json?.accepted === true,
    `status=${vote.status}`,
  );

  const dup = await call("POST", `${vp}/votes`, {
    body: {candidateId: "cand-1", nullifier, signature: sigB64},
  });
  check(
    "reintento -> NULLIFIER_USED (409)",
    dup.status === 409 && dup.json?.code === "NULLIFIER_USED",
    JSON.stringify(dup.json),
  );

  const other = toHex(crypto.getRandomValues(new Uint8Array(32)));
  const bad = await call("POST", `${vp}/votes`, {
    body: {candidateId: "cand-1", nullifier: other, signature: sigB64},
  });
  check(
    "firma de otro nullifier -> 400 INVALID_SIGNATURE",
    bad.status === 400 && bad.json?.code === "INVALID_SIGNATURE",
    JSON.stringify(bad.json),
  );

  // 7. Reporte "ya voté"
  const voted = await call("POST", `${vp}/voted`, {cookie});
  check("voted 204", voted.status === 204, `status=${voted.status}`);
  const st3 = await call("GET", `${vp}/signature/status`, {cookie});
  check(
    "estado VOTE_REPORTED",
    st3.json?.state === "VOTE_REPORTED",
    JSON.stringify(st3.json),
  );

  // 8. Resultados
  const noAuth = await call("GET", `/api/v1/elections/${ELECTION}/results`);
  check(
    "resultados sin cookie -> 401",
    noAuth.status === 401,
    `status=${noAuth.status}`,
  );

  const results = await call("GET", `/api/v1/elections/${ELECTION}/results`, {
    cookie,
  });
  check(
    "resultados con cookie: total=1 y candidacies",
    results.status === 200 &&
      results.json?.total === 1 &&
      Array.isArray(results.json?.candidacies),
    JSON.stringify(results.json),
  );

  const stats = await call("GET", "/stats");
  console.log("\nstats del mock:", JSON.stringify(stats.json));

  console.log(
    failures === 0 ? "\nTODO OK" : `\n${failures} verificación(es) fallaron`,
  );
  process.exit(failures === 0 ? 0 : 1);
}

main().catch((err) => {
  console.error("Error inesperado:", err);
  process.exit(1);
});
