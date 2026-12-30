// The page's state and its calls to the server: the design as the server holds it, the command table's schemas,
// what's selected, and every change made through POST /api/run, the same commands as the CLI and MCP.
const listeners = {};
export const store = { design: null, document: null, revision: null, tools: {}, selection: null, lastAnswer: null };

export function on(event, fn) { (listeners[event] ??= []).push(fn); }
export function emit(event, value) { for (const fn of listeners[event] ?? []) fn(value); }

export async function getJSON(url) {
  const r = await fetch(url);
  const body = await r.json();
  if (!r.ok) throw new Error(body.error ?? r.statusText);
  return body;
}

export async function loadTools() {
  const tools = await getJSON("/api/tools");
  for (const t of tools) store.tools[t.name.replaceAll("_", "-")] = t;
}

// Fetches the design; emits "design" when its revision changed (an edit here, or the file changed on disk).
export async function refresh() {
  const d = await getJSON("/api/design");
  const changed = d.revision !== store.revision;
  store.design = d;
  store.document = d.document;
  store.revision = d.revision;
  emit("status", d);
  if (changed) emit("design", d);
  if (d.reloaded) toast("The design changed on disk and was reloaded");
  return d;
}

// Runs one command of the table; the answer is what the CLI would print.
export async function run(command, args = {}) {
  const r = await fetch("/api/run", { method: "POST", body: JSON.stringify({ command, args }) });
  const answer = await r.json();
  const kind = store.tools[command]?.annotations?.readOnlyHint ? "query" : "edit";
  if (kind === "edit") {
    store.lastAnswer = { command, args, answer, at: Date.now() };
    await refresh();
    emit("answer", store.lastAnswer);
  }
  return answer;
}

export function select(selection) {
  store.selection = selection;
  emit("select", selection);
}

let toastTimer;
export function toast(text) {
  const el = document.getElementById("toast");
  el.textContent = text;
  el.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (el.hidden = true), 3200);
}

// A one-line account of an edit's answer for the toast.
export function describe(command, answer) {
  if (!answer.ok) return `${command}: ${answer.error}`;
  const parts = [command];
  if (answer.errors?.length) parts.push(`${answer.errors.length} error${answer.errors.length > 1 ? "s" : ""} left`);
  if (answer.newIssues?.length) parts.push(`${answer.newIssues.length} new issue${answer.newIssues.length > 1 ? "s" : ""}`);
  if (answer.fixed?.length) parts.push(`${answer.fixed.length} fixed`);
  if (answer.routes?.length) parts.push(`${answer.routes.length} route${answer.routes.length > 1 ? "s" : ""} changed`);
  return parts.join(" · ");
}

// Map km (x east, y north) to the world's metres (x east, y up, z south) and back.
export const toWorld = (x, y) => [x * 1000, -y * 1000];
export const toMap = (wx, wz) => [wx / 1000, -wz / 1000];
