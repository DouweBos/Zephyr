// A command's form, built from its JSON schema in the command table (as MCP lists it), and its answer shown below.
import { store, run } from "./store.js";

function input(key, schema, value, required) {
  const type = schema.type;
  const types = Array.isArray(type) ? type : [type];
  let field;
  if (schema.enum) {
    field = document.createElement("select");
    if (!required) field.append(new Option("", ""));
    for (const v of schema.enum) field.append(new Option(v, v));
  } else if (types.includes("boolean")) {
    field = document.createElement("select");
    for (const [label, v] of [["", ""], ["true", "true"], ["false", "false"]]) field.append(new Option(label, v));
  } else if (types.includes("object") || (types.includes("array") && schema.items?.type === "object")) {
    field = document.createElement("textarea");
    field.rows = 4;
  } else {
    field = document.createElement("input");
    if (types.length === 1 && (types[0] === "number" || types[0] === "integer")) { field.type = "number"; field.step = "any"; }
  }
  field.name = key;
  field.dataset.types = types.join(",");
  if (value !== undefined && value !== null) field.value = typeof value === "object" ? JSON.stringify(value) : String(value);
  else if (value === null) field.value = "null";
  return field;
}

function read(field) {
  const raw = field.value.trim();
  if (raw === "") return undefined;
  const types = field.dataset.types.split(",");
  if (types.includes("array") || types.includes("object")) return JSON.parse(raw);
  if (types.includes("boolean")) return raw === "true";
  if (raw === "null" && types.includes("null")) return null;
  if ((types.includes("number") || types.includes("integer")) && raw !== "" && !Number.isNaN(Number(raw))) return Number(raw);
  return raw;
}

// What an answer says, short: an edit's errors, new issues, fixes and routes; a query's JSON.
export function answerText(answer) {
  if (!answer.ok && answer.error) return `Failed: ${answer.error}`;
  if (answer.edit || answer.undone !== undefined || answer.redone !== undefined || answer.edits !== undefined) {
    const lines = [answer.saved ? "Done and saved" : "Done"];
    for (const e of answer.errors ?? []) lines.push(`error ${e.code}: ${e.message}`);
    for (const i of answer.newIssues ?? []) lines.push(`new ${i.severity} ${i.code}: ${i.message}`);
    for (const f of answer.fixed ?? []) lines.push(`fixed ${f.code}: ${f.message}`);
    for (const r of answer.routes ?? []) lines.push(`${r.id}: ${r.wasLengthKm} → ${r.lengthKm} km, ${r.wasClimbM} → ${r.climbM} m${r.resolves ? "" : " (broken)"}`);
    return lines.join("\n");
  }
  // Arrays of numbers (points, profiles) on one line, so a query reads as rows rather than a column of digits.
  const text = JSON.stringify(answer, null, 1).replace(/\[\s*(-?[\d.e+-]+(?:,\s*-?[\d.e+-]+)*)\s*\]/g, (_, n) => `[${n.split(/,\s*/).join(", ")}]`);
  return text.length > 4000 ? `${text.slice(0, 4000)}\n…` : text;
}

// `<details>` with the command's form; `fixed` arguments are filled in and hidden, `prefill` filled in and shown.
export function commandForm(command, { fixed = {}, prefill = {}, open = false, label } = {}) {
  const tool = store.tools[command];
  const details = document.createElement("details");
  details.className = "command";
  details.open = open;
  const summary = document.createElement("summary");
  summary.textContent = label ?? command;
  summary.title = tool?.description ?? "";
  details.append(summary);
  const form = document.createElement("form");
  const schema = tool?.inputSchema ?? { properties: {} };
  const required = new Set(schema.required ?? []);
  for (const [key, prop] of Object.entries(schema.properties ?? {})) {
    if (key in fixed) continue;
    const label = document.createElement("label");
    const name = document.createElement("span");
    name.textContent = required.has(key) ? `${key} *` : key;
    const hint = Object.assign(document.createElement("span"), { className: "hint", textContent: prop.description ?? "" });
    label.append(name, input(key, prop, prefill[key], required.has(key)), hint);
    form.append(label);
  }
  const go = Object.assign(document.createElement("button"), { type: "submit", textContent: tool?.annotations?.readOnlyHint ? "Ask" : "Run" });
  if (tool?.annotations?.destructiveHint) go.className = "danger";
  const answer = Object.assign(document.createElement("div"), { className: "answer", hidden: true });
  form.append(go, answer);
  form.onsubmit = async e => {
    e.preventDefault();
    const args = { ...fixed };
    try {
      for (const field of form.querySelectorAll("[name]")) {
        const v = read(field);
        if (v !== undefined) args[field.name] = v;
      }
    } catch (err) {
      answer.hidden = false;
      answer.className = "answer bad";
      answer.textContent = `An argument isn't JSON: ${err.message}`;
      return;
    }
    go.disabled = true;
    const result = await run(command, args);
    go.disabled = false;
    answer.hidden = false;
    answer.className = `answer ${result.ok === false || result.errors?.length ? "bad" : "good"}`;
    answer.textContent = answerText(result);
  };
  details.append(form);
  return details;
}
