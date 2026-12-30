// The route picker: the world crate's route library, Aeolia's loops by style and then the classic climbs. Picking one
// reloads the page on it (`?ride=<id>`), keeping the backend and device parameters.

const GROUPS = [["flats", "Flats"], ["coast", "Coast"], ["hills", "Hills"], ["alpine", "Alpine"], ["classic", "Classic climbs"]];
const KEEP = ["webgl", "mockble", "workers", "assets", "design", "ftp", "kg", "power", "camera"];

export function routeUrl(id, params) {
  const next = new URLSearchParams();
  for (const k of KEEP) if (params.has(k)) next.set(k, params.get(k));
  next.set("ride", id);
  return `?${next}`;
}

export class Picker {
  constructor(routes, { current, params, closable }) {
    const el = (tag, cls, text = "") => Object.assign(document.createElement(tag), { className: cls, textContent: text });
    this.root = el("div", "picker");
    this.root.setAttribute("role", "dialog");
    this.root.setAttribute("aria-label", "Choose a route");
    const card = el("div", "picker-card");
    const head = el("div", "picker-head");
    head.append(el("h1", "", "Choose a route"));
    if (closable) {
      const close = el("button", "chip", "Close");
      close.setAttribute("aria-label", "Close the route picker");
      close.onclick = () => this.hide();
      head.append(close);
    }
    card.append(head);
    for (const [style, title] of GROUPS) {
      const list = routes.filter(r => r.style === style);
      if (!list.length) continue;
      const group = el("section", "picker-group");
      group.append(el("h2", "", title));
      const grid = el("div", "picker-grid");
      for (const r of list) {
        const a = el("a", `picker-route${r.id === current ? " current" : ""}`, r.name);
        a.href = routeUrl(r.id, params);
        a.dataset.route = r.id;
        grid.append(a);
      }
      group.append(grid);
      card.append(group);
    }
    this.root.append(card);
    if (closable) {
      this.root.addEventListener("click", e => { if (e.target === this.root) this.hide(); });
      addEventListener("keydown", e => { if (e.key === "Escape") this.hide(); });
    }
    document.body.append(this.root);
    this.hide();
  }

  show() { this.root.hidden = false; }
  hide() { this.root.hidden = true; }
  toggle() { this.root.hidden = !this.root.hidden; }
}
