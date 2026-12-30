// The World view's editing of placed models: click picks one (the renderer's ray test), the renderer draws its box
// and the gizmo, drags move it on the ground, turn it about its up axis and scale it, and the palette places new
// ones. Every change is one instance command through /api/run; nothing is edited here.
import { run, toast, getJSON } from "./store.js";

const $ = id => document.getElementById(id);
function build(tag, props = {}, kids = []) {
  const el = Object.assign(document.createElement(tag), props);
  for (const k of kids.flat()) if (k != null) el.append(k);
  return el;
}

const COLORS = { box: [1, 0.62, 0.1, 1], preview: [1, 1, 1, 0.9], x: [0.95, 0.25, 0.2, 1], z: [0.25, 0.55, 1, 1], ring: [1, 0.85, 0.2, 1], scale: [0.9, 0.9, 0.9, 1], hot: [1, 1, 1, 1] };
const KINDS = ["broadleaf", "shrub", "conifer", "poplar", "rock", "house", "windmill", "lighthouse", "lampPost", "stoneWall", "railing", "kmMarker", "hairpinSign", "summitTower", "pier", "deck", "pylon", "cable", "belfry", "chapel", "beacon", "fort", "refuge", "marketHall", "sprintBanner", "climbBanner", "boat", "farHouse", "segmentBoard", "startLine", "finishLine", "quay", "parapet", "snowPole", "vineBlock", "tussock", "pool", "fan", "cow", "sheep", "sailboat", "flag", "bunting", "sails", "horse", "digit", "climbHouse", "farClimbHouse", "climbFeature", "snowBank", "serac", "harbourProp", "harbourLight", "seaLane", "birds", "kerbStone", "gatewayPost", "bollard", "nameSign"];

