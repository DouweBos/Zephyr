// The sky at any hour and in any weather: sunlight scattered by air, haze and ozone along each view (deep blue
// overhead, gold and rose toward a low sun, the blue hour after it sets), cumulus marched through as a lit volume, and
// stars and a full moon at night. Directions are x east, y up, z south; distances in metres.
shader_type sky;
render_mode use_half_res_pass;

#include "res://shaders/atmosphere.gdshaderinc"

uniform vec3 sun_dir = vec3(-0.55, 0.33, 0.77);
uniform vec3 moon_dir = vec3(0.55, -0.33, -0.77);
uniform float clouds = 0.12;
uniform float fog = 0.0;
uniform float night = 0.0;
uniform float exposure = 1.0;
// From atmosphere.gd (sky_light.gd), the same air on the CPU: the sky overhead and the sun's and moon's light at the
// clouds, and how far the eye has opened as the light goes after sunset.
uniform vec3 zenith = vec3(0.13, 0.26, 0.54);
uniform vec3 sun_light = vec3(20.0, 18.0, 15.0);
uniform vec3 moon_light = vec3(0.0);
uniform float adapt = 1.0;
uniform sampler2D cloud_noise : filter_linear_mipmap, repeat_enable;
uniform sampler3D cloud_detail : filter_linear_mipmap, repeat_enable;
// Cloud drift in sky units, moved by the wind every frame; a global, so moving it doesn't rebuild the sky's lighting.
global uniform vec2 cloud_drift;

const float CLOUD_BASE = 1200.0;
const float CLOUD_TOP = 3200.0;
// The moon's light against the sun's.
const float MOON = 0.0025;
const float SKY_SATURATION = 0.45;
const float SHADE_PALE = 0.5;

float hash13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float fog_amount(vec3 v) {
	return fog * (1.0 - smoothstep(0.0, 0.6, v.y) * 0.6);
}

// Cloud density at `p` (metres, y up from the ground): a drifting weather map decides where cumulus gather and how
// high they heap, the billow noise read squashed (cells wider than tall) at two scales turned against each other gives
// clouds of many sizes on flat bases, and finer billows erode them: cauliflower at the top, wisps at the base and edges.
float density(vec3 p, float c, bool detail) {
	// Mips by distance, not the screen's derivatives: those jump where neighbouring rays part at a cloud's edge.
	float foot = log2(max(length(p) * 0.0023, 1.0));
	float h = (p.y - CLOUD_BASE) / (CLOUD_TOP - CLOUD_BASE);
	if (h < 0.0 || h > 1.0) {
		return 0.0;
	}
	vec2 uv = p.xz / 16000.0 + cloud_drift;
	float weather = textureLod(cloud_noise, uv, foot - 4.95).r * 0.7 + textureLod(cloud_noise, uv * 3.7 + 0.37, foot - 3.06).r * 0.3;
	// A clear sky (0.12) keeps a scattering of fair-weather clouds with plenty of blue between.
	float edge = 0.66 - c * 0.49;
	float cover = smoothstep(edge, edge + 0.25, weather);
	if (cover <= 0.0) {
		return 0.0;
	}
	// Fair-weather cumulus are wider than tall, heaped higher as the sky fills.
	float top = mix(0.16, 0.7, cover);
	float profile = smoothstep(0.0, 0.03, h) * smoothstep(top, top * 0.35, h);
	vec3 m = p + vec3(cloud_drift.x, 0.0, cloud_drift.y) * 16000.0;
	float big = textureLod(cloud_detail, m / vec3(5200.0, 2600.0, 5200.0), foot - 6.3).r;
	float shape = big;
	// The light's march through the cloud does without the small cells: it only needs the broad mass.
	if (detail) {
		vec3 r = vec3(0.8 * m.x + 0.6 * m.z, m.y, -0.6 * m.x + 0.8 * m.z);
		shape = max(big, textureLod(cloud_detail, r / vec3(2100.0, 1050.0, 2100.0) + 0.41, foot - 5.04).r * 0.9);
	}
	float d = clamp((shape * profile - (1.0 - cover)) / max(cover, 0.05), 0.0, 1.0);
	if (detail && d > 0.0) {
		vec3 q = m / 900.0;
		float billow = textureLod(cloud_detail, q, foot - 3.81).r * 0.65
			+ textureLod(cloud_detail, q.zxy * 2.6 + 0.37, foot - 2.43).r * 0.35;
		float up = clamp(h / top, 0.0, 1.0);
		d = clamp((d - (1.0 - billow) * mix(0.5, 0.3, up)) / 0.5, 0.0, 1.0);
	}
	return d;
}

float hg(float c, float g) {
	return 0.0795775 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * c, 1.5);
}

