// Zephyr World's painted sunlight: a soft banded ramp over half-Lambert, so a face turned from the sun keeps some of it
// and form reads in broad bands while the cast shadows carry the contrast, with a soft sheen toward the sun. Define
// STYLIZED_GROUND first for terrain (flat ground lit by the sun's height, slopes relative to it) or STYLIZED_CROWN for
// tree crowns (wrapped further, a little sun kept in their own shade, light through the thin edges) or STYLIZED_RIDER
// for riders (a softer ramp from a brighter floor, so kit colours stay bold on the shaded side).

// How far a crown's light wraps round it, and how much sun it keeps inside its own cast shadow.
#ifndef CROWN_WRAP
#define CROWN_WRAP 0.35
#endif
#ifndef CROWN_KEEP
#define CROWN_KEEP 0.28
#endif

#ifndef SHADOW_TAKE
#define SHADOW_TAKE vec3(0.02, 0.026, 0.034)
#endif

float stylized_ramp(float ndl) {
	float f = clamp((ndl * 0.5 + 0.5) * 8.0 - 0.5, 0.0, 7.0);
	int i = min(int(f), 6);
	float k[8] = float[](44.0, 80.0, 112.0, 144.0, 176.0, 206.0, 232.0, 255.0);
	return mix(k[i], k[i + 1], f - float(i)) / 255.0;
}

// STYLIZED_RAMP_ONLY: just the ramp, for a shader with its own light().
#ifndef STYLIZED_RAMP_ONLY
void light() {
	float ndl = dot(NORMAL, LIGHT);
	if (!LIGHT_IS_DIRECTIONAL) {
		DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * max(ndl, 0.0) / PI;
	} else {
		float shadow = ATTENUATION;
		// A low warm sun on brick and tile compounds into oxblood: reds take it whiter, and no dimmer.
		vec3 sun = LIGHT_COLOR;
		float red = smoothstep(0.15, 0.45, (ALBEDO.r - max(ALBEDO.g, ALBEDO.b)) / max(ALBEDO.r, 1e-3));
		float warm = smoothstep(0.75, 0.35, LIGHT_COLOR.b / max(LIGHT_COLOR.r, 1e-4));
		sun = mix(sun, vec3(LIGHT_COLOR.r) * vec3(1.0, 0.86, 0.74), red * warm * 0.85);
		float ramp;
#if defined(STYLIZED_GROUND)
		float flat_nl = dot((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz, LIGHT);
		float slope = clamp(max(ndl + 0.2, 0.0) / max(flat_nl + 0.2, 0.05), 0.3, 1.35);
		ramp = stylized_ramp(flat_nl) * slope;
#elif defined(STYLIZED_CROWN)
		ramp = stylized_ramp(ndl);
		if (STYLIZED_CROWN) {
			ramp = stylized_ramp(clamp((ndl + CROWN_WRAP) / (1.0 + CROWN_WRAP), 0.0, 1.0) * 2.0 - 1.0);
			shadow = mix(CROWN_KEEP, 1.0, ATTENUATION);
			float forward = max(0.0, dot(-VIEW, LIGHT));
			float thin = 1.0 - smoothstep(0.06, 0.86, abs(dot(NORMAL, VIEW)));
			DIFFUSE_LIGHT += LIGHT_COLOR * shadow * vec3(0.19, 0.16, 0.068) * 3.0 * forward * forward * (0.32 + 0.68 * forward)
				* thin * (1.0 - smoothstep(0.1, 0.8, ndl)) / PI;
		}
#elif defined(STYLIZED_RIDER)
		ramp = mix(88.0 / 255.0, 1.0, (stylized_ramp(ndl) - 44.0 / 255.0) / (211.0 / 255.0));
#else
		ramp = stylized_ramp(ndl);
#endif
		DIFFUSE_LIGHT += sun * shadow * ramp / PI;
		// Cast shadows deeper and cool: where the sun is blocked, some of its warm bounce in the fill is taken back.
		DIFFUSE_LIGHT -= sun * (1.0 - ATTENUATION) * smoothstep(0.0, 0.3, ndl) * SHADOW_TAKE / PI;
#if defined(STYLIZED_RIDER)
		// Kit and skin are matte: no highlight facing the sun, only a soft sheen where the surface turns away from the
		// eye, as lycra and jersey fabric show (a lobe here put two glossy spots on the bibs with the sun behind you).
		float graze = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 4.0);
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * graze * SPECULAR_AMOUNT * 0.5 * smoothstep(0.0, 0.2, ndl) / PI;
#else
		vec3 h = normalize(LIGHT + VIEW);
		float power = exp2(10.0 * (1.0 - ROUGHNESS) + 1.0);
		float fresnel = 0.04 + 0.96 * pow(1.0 - clamp(dot(h, VIEW), 0.0, 1.0), 5.0);
		float lobe = pow(max(dot(NORMAL, h), 0.0), power) * (power + 2.0) * 0.125;
		SPECULAR_LIGHT += LIGHT_COLOR * ATTENUATION * lobe * fresnel * SPECULAR_AMOUNT * 2.0 * smoothstep(0.0, 0.1, ndl) / PI;
#endif
	}
}
#endif
