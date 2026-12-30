// The properties panel: what's selected with its fields, the commands that apply to it, the issues, and a command
// bar for any command of the table. Also the sidebar's lists.
import { store, on, emit, run, select } from "./store.js";
import { commandForm, answerText } from "./forms.js";

const $ = id => document.getElementById(id);
const h = (tag, props = {}, ...children) => {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children.filter(c => c != null));
  return e;
};

function fields(object) {
  const dl = h("dl", { className: "fields" });
  for (const [k, v] of Object.entries(object ?? {})) {
    if (k === "path" || k === "polygon") { dl.append(h("dt", {}, k), h("dd", {}, `${v.length} points`)); continue; }
    dl.append(h("dt", {}, k), h("dd", { className: "mono" }, typeof v === "object" ? JSON.stringify(v) : String(v)));
  }
  return dl;
}

const title = (text, kind) => [h("h2", {}, text), h("div", { className: "kind" }, kind)];
const section = text => h("div", { className: "section-title" }, text);

function profileChart(points) {
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
  svg.setAttribute("class", "profile");
  svg.setAttribute("viewBox", "0 0 300 90");
  svg.setAttribute("preserveAspectRatio", "none");
  if (points.length < 2) return svg;
  const d = points.map(p => p[0]), e = points.map(p => p[1]);
  const [d1, lo, hi] = [Math.max(...d), Math.min(...e), Math.max(...e)];
  const line = points.map(p => `${(p[0] / d1 * 300).toFixed(1)},${(85 - (p[1] - lo) / Math.max(1, hi - lo) * 75).toFixed(1)}`).join(" ");
  svg.innerHTML = `<polygon points="0,90 ${line} 300,90" fill="rgba(79,157,255,.25)"/><polyline points="${line}" fill="none" stroke="#4f9dff" stroke-width="1.5"/>`
    + `<text x="4" y="12" fill="#9aa1a9" font-size="10">${Math.round(hi)} m</text><text x="4" y="86" fill="#9aa1a9" font-size="10">${Math.round(lo)} m · ${(d1 / 1000).toFixed(1)} km</text>`;
  return svg;
}

async function profile(args) {
  const box = h("div", {}, section("Profile"));
  const answer = await run("profile", { ...args, step: 100 });
  const points = (answer.points ?? answer.profile ?? []).map(p => [p[0], p[1]]);
  box.append(points.length ? profileChart(points) : h("div", { className: "empty" }, answer.error ?? "No profile"));
  return box;
}

let routeCache = { revision: null, routes: [] };
export async function routes() {
  if (routeCache.revision !== store.revision) {
    const answer = await run("routes");
    routeCache = { revision: store.revision, routes: Array.isArray(answer) ? answer : [] };
  }
  return routeCache.routes;
}

// The last edit's answer, kept on top of the panel through the redraw it causes.
function lastChange() {
  const last = store.lastAnswer;
  if (!last || Date.now() - last.at > 15000 || store.tools[last.command]?.annotations?.readOnlyHint) return null;
  const bad = last.answer.ok === false || last.answer.errors?.length;
  return h("div", { className: `answer ${bad ? "bad" : "good"}` }, `${last.command}\n${answerText(last.answer)}`);
}

function show3D(x, y) {
  return h("button", { textContent: "Show in 3D", onclick: () => emit("show-in-world", [x, y]) });
}

