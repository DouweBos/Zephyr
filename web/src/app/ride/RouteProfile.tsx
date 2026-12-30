// A route's elevation profile: a route card's small one, or the HUD's with where you are on the lap.

export function RouteProfile({ heights, at, height = 48, label }: { heights: number[]; at?: number; height?: number; label: string }) {
  if (heights.length < 2) return null;
  const W = 300;
  const low = Math.min(...heights);
  // A flat road stays flat: at least 40 m of rise, as the Mac's profile scales.
  const span = Math.max(40, Math.max(...heights) - low);
  const y = (h: number) => height - 2 - ((h - low) / span) * (height - 6);
  const x = (i: number) => (i / (heights.length - 1)) * W;
  const line = heights.map((h, i) => `${i ? "L" : "M"}${x(i).toFixed(1)},${y(h).toFixed(1)}`).join("");
  const marker = at === undefined ? null : Math.min(Math.max(at, 0), 1) * W;
  return (
    <svg className="route-profile" viewBox={`0 0 ${W} ${height}`} preserveAspectRatio="none" role="img" aria-label={label} style={{ height }}>
      <path d={`${line}L${W},${height}L0,${height}Z`} className="fill" />
      <path d={line} className="line" vectorEffect="non-scaling-stroke" />
      {marker !== null ? <line x1={marker} x2={marker} y1={0} y2={height} className="marker" vectorEffect="non-scaling-stroke" /> : null}
    </svg>
  );
}
