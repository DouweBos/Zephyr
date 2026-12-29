// The Stelvio's ploughed snow walls, painted: the cut face toward the road shows the winter's layers, each its own
// whiteness with thin dirty partings between, darkened and wet with meltwater at the foot; the crest and back are clean
// snow in the terrain's white.
shader_type spatial;

uniform vec3 snow_white : source_color = vec3(0.95, 0.96, 0.98);

varying float rise;
varying float along;
varying float cut;
varying vec3 world;

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash2(i), hash2(i + vec2(1, 0)), u.x), mix(hash2(i + vec2(0, 1)), hash2(i + vec2(1, 1)), u.x), u.y);
}
#include "res://shaders/stylized_paint.gdshaderinc"
#include "res://shaders/stylized_light.gdshaderinc"

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Metres above the wall's base whatever height it was stretched to, and along the road, so runs line up.
	rise = world.y - MODEL_MATRIX[3].y + 0.1;
	along = dot(world.xz, normalize(MODEL_MATRIX[0].xz));
	cut = smoothstep(-0.6, -0.9, NORMAL.z);
}

void fragment() {
	vec2 uv = mix(world.xz, vec2(along, world.y), cut) / 2.5;
	// The cut face stands square to a high sun, lit harder than the snow lying on the ground: a shade greyer and cooler.
	vec3 snow = art_white(snow_white * vec3(0.95, 0.99, 1.06)) * mix(0.88, 1.04, noise(uv * 1.5)) * mix(1.0, 0.82, cut);
	snow = mix(snow, paint_strokes(snow, uv * 2.5, pixel_metres(uv * 2.5)), 0.35);
	// Layers about 17 cm thick by height, so they run on unbroken from one run of wall to the next, gently wavy.
	float y = world.y * 6.0 + sin(along * 0.29) * 0.35 + sin(along * 1.3) * 0.08;
	float layer = floor(y);
	float f = fract(y);
	vec3 strata = snow * mix(0.6, 1.0, hash(layer)) * mix(vec3(1.0), vec3(0.98, 0.97, 1.03), hash(layer + 5.0));
	float parting = (1.0 - smoothstep(0.0, 0.16, f)) * mix(0.3, 1.0, hash(layer + 17.0));
	strata = mix(strata, vec3(0.38, 0.35, 0.31), parting * 0.8);
	vec3 colour = mix(snow, strata, cut);
	// Grit thrown up by the traffic on the bottom of the face, and meltwater soaking its foot.
	float grit = (1.0 - smoothstep(0.1, 0.7, rise)) * cut;
	colour = mix(colour, colour * vec3(0.78, 0.75, 0.7), grit * 0.6);
	float wet = 1.0 - smoothstep(0.05, 0.35, rise + sin(along * 2.3) * 0.04);
	colour = mix(colour, colour * vec3(0.42, 0.43, 0.44), wet * 0.9);
	ALBEDO = colour;
	ROUGHNESS = mix(mix(0.8, 0.7, cut), 0.15, wet);
	SPECULAR = 0.45;
}
