// Zephyr World's painted surfaces: brushwork at the metre scale in place of photographed grain, each band of it fading
// by how many metres a pixel covers, so nothing shimmers. Include after `noise(vec2)`.

float luma3(vec3 c) { return dot(c, vec3(0.3, 0.59, 0.11)); }

// Metres per pixel at `p` (metres).
float pixel_metres(vec2 p) { return length(fwidth(p)); }

// Daubs a metre across, a slight warm-cool hue drift, then strokes, bristles and grain as the eye comes close.
vec3 paint_strokes(vec3 albedo, vec2 p, float px) {
	float value = 1.0 + 0.42 * (noise(p * vec2(0.8, 1.9) + 3.7) - 0.5);
	float hue = (noise(p * vec2(0.5, 1.2) + 19.0) - 0.5) * 0.12;
	value += 0.34 * (noise(p * vec2(1.3, 11.0) + 11.0) - 0.5) * (1.0 - smoothstep(0.03, 0.12, px));
	value += 0.2 * (noise(p * vec2(3.1, 43.0) + 5.0) - 0.5) * (1.0 - smoothstep(0.008, 0.03, px));
	return albedo * value * vec3(1.0 + hue, 1.0, 1.0 - hue);
}

// A white base held down with a soft knee past 0.25 linear (0.95 paints as about 0.45), before its brushwork: snow
// and limewash would otherwise clip in a high sun against asphalt a tenth as bright, losing their layers and shading.
vec3 art_white(vec3 c) {
	float l = luma3(c);
	return c * (l > 0.25 ? (0.25 + (l - 0.25) * 0.3) / l : 1.0);
}

// Greens pushed toward yellow at their own brightness, the rest a touch muted.
vec3 art_green(vec3 c) {
	float l = luma3(c);
	vec3 muted = mix(vec3(l), c, 0.86);
	float lead = (c.g - max(c.r, c.b)) / max(c.g, 1e-4);
	vec3 shifted = muted * mix(vec3(1.0), vec3(1.13, 0.96, 0.76), smoothstep(0.05, 0.4, lead));
	return shifted * (l / max(luma3(shifted), 1e-5));
}

