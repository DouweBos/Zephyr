// The Models view: every model the world uses (code-built, generated and modelled files), one at a time in the Ride
// engine with its levels side by side, labelled with their counts, beside its sizes, budget and the asset check.
import { getJSON, toast } from "./store.js";
import { createEngine, backendName } from "./engine.js";

// Synthetic events (tests) have no pointer to capture.
const capture = (node, e) => { try { node.setPointerCapture(e.pointerId); } catch {} };
const $ = id => document.getElementById(id);
const h = (tag, props = {}, ...children) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children.filter(c => c != null));
  return e;
};
const orbit = { yaw: 0.7, pitch: 0.3, distance: 10, target: [0, 1, 0], fov: 40 };
let engine = null, visible = false, models = [], current = null, layout = [], loading = null, level = "all", variant = "";
const SOURCES = [["code", "Code-built (meshes crate)"], ["generated", "Generated files"], ["modelled", "Modelled files"]];

function eye() {
  const { yaw, pitch, distance: d, target: t } = orbit;
  return [t[0] + Math.sin(yaw) * Math.cos(pitch) * d, t[1] + Math.sin(pitch) * d, t[2] + Math.cos(yaw) * Math.cos(pitch) * d];
}

// Screen position of a world point under the orbit camera, for the labels.
function project(p) {
  const e = eye(), t = orbit.target, c = $("model-canvas");
  const sub = (a, b) => a.map((v, i) => v - b[i]);
  const norm = a => { const l = Math.hypot(...a); return a.map(v => v / l); };
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
  const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  const f = norm(sub(t, e)), r = norm(cross(f, [0, 1, 0])), u = cross(r, f), v = sub(p, e);
  const z = dot(v, f);
  if (z <= 0.01) return null;
  const k = Math.tan(orbit.fov * Math.PI / 360);
  const aspect = c.clientWidth / c.clientHeight;
  return [(dot(v, r) / (z * k * aspect) + 1) / 2 * c.clientWidth, (1 - dot(v, u) / (z * k)) / 2 * c.clientHeight];
}

function frame(now) {
  if (!visible) return;
  const [ex, ey, ez] = eye();
  engine.look_at(ex, ey, ez, ...orbit.target, orbit.fov);
  try { engine.render(16); } catch (e) { console.warn(e); }
  const labels = $("model-labels").children;
  layout.forEach((p, i) => {
    const s = project([p.x + (p.min[0] + p.max[0]) / 2, (p.y ?? 0) + p.max[1] + 0.05 * orbit.distance / 6, (p.z ?? 0) + (p.min[2] + p.max[2]) / 2]);
    if (labels[i]) Object.assign(labels[i].style, s ? { left: `${s[0]}px`, top: `${s[1] - 40}px`, display: "" } : { display: "none" });
  });
  requestAnimationFrame(frame);
}

function frameLayout() {
  const lo = Math.min(...layout.map(p => p.x + p.min[0])), hi = Math.max(...layout.map(p => p.x + p.max[0]));
  const top = Math.max(...layout.map(p => p.max[1])), bottom = Math.min(...layout.map(p => p.min[1]));
  const back = Math.min(...layout.map(p => (p.z ?? 0) + p.min[2])), front = Math.max(...layout.map(p => (p.z ?? 0) + p.max[2]));
  const depth = front - back;
  orbit.target = [(lo + hi) / 2, (layout[0].y ?? 0) + (top + bottom) / 2, (back + front) / 2];
  const size = Math.max(hi - lo, (top - bottom) * 1.6, depth);
  orbit.distance = Math.max(1.5, size * 1.25 / Math.tan(orbit.fov * Math.PI / 360) / 2);
}

async function pick(id) {
  current = id;
  for (const row of document.querySelectorAll("#model-groups .row")) row.classList.toggle("selected", row.dataset.id === id);
  $("model-status").textContent = `Loading ${id}`;
  const params = new URLSearchParams({ id, level });
  if (variant) params.set("variant", variant);
  const [info, response] = await Promise.all([getJSON(`/api/models/info?id=${encodeURIComponent(id)}`), fetch(`/api/models/stream?${params}`)]);
  if (current !== id) return;
  showInfo(info);
  if (!response.ok) return toast((await response.json()).error);
  layout = JSON.parse(response.headers.get("X-Layout") || "[]");
  const bytes = new Uint8Array(await response.arrayBuffer());
  await loading;
  engine.reset();
  engine.feed(bytes);
  frameLayout();
  // Past eight pieces only names fit; the counts are in the table beside.
  const brief = layout.length > 8;
  $("model-labels").replaceChildren(...layout.map(p => h("div", {}, h("b", {}, p.label), ...(brief ? [] : [h("br"), `${p.triangles.toLocaleString()} tris · ${p.vertices.toLocaleString()} verts`]))));
  $("model-status").textContent = `${backendName(engine)} · ${id} · ${(bytes.length / 1e6).toFixed(1)} MB`;
  bar(info);
}

// Level and variant switches over the stage.
function bar(info) {
  const names = info.source === "code" ? ["all", "near", ...(info.levels.some(l => !l.name.startsWith("variant")) ? ["far"] : [])] : ["all", ...info.levels.map(l => l.name)];
  const buttons = names.length > 2 ? names.map(n => h("button", { className: n === level && !variant ? "active" : "", textContent: n === "all" ? "All levels" : n, onclick: () => { level = n; variant = ""; pick(current); } })) : [];
  const variants = info.source !== "code" && info.variants?.length ? h("select", { "aria-label": "Variant", onchange: e => { variant = e.target.value; pick(current); } }, new Option("Variant", ""), ...info.variants.map(v => new Option(v, v))) : null;
  if (variants) variants.value = variant;
  $("model-bar").replaceChildren(...buttons, ...(variants ? [variants] : []));
  $("model-bar").hidden = !buttons.length && !variants;
}

