// Where the design's things are on the map, in km: junctions, roads through their corners, regions, landmarks.
// The server's render draws them properly; these are only for picking and dragging over it.
export function junctionsById(doc) {
  return Object.fromEntries((doc.junctions ?? []).map(j => [j.id, j]));
}

// A road's line: its from junction, its corners, its to junction (roads following a coast or river: just the ends).
export function roadLine(doc, road, byId = junctionsById(doc)) {
  const a = byId[road.from], b = byId[road.to];
  const corners = (road.path ?? []).map(p => [p[0], p[1]]);
  return [a && [a.x, a.y], ...corners, b && [b.x, b.y]].filter(Boolean);
}

function lengthOf(line) {
  let total = 0;
  for (let i = 1; i < line.length; i++) total += Math.hypot(line[i][0] - line[i - 1][0], line[i][1] - line[i - 1][1]);
  return total;
}

// The point `fraction` of the way along a line.
export function along(line, fraction) {
  let left = lengthOf(line) * Math.max(0, Math.min(1, fraction));
  for (let i = 1; i < line.length; i++) {
    const d = Math.hypot(line[i][0] - line[i - 1][0], line[i][1] - line[i - 1][1]);
    if (left <= d && d > 0) {
      const t = left / d;
      return [line[i - 1][0] + (line[i][0] - line[i - 1][0]) * t, line[i - 1][1] + (line[i][1] - line[i - 1][1]) * t];
    }
    left -= d;
  }
  return line[line.length - 1];
}

// Where a landmark stands: its point, its mooring, or roughly beside its road.
export function landmarkSpot(doc, landmark, byId = junctionsById(doc)) {
  if (landmark.point) return { at: landmark.point, free: true };
  if (landmark.moored) return { at: landmark.moored, free: true };
  const road = (doc.roads ?? []).find(r => r.name === landmark.road);
  if (!road) return null;
  return { at: along(roadLine(doc, road, byId), landmark.fraction ?? 0.5), free: false };
}

// The corner index to insert before for a click at `p` on a road: the segment of the line nearest it.
export function insertIndex(line, p) {
  let best = 0, bestD = Infinity;
  for (let i = 1; i < line.length; i++) {
    const d = segmentDistance(p, line[i - 1], line[i]);
    if (d < bestD) { bestD = d; best = i; }
  }
  // Segment i runs from line[i-1] to line[i]; line[0] is the from junction, so path index is i - 1.
  return Math.max(0, best - 1);
}

function segmentDistance(p, a, b) {
  const [dx, dy] = [b[0] - a[0], b[1] - a[1]];
  const len = dx * dx + dy * dy;
  const t = len ? Math.max(0, Math.min(1, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / len)) : 0;
  return Math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dy);
}

// Rounded to 10 m, as the design writes positions.
export const km = v => Math.round(v * 1000) / 1000;

// A wheel's lines or a trackpad pinch (ctrlKey, small deltas) as pixels of scroll.
export const wheelPixels = e => e.deltaY * (e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? 400 : 1) * (e.ctrlKey ? 8 : 1);
