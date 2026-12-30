// The Map view: the server's render of the design (sharpened for the view once it settles) with the design's
// junctions, roads, regions and landmarks over it to pick and drag. Every change is a command of the table.
import { store, on, emit, run, select, toast } from "./store.js";
import { junctionsById, roadLine, landmarkSpot, insertIndex, km, wheelPixels } from "./geometry.js";
import { openCommand } from "./props.js";

// Synthetic events (tests) have no pointer to capture.
const capture = (node, e) => { try { node.setPointerCapture(e.pointerId); } catch {} };
const $ = id => document.getElementById(id);
const NS = "http://www.w3.org/2000/svg";
const view = { cx: 0, cy: 0, s: 40 };
const pictures = { base: null, detail: null };
let tool = "select", drag = null, draft = [], hoverRoad = null, detailTimer = null, island = null, moved = false;

const W = () => $("map").clientWidth, H = () => $("map").clientHeight;
const sx = x => W() / 2 + (x - view.cx) * view.s;
const sy = y => H() / 2 - (y - view.cy) * view.s;
const toKm = (px, py) => [view.cx + (px - W() / 2) / view.s, view.cy - (py - H() / 2) / view.s];

// A hidden map has no size: it fits once it shows.
let fitPending = false;
function fit() {
  if (!W() || !H()) { fitPending = true; return; }
  fitPending = false;
  const v = island ?? [-14, -12.5, 13.5, 12.5];
  view.cx = (v[0] + v[2]) / 2;
  view.cy = (v[1] + v[3]) / 2;
  view.s = Math.min(W() / (v[2] - v[0]), H() / (v[3] - v[1])) * 0.96;
  changed();
}

async function picture(params) {
  const r = await fetch(`/api/map.png?${new URLSearchParams(params)}`);
  if (!r.ok) throw new Error((await r.json()).error);
  const view = JSON.parse(r.headers.get("X-View") || "null");
  const img = new Image();
  img.src = URL.createObjectURL(await r.blob());
  await img.decode();
  return { img, view };
}

function highlight() {
  const s = store.selection;
  return s?.kind === "route" ? s.id : s?.kind === "road" ? s.id : "";
}

// The whole island at a fixed size, redrawn per revision and highlight.
async function loadBase() {
  const p = await picture({ size: 2400, highlight: highlight(), r: store.revision });
  // The first fit guessed the island's box; fit its real one (with the isles off the west) unless the view moved.
  const first = !island;
  island ??= p.view;
  if (first && !moved) fit();
  place("base", p);
  scheduleDetail(0);
}

// A picture of just the view, at the screen's resolution, once zoomed past the base's.
function scheduleDetail(delay = 300) {
  clearTimeout(detailTimer);
  detailTimer = setTimeout(async () => {
    const base = pictures.base;
    const basePxPerKm = base ? base.img.naturalWidth / (base.view[2] - base.view[0]) : 0;
    if (view.s * devicePixelRatio <= basePxPerKm * 1.1) return place("detail", null);
    const aspect = island ? (island[3] - island[1]) / (island[2] - island[0]) : 0.91;
    const span = Math.max(W() / view.s, H() / view.s / aspect) * 1.15;
    const size = Math.min(4000, Math.round(span * view.s * Math.min(devicePixelRatio, 2)));
    try {
      place("detail", await picture({ center: `${view.cx},${view.cy}`, span, size, highlight: highlight(), r: store.revision }));
    } catch (e) { console.warn(e); }
  }, delay);
}

function place(which, p) {
  pictures[which]?.img.remove();
  pictures[which] = p;
  if (p) $("map-stage").append(p.img);
  layoutPictures();
}

function layoutPictures() {
  for (const p of Object.values(pictures)) {
    if (!p) continue;
    const [x0, y0, x1, y1] = p.view;
    Object.assign(p.img.style, { left: `${sx(x0)}px`, top: `${sy(y1)}px`, width: `${(x1 - x0) * view.s}px`, height: `${(y1 - y0) * view.s}px` });
  }
}

function changed() {
  layoutPictures();
  draw();
  scheduleDetail();
}

function el(name, attrs, parent) {
  const e = document.createElementNS(NS, name);
  for (const [k, v] of Object.entries(attrs)) e.setAttribute(k, v);
  parent?.append(e);
  return e;
}
const pts = line => line.map(([x, y]) => `${sx(x).toFixed(1)},${sy(y).toFixed(1)}`).join(" ");
const isSel = (kind, id) => store.selection?.kind === kind && store.selection.id === id;

