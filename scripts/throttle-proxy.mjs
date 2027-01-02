#!/usr/bin/env node
// A throttled link in front of a local server, to measure streaming as a phone would see it:
// `node scripts/throttle-proxy.mjs [--port 8788] [--target http://localhost:8787] [--mbit 20] [--rtt 80]`.
// Each response waits one RTT, then shares one token bucket of --mbit. GET /__stats returns and resets the
// counts; GET /__offline drops every request (as a lost connection) until GET /__online.
import http from "node:http";

const arg = (name, fallback) => {
  const i = process.argv.indexOf(`--${name}`);
  return i > 0 ? process.argv[i + 1] : fallback;
};
const port = Number(arg("port", 8788));
const target = new URL(arg("target", "http://localhost:8787"));
const bytesPerMs = (Number(arg("mbit", 20)) * 1e6) / 8 / 1000;
const rtt = Number(arg("rtt", 80));

let stats = { requests: 0, bytes: 0, first: 0, last: 0 };
let offline = false;
// The shared link: the time at which it is next free.
let linkFree = 0;
const sleep = (ms) => new Promise((r) => setTimeout(r, Math.max(0, ms)));

async function send(res, chunk) {
  const now = Date.now();
  const start = Math.max(now, linkFree);
  linkFree = start + chunk.length / bytesPerMs;
  await sleep(linkFree - now);
  res.write(chunk);
}

http
  .createServer((req, res) => {
    if (req.url === "/__stats") {
      const s = { ...stats, spanMs: stats.last - stats.first };
      stats = { requests: 0, bytes: 0, first: 0, last: 0 };
      res.end(JSON.stringify(s) + "\n");
      return;
    }
    if (req.url === "/__offline" || req.url === "/__online") {
      offline = req.url === "/__offline";
      res.end(`offline ${offline}\n`);
      return;
    }
    if (offline) {
      req.socket.destroy();
      return;
    }
    const begun = Date.now();
    stats.requests += 1;
    stats.first ||= begun;
    const upstream = http.request(
      { host: target.hostname, port: target.port, path: req.url, method: req.method, headers: { ...req.headers, host: target.host } },
      async (up) => {
        const chunks = [];
        for await (const c of up) chunks.push(c);
        const body = Buffer.concat(chunks);
        await sleep(begun + rtt - Date.now());
        res.writeHead(up.statusCode, up.headers);
        for (let i = 0; i < body.length; i += 16384) await send(res, body.subarray(i, i + 16384));
        res.end();
        stats.bytes += body.length;
        stats.last = Date.now();
      },
    );
    upstream.on("error", () => res.destroy());
    req.pipe(upstream);
  })
  .listen(port, () => console.log(`throttle ${target.href} on :${port}, ${arg("mbit", 20)} Mbit/s, ${rtt} ms`));
