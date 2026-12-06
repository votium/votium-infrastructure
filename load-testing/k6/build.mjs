import {build} from "esbuild";

// Scripts de K6 (corren en el motor de K6)
await build({
  entryPoints: ["src/smoke-vote-flow.js", "src/vote-flow.js", "src/load.js"],
  outdir: "../scripts/dist",
  bundle: true,
  format: "esm",
  platform: "neutral",
  mainFields: ["module", "main"],
  target: "es2020",
  external: ["k6", "k6/*"],
  legalComments: "none",
  logLevel: "info",
});

// Generador de votantes (corre en Node dentro del initContainer)
await build({
  entryPoints: ["../tools/gen-voters.mjs"],
  outfile: "../scripts/dist/gen-voters.mjs",
  bundle: true,
  format: "esm",
  platform: "node",
  target: "node20",
  nodePaths: ["node_modules"],
  legalComments: "none",
  logLevel: "info",
});
