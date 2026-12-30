// Fired clay: brick walls and tiled roofs as clean colour, courses and tiles drawn only where they're big enough on
// screen not to shimmer, each house's roof its own shade.
shader_type spatial;

uniform vec3 tile : source_color = vec3(0.74, 0.3, 0.17);
uniform vec3 tile_dark : source_color = vec3(0.5, 0.2, 0.14);
uniform vec3 slate : source_color = vec3(0.24, 0.24, 0.26);
uniform vec3 brick : source_color = vec3(0.53, 0.36, 0.29);
// Modelled buildings are instanced one per building, so their shade goes by the instance's origin, not a 9 m grid.
uniform bool per_building = false;

varying vec3 world_pos;
varying vec3 world_normal;
varying vec2 seed;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}
float keep(vec2 p, float freq) { return 1.0 - smoothstep(0.2, 0.5, length(fwidth(p)) * freq); }
#include "res://shaders/stylized_paint.gdshaderinc"
#include "res://shaders/stylized_light.gdshaderinc"

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	seed = per_building ? floor(MODEL_MATRIX[3].xz) : vec2(0.0);
}

void fragment() {
	float wall = smoothstep(0.5, 0.3, abs(world_normal.y));
	// Each house picks its own tile, from new red to old dark, by where it stands.
	vec2 cell = per_building ? seed : floor(world_pos.xz / 9.0);
	float house = hash(cell);
	// Clean tile colour, one per house: new orange-red, old dark red or anthracite.
	vec3 roof = house < 0.55 ? mix(tile, tile_dark, house / 0.55 * 0.5) : (house < 0.8 ? tile_dark : slate * mix(0.9, 1.1, house));
	roof = paint_strokes(roof, world_pos.xz * vec2(1.0, 0.5), pixel_metres(world_pos.xz)) ;
	vec2 t = UV * vec2(4.0, 3.2);
	float row = floor(t.y);
	vec2 f = fract(vec2(t.x + 0.5 * mod(row, 2.0), t.y));
	float k = keep(UV, 4.0);
	roof *= mix(1.0, mix(0.95, 1.05, hash(floor(vec2(t.x + 0.5 * mod(row, 2.0), row)))) * mix(0.82, 1.0, smoothstep(0.0, 0.25, f.y)), k);
	vec2 side = vec2(abs(world_normal.x) > abs(world_normal.z) ? world_pos.z : world_pos.x, world_pos.y);
	float course = smoothstep(0.0, 0.12, abs(fract(side.y / 0.065) - 0.5) - 0.38) * keep(side, 15.0);
	vec3 walls = paint_strokes(brick * mix(0.88, 1.08, hash(cell + 3.0)), side, pixel_metres(side)) * (1.0 - 0.22 * course);
	ALBEDO = mix(roof, walls, wall);
	NORMAL_MAP = mix(vec3(0.5, 0.5 + (1.0 - smoothstep(0.0, 0.25, f.y)) * 0.25 * k, 1.0), vec3(0.5, 0.5, 1.0), wall);
	ROUGHNESS = mix(0.7, 0.9, wall);
}