// Marches the cloud layer along `v`: the light the clouds send toward the eye (rgb) and how much sky shows through (a).
vec4 march_clouds(vec3 v, vec3 key, vec3 key_light, vec3 ambient, int steps, float jitter) {
	if (v.y <= 0.004 || steps == 0) {
		return vec4(0.0, 0.0, 0.0, 1.0);
	}
	vec3 o = vec3(0.0, EARTH + EYE_HEIGHT, 0.0);
	float t0 = sphere_far(o, v, EARTH + CLOUD_BASE);
	float t1 = min(sphere_far(o, v, EARTH + CLOUD_TOP), t0 + 6000.0);
	float c = clamp(clouds, 0.0, 1.0);
	float dt = (t1 - t0) / float(steps);
	float cosang = dot(v, key);
	// Bright toward the sun, a silver edge round it, and a little back-scatter away from it.
	float phase = mix(hg(cosang, -0.2), hg(cosang, 0.8), 0.5) * 4.0 + 0.3;
	// Cumulus are near opaque a few tens of metres in; light inside them, scattered on and on, carries much further.
	float sigma = 0.04;
	float sigma_light = 0.009;
	float trans = 1.0;
	vec3 light = vec3(0.0);
	// Far clouds are a few pixels across: two steps toward the light are enough there.
	int light_steps = t0 > 8000.0 ? 2 : 4;
	float t = t0 + dt * jitter;
	for (int i = 0; i < steps; i++) {
		vec3 p = vec3(v.x * t, length(o + v * t) - EARTH, v.z * t);
		float d = density(p, c, true);
		if (d > 0.003) {
			// Light reaching here through the cloud: steps toward the sun or moon, longer each time.
			float od = 0.0;
			float reach = 80.0;
			vec3 q = p;
			for (int j = 0; j < light_steps; j++) {
				q += key * reach;
				od += density(q, c, false) * reach;
				reach *= light_steps == 4 ? 2.0 : 6.0;
			}
			float beer = max(exp(-od * sigma_light), 0.25 * exp(-od * sigma_light * 0.25));
			float powder = 1.0 - exp(-d * 2.0);
			float hgt = clamp((p.y - CLOUD_BASE) / (CLOUD_TOP - CLOUD_BASE) / 0.45, 0.0, 1.0);
			vec3 lum = key_light * beer * phase * mix(0.5, 1.0, powder) + ambient * mix(0.3, 1.0, hgt);
			float step_t = exp(-d * sigma * dt);
			light += trans * lum * (1.0 - step_t);
			trans *= step_t;
			if (trans < 0.06) {
				break;
			}
		}
		t += dt;
	}
	// Far clouds sink into the air in front of them.
	float haze = exp(-t0 / 70000.0);
	return vec4(light * haze, mix(1.0, trans, haze));
}