function showInfo(info) {
  const rows = info.levels.map(l => h("tr", {}, h("td", {}, l.name), h("td", { className: "mono" }, l.triangles.toLocaleString()), h("td", { className: "mono" }, l.vertices.toLocaleString()), h("td", { className: "mono" }, l.size ? l.size.map(v => v.toFixed(2)).join(" × ") : "")));
  const out = [h("h2", {}, info.name), h("div", { className: "kind" }, `${info.id} · ${info.source} · ${info.category}`)];
  out.push(h("table", { className: "levels" }, h("tr", {}, h("th", {}, "Level"), h("th", {}, "Tris"), h("th", {}, "Verts"), h("th", {}, "Size m")), ...rows));
  if (info.budget) out.push(h("div", { className: "section-title" }, "Budget"), h("div", { className: "mono" }, `${info.budget.triangles.toLocaleString()} tris · ${info.budget.vertices.toLocaleString()} verts · textures ${info.budget.texture} px`));
  if (info.findings) {
    out.push(h("div", { className: "section-title" }, `Asset check: ${info.verdict}`));
    if (!info.findings.length) out.push(h("div", { className: "empty" }, "Within its budgets, levels, scale and pivot."));
    for (const f of info.findings) out.push(h("div", { className: `issue ${f.severity}` }, h("div", { className: "code" }, `${f.severity} · ${f.code}`), h("div", {}, f.message)));
  }
  if (info.variants?.length) out.push(h("div", { className: "section-title" }, "Variants"), h("div", {}, info.variants.join(", ")));
  if (info.animations?.length) out.push(h("div", { className: "section-title" }, "Animations"), h("div", {}, info.animations.join(", ")));
  if (info.replaces) out.push(h("div", { className: "section-title" }, "Replaces"), h("div", { className: "mono" }, info.replaces));
  if (info.note) out.push(h("div", { className: "kind" }, info.note));
  $("model-info").replaceChildren(...out);
}

function list() {
  const filter = $("model-filter").value.trim().toLowerCase();
  const out = [];
  for (const [source, title] of SOURCES) {
    const shown = models.filter(m => m.source === source && (!filter || `${m.id} ${m.category}`.toLowerCase().includes(filter)));
    if (!shown.length) continue;
    out.push(h("h3", {}, h("span", {}, title), h("span", {}, String(shown.length))));
    let category = null;
    for (const m of shown.sort((a, b) => a.category.localeCompare(b.category) || a.name.localeCompare(b.name))) {
      if (m.category !== category) { category = m.category; out.push(h("div", { className: "meta", style: "padding: 6px 6px 2px; color: var(--dim); font-size: 11px" }, category)); }
      const badge = m.verdict === "code" ? `${m.variants} var` : m.verdict;
      out.push(h("div", { className: `row${m.id === current ? " selected" : ""}`, onclick: () => { level = "all"; variant = ""; pick(m.id); } },
        h("span", {}, m.name), h("span", { className: "meta" }, `${m.triangles.toLocaleString()} t · `, h("span", { className: m.verdict }, badge))));
      out[out.length - 1].dataset.id = m.id;
    }
  }
  $("model-groups").replaceChildren(h("div", { className: "list" }, ...out));
}

function controls() {
  const canvas = $("model-canvas");
  let drag = null;
  canvas.addEventListener("contextmenu", e => e.preventDefault());
  canvas.addEventListener("pointerdown", e => { drag = { x: e.clientX, y: e.clientY, pan: e.shiftKey || e.button === 2 }; capture(canvas, e); });
  canvas.addEventListener("pointerup", () => (drag = null));
  canvas.addEventListener("pointermove", e => {
    if (!drag) return;
    const [dx, dy] = [e.clientX - drag.x, e.clientY - drag.y];
    drag.x = e.clientX; drag.y = e.clientY;
    if (drag.pan) {
      const k = orbit.distance / canvas.clientHeight;
      orbit.target[0] -= Math.cos(orbit.yaw) * dx * k;
      orbit.target[2] += Math.sin(orbit.yaw) * dx * k;
      orbit.target[1] += dy * k;
    } else {
      orbit.yaw -= dx * 0.006;
      orbit.pitch = Math.max(-0.2, Math.min(1.5, orbit.pitch + dy * 0.005));
    }
  });
  canvas.addEventListener("wheel", e => { e.preventDefault(); orbit.distance = Math.max(0.3, Math.min(400, orbit.distance * Math.exp(e.deltaY * 0.0015))); }, { passive: false });
}

async function start() {
  try {
    engine = await createEngine($("model-canvas"));
  } catch (e) {
    $("model-status").textContent = `This browser can't draw models (${e.message ?? e})`;
    throw e;
  }
  window.modelEngine = engine;
  controls();
}

export function initModels() {
  loading = start();
  $("model-filter").oninput = list;
  getJSON("/api/models").then(d => {
    models = d.models;
    list();
    const first = new URLSearchParams(location.search).get("model") ?? models.find(m => m.source !== "code")?.id ?? models[0]?.id;
    if (first) pick(first);
  });
  return {
    async show() { visible = true; await loading; requestAnimationFrame(frame); },
    hide() { visible = false; },
    pick,
  };
}