// Redraws the overlay from the document in screen space.
function draw() {
  const svg = $("map-overlay");
  svg.replaceChildren();
  const doc = store.document;
  if (!doc) return;
  const byId = junctionsById(doc);
  if (doc.coast) el("polygon", { class: "coast", points: pts(doc.coast.map(p => [p[0], p[1]])) }, svg);
  (doc.regions ?? []).forEach((r, i) => {
    el("polygon", { class: `region${isSel("region", i) ? " selected" : ""}`, points: pts(r.polygon), "data-kind": "region", "data-id": i }, svg);
  });
  for (const road of doc.roads ?? []) {
    const line = roadLine(doc, road, byId);
    el("polyline", { class: "road-hit", points: pts(line), "data-kind": "road", "data-id": road.name }, svg);
    const cls = isSel("road", road.name) ? " selected" : hoverRoad === road.name ? " hover" : "";
    el("polyline", { class: `road-line${cls}`, points: pts(line) }, svg);
  }
  for (const j of doc.junctions ?? []) {
    el("circle", { class: `junction${isSel("junction", j.id) ? " selected" : ""}`, cx: sx(j.x), cy: sy(j.y), r: 8, "data-kind": "junction", "data-id": j.id }, svg);
  }
  (doc.landmarks ?? []).forEach((m, i) => {
    const spot = landmarkSpot(doc, m, byId);
    if (!spot) return;
    const [x, y] = [sx(spot.at[0]), sy(spot.at[1])];
    el("rect", { class: `landmark${isSel("landmark", i) ? " selected" : ""}`, x: x - 5, y: y - 5, width: 10, height: 10, transform: `rotate(45 ${x} ${y})`, "data-kind": "landmark", "data-id": i }, svg).append(title(`${m.name} (${m.kind})`));
  });
  handles(svg, doc, byId);
  if (draft.length) el(draft.length > 2 ? "polygon" : "polyline", { class: "draft", points: pts(draft) }, svg);
}

function title(text) {
  const t = document.createElementNS(NS, "title");
  t.textContent = text;
  return t;
}

// The selected road's or region's corners, to drag.
function handles(svg, doc, byId) {
  const s = store.selection;
  const corners = s?.kind === "road" ? (doc.roads.find(r => r.name === s.id)?.path ?? []) : s?.kind === "region" ? doc.regions[s.id]?.polygon ?? [] : [];
  corners.forEach((p, i) => {
    el("circle", { class: `handle${s.index === i ? " selected" : ""}`, cx: sx(p[0]), cy: sy(p[1]), r: 5.5, "data-kind": `${s.kind}-point`, "data-id": s.id, "data-index": i }, svg);
  });
}

function target(e, node = e.target) {
  const t = node?.closest?.("[data-kind]");
  if (!t) return null;
  const kind = t.dataset.kind;
  const numeric = kind === "region" || kind === "landmark" || kind === "region-point";
  return { kind, id: numeric ? Number(t.dataset.id) : t.dataset.id, index: t.dataset.index != null ? Number(t.dataset.index) : undefined, node: t };
}

function local(e) {
  const r = $("map").getBoundingClientRect();
  return [e.clientX - r.left, e.clientY - r.top];
}

// The command a drag ends in, by what was dragged.
function dropCommand(t, [x, y]) {
  x = km(x); y = km(y);
  switch (t.kind) {
    case "junction": return ["move-junction", { junction: t.id, x, y }];
    case "road-point": return ["move-road-point", { road: t.id, index: t.index, x, y }];
    case "region-point": return ["move-region-point", { region: t.id, index: t.index, x, y }];
    case "landmark": return ["move-landmark", { landmark: t.id, point: [x, y] }];
  }
}

function down(e) {
  if (e.button === 2) return;
  const p = local(e);
  if (tool !== "select") return addAt(toKm(...p));
  const t = target(e);
  capture($("map"), e);
  if (t && e.altKey && (t.kind === "road-point" || t.kind === "region-point")) {
    const [command, key] = t.kind === "road-point" ? ["remove-road-point", "road"] : ["remove-region-point", "region"];
    return run(command, { [key]: t.id, index: t.index });
  }
  if (t) {
    const selKind = t.kind.replace("-point", "");
    const keep = store.selection?.kind === selKind && store.selection.id === t.id;
    if (!t.kind.endsWith("-point") || !keep) select({ kind: selKind, id: t.id, index: t.index });
    else select({ ...store.selection, index: t.index });
    const draggable = ["junction", "road-point", "region-point"].includes(t.kind) || (t.kind === "landmark" && landmarkSpot(store.document, store.document.landmarks[t.id])?.free);
    drag = draggable ? { t, start: p, moved: false } : { pan: true, start: p, view: { ...view } };
  } else {
    drag = { pan: true, start: p, view: { ...view }, click: true };
  }
  $("map").classList.add("dragging");
}

