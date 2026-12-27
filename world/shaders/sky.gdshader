// The sky at any hour and in any weather: air scattering the sun (blue overhead, warm and dim toward a low sun, red
// through twilight), a layer of drifting cloud, and stars and a full moon at night. Directions are x east, y up, z south.
shader_type sky;

uniform vec3 sun_dir = vec3(-0.55, 0.33, 0.77);
uniform vec3 moon_dir = vec3(0.55, -0.33, -0.77);
uniform float clouds = 0.12;
uniform float fog = 0.0;
uniform float night = 0.0;
uniform float exposure = 1.0;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
// Cloud drift in sky units, moved by the wind every frame; a global, so moving it doesn't rebuild the sky's lighting.
global uniform vec2 cloud_drift;

const vec3 BETA_R = vec3(5.8e-6, 13.5e-6, 33.1e-6);
const float BETA_M = 2.1e-5;
const float SUN_E = 22.0;

// Air mass along a direction `mu` (cosine from the zenith) from the ground, Kasten and Young's fit, in scale heights.
float air_mass(float mu) {
	float z = degrees(acos(clamp(mu, 0.0, 1.0)));
	return 1.0 / (max(mu, 0.0) + 0.50572 * pow(max(96.07995 - z, 0.01), -1.6364));
}

// Sunlight left after crossing the air toward a sun at `mu`.
vec3 transmittance(float mu) {
	float m = air_mass(mu);
	return exp(-(BETA_R * 8000.0 + BETA_M * 1200.0) * m);
}

vec3 scatter(vec3 v, vec3 s, float strength) {
	float mu = max(v.y, 0.0);
	float c = dot(v, s);
	float phase_r = 0.0596831 * (1.0 + c * c);
	float g = 0.76;
	float phase_m = 0.0795775 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * c, 1.5);
	vec3 tau_v = (BETA_R * 8000.0 + BETA_M * 1200.0) * air_mass(mu);
	// Below the horizon the sun still lights the upper air for a while: twilight fades over about 8 degrees.
	float below = smoothstep(-0.14, 0.0, s.y);
	vec3 sun_light = transmittance(max(s.y, 0.0) + 0.02) * below * below;
	vec3 inscatter = (BETA_R * phase_r + BETA_M * phase_m) / (BETA_R + BETA_M) * (1.0 - exp(-tau_v));
	return inscatter * sun_light * strength;
}

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float cloud_density(vec3 v) {
	vec2 uv = v.xz / (v.y + 0.06) * 0.22 + cloud_drift;
	float n = texture(cloud_noise, uv).r * 0.55 + texture(cloud_noise, uv * 2.7 + 0.31).r * 0.3
		+ texture(cloud_noise, uv * 7.1 + 0.73).r * 0.15;
	float cover = clamp(clouds, 0.0, 1.0);
	float d = smoothstep(1.0 - cover * 1.05, 1.15 - cover * 0.85, n);
	// Overcast closes the gaps entirely.
	d = mix(d, 1.0, smoothstep(0.82, 1.0, cover));
	return d * smoothstep(0.0, 0.1, v.y);
}

void sky() {
	vec3 v = normalize(EYEDIR);
	vec3 s = normalize(sun_dir);
	vec3 up = vec3(v.x, abs(v.y), v.z);
	vec3 col = scatter(up, s, SUN_E);
	// Night's own dark blue, and the moon's faint scattered light.
	vec3 m = normalize(moon_dir);
	col += vec3(0.008, 0.013, 0.03) * night + scatter(up, m, SUN_E * 0.004) * smoothstep(-0.05, 0.1, m.y);
	// Twilight: with the sun just under the horizon the upper air still glows, blue overhead and warm toward the sun.
	float twilight = smoothstep(-0.2, -0.01, s.y) * (1.0 - smoothstep(-0.01, 0.08, s.y));
	float toward = pow(max(dot(normalize(vec3(up.x, 0.0, up.z) + 1e-4), normalize(vec3(s.x, 0.0, s.z) + 1e-4)), 0.0), 3.0);
	float low = 1.0 - smoothstep(0.0, 0.35, up.y);
	col += twilight * (vec3(0.05, 0.07, 0.14) * (1.0 - low * 0.5) + vec3(0.5, 0.2, 0.08) * toward * low);
	float sky_open = 1.0;
	if (v.y > 0.0) {
		float d = cloud_density(v);
		float c = dot(v, s);
		vec3 sun_at = transmittance(max(s.y, 0.0) + 0.04) * smoothstep(-0.1, 0.02, s.y) * SUN_E * 0.06;
		vec3 base = scatter(vec3(0.0, 1.0, 0.0), s, SUN_E) * 1.4 + vec3(0.01, 0.012, 0.016) * night;
		float silver = pow(max(c, 0.0), 12.0) * (1.0 - d) * 2.0;
		vec3 lit = sun_at * (0.55 + silver) * mix(1.0, 0.35, d * clouds) + base;
		vec3 grey = mix(vec3(0.62, 0.65, 0.7), vec3(0.5, 0.52, 0.56), fog) * (sun_at.g * 0.9 + 0.12 * twilight + 0.004);
		vec3 cloud = mix(lit, grey, smoothstep(0.75, 1.0, clouds));
		// By night the cloud's underside glows faintly with the towns' light.
		cloud += vec3(0.035, 0.028, 0.022) * night;
		col = mix(col, cloud, d);
		sky_open = 1.0 - d;
		// Stars where the sky is clear and dark, and the moon.
		if (night > 0.01) {
			vec3 p = v * 420.0;
			vec3 cell = floor(p);
			float h = hash13(cell);
			float star = step(0.9965, h) * smoothstep(0.42, 0.0, length(fract(p) - 0.5));
			col += vec3(0.8, 0.85, 1.0) * star * (h - 0.9965) * 900.0 * night * sky_open * smoothstep(0.0, 0.25, v.y);
		}
		float mc = dot(v, m);
		float disc = smoothstep(0.99994, 0.99996, mc);
		float maria = 0.75 + 0.25 * texture(cloud_noise, (v.xz - m.xz) * 30.0).r;
		col += vec3(0.95, 0.96, 1.0) * disc * maria * 1.6 * sky_open * smoothstep(-0.02, 0.02, m.y);
		col += vec3(0.5, 0.55, 0.7) * pow(max(mc, 0.0), 600.0) * 0.08 * night * sky_open;
		// The sun's disc, dimmed by the air and hidden by cloud.
		float sun_disc = smoothstep(0.99996, 0.99998, c);
		col += transmittance(max(s.y, 0.0)) * sun_disc * SUN_E * 4.0 * sky_open * smoothstep(-0.01, 0.01, s.y);
	} else {
		// Under the horizon (seen past the sea's edge): the haze at the horizon, darkening downward.
		col *= mix(0.6, 0.25, smoothstep(0.0, -0.4, v.y));
	}
	// Fog hides the sky toward the horizon in its own grey.
	vec3 fog_col = mix(vec3(0.55, 0.58, 0.62) * (scatter(vec3(0.0, 1.0, 0.0), s, SUN_E).b * 2.5 + 0.1 * twilight + 0.004), col, 0.25);
	col = mix(col, fog_col, fog * (1.0 - smoothstep(0.0, 0.6, v.y) * 0.6));
	COLOR = col * exposure;
}
