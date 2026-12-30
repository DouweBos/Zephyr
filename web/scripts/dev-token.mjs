// A signed-in session for local development without Clerk: writes a dev issuer and its JWKS into backend/.dev.vars
// (which `wrangler dev` trusts on localhost only) and prints a session token for that rider.
//   node web/scripts/dev-token.mjs [rider-id]   → open http://localhost:5173/app/today?devToken=<token>
import { createPrivateKey, generateKeyPairSync, sign } from "node:crypto";
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const ISSUER = "https://dev.zephyr.local";
const KID = "zephyr-dev";
const varsPath = join(import.meta.dirname, "../../backend/.dev.vars");
const keyPath = join(import.meta.dirname, "../../backend/.dev-signing-key.pem");

let pem = existsSync(keyPath) ? readFileSync(keyPath, "utf8") : null;
if (!pem) {
  pem = generateKeyPairSync("rsa", { modulusLength: 2048 }).privateKey.export({ type: "pkcs8", format: "pem" }).toString();
  writeFileSync(keyPath, pem, { mode: 0o600 });
}
const key = createPrivateKey(pem);
const { n, e } = key.export({ format: "jwk" });
const jwks = JSON.stringify({ keys: [{ kty: "RSA", kid: KID, alg: "RS256", n, e }] });

const lines = (existsSync(varsPath) ? readFileSync(varsPath, "utf8") : "").split("\n").filter((l) => l && !/^ZEPHYR_DEV_(ISSUER|JWKS)=/.test(l));
// Single quotes keep the JSON whole through the .dev.vars parser.
lines.push(`ZEPHYR_DEV_ISSUER=${ISSUER}`, `ZEPHYR_DEV_JWKS='${jwks}'`);
writeFileSync(varsPath, `${lines.join("\n")}\n`, { mode: 0o600 });

const b64 = (v) => Buffer.from(typeof v === "string" ? v : JSON.stringify(v)).toString("base64url");
const now = Math.floor(Date.now() / 1000);
const head = b64({ alg: "RS256", kid: KID, typ: "JWT" });
const body = b64({ iss: ISSUER, sub: process.argv[2] ?? "dev-rider", iat: now, exp: now + 7 * 86_400 });
const signature = sign("RSA-SHA256", Buffer.from(`${head}.${body}`), key).toString("base64url");
console.log(`${head}.${body}.${signature}`);
