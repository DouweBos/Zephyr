// The ride's GPS track drawn as a line, with no map tiles: no keys, nothing loaded from elsewhere, and it reads the same
// for a ride in Aeolia as for one outdoors.
const W = 600;
const PAD = 16;

/** Equirectangular, with longitude shrunk by the latitude's cosine so the shape keeps its proportions. */
export function projectTrack(track: number[][], width = W, pad = PAD): { points: [number, number][]; height: number } {
  const lats = track.map((p) => p[0]!);
  const lons = track.map((p) => p[1]!);
  const k = Math.cos((((Math.min(...lats) + Math.max(...lats)) / 2) * Math.PI) / 180);
  const xs = lons.map((l) => l * k);
  const minX = Math.min(...xs);
  const maxX = Math.max(...xs);
  const minY = Math.min(...lats);
  const maxY = Math.max(...lats);
  const spanX = Math.max(maxX - minX, 1e-6);
  const spanY = Math.max(maxY - minY, 1e-6);
  const scale = Math.min((width - 2 * pad) / spanX, (width * 0.75 - 2 * pad) / spanY);
  const height = Math.max(120, Math.round(spanY * scale + 2 * pad));
  const offX = (width - spanX * scale) / 2;
  const offY = (height - spanY * scale) / 2;
  return {
    height,
    points: track.map((_, i) => [offX + (xs[i]! - minX) * scale, height - offY - (lats[i]! - minY) * scale]),
  };
}

export function RouteMap({ track }: { track: number[][] | undefined }) {
  if (!track || track.length < 2) return null;
  const { points, height } = projectTrack(track);
  const d = points.map(([x, y], i) => `${i === 0 ? "M" : "L"}${x.toFixed(1)},${y.toFixed(1)}`).join(" ");
  const [sx, sy] = points[0]!;
  const [ex, ey] = points.at(-1)!;
  return (
    <section className="card stack" aria-label="Route">
      <h2>Route</h2>
      <svg className="route-map" viewBox={`0 0 ${W} ${height}`} role="img" aria-label="Map of the ride's route, from the green start to the red finish">
        <path d={d} fill="none" stroke="var(--accent)" strokeWidth={3} strokeLinejoin="round" strokeLinecap="round" />
        <circle cx={sx} cy={sy} r={6} fill="var(--success)" stroke="var(--surface)" strokeWidth={2} />
        <circle cx={ex} cy={ey} r={6} fill="var(--danger)" stroke="var(--surface)" strokeWidth={2} />
      </svg>
    </section>
  );
}
