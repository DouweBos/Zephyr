// Laid stone (dry-stone walls, quays, parapets): a rock photograph projected in world space, each face of the coarse
// stones lit flat so they read as split, faceted rock rather than smooth pillows. Coursed, it's cut stone instead:
// ashlar blocks in running bond up the sides and flagstones on top, each block its own shade, in mortared joints.
shader_type spatial;

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rough_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float scale = 2.0;
// How far each triangle's own plane wins over the smoothed normal.
uniform float facet = 0.8;
uniform bool coursed = false;
// Ashlar course height and block length, metres.
uniform vec2 block = vec2(1.15, 0.46);

float stone_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// For coursed stone: x the block's shade, y how far into a joint (1 in the mortar).
vec2 ashlar(vec2 p, vec2 size) {
	float row = floor(p.y / size.y);
	// Running bond: each course shifted by part of a block, block lengths varying a little course to course.
	float length = size.x * mix(0.8, 1.25, stone_hash(vec2(row, 7.0)));
	float u = p.x / length + 0.5 * row + stone_hash(vec2(row, 3.0));
	vec2 cell = vec2(floor(u), row);
	float du = min(fract(u), 1.0 - fract(u)) * length;
	float dv = min(fract(p.y / size.y), 1.0 - fract(p.y / size.y)) * size.y;
	float joint = 1.0 - smoothstep(0.008, 0.022, min(du, dv));
	return vec2(stone_hash(cell), joint);
}

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 face = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	face *= sign(dot(face, NORMAL));
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(normalize(mix(NORMAL, face, facet)), 0.0)).xyz);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec2 ux = world_pos.zy / scale, uy = world_pos.xz / scale, uz = world_pos.xy / scale;
	ALBEDO = (texture(albedo_tex, ux).rgb * w.x + texture(albedo_tex, uy).rgb * w.y + texture(albedo_tex, uz).rgb * w.z) * tint;
	ROUGHNESS = texture(rough_tex, ux).r * w.x + texture(rough_tex, uy).r * w.y + texture(rough_tex, uz).r * w.z;
	// Whiteout blend: each projection's normal map tilts the faceted normal in its own plane.
	vec3 tx = texture(normal_tex, ux).xyz * 2.0 - 1.0;
	vec3 ty = texture(normal_tex, uy).xyz * 2.0 - 1.0;
	vec3 tz = texture(normal_tex, uz).xyz * 2.0 - 1.0;
	vec3 nx = vec3(tx.xy + n.zy, abs(tx.z) * n.x).zyx;
	vec3 ny = vec3(ty.xy + n.xz, abs(ty.z) * n.y).xzy;
	vec3 nz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	vec3 bumped = normalize(nx * w.x + ny * w.y + nz * w.z);
	if (coursed) {
		// Sides along whichever horizontal axis they face across; tops as flagstones.
		vec2 side = vec2(abs(n.x) > abs(n.z) ? world_pos.z : world_pos.x, world_pos.y);
		vec2 cut = w.y > 0.5 ? ashlar(world_pos.xz, vec2(1.0, 0.75)) : ashlar(side, block);
		// Granite: the photograph's warm rock greyed, each block a shade lighter or darker.
		ALBEDO = mix(vec3(dot(ALBEDO, vec3(0.3, 0.59, 0.11))), ALBEDO, 0.35) * tint * mix(0.8, 1.15, cut.x) * mix(1.0, 0.45, cut.y);
		ROUGHNESS = mix(ROUGHNESS, 1.0, cut.y);
		// Dressed faces are flatter than split rock; the joints sink in.
		bumped = normalize(mix(bumped, n, 0.5 * (1.0 - cut.y)));
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(bumped, 0.0)).xyz);
}