function overview() {
  const d = store.document, issues = store.design?.issues ?? [];
  const counts = `${d.junctions?.length ?? 0} junctions · ${d.roads?.length ?? 0} roads · ${d.regions?.length ?? 0} regions · ${d.landmarks?.length ?? 0} landmarks`;
  const list = h("div", { id: "issues" }, section(`Issues (${issues.length})`));
  if (!issues.length) list.append(h("div", { className: "empty" }, "Validate finds no problems."));
  for (const i of issues) list.append(h("div", { className: `issue ${i.severity}`, onclick: () => pickSubject(i.subject) }, h("div", { className: "code" }, `${i.severity} · ${i.code}`), h("div", {}, i.message)));
  const any = h("div", {}, section("Run any command"));
  const pick = h("select", { "aria-label": "Command" }, ...Object.keys(store.tools).map(n => new Option(n, n)));
  const slot = h("div");
  pick.onchange = () => slot.replaceChildren(commandForm(pick.value, { open: true }));
  pick.value = "validate";
  pick.onchange();
  any.append(pick, slot);
  return [...title("Aeolia", counts), h("div", { className: "kind" }, "Click something on the map, or a list, to edit it. Right-click the map to see that spot in 3D."), list, any];
}

// An issue's subject ("Market Lane", "Market Lane / Ridgeway") picked on the map.
function pickSubject(subject = "") {
  const d = store.document;
  for (const name of subject.split(" / ")) {
    if (d.roads.some(r => r.name === name)) return select({ kind: "road", id: name });
    const j = d.junctions.find(j => j.name === name || j.id === name);
    if (j) return select({ kind: "junction", id: j.id });
    const m = d.landmarks.findIndex(l => l.name === name);
    if (m >= 0) return select({ kind: "landmark", id: m });
    const r = d.regions.findIndex(r => r.name === name);
    if (r >= 0) return select({ kind: "region", id: r });
  }
}

async function render() {
  const panel = $("props");
  const s = store.selection, d = store.document;
  if (!d) return;
  if (!s) return panel.replaceChildren(...[lastChange(), ...overview()].filter(Boolean));
  const out = [lastChange()];
  if (s.kind === "junction") {
    const j = d.junctions.find(j => j.id === s.id);
    if (!j) return select(null);
    const town = d.towns?.find(t => t[0] === j.id), centre = d.centres?.find(c => c[0] === j.id);
    out.push(...title(j.name, `Junction ${j.id}${town ? ` · ${town[1]}` : ""}`), fields({ ...j, ...(centre ? { centre: `${centre[1]}, ${centre[2]} m` } : {}) }), h("div", { className: "row-buttons" }, show3D(j.x, j.y)));
    const f = { junction: j.id };
    out.push(commandForm("rename-junction", { fixed: f, prefill: { name: j.name } }), commandForm("move-junction", { fixed: f, prefill: { x: j.x, y: j.y } }),
      commandForm("set-junction-elevation", { fixed: f, prefill: { elevation: j.elevation ?? null } }), commandForm("set-town", { fixed: f, prefill: { kind: town?.[1] } }),
      commandForm("set-centre", { fixed: f, prefill: { paving: centre?.[1], metres: centre?.[2] } }), commandForm("add-road", { prefill: { from: j.id }, label: "add-road from here" }));
    if (town) out.push(commandForm("remove-town", { fixed: f }));
    out.push(commandForm("remove-junction", { fixed: f }));
  } else if (s.kind === "road") {
    const r = d.roads.find(r => r.name === s.id);
    if (!r) return select(null);
    out.push(...title(r.name, `Road · ${r.class ?? "country"} · ${r.from} → ${r.to}`), fields(r));
    const f = { road: r.name };
    if (s.index != null) {
      const p = r.path[s.index];
      out.push(section(`Corner ${s.index}`), commandForm("set-road-point", { fixed: { ...f, index: s.index }, prefill: { radius: p[2], pin: p[3] }, open: true }),
        commandForm("move-road-point", { fixed: { ...f, index: s.index }, prefill: { x: p[0], y: p[1] } }), commandForm("remove-road-point", { fixed: { ...f, index: s.index } }));
    }
    out.push(section("Road"), commandForm("set-road", { fixed: f, prefill: r }), commandForm("insert-road-point", { fixed: f, prefill: { index: r.path?.length ?? 0 } }), commandForm("show-road", { fixed: f, open: true }), commandForm("remove-road", { fixed: f }));
    out.push(h("div", { className: "kind" }, "Drag a corner to move it, double-click the road to add one, alt-click a corner to remove it."));
    panel.replaceChildren(...out.filter(Boolean));
    panel.querySelector("details[open] form")?.requestSubmit();
    panel.append(await profile({ road: r.name }));
    return;
  } else if (s.kind === "region") {
    const r = d.regions[s.id];
    if (!r) return select(null);
    out.push(...title(r.name ?? `Region ${s.id}`, `Region ${s.id} · ${r.biome}`), fields(r));
    const f = { region: s.id };
    if (s.index != null) out.push(section(`Corner ${s.index}`), commandForm("remove-region-point", { fixed: { ...f, index: s.index } }));
    out.push(commandForm("set-region", { fixed: f, prefill: r, open: true }), commandForm("insert-region-point", { fixed: f }), commandForm("remove-region", { fixed: f }));
  } else if (s.kind === "landmark") {
    const m = d.landmarks[s.id];
    if (!m) return select(null);
    const at = m.point ?? m.moored;
    out.push(...title(m.name, `Landmark ${s.id} · ${m.kind}`), fields(m), at ? h("div", { className: "row-buttons" }, show3D(at[0], at[1])) : null);
    const f = { landmark: s.id };
    out.push(commandForm("move-landmark", { fixed: f, prefill: m, open: true }), commandForm("remove-landmark", { fixed: f }));
  } else if (s.kind === "route") {
    const r = (await routes()).find(r => r.id === s.id) ?? { id: s.id };
    out.push(...title(r.name ?? s.id, `Route ${s.id}`), fields(r), h("div", { className: "row-buttons" }, h("button", { textContent: "Ride in 3D", onclick: () => emit("ride", s.id) })));
    panel.replaceChildren(...out.filter(Boolean));
    panel.append(await profile({ route: s.id }));
    return;
  }
  panel.replaceChildren(...out.filter(Boolean));
}

