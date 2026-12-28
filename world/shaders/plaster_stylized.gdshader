// Limewashed house fronts in the stylized look (Look.stylized): each house its own wash (the instance colour) over
// one plaster colour, with soft weathering streaks down the walls.
shader_type spatial;

uniform vec3 plaster : source_color = vec3(0.93, 0.89, 0.81);

varying vec3 world_pos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	float along = abs(n.x) > abs(n.z) ? world_pos.z : world_pos.x;
	float streaks = noise(vec2(along * 0.9, world_pos.y * 0.12)) * 0.6 + noise(vec2(along * 0.25, world_pos.y * 0.3)) * 0.4;
	vec3 wash = min(COLOR.rgb, vec3(1.15));
	ALBEDO = plaster * wash * mix(0.9, 1.03, streaks);
	ROUGHNESS = 0.9;
}
