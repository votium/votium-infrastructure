import {mkdirSync, writeFileSync} from "node:fs";
import {dirname} from "node:path";
import {identity} from "./voter-identity.mjs";

const COUNT = parseInt(process.env.COUNT || "4000", 10);
const OUT = process.env.OUT || "../data/voters.csv";
const DELIM = process.env.DELIM || ","; // usa DELIM=$'\t' si tu plantilla va separada por tabulaciones

const COLUMNS = [
  "studentCode",
  "firstName",
  "lastName",
  "programCode",
  "email",
];

const lines = [COLUMNS.join(DELIM)];
for (let i = 0; i < COUNT; i++) {
  const v = identity(i);
  lines.push(COLUMNS.map((c) => v[c]).join(DELIM));
}

mkdirSync(dirname(OUT), {recursive: true});
writeFileSync(OUT, lines.join("\n") + "\n");
console.log(`Escribí ${COUNT} filas en ${OUT}`);
console.log(`Primer votante: ${JSON.stringify(identity(0))}`);
