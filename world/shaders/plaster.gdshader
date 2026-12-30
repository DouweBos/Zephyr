// Limewashed house fronts: each house its own wash (the instance colour) over one plaster colour, brushed on in daubs
// and strokes; window frames and glazing bars (vertex alpha 0, marked by Stylized.mark_trim) stay white.
shader_type spatial;

uniform vec3 plaster : source_color = vec3(0.93, 0.89, 0.81);
uniform vec3 trim : source_color = vec3(0.95, 0.94, 0.9);
// Painted over the plaster: a lighthouse's red band, doors and shutters (Modelled.PAINT).
uniform vec3 wash : source_color = vec3(1.0);

varying vec3 world_pos;
varying vec3 world_normal;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
#include "res://shaders/stylized_paint.gdshaderinc"
#include "res://shaders/stylized_light.gdshaderinc"

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 side = vec2(abs(world_normal.x) > abs(world_normal.z) ? world_pos.z : world_pos.x, world_pos.y);
	vec3 house_wash = min(COLOR.rgb, vec3(1.15)) * wash;
	vec3 wall = paint_strokes(art_white(plaster * house_wash), side, pixel_metres(side));
	ALBEDO = mix(art_white(trim), wall, step(0.5, COLOR.a));
	ROUGHNESS = 0.9;
}