// The sidebar: junctions, roads, regions, landmarks and routes, filtered.
async function lists() {
  const d = store.document;
  if (!d) return;
  const filter = $("filter").value.trim().toLowerCase();
  const groups = [
    ["Routes", (await routes()).map(r => ({ kind: "route", id: r.id, label: r.name ?? r.id, meta: `${r.lengthKm} km` }))],
    ["Junctions", d.junctions.map(j => ({ kind: "junction", id: j.id, label: j.name, meta: j.id }))],
    ["Roads", d.roads.map(r => ({ kind: "road", id: r.name, label: r.name, meta: r.class ?? "" }))],
    ["Regions", d.regions.map((r, i) => ({ kind: "region", id: i, label: r.name ?? `Region ${i}`, meta: r.biome }))],
    ["Landmarks", d.landmarks.map((m, i) => ({ kind: "landmark", id: i, label: m.name, meta: m.kind }))],
  ];
  const out = [];
  for (const [name, items] of groups) {
    const shown = items.filter(i => !filter || `${i.label} ${i.meta}`.toLowerCase().includes(filter));
    out.push(h("h3", {}, h("span", {}, name), h("span", {}, String(shown.length))));
    for (const i of shown) {
      const sel = store.selection?.kind === i.kind && store.selection.id === i.id;
      out.push(h("div", { className: `row${sel ? " selected" : ""}`, onclick: () => select({ kind: i.kind, id: i.id }) }, h("span", {}, i.label), h("span", { className: "meta" }, i.meta)));
    }
  }
  $("lists").replaceChildren(h("div", { className: "list" }, ...out));
}

export function openCommand(command, prefill) {
  select(null);
  $("props").replaceChildren(...title(command, store.tools[command]?.description ?? ""), commandForm(command, { prefill, open: true }));
}

export function showIssues() {
  select(null);
  $("issues")?.scrollIntoView({ behavior: "smooth" });
}

export function initProps() {
  on("select", () => { render(); lists(); });
  on("design", () => { render(); lists(); });
  $("filter").oninput = lists;
}
