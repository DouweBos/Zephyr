// Glacier seracs: blocks of old ice weathered white-grey, bluer where they've freshly broken and deep blue down the
// crevasses between them, banded with the dirty layers of the winters they've carried, under domed caps of snow;
// light gets into the thin ice.
shader_type spatial;
render_mode cull_disabled;

uniform sampler2D snow_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// A fractured rock face's photograph, for the broken ice's relief and the cracks through it.
uniform sampler2D crack_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D crack_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 world;
// The model's own space (about a metre tall, placed scaled up): the winters' layers tilt with the block.
varying vec3 local;
// Vertex colour (Climbs.serac): red 1 out on a broken face, 0 down a crevasse; green the snow cap.
varying float open;
varying float capped;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local = VERTEX;
	open = COLOR.r;
	capped = COLOR.g;
}

void fragment() {
	// Each facet lit flat, so the ice reads as broken planes rather than a smooth lump, turned to the eye whichever way
	// its triangle winds.
	vec3 face = normalize(cross(dFdx(world), dFdy(world)));
	face *= sign(dot(face, CAMERA_POSITION_WORLD - world));
	vec3 n = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	n *= sign(dot(n, face));
	float rise = clamp(local.y / 1.1, 0.0, 1.0);
	// Snow on the caps, and dusting any upward face of the fallen blocks.
	float top = max(capped, smoothstep(0.7, 0.9, face.y) * step(0.5, open));
	vec2 side_uv = vec2(dot(world.xz, normalize(vec2(face.z, -face.x) + 1e-4)), world.y) / 9.0;
	// Wind-packed snow: the photograph on the cap's top, a plain bright crust down its sides (the photo streaks there).
	vec3 snow = abs(face.y) > 0.6 ? texture(snow_albedo, world.xz / 6.0).rgb * vec3(1.02, 1.05, 1.1)
		: vec3(0.9, 0.93, 0.97) * (0.9 + 0.1 * noise(world.xz * 0.8 + world.y));
	// The cornice's underside in its own blue shade.
	snow *= mix(vec3(1.0), vec3(0.72, 0.82, 0.95), smoothstep(0.0, -0.6, face.y));

	// Ice: weathered white-grey out in the air, fresh breaks bluer facet by facet, deep blue down the crevasses and
	// toward the foot where little light reaches.
	float fresh = smoothstep(0.55, 0.85, hash(floor(face.xz * 6.0 + 3.0)));
	vec3 ice = mix(vec3(0.3, 0.38, 0.46), vec3(0.13, 0.29, 0.5), fresh * 0.8);
	float deep = clamp((1.0 - open) * 0.95 + pow(1.0 - rise, 3.0) * 0.45 + smoothstep(0.12, 0.0, local.y) * 0.5, 0.0, 1.0);
	ice = mix(ice, vec3(0.03, 0.17, 0.38), deep);
	// The winters' layers, wavy, of every thickness; some dark with rock dust, the rest a cleaner grey-blue.
	float ly = local.y * 9.0 + sin(local.x * 7.0 + local.z * 4.0) * 0.4 + noise(local.xz * 6.0) * 0.5;
	float layer = floor(ly);
	float thick = 0.03 + 0.16 * hash(vec2(layer, 1.7));
	float band = smoothstep(thick + 0.04, thick, abs(fract(ly) - 0.5));
	float dirty = step(0.45, hash(vec2(layer, 9.1)));
	// Clean layers alternate clear blue ice and bubbly white; the dusty ones are grey-brown.
	vec3 clean = mix(vec3(0.17, 0.35, 0.57), vec3(0.74, 0.8, 0.85), step(0.5, hash(vec2(layer, 4.3))));
	vec3 dirt = mix(clean, vec3(0.22, 0.2, 0.18), dirty);
	ice = mix(ice, dirt, band * (1.0 - deep * 0.5) * mix(0.65, 1.0, noise(world.xz * 0.2)));
	// Vertical meltwater runnels and fracture planes.
	float runnel = smoothstep(0.8, 1.0, sin(side_uv.x * 45.0 + sin(side_uv.y * 3.0) * 2.0));
	float streak = smoothstep(0.35, 0.8, noise(vec2(side_uv.x * 14.0, side_uv.y * 1.2)));
	ice *= (1.0 - runnel * 0.18) * mix(1.0, 0.72, streak * (1.0 - deep));
	// The photo's shading against its own mean, so its cracks and fractured relief show at full strength.
	float crack = dot(texture(crack_albedo, side_uv * 1.3).rgb, vec3(0.33)) * 0.6 + dot(texture(crack_albedo, side_uv * 0.37).rgb, vec3(0.33)) * 0.4;
	float mean = dot(textureLod(crack_albedo, vec2(0.5), 10.0).rgb, vec3(0.33));
	ice *= mix(vec3(0.3, 0.48, 0.7), vec3(1.12), smoothstep(0.55, 1.05, crack / max(mean, 0.05)));

	// Fracture lines through the ice, dark blue where they open.
	float line = 1.0 - abs(noise(side_uv * vec2(5.0, 2.5) + 1.3) * 2.0 - 1.0);
	float line2 = 1.0 - abs(noise(side_uv * vec2(11.0, 7.0) + 4.1) * 2.0 - 1.0);
	ice = mix(ice, vec3(0.03, 0.13, 0.28), max(smoothstep(0.9, 0.975, line), smoothstep(0.93, 0.985, line2) * 0.8) * (1.0 - deep));
	ALBEDO = mix(ice, snow, top);
	ROUGHNESS = mix(mix(0.45, 0.7, band * dirty), 0.8, top);
	SPECULAR = 0.25;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(n, face, mix(0.85, 0.3, capped))), 0.0)).xyz);
	NORMAL_MAP = mix(mix(texture(crack_normal, side_uv * 1.3).rgb, texture(crack_normal, side_uv * 4.7 + 0.3).rgb, 0.45), texture(snow_normal, world.xz / 6.0).rgb, top);
	NORMAL_MAP_DEPTH = mix(3.5, 1.0, top);
	// Light getting through the thinner ice of the open faces, blue.
	BACKLIGHT = vec3(0.02, 0.07, 0.12) * open * (1.0 - top);
	SSS_STRENGTH = 0.06 * (1.0 - top);
}