// `world` gives the engine, the canvas, the camera's distance and a way to refetch tiles.
export function initPlace(world) {
  const state = { selected: null, placed: null, drag: null, hot: null, placing: null, junction: null, stamp: 0 };
  const engine = () => world.engine();
  const canvas = $("world-canvas");
  const aspect = () => canvas.clientWidth / Math.max(1, canvas.clientHeight);
  const ndc = e => {
    const r = canvas.getBoundingClientRect();
    return [((e.clientX - r.left) / r.width) * 2 - 1, 1 - ((e.clientY - r.top) / r.height) * 2];
  };

  // Projects world points to canvas pixels through the matrix the renderer draws with.
  function projector() {
    const m = engine().clip_from_world(aspect());
    const r = canvas.getBoundingClientRect();
    return p => {
      const x = m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12];
      const y = m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13];
      const w = m[3] * p[0] + m[7] * p[1] + m[11] * p[2] + m[15];
      if (w <= 0.01) return null;
      return [(x / w * 0.5 + 0.5) * r.width, (0.5 - y / w * 0.5) * r.height];
    };
  }

  // Where the selection stands now (or while dragged), in world space.
  function pose() {
    const s = state.selected;
    if (!s) return null;
    const p = state.drag?.preview ?? s;
    return { x: p.x, z: -p.y, y: s.groundY, yaw: p.yaw, scale: p.scale };
  }

  function gizmo() {
    const p = pose();
    if (!p) return null;
    const size = Math.max(2.5, Math.min(60, world.distance() * 0.1));
    const o = [p.x, p.y + 0.3, p.z];
    const ring = [];
    for (let i = 0; i <= 48; i++) {
      const a = (i / 48) * Math.PI * 2;
      ring.push([o[0] + Math.cos(a) * size * 1.25, o[1], o[2] + Math.sin(a) * size * 1.25]);
    }
    return { o, x: [o[0] + size, o[1], o[2]], z: [o[0], o[1], o[2] - size], up: [o[0], o[1] + size, o[2]], ring };
  }

  function lines() {
    const out = [];
    const seg = (a, b, c) => out.push(...a, ...c, ...b, ...c);
    const g = gizmo();
    if (g) {
      const color = k => (state.hot === k || state.drag?.handle === k ? COLORS.hot : COLORS[k]);
      seg(g.o, g.x, color("x"));
      seg(g.o, g.z, color("z"));
      seg(g.o, g.up, color("scale"));
      for (let i = 0; i < g.ring.length - 1; i++) seg(g.ring[i], g.ring[i + 1], color("ring"));
      const s = 0.08 * (g.up[1] - g.o[1]);
      for (const [dx, dz] of [[1, 0], [0, 1]]) seg([g.up[0] - s * dx, g.up[1], g.up[2] - s * dz], [g.up[0] + s * dx, g.up[1], g.up[2] + s * dz], color("scale"));
    }
    if (state.placed) {
      const [level, tx, ty, index] = state.placed;
      const box = engine().box_lines(level, tx, ty, index, ...(state.drag ? [1, 0.62, 0.1, 0.35] : COLORS.box));
      out.push(...box);
      if (state.drag?.preview && box.length) out.push(...movedBox(box));
    }
    engine().set_lines(new Float32Array(out));
  }

  // The box as it would stand at the drag's preview: turned and scaled about the model's origin, then moved.
  function movedBox(box) {
    const s = state.selected, p = state.drag.preview;
    const ox = s.x, oz = -s.y, cy = s.groundY;
    const turn = p.yaw - s.yaw, k = p.scale / s.scale;
    const out = [];
    for (let i = 0; i < box.length; i += 7) {
      const dx = (box[i] - ox) * k, dy = (box[i + 1] - cy) * k, dz = (box[i + 2] - oz) * k;
      // Counter-clockwise seen from above about +y.
      const rx = dx * Math.cos(turn) + dz * Math.sin(turn), rz = -dx * Math.sin(turn) + dz * Math.cos(turn);
      out.push(p.x + rx, cy + dy, -p.y + rz, ...COLORS.preview);
    }
    return out;
  }

  // Finds the selection's placement again (after a tile came back rebuilt) by its model and where it stands.
  function locate() {
    const s = state.selected;
    if (!s) { state.placed = null; return; }
    const found = engine().find_placed(s.kind, s.variant, s.x, -s.y, 0.6);
    state.placed = found.length ? Array.from(found) : null;
    if (found.length && !state.drag) {
      const box = engine().box_lines(...state.placed, 1, 1, 1, 1);
      if (box.length) s.groundY = Math.min(...box.filter((_, i) => i % 7 === 1));
    }
  }

  function setSelected(instance) {
    if (instance) state.junction = null;
    if (!instance) { state.selected = null; state.placed = null; props(); lines(); return; }
    const [kindName, variant] = splitModel(instance.model);
    state.selected = { ...instance, kind: KINDS.indexOf(kindName), variant, x: instance.x * 1000, y: instance.y * 1000, yaw: instance.yaw * Math.PI / 180, groundY: state.selected?.id === instance.id ? state.selected.groundY : 0 };
    locate();
    props();
    lines();
  }

  function splitModel(m) {
    const i = m.lastIndexOf("-");
    return [m.slice(0, i), Number(m.slice(i + 1))];
  }

  // A baked model comes back from its first edit under a new hand-placed id; the selection follows it.
  async function command(name, args) {
    const answer = await world.edit(name, args);
    if (!answer.ok) { toast(`${name}: ${answer.error}`); return null; }
    if (answer.instance && state.selected && args.id === state.selected.id) setSelected(answer.instance);
    return answer;
  }

  async function pickAt(e) {
    const hit = engine().pick(...ndc(e), aspect());
    if (state.placing) {
      if (hit.length && hit[0] >= 1) place(state.placing, hit[1], hit[3]);
      return;
    }
    if (!hit.length || hit[0] !== 2) {
      setSelected(null);
      if (hit.length && hit[4]) pickJunction(hit[1], hit[3]);
      return;
    }
    const [ox, oz, kind, variant] = [hit[10], hit[12], hit[8], hit[9]];
    const answer = await run("instance-at", { x: ox / 1000, y: -oz / 1000, radius: 1.5, model: `${KINDS[kind]}-${variant}` });
    if (answer.error) { toast(answer.error); return; }
    setSelected(answer.instance);
    state.selected.groundY = hit[11];
    lines();
  }

  // A click on a road near a junction shows its piece and the types that fit.
  async function pickJunction(wx, wz) {
    const answer = await run("junction-piece", { x: wx / 1000, y: -wz / 1000, radius: 30 });
    state.junction = answer.junction ? answer : null;
    props();
  }

  async function setPiece(kind) {
    const j = state.junction;
    if (!j) return;
    if (await command("set-junction-piece", { junction: j.junction.id, kind })) {
      const answer = await run("junction-piece", { junction: j.junction.id });
      state.junction = answer.junction ? answer : null;
      props();
    }
  }

  async function place(model, wx, wz) {
    const answer = await command("add-instance", { model, x: wx / 1000, y: -wz / 1000 });
    if (answer) { setSelected(answer.instance); toast(`Placed ${model} (${answer.instance.id})`); }
  }

  // The gizmo handle under the pointer, if any.
  function handleAt(e) {
    const g = gizmo();
    if (!g) return null;
    const project = projector();
    const r = canvas.getBoundingClientRect();
    const m = [e.clientX - r.left, e.clientY - r.top];
    const near = (a, b) => {
      const [pa, pb] = [project(a), project(b)];
      if (!pa || !pb) return Infinity;
      const [dx, dy] = [pb[0] - pa[0], pb[1] - pa[1]];
      const t = Math.max(0, Math.min(1, ((m[0] - pa[0]) * dx + (m[1] - pa[1]) * dy) / Math.max(1e-6, dx * dx + dy * dy)));
      return Math.hypot(pa[0] + dx * t - m[0], pa[1] + dy * t - m[1]);
    };
    const candidates = [["scale", near(g.o, g.up)], ["x", near(g.o, g.x)], ["z", near(g.o, g.z)]];
    let ring = Infinity;
    for (let i = 0; i < g.ring.length - 1; i++) ring = Math.min(ring, near(g.ring[i], g.ring[i + 1]));
    candidates.push(["ring", ring]);
    const pc = project(g.o);
    if (pc && Math.hypot(pc[0] - m[0], pc[1] - m[1]) < 14) return "move";
    const [best, d] = candidates.sort((a, b) => a[1] - b[1])[0];
    return d < 9 ? best : null;
  }

  function ground(e) {
    const p = engine().pick_ground(...ndc(e), aspect());
    return p.length ? [p[0], p[2]] : null;
  }

  // Pointer handling the World view hands over first; true when it took the event.
  const pointer = {
    down(e) {
      if (e.button !== 0 || e.shiftKey || !state.selected || state.selected.locked) return false;
      const handle = handleAt(e);
      if (!handle) return false;
      const s = state.selected;
      state.drag = { handle, start: ground(e), y0: e.clientY, preview: { x: s.x, y: s.y, yaw: s.yaw, scale: s.scale } };
      lines();
      return true;
    },
    move(e) {
      if (!state.drag) {
        const hot = state.selected && !state.selected.locked ? handleAt(e) : null;
        if (hot !== state.hot) { state.hot = hot; canvas.style.cursor = hot ? (hot === "ring" ? "grab" : "move") : ""; lines(); }
        return false;
      }
      const d = state.drag, s = state.selected, g = ground(e);
      if (d.handle === "scale") {
        d.preview.scale = Math.max(0.25, Math.min(4, s.scale * Math.exp((d.y0 - e.clientY) * 0.006)));
      } else if (g && d.start) {
        const [mx, my] = [g[0] - d.start[0], -(g[1] - d.start[1])];
        if (d.handle === "move") { d.preview.x = s.x + mx; d.preview.y = s.y + my; }
        if (d.handle === "x") d.preview.x = s.x + mx;
        if (d.handle === "z") d.preview.y = s.y + my;
        if (d.handle === "ring") {
          const angle = p => Math.atan2(-(p[1] + s.y), p[0] - s.x);
          let turn = angle(g) - angle(d.start);
          if (e.altKey) turn = Math.round(turn / (Math.PI / 12)) * (Math.PI / 12);
          d.preview.yaw = s.yaw + turn;
        }
      }
      lines();
      return true;
    },
    async up() {
      const d = state.drag;
      if (!d) return false;
      state.drag = null;
      const s = state.selected, p = d.preview;
      const id = s.id;
      if (d.handle === "scale" && Math.abs(p.scale - s.scale) > 1e-3) await command("scale-instance", { id, scale: Math.round(p.scale * 1000) / 1000 });
      else if (d.handle === "ring" && Math.abs(p.yaw - s.yaw) > 1e-3) await command("turn-instance", { id, yaw: Math.round(((p.yaw * 180 / Math.PI) % 360 + 360) % 360 * 10) / 10 });
      else if (["move", "x", "z"].includes(d.handle) && Math.hypot(p.x - s.x, p.y - s.y) > 0.05) await command("move-instance", { id, x: p.x / 1000, y: p.y / 1000 });
      lines();
      return true;
    },
    click: pickAt,
  };

  async function refreshSelected() {
    // A junction's panel follows undo and redo of its piece too.
    if (state.junction) {
      const answer = await run("junction-piece", { junction: state.junction.junction.id });
      if (state.junction) { state.junction = answer.junction ? answer : null; props(); }
    }
    if (!state.selected) return;
    const id = state.selected.id;
    const answer = await run("show-instance", { id });
    // An edit may have moved the selection to a new id meanwhile.
    if (state.selected?.id !== id) return;
    if (answer.instance) setSelected(answer.instance); else setSelected(null);
  }

  function junctionProps(panel) {
    const j = state.junction;
    const row = (k, v) => build("div", { className: "kv" }, [build("span", { className: "k" }, [k]), build("span", { className: "v mono" }, [String(v)])]);
    const select = build("select", { ariaLabel: "The junction's piece", disabled: !j.editable });
    for (const k of ["auto", ...j.kinds]) select.append(build("option", { value: k, selected: j.named ? k === j.kind : k === "auto" }, [k === "auto" ? `auto (${j.picked})` : k]));
    select.onchange = () => setPiece(select.value);
    panel.replaceChildren(
      build("div", { className: "section-title" }, [j.junction.name]),
      row("Id", j.junction.id), row("Arms", j.arms), row("Piece", j.kind ?? "none"),
      build("label", { className: "kv" }, [build("span", { className: "k" }, ["Pick"]), select]),
      build("div", { className: "hint" }, [j.editable ? "The piece is kept in the level's roads.json; auto hands it back to the pick." : "Bake the level to name a junction's piece."]),
    );
  }

  function props() {
    const s = state.selected, panel = $("instance-props");
    if (!s && state.junction) { panel.hidden = false; junctionProps(panel); return; }
    if (!s) { panel.hidden = true; return; }
    panel.hidden = false;
    const row = (k, v) => build("div", { className: "kv" }, [build("span", { className: "k" }, [k]), build("span", { className: "v mono" }, [String(v)])]);
    const number = (label, value, min, max, step, apply) => {
      const input = build("input", { type: "number", value, min, max, step, className: "mono", ariaLabel: label });
      input.onchange = () => apply(Number(input.value));
      return build("label", { className: "kv" }, [build("span", { className: "k" }, [label]), input]);
    };
    const yaw = Math.round(((s.yaw * 180 / Math.PI) % 360 + 360) % 360 * 10) / 10;
    panel.replaceChildren(
      build("div", { className: "section-title" }, [s.model]),
      row("Id", s.id), row("Variant", s.variant), row("Source", s.source), row("Locked", s.locked ? "yes" : "no"),
      row("Where", `${(s.x / 1000).toFixed(4)}, ${(s.y / 1000).toFixed(4)} km`),
      number("Yaw °", yaw, 0, 360, 1, v => command("turn-instance", { id: s.id, yaw: v })),
      number("Scale", s.scale, 0.25, 4, 0.05, v => command("scale-instance", { id: s.id, scale: v })),
      build("div", { className: "buttons" }, [
        build("button", { onclick: () => command("duplicate-instance", { id: s.id }).then(a => a && setSelected(a.instance)), ariaLabel: "Duplicate the model" }, ["Duplicate"]),
        build("button", { onclick: () => command("lock-instance", { id: s.id, locked: !s.locked }), ariaLabel: s.locked ? "Unlock the model" : "Lock the model" }, [s.locked ? "Unlock" : "Lock"]),
        build("button", { className: "danger", onclick: remove, ariaLabel: "Delete the model" }, ["Delete"]),
      ]),
      build("div", { className: "hint" }, ["Drag the centre to move, the arrows along east or north, the ring to turn (Alt snaps 15°), the post to scale. Delete removes, ⌘D duplicates, Esc deselects."]),
    );
  }

  async function remove() {
    const s = state.selected;
    if (!s) return;
    if (await command("remove-instance", { id: s.id })) setSelected(null);
  }

  // The palette: every model that can be placed; drag one onto the world, or pick it and click the ground.
  async function palette() {
    const models = await getJSON("/api/instances/models");
    const list = $("palette-list"), filter = $("palette-filter");
    const draw = () => {
      const f = filter.value.trim().toLowerCase();
      const rows = [];
      let category = null;
      for (const m of models.filter(m => !f || `${m.name} ${m.model} ${m.category}`.toLowerCase().includes(f))) {
        if (m.category !== category) { category = m.category; rows.push(build("div", { className: "meta group" }, [category])); }
        const row = build("div", { className: `row${state.placing === m.model ? " selected" : ""}`, draggable: true, title: m.model }, [build("span", {}, [m.name]), build("span", { className: "meta mono" }, [m.model])]);
        row.ondragstart = e => { e.dataTransfer.setData("text/x-zephyr-model", m.model); e.dataTransfer.effectAllowed = "copy"; };
        row.onclick = () => setPlacing(state.placing === m.model ? null : m.model);
        rows.push(row);
      }
      list.replaceChildren(...rows);
    };
    filter.oninput = draw;
    redrawPalette = draw;
    draw();
    $("palette-toggle").onclick = () => { $("palette").classList.toggle("open"); };
    canvas.addEventListener("dragover", e => { if (e.dataTransfer.types.includes("text/x-zephyr-model")) { e.preventDefault(); e.dataTransfer.dropEffect = "copy"; } });
    canvas.addEventListener("drop", e => {
      const model = e.dataTransfer.getData("text/x-zephyr-model");
      if (!model) return;
      e.preventDefault();
      const g = ground(e);
      if (g) place(model, g[0], g[1]); else toast("Drop it on the ground");
    });
  }

  let redrawPalette = () => {};
  function setPlacing(model) {
    state.placing = model;
    redrawPalette();
    $("world-help").textContent = model ? `Click the ground to place ${model} · Esc stops` : "Click a model to edit it · Drag to turn · Shift-drag to pan · Scroll to fly in and out · WASD to move";
  }

  function key(e) {
    if (e.target instanceof HTMLInputElement) return false;
    if (e.key === "Escape") { setPlacing(null); state.junction = null; setSelected(null); return true; }
    if (!state.selected) return false;
    if (e.key === "Delete" || e.key === "Backspace") { remove(); return true; }
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "d") { e.preventDefault(); command("duplicate-instance", { id: state.selected.id }).then(a => a && setSelected(a.instance)); return true; }
    return false;
  }

  palette();
  setPlacing(null);
  return {
    pointer,
    key,
    // After tiles came back: find the selection again and redraw its box.
    tilesArrived() { if (state.selected) { locate(); lines(); } },
    // After any command that touched instances (here, the top bar's undo, an agent): re-read the selection.
    changed: refreshSelected,
    select: setSelected,
    // Drops the selection and the junction's panel (a ride starting).
    clear() { state.junction = null; setPlacing(null); setSelected(null); },
    get selected() { return state.selected; },
    place,
    setPlacing,
  };
}
