// Each tree, not each cell of them, picks its full model or its impostor by its own distance, crossing over in a
// dithered band: a cell straddling the line no longer draws all its trees in full.

// The full model is drawn out to lod_distance and the impostor from there, over lod_band metres; 0 turns it off.
uniform float lod_distance = 0.0;
uniform float lod_band = 15.0;

// How much of the full model shows (1 near, 0 far) for a tree standing at `origin`.
float lod_full(vec3 origin, vec3 camera) {
	return lod_distance <= 0.0 ? 1.0 : clamp((lod_distance + lod_band - distance(origin, camera)) / lod_band, 0.0, 1.0);
}

// Interleaved gradient noise, the same both sides of the band so their pixels never overlap; it shifts every frame so
// TAA blends the two rather than showing a screen door.
float lod_dither(vec2 pixel, float time) {
	pixel += 5.588238 * mod(floor(time * 60.0), 64.0);
	return fract(52.9829189 * fract(dot(pixel, vec2(0.06711056, 0.00583715))));
}
