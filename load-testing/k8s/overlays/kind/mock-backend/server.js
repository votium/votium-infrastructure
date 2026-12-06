"use strict";

const http = require("http");
const crypto = require("crypto");

const PORT = parseInt(process.env.PORT || "3000", 10);
const ELECTION_ID = process.env.ELECTION_ID || "eleccion-2026";
const RSA_BITS = parseInt(process.env.RSA_BITS || "2048", 10);
const LAT_MIN = parseInt(process.env.LATENCY_MIN_MS || "200", 10);
const LAT_MAX = parseInt(process.env.LATENCY_MAX_MS || "600", 10);
const MAX_BODY_BYTES = 10 * 1024;
const COOKIE_NAME = "access_token";
const COOKIE_SECURE = process.env.COOKIE_SECURE === "true";
const API = "/api/v1";

// Par de claves de la elección (RSABSSA-SHA384-PSS-Deterministic, RFC 9474)
const {publicKey, privateKey} = crypto.generateKeyPairSync("rsa", {
  modulusLength: RSA_BITS,
  publicExponent: 0x10001,
});
const publicKeyPem = publicKey.export({type: "spki", format: "pem"}).toString();
const MODULUS_BYTES = RSA_BITS / 8;

const candidates = [
  {
    candidateId: "cand-1",
    name: "Candidato A",
    photoUrl: "https://example.invalid/a.png",
    position: "1",
  },
  {
    candidateId: "cand-2",
    name: "Candidato B",
    photoUrl: "https://example.invalid/b.png",
    position: "2",
  },
  {
    candidateId: "cand-3",
    name: "Candidato C",
    photoUrl: "https://example.invalid/c.png",
    position: "3",
  },
];
const tally = new Map(candidates.map((c) => [c.candidateId, 0]));

const sessions = new Map(); // token -> email
const users = new Map(); // email -> { state, blindedMessage, blindSignature }
const usedNullifiers = new Set();
const stats = {logins: 0, signatures: 0, votes: 0, reports: 0};

class HttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const jitter = (min, max) => sleep(min + Math.random() * (max - min));
const chainDelay = () => jitter(LAT_MIN, LAT_MAX);

function send(res, status, body, headers = {}) {
  if (status === 204) {
    res.writeHead(204, headers);
    return res.end();
  }
  const payload = JSON.stringify(body);
  res.writeHead(status, {
    "Content-Type": "application/json",
    "Content-Length": Buffer.byteLength(payload),
    ...headers,
  });
  return res.end(payload);
}

function readJson(req) {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks = [];
    req.on("data", (chunk) => {
      size += chunk.length;
      if (size > MAX_BODY_BYTES) {
        reject(new HttpError(413, "PAYLOAD_TOO_LARGE"));
        req.destroy();
        return;
      }
      chunks.push(chunk);
    });
    req.on("end", () => {
      try {
        const raw = Buffer.concat(chunks).toString("utf8");
        resolve(raw ? JSON.parse(raw) : {});
      } catch (err) {
        reject(new HttpError(400, "INVALID_JSON"));
      }
    });
    req.on("error", reject);
  });
}

function parseCookies(header) {
  const out = {};
  for (const part of (header || "").split(";")) {
    const idx = part.indexOf("=");
    if (idx > 0) {
      out[part.slice(0, idx).trim()] = part.slice(idx + 1).trim();
    }
  }
  return out;
}

function requireUser(req) {
  const token = parseCookies(req.headers["cookie"])[COOKIE_NAME];
  const email = token ? sessions.get(token) : undefined;
  if (!email) {
    throw new HttpError(401, "UNAUTHORIZED");
  }
  return {email, user: users.get(email)};
}

function requireElection(electionId) {
  if (electionId !== ELECTION_ID) {
    throw new HttpError(404, "ELECTION_NOT_FOUND");
  }
}

