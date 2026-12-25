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

// Lettering from make_prints.py's sheet: eight words, one per row, each set centred in an 8:1 box.
uniform sampler2D words : hint_default_black, filter_linear_mipmap_anisotropic, repeat_disable;

// Word `row` printed with letters `h` half-high, centred at q = 0 (q.x along the text); `flip` turns it round for
// the far side of a surface, where q runs backwards and upside down.
float word(vec2 q, float h, int row, bool flip) {
	vec2 uv = vec2(q.x / (16.0 * h) + 0.5, 0.5 - q.y / (2.0 * h));
	if (flip) {
		uv = 1.0 - uv;
	}
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	return inside * texture(words, vec2(uv.x, (float(row) + uv.y) / 8.0)).r;
}
