// Printed graphics shared by the kit and bike shaders.

// Block letters inside a box of half-size `size` at `q`: strokes of varying width so it reads as a word, not a stripe.
float wordmark(vec2 q, vec2 size, float freq) {
	float inside = step(abs(q.x), size.x) * step(abs(q.y), size.y);
	float cell = floor(q.x * freq);
	float k = fract(sin(cell * 12.9898) * 43758.5453);
	float f = fract(q.x * freq);
	float stem = step(0.15, f) * step(f, 0.45 + 0.4 * k);
	float bar = step(abs(q.y / size.y - (k - 0.5) * 1.2), 0.28) * step(f, 0.85);
	float edge = step(0.7, abs(q.y / size.y)) * step(0.5, k) * step(f, 0.85);
	return inside * max(stem, max(bar, edge));
}