const B64 = /^[A-Za-z0-9+/]+={0,2}$/;
function decodeB64(value, expectedBytes, code) {
  if (typeof value !== "string" || !B64.test(value)) {
    throw new HttpError(400, code);
  }
  const buf = Buffer.from(value, "base64");
  if (buf.length !== expectedBytes) {
    throw new HttpError(400, code);
  }
  return buf;
}

// ---------- Handlers ----------

async function login(req, res) {
  const body = await readJson(req);
  if (
    typeof body.email !== "string" ||
    !body.email ||
    typeof body.password !== "string" ||
    !body.password
  ) {
    throw new HttpError(400, "INVALID_CREDENTIALS");
  }
  await jitter(50, 150); // simula consulta a BD + hash de contraseña
  if (!users.has(body.email)) {
    users.set(body.email, {
      state: "CAN_REQUEST",
      blindedMessage: null,
      blindSignature: null,
    });
  }
  const token = crypto.randomUUID();
  sessions.set(token, body.email);
  stats.logins++;
  return send(
    res,
    200,
    {expiresIn: 3600},
    {
      "Set-Cookie": `${COOKIE_NAME}=${token}; HttpOnly; Path=/; SameSite=Lax; Max-Age=3600${COOKIE_SECURE ? "; Secure" : ""}`,
    },
  );
}

async function ballot(req, res, electionId) {
  requireUser(req);
  requireElection(electionId);
  await jitter(20, 60);
  return send(res, 200, {
    electionId,
    name: "Elección Presidencial 2026",
    status: "ACTIVE",
    startDate: "2026-01-01T00:00:00.000Z",
    endDate: "2026-12-31T00:00:00.000Z",
    signingPublicKey: publicKeyPem,
    messageFormat: "votium|v1|<electionId>|<nullifier>",
    candidates,
  });
}

async function signatureStatus(req, res, electionId) {
  const {user} = requireUser(req);
  requireElection(electionId);
  await jitter(10, 40);
  return send(res, 200, {state: user.state});
}

async function signature(req, res, electionId) {
  const {user} = requireUser(req);
  requireElection(electionId);
  const body = await readJson(req);

  if (user.state === "VOTE_REPORTED") {
    throw new HttpError(409, "ALREADY_VOTED");
  }
  // Idempotente: misma petición -> misma firma
  if (user.blindSignature) {
    if (user.blindedMessage === body.blindedMessage) {
      return send(res, 200, {blindSignature: user.blindSignature});
    }
    throw new HttpError(409, "SIGNATURE_ALREADY_ISSUED");
  }

  const blinded = decodeB64(
    body.blindedMessage,
    MODULUS_BYTES,
    "INVALID_BLINDED_MESSAGE",
  );
  await jitter(50, 150); // simula validaciones + firma
  let blindSig;
  try {
    // Operación RSA privada "cruda" (m^d mod n), que es la firma ciega de RFC 9474
    blindSig = crypto
      .privateDecrypt(
        {key: privateKey, padding: crypto.constants.RSA_NO_PADDING},
        blinded,
      )
      .toString("base64");
  } catch (err) {
    throw new HttpError(400, "INVALID_BLINDED_MESSAGE");
  }
  user.blindedMessage = body.blindedMessage;
  user.blindSignature = blindSig;
  user.state = "SIGNATURE_DELIVERED";
  stats.signatures++;
  return send(res, 200, {blindSignature: blindSig});
}