function move(e) {
  const p = local(e);
  const [x, y] = toKm(...p);
  $("map-readout").textContent = `${x.toFixed(3)}, ${y.toFixed(3)} km`;
  if (!drag) {
    const t = target(e);
    const road = t?.kind === "road" ? t.id : null;
    if (road !== hoverRoad) { hoverRoad = road; draw(); }
    return;
  }
  const [dx, dy] = [p[0] - drag.start[0], p[1] - drag.start[1]];
  if (Math.hypot(dx, dy) > 3) drag.moved = true;
  if (drag.pan) {
    moved = true;
    view.cx = drag.view.cx - dx / view.s;
    view.cy = drag.view.cy + dy / view.s;
    return changed();
  }
  const n = drag.t.node;
  if (n.tagName === "circle") { n.setAttribute("cx", p[0]); n.setAttribute("cy", p[1]); }
  else n.setAttribute("transform", `translate(${dx} ${dy}) ${n.getAttribute("transform")?.replace(/translate\([^)]*\)\s*/, "") ?? ""}`);
}

async function up(e) {
  $("map").classList.remove("dragging");
  const d = drag;
  drag = null;
  if (!d) return;
  if (d.pan && d.click && !d.moved) select(null);
  if (d.t && d.moved) {
    const [command, args] = dropCommand(d.t, toKm(...local(e)));
    const answer = await run(command, args);
    if (!answer.ok) { toast(`${command}: ${answer.error}`); draw(); }
  }
}

function wheel(e) {
  e.preventDefault();
  moved = true;
  const p = local(e);
  const before = toKm(...p);
  view.s = Math.max(8, Math.min(20000, view.s * Math.exp(-wheelPixels(e) * 0.0015)));
  const after = toKm(...p);
  view.cx += before[0] - after[0];
  view.cy += before[1] - after[1];
  changed();
}

function dblclick(e) {
  const t = target(e, document.elementFromPoint(e.clientX, e.clientY));
  if (t?.kind !== "road" || !isSel("road", t.id)) return;
  const road = store.document.roads.find(r => r.name === t.id);
  const at = toKm(...local(e));
  const index = insertIndex(roadLine(store.document, road), at);
  run("insert-road-point", { road: t.id, index, x: km(at[0]), y: km(at[1]) });
}

function setTool(name) {
  tool = name;
  draft = [];
  for (const b of document.querySelectorAll("#map-tools [data-tool]")) b.classList.toggle("active", b.dataset.tool === name);
  $("map").classList.toggle("adding", name !== "select");
  $("region-finish").hidden = name !== "region";
  const hints = { junction: "Click where the junction goes", landmark: "Click where the landmark stands", region: "Click the region's corners, then Finish" };
  $("map-hint").textContent = hints[name] ?? "";
  $("map-hint").classList.toggle("on", name !== "select");
  draw();
}

function addAt([x, y]) {
  x = km(x); y = km(y);
  if (tool === "junction") { openCommand("add-junction", { x, y }); setTool("select"); }
  else if (tool === "landmark") { openCommand("add-landmark", { point: [x, y] }); setTool("select"); }
  else if (tool === "region") { draft.push([x, y]); draw(); }
}

export function centreOn(x, y, s) {
  view.cx = x; view.cy = y;
  if (s) view.s = s;
  changed();
}

export function initMap() {
  const map = $("map");
  map.addEventListener("pointerdown", down);
  map.addEventListener("pointermove", move);
  map.addEventListener("pointerup", up);
  map.addEventListener("wheel", wheel, { passive: false });
  map.addEventListener("dblclick", dblclick);
  map.addEventListener("contextmenu", e => { e.preventDefault(); emit("show-in-world", toKm(...local(e))); });
  for (const b of document.querySelectorAll("#map-tools [data-tool]")) b.onclick = () => setTool(b.dataset.tool);
  $("region-finish").onclick = () => {
    if (draft.length < 3) return toast("A region needs three corners");
    openCommand("paint-region", { polygon: draft.slice() });
    setTool("select");
  };
  $("zoom-in").onclick = () => { view.s *= 1.5; changed(); };
  $("zoom-out").onclick = () => { view.s /= 1.5; changed(); };
  $("zoom-fit").onclick = fit;
  addEventListener("keydown", e => { if (e.key === "Escape") setTool("select"); });
  new ResizeObserver(() => (fitPending ? fit() : changed())).observe(map);
  let lastHighlight = "";
  on("design", () => { loadBase(); draw(); });
  on("select", () => {
    if (highlight() !== lastHighlight) { lastHighlight = highlight(); loadBase(); }
    draw();
  });
  fit();
}