// Turf over a grass `base`: a sward of fine clumps a hand to a stride across, patches of a few metres a shade lighter
// or darker, soft drifts at fifteen metres and dry and lush shifts at ten and thirty, drifts of `bloom` (rgb, a its
// share) where flowers are out, a touch more saturated near the eye, warmer looking into the sun. `tilt` is its bump
// for the normal map. `detail` is the turf texture (terrain.gdshader's turf_detail) at 2, 6 and 23 m tiles: clumps and
// tussocks that hold out across the fields, where the noise bands below fade with a pixel's footprint.
vec3 turf_paint(vec2 p, vec3 base, float dist, float down, float toward_sun, vec4 bloom, vec3 detail, out vec2 tilt) {
	float px = pixel_metres(p);
	float near = 1.0 - smoothstep(50.0, 380.0, dist);
	float value = 1.0 + 0.22 * (noise(p / 15.0 + 4.0) - 0.5) + 0.12 * (noise(p / 15.0 * vec2(1.0, 3.0) + 9.0) - 0.5);
	value += 0.3 * (detail.y - 0.5) + 0.3 * (detail.z - 0.5) + 0.16 * (detail.x - 0.5);
	float drift = noise(p / 8.5) * 0.55 + noise(p / 29.0 + 3.0) * 0.45;
	vec3 c = base;
	c *= mix(vec3(1.0), vec3(1.16, 1.05, 0.8), 0.5 * smoothstep(0.5, 0.8, drift));
	// Lit tussocks go straw, the hollows between them cooler.
	c *= mix(vec3(1.0), vec3(1.14, 1.06, 0.78), 0.6 * smoothstep(0.6, 0.95, detail.y));
	c *= mix(vec3(1.0), vec3(0.88, 0.96, 0.94), 0.5 * smoothstep(0.4, 0.05, detail.y));
	c *= mix(vec3(1.0), vec3(0.86, 0.95, 0.88), 0.5 * smoothstep(0.5, 0.2, drift));
	// Patches a few metres across, lighter and darker, held until a pixel covers about a metre.
	float patches = noise(p / 4.0 + 13.0) * 0.65 + noise(p / 1.7 + 5.0) * 0.35;
	value += 0.26 * (patches - 0.5) * (1.0 - smoothstep(0.3, 1.2, px));
	c = mix(c, c * vec3(1.08, 1.04, 0.86), smoothstep(0.62, 0.8, patches) * 0.5 * (1.0 - smoothstep(0.3, 1.2, px)));
	// Flowers in drifts: a wash of their colour at any distance, strongest in the middle of a drift.
	float blooming = smoothstep(0.55, 0.82, noise(p / 9.0 + 21.0) * 0.7 + noise(p / 2.6 + 8.0) * 0.3);
	c = mix(c, bloom.rgb, blooming * bloom.a);
	tilt = vec2(0.0);
	// The finer bands only where a pixel is small enough to show them; far ground skips the work.
	float fine_k = 1.0 - smoothstep(0.04, 0.3, px);
	if (fine_k > 0.0) {
		// Clumps at a stride and a hand: lit crowns, darker cool hollows, all soft-edged.
		float stride = noise(p * vec2(0.9, 1.3) + 1.3);
		float hand = noise(p * vec2(3.1, 4.3) + 7.7);
		float k_hand = 1.0 - smoothstep(0.015, 0.08, px);
		float clump = mix(stride, stride * 0.55 + hand * 0.45, k_hand);
		value += fine_k * 0.36 * (clump - 0.5);
		c = mix(c, c * vec3(0.8, 0.88, 0.96), smoothstep(0.42, 0.2, clump) * 0.7 * fine_k);
		c = mix(c, c * vec3(1.1, 1.06, 0.86), smoothstep(0.6, 0.82, clump) * 0.6 * fine_k);
		float straw = noise(p * vec2(1.9, 4.6) + 3.1);
		c *= mix(vec3(1.0), vec3(1.2, 1.1, 0.78), smoothstep(0.62, 0.85, straw) * 0.45 * fine_k);
		tilt = vec2(dFdx(clump), dFdy(clump)) / max(px, 1e-3) * 0.35 * fine_k;
		// Blades along the grain and wildflowers in loose drifts, right up close.
		float k3 = 1.0 - smoothstep(0.006, 0.03, px);
		if (k3 > 0.0) {
			value *= 1.0 + 0.22 * (noise(vec2(p.x * 3.0 + noise(p * 0.5) * 2.0, p.y * 14.0)) - 0.5) * k3;
			vec2 cell = floor(p * 5.0);
			float h = fract(sin(dot(cell, vec2(41.3, 289.1))) * 43758.5453);
			float bloom_drift = smoothstep(0.45, 0.75, noise(p * 0.15 + 2.7));
			float petal = smoothstep(0.09, 0.05, length(fract(p * 5.0) - 0.5)) * step(1.0 - 0.12 * bloom_drift, h)
				* (1.0 - smoothstep(0.012, 0.03, px));
			vec3 bloom = h > 0.99 ? vec3(0.86, 0.42, 0.6) : (fract(h * 37.0) > 0.45 ? vec3(0.95, 0.93, 0.84) : vec3(0.95, 0.78, 0.2));
			c = mix(c, bloom / max(value, 0.5), petal * 0.9);
		}
	}
	// A touch deeper and more saturated near the eye, warmer looking into the sun.
	float l = luma3(c);
	c = max(vec3(0.0), vec3(l) + (c - vec3(l)) * mix(1.0, 1.12, near));
	value *= mix(1.0, 0.72, near * mix(0.45, 1.0, smoothstep(0.0, 0.45, down)) * 0.6);
	c *= mix(vec3(1.0), vec3(1.1, 1.06, 0.72) * 1.25, near * toward_sun * toward_sun * 0.5);
	return c * value;
}