// The sky and its clouds along `v` (y >= 0), without the sun's disc, the moon or stars.
vec4 sky_and_clouds(vec3 v, vec3 s, vec3 m, int steps, float jitter) {
	float moon_up = smoothstep(-0.05, 0.1, m.y);
	vec3 col = sky_radiance(v, s) * SUN_E * adapt;
	if (moon_up > 0.0) {
		col += sky_radiance(v, m) * SUN_E * MOON * moon_up;
	}
	// The blue hour: around sunset the sky overhead deepens to blue, the pinks and golds staying low by the horizon
	// (the single-scattering model leaves it too purple).
	float twilight = smoothstep(0.1, -0.02, s.y) * smoothstep(-0.2, -0.06, s.y);
	col *= mix(vec3(1.0), vec3(0.45, 0.72, 1.15), twilight * smoothstep(0.02, 0.45, v.y));
	col += vec3(0.002, 0.004, 0.011) * night;
	// Painted daylight: the air's blue richer than physics gives and leaning off green, for the eye; the light it
	// fills the shade with (the cubemap) paler instead, so shadows read a cool violet-grey rather than navy.
	float day_sky = smoothstep(0.02, 0.2, s.y);
	float sky_luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
	if (AT_CUBEMAP_PASS) {
		col = mix(col, vec3(sky_luma) * vec3(1.0, 0.97, 1.02), SHADE_PALE * day_sky);
	} else {
		col *= mix(vec3(1.0), vec3(0.9, 0.96, 1.1), day_sky);
		col = max(mix(vec3(sky_luma), col, 1.0 + SKY_SATURATION * day_sky), vec3(0.0));
	}
	// The clouds are lit by the sun or, once it's down, the moon, through the air's colour at their height.
	vec3 sun_l = sun_light * adapt;
	// Moonlight reads silver whatever the air does to it.
	vec3 moon_l = vec3(0.7, 0.8, 1.0) * dot(moon_light, vec3(0.3, 0.5, 0.2)) * MOON * moon_up;
	bool by_moon = dot(moon_l, vec3(1.0)) > dot(sun_l, vec3(1.0));
	vec3 key = by_moon ? m : s;
	vec3 key_light = (by_moon ? moon_l : sun_l) * 0.22;
	// Sunlight reaches a cloud's lit side through more air than the straight path (scattered round inside it): the
	// reddening a half again, so late-day tops go peach.
	key_light *= by_moon ? vec3(1.0) : pow(key_light / max(key_light.r, 1e-6), vec3(0.6));
	vec3 sky_top = zenith * adapt + vec3(0.003, 0.0035, 0.005) * night;
	// Lit from above by the sky and from below by the sunlit land, warm at the ends of the day.
	vec3 ambient = sky_top * 0.85 + sun_l * (max(s.y, 0.0) * 0.012 + 0.006 * smoothstep(0.0, 0.05, s.y));
	vec4 cl = march_clouds(v, key, key_light, ambient, steps, jitter);
	// By night the cloud's underside glows faintly with the towns' light.
	cl.rgb += vec3(0.0022, 0.0021, 0.0022) * night * (1.0 - cl.a);
	vec3 sky = col * cl.a + cl.rgb;
	// Overcast closes the gaps into one grey deck, lit from above.
	float deck = smoothstep(0.8, 1.0, clouds);
	float lum = dot(sun_l, vec3(0.3, 0.5, 0.2)) * max(s.y, 0.0) * 0.05 + dot(sky_top, vec3(0.3, 0.5, 0.2)) * 0.9;
	vec2 uv = v.xz / (v.y + 0.08) * 0.35 + cloud_drift * 3.0;
	float rough = 0.85 + 0.3 * texture(cloud_noise, uv).r;
	vec3 grey = mix(vec3(0.92, 0.95, 1.0), vec3(0.85, 0.87, 0.9), fog) * lum * rough + vec3(0.016, 0.013, 0.01) * night;
	sky = mix(sky, grey, deck);
	// Fog hides the sky toward the horizon in its own grey.
	vec3 fog_col = mix(vec3(0.55, 0.58, 0.62) * (sky_top.b * 2.5 + 0.004), sky, 0.25);
	sky = mix(sky, fog_col, fog_amount(v));
	return vec4(sky, mix(cl.a, 0.0, deck));
}

void sky() {
	vec3 v = normalize(EYEDIR);
	vec3 s = normalize(sun_dir);
	vec3 m = normalize(moon_dir);
	// Below the horizon (past the sea's edge) the sky is seen mirrored, darkening downward.
	vec3 up = vec3(v.x, abs(v.y), v.z);
	vec4 c;
	if (AT_CUBEMAP_PASS) {
		c = sky_and_clouds(up, s, m, 14, 0.5);
	} else if (AT_HALF_RES_PASS) {
		// A different start in each pixel trades the march's bands for a fine grain the upscale smooths.
		float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
		// Well below the horizon the land and sea hide the mirrored sky (the cubemap keeps its clouds for reflections).
		c = sky_and_clouds(up, s, m, v.y < -0.12 ? 0 : 48, jitter);
	} else {
		c = HALF_RES_COLOR;
	}
	vec3 col = c.rgb;
	if (!AT_HALF_RES_PASS) {
		float open = v.y > 0.0 ? c.a * c.a * c.a * (1.0 - fog_amount(v) * 0.8) : 0.0;
		// Stars where the sky is clear and dark, and the moon.
		if (night > 0.01 && open > 0.0) {
			vec3 p = v * 420.0;
			float h = hash13(floor(p));
			float star = step(0.9965, h) * smoothstep(0.42, 0.0, length(fract(p) - 0.5));
			col += vec3(0.8, 0.85, 1.0) * star * (h - 0.9965) * 900.0 * night * open * smoothstep(0.0, 0.25, v.y);
		}
		float mc = dot(v, m);
		float disc = smoothstep(0.99994, 0.99996, mc);
		float maria = 0.75 + 0.25 * texture(cloud_noise, (v.xz - m.xz) * 30.0).r;
		col += vec3(0.95, 0.96, 1.0) * disc * maria * 1.6 * open * smoothstep(-0.02, 0.02, m.y);
		col += vec3(0.5, 0.55, 0.7) * pow(max(mc, 0.0), 600.0) * 0.08 * night * open;
		// The sun's disc, reddened by the air and hidden by cloud.
		float sun_disc = smoothstep(0.99996, 0.99998, dot(v, s));
		col += sun_light * 4.0 * sun_disc * open * smoothstep(-0.01, 0.01, s.y);
		if (v.y < 0.0) {
			col *= mix(0.6, 0.25, smoothstep(0.0, -0.4, v.y));
		}
	}
	COLOR = col * exposure;
	if (AT_HALF_RES_PASS) {
		ALPHA = c.a;
	}
}
