// Each tree, not each cell of them, picks its full model, its lighter mid model or its impostor by its own distance,
// crossing over in dithered bands: a cell straddling a line no longer draws all its trees in one form.

// A model is drawn from lod_from to lod_to metres (0: from the eye, or without end), each edge a band lod_band deep.
uniform float lod_from = 0.0;
uniform float lod_to = 0.0;
uniform float lod_band = 12.0;

float lod_edge(float at, float d) {
	return clamp((at + lod_band - d) / lod_band, 0.0, 1.0);
}

// The dither range a tree standing at `origin` is drawn over: x the lowest dither value shown, y the highest.
vec2 lod_range(vec3 origin, vec3 camera) {
	float d = distance(origin, camera);
	return vec2(lod_from > 0.0 ? lod_edge(lod_from, d) : 0.0, lod_to > 0.0 ? lod_edge(lod_to, d) : 1.0);
}

// Whether a tree drawn over `range` is nowhere on screen at this distance, so its vertices can collapse.
bool lod_hidden(vec2 range) {
	return range.x >= range.y;
}

// Interleaved gradient noise, the same for every form so neighbouring bands never overlap; it shifts every frame so
// TAA blends them rather than showing a screen door.
float lod_dither(vec2 pixel, float time) {
	pixel += 5.588238 * mod(floor(time * 60.0), 64.0);
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}

bool lod_discard(vec2 range, vec2 pixel, float time) {
	float t = lod_dither(pixel, time);
	return t < range.x || t >= range.y;
}
