// Glacier seracs: faceted blocks of old ice, blue-white where they've broken off and deep blue down the crevasses
// between them, dirty bands of the winters they've carried, a cap of snow on their tops; glossy, light getting in.
shader_type spatial;
render_mode cull_back;

uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// A fractured rock face's photograph, for the broken ice's relief and the cracks through it.
uniform sampler2D crack_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crack_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world;
// Height up the block, 0 at its foot to 1 at the model's top (the mesh is about a metre tall, placed scaled up).
varying float rise;
// The vertex colour's red: 1 out on a block's broken face, 0 down in a crevasse between blocks.
varying float open;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	rise = clamp(VERTEX.y / 1.2, 0.0, 1.0);
	open = COLOR.r;
}

void fragment() {
	vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	// Each facet lit flat, so the ice reads as broken planes rather than a smooth lump.
	vec3 face = normalize(cross(dFdx(world), dFdy(world)));
	face *= sign(dot(face, n));
	float top = smoothstep(0.55, 0.8, face.y);
	vec2 side_uv = vec2(dot(world.xz, normalize(vec2(face.z, -face.x) + 1e-4)), world.y) / 9.0;
	vec3 snow = texture(snow_albedo, world.xz / 6.0).rgb * vec3(1.06, 1.1, 1.18);
	// Ice: pale blue-white on the open faces, deepening to glacier blue down the crevasses and toward the foot.
	float deep = clamp((1.0 - open) * 0.9 + pow(1.0 - rise, 2.0) * 0.6, 0.0, 1.0);
	vec3 ice = mix(vec3(0.36, 0.6, 0.82), vec3(0.03, 0.16, 0.36), deep);
	// The winters' layers: thin grey-blue bands, gently wavy, and the odd darker band of dust.
	float y = world.y * 0.55 + sin(dot(world.xz, vec2(0.05, 0.03))) * 0.6;
	float band = 1.0 - smoothstep(0.0, 0.12, abs(fract(y) - 0.5));
	float dust = step(0.82, hash(vec2(floor(y), 3.0)));
	ice = mix(ice, ice * vec3(0.8, 0.86, 0.92), band * 0.5);
	ice = mix(ice, vec3(0.42, 0.44, 0.46), band * dust * 0.6);
	// Vertical meltwater runnels on the faces.
	float runnel = smoothstep(0.75, 1.0, sin(side_uv.x * 40.0 + sin(side_uv.y * 3.0) * 2.0));
	ice *= 1.0 - runnel * 0.12;
	// Cracks and fractured relief from the rock photograph's shading, two scales so it doesn't repeat.
	float crack = dot(texture(crack_albedo, side_uv * 1.3).rgb, vec3(0.33)) * 0.6 + dot(texture(crack_albedo, side_uv * 0.37).rgb, vec3(0.33)) * 0.4;
	ice *= mix(vec3(0.55, 0.7, 0.85), vec3(1.15), smoothstep(0.02, 0.22, crack));
	ALBEDO = mix(ice, snow, top);
	ROUGHNESS = mix(mix(0.22, 0.4, band), 0.75, top);
	SPECULAR = 0.4;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(n, face, 0.85)), 0.0)).xyz);
	NORMAL_MAP = mix(texture(crack_normal, side_uv * 1.3).rgb, texture(snow_normal, world.xz / 6.0).rgb, top);
	NORMAL_MAP_DEPTH = mix(2.5, 1.0, top);
	// A little light getting into the ice.
	SSS_STRENGTH = 0.12 * (1.0 - top);
}
