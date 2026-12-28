// Fired clay: walls of brick (brick fronts, gable ends, chimneys, Flanders' farmhouses), pitched faces of roof tiles, by the face's lean.
shader_type spatial;

uniform sampler2D tiles_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tiles_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D brick_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	float wall = smoothstep(0.5, 0.3, abs(world_normal.y));
	vec2 side = abs(world_normal.x) > abs(world_normal.z) ? world_pos.zy : world_pos.xy;
	vec3 brick = texture(brick_albedo, side / 1.6).rgb * vec3(1.0, 0.92, 0.88);
	vec3 tiles = texture(tiles_albedo, UV / 2.0).rgb;
	ALBEDO = mix(tiles, brick, wall);
	NORMAL_MAP = mix(texture(tiles_normal, UV / 2.0).rgb, texture(brick_normal, side / 1.6).rgb, wall);
	ROUGHNESS = mix(0.75, 0.9, wall);
}
