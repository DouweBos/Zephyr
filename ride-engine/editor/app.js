// The island editor app: the top bar (file, saved state, undo and redo, issues), the three views, and the poll that
// picks up changes the CLI or an agent makes to the same design.
import { store, on, refresh, run, loadTools, toast, describe } from "./store.js";
import { initMap } from "./map.js";
import { initProps, showIssues } from "./props.js";

const $ = id => document.getElementById(id);
const views = {};
let current = "map";

async function show(view) {
  current = view;
  for (const b of document.querySelectorAll("#tabs button")) b.setAttribute("aria-selected", String(b.dataset.view === view));
  for (const s of document.querySelectorAll(".view")) s.classList.toggle("active", s.id === `view-${view}`);
  history.replaceState(null, "", `#${view}`);
  if (view === "world") (views.world ??= (await import("./world.js")).initWorld()).show?.();
  if (view === "models") (views.models ??= (await import("./models.js")).initModels()).show?.();
  for (const [k, v] of Object.entries(views)) if (k !== view) v.hide?.();
}

// The map's "Show in 3D" and the world's minimap both land here.
export async function showInWorld(x, y) {
  await show("world");
  views.world.jump(x, y);
}

function status(d) {
  const name = d.design.split("/").pop();
  $("file").textContent = name;
  $("file").title = d.design;
  $("saved").textContent = d.saved ? (d.edited ? "Saved · edited since opened" : "Saved") : "Edited, not saved";
  $("saved").classList.toggle("edited", !d.saved);
  $("undo").disabled = !d.canUndo;
  $("redo").disabled = !d.canRedo;
  $("undo").title = d.undo ? `Undo ${d.undo}` : "Nothing to undo";
  $("redo").title = d.redo ? `Redo ${d.redo}` : "Nothing to redo";
  const errors = d.issues.filter(i => i.severity === "error").length;
  const warnings = d.issues.length - errors;
  const badge = $("issues-badge");
  badge.textContent = d.issues.length === 0 ? "No issues" : [errors && `${errors} error${errors > 1 ? "s" : ""}`, warnings && `${warnings} warning${warnings > 1 ? "s" : ""}`].filter(Boolean).join(" · ");
  badge.className = `pill issues${errors ? " errors" : warnings ? " warnings" : ""}`;
}

async function undoRedo(command) {
  const answer = await run(command);
  toast(answer.ok ? `${command === "undo" ? "Undid" : "Redid"} ${answer.undone ?? answer.redone ?? ""}` : answer.error);
}

async function poll() {
  try {
    await refresh();
    $("banner").hidden = true;
  } catch {
    $("banner").textContent = "The editor's server stopped. Start it again with: zephyr-island serve";
    $("banner").hidden = false;
  }
  setTimeout(poll, 2000);
}

async function boot() {
  on("status", status);
  on("show-in-world", ([x, y]) => showInWorld(x, y));
  on("ride", async id => { await show("world"); views.world.ride(id); });
  on("place", async model => { await show("world"); views.world.placing(model); });
  on("answer", ({ command, answer }) => { if (!["undo", "redo"].includes(command)) toast(describe(command, answer)); });
  $("undo").onclick = () => undoRedo("undo");
  $("redo").onclick = () => undoRedo("redo");
  $("issues-badge").onclick = () => { show("map"); showIssues(); };
  for (const b of document.querySelectorAll("#tabs button")) b.onclick = () => show(b.dataset.view);
  addEventListener("keydown", e => {
    if (!(e.metaKey || e.ctrlKey) || e.key.toLowerCase() !== "z") return;
    if (e.target instanceof HTMLInputElement || e.target instanceof HTMLTextAreaElement) return;
    e.preventDefault();
    undoRedo(e.shiftKey ? "redo" : "undo");
  });
  await loadTools();
  initProps();
  initMap();
  await poll();
  const start = location.hash.slice(1);
  if (["world", "models"].includes(start)) show(start);
  window.editor = { store, run, show };
}

boot();