// Endpoint ANÓNIMO: no usa cookie
async function votes(req, res, electionId) {
  requireElection(electionId);
  const body = await readJson(req);

  if (!tally.has(body.candidateId)) {
    throw new HttpError(400, "INVALID_CANDIDATE");
  }
  if (
    typeof body.nullifier !== "string" ||
    !/^[0-9a-f]{64}$/.test(body.nullifier)
  ) {
    throw new HttpError(400, "INVALID_NULLIFIER");
  }
  const sig = decodeB64(body.signature, MODULUS_BYTES, "INVALID_SIGNATURE");
  const message = Buffer.from(
    `votium|v1|${electionId}|${body.nullifier}`,
    "utf8",
  );
  const valid = crypto.verify(
    "sha384",
    message,
    {
      key: publicKey,
      padding: crypto.constants.RSA_PKCS1_PSS_PADDING,
      saltLength: 48,
    },
    sig,
  );
  if (!valid) {
    throw new HttpError(400, "INVALID_SIGNATURE");
  }
  if (usedNullifiers.has(body.nullifier)) {
    throw new HttpError(409, "NULLIFIER_USED");
  }
  usedNullifiers.add(body.nullifier); // reserva antes del delay: evita doble voto concurrente
  await chainDelay(); // simula commit en Fabric
  tally.set(body.candidateId, tally.get(body.candidateId) + 1);
  stats.votes++;
  return send(res, 200, {
    accepted: true,
    txId: crypto.randomBytes(32).toString("hex"),
    recovered: false,
  });
}

async function voted(req, res, electionId) {
  const {user} = requireUser(req);
  requireElection(electionId);
  await jitter(10, 40);
  if (user.state === "VOTE_REPORTED") {
    return send(res, 204);
  }
  if (user.state !== "SIGNATURE_DELIVERED") {
    throw new HttpError(404, "NOTHING_TO_REPORT");
  }
  user.state = "VOTE_REPORTED";
  stats.reports++;
  return send(res, 204);
}

async function results(req, res, electionId) {
  requireUser(req);
  requireElection(electionId);
  await jitter(20, 60);
  return send(res, 200, {
    electionId,
    total: usedNullifiers.size,
    registeredVoters: 1250,
    electionStatus: "PUBLISHED",
    candidacies: candidates.map((c) => ({
      candidateId: c.candidateId,
      name: c.name,
      votes: tally.get(c.candidateId),
    })),
  });
}

// ---------- Router ----------

const RESULTS_RE = new RegExp(`^${API}/elections/([^/]+)/results$`);
const VOTE_RE = new RegExp(
  `^${API}/vote-processing/elections/([^/]+)/(ballot|signature/status|signature|votes|voted)$`,
);

async function handle(req, res) {
  const {pathname} = new URL(req.url, "http://localhost");
  const method = req.method;

  if (method === "GET" && pathname === "/health") {
    return send(res, 200, {status: "ok"});
  }
  if (method === "GET" && pathname === "/stats") {
    return send(res, 200, {
      ...stats,
      users: users.size,
      acceptedNullifiers: usedNullifiers.size,
      tally: Object.fromEntries(tally),
    });
  }
  if (method === "POST" && pathname === `${API}/auth/electors/login-direct`) {
    return login(req, res);
  }

  let m = pathname.match(RESULTS_RE);
  if (m && method === "GET") {
    return results(req, res, m[1]);
  }

  m = pathname.match(VOTE_RE);
  if (m) {
    const [, electionId, action] = m;
    switch (`${method} ${action}`) {
      case "GET ballot":
        return ballot(req, res, electionId);
      case "GET signature/status":
        return signatureStatus(req, res, electionId);
      case "POST signature":
        return signature(req, res, electionId);
      case "POST votes":
        return votes(req, res, electionId);
      case "POST voted":
        return voted(req, res, electionId);
      default:
        break;
    }
  }
  throw new HttpError(404, "NOT_FOUND");
}

const server = http.createServer(async (req, res) => {
  try {
    await handle(req, res);
  } catch (err) {
    if (err instanceof HttpError) {
      return send(res, err.status, {
        statusCode: err.status,
        code: err.code,
        message: err.code,
      });
    }
    console.error(err);
    return send(res, 500, {
      statusCode: 500,
      code: "INTERNAL_ERROR",
      message: "INTERNAL_ERROR",
    });
  }
});

server.listen(PORT, () => {
  console.log(
    `mock-backend :${PORT} | elección=${ELECTION_ID} | RSA-${RSA_BITS} | latencia voto ${LAT_MIN}-${LAT_MAX} ms`,
  );
});
