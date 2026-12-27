// The earth's air for the sky: Rayleigh scattering by the air, Mie by haze and absorption by ozone (Bruneton and
// Hillaire's coefficients), single-scattered along each view with a cheap allowance for light scattered more than once.

const float EARTH = 6360e3;
const float AIR_TOP = 6460e3;
const float EYE_HEIGHT = 200.0;
// The sun's illuminance in the world's light units: midday's blue overhead comes out where the old sky's did.
const float SUN_E = 20.0;
const vec3 RAYLEIGH = vec3(5.802e-6, 13.558e-6, 33.1e-6);
const float MIE_SCATTER = 3.996e-6;
const float MIE_EXTINCT = 4.44e-6;
// Light scattered more than once, against the single-scattered sky's isotropic part: bluer, having been scattered by
// the air already, which keeps the zenith blue through twilight.
const vec3 MULTI = vec3(0.45, 0.75, 1.12);
const vec3 OZONE = vec3(0.650e-6, 1.881e-6, 0.085e-6);

// Distance along `d` from `o` to where it leaves a sphere of radius `r` round the earth's centre (o inside it).
float sphere_far(vec3 o, vec3 d, float r) {
	float b = dot(o, d);
	float c = dot(o, o) - r * r;
	return -b + sqrt(max(b * b - c, 0.0));
}

// Distance to the ground along `d`, or -1 if the ray misses the earth.
float ground_hit(vec3 o, vec3 d) {
	float b = dot(o, d);
	float c = dot(o, o) - EARTH * EARTH;
	float h = b * b - c;
	if (h < 0.0 || b > 0.0) {
		return -1.0;
	}
	return -b - sqrt(h);
}

// Air, haze and ozone densities at height `h`.
vec3 air_density(float h) {
	return vec3(exp(-h / 8000.0), exp(-h / 1200.0), max(0.0, 1.0 - abs(h - 25000.0) / 15000.0));
}

vec3 extinction(vec3 d) {
	return RAYLEIGH * d.x + MIE_EXTINCT * d.y + OZONE * d.z;
}

// Optical depth from `p` toward the sun at `s`, to the top of the air; the earth's shadow blocks it outright.
vec3 depth_to_sun(vec3 p, vec3 s) {
	// The sun's disc sets over half a degree; a soft edge keeps the earth's shadow from banding.
	float r = length(p);
	float horizon = -sqrt(max(1.0 - (EARTH * EARTH) / (r * r), 0.0));
	float lit = smoothstep(horizon - 0.006, horizon + 0.006, dot(p / r, s));
	if (lit <= 0.0) {
		return vec3(1e3);
	}
	float len = sphere_far(p, s, AIR_TOP);
	float dt = len / 6.0;
	vec3 sum = vec3(0.0);
	for (int i = 0; i < 6; i++) {
		vec3 q = p + s * dt * (float(i) + 0.5);
		sum += air_density(length(q) - EARTH);
	}
	return extinction(sum * dt) - log(lit);
}

// Sunlight left at height `h` after crossing the air from a sun at `s`.
vec3 sun_transmittance(float h, vec3 s) {
	return exp(-depth_to_sun(vec3(0.0, EARTH + h, 0.0), s));
}

// The sky's radiance along `v` from the eye, for a sun of unit illuminance at `s`.
vec3 sky_radiance(vec3 v, vec3 s) {
	vec3 o = vec3(0.0, EARTH + EYE_HEIGHT, 0.0);
	float len = sphere_far(o, v, AIR_TOP);
	// Rays just above the horizon cross the most air: put more of the march near the eye.
	len = min(len, 400e3);
	float c = dot(v, s);
	float phase_r = 0.0596831 * (1.0 + c * c);
	float g = 0.8;
	float phase_m = 0.1193662 * (1.0 - g * g) * (1.0 + c * c) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * c, 1.5));
	vec3 optical = vec3(0.0);
	vec3 single = vec3(0.0);
	vec3 multi = vec3(0.0);
	const int STEPS = 16;
	for (int i = 0; i < STEPS; i++) {
		float f = (float(i) + 0.5) / float(STEPS);
		float t = len * f * f;
		float dt = len * (2.0 * f) / float(STEPS);
		vec3 p = o + v * t;
		vec3 d = air_density(length(p) - EARTH);
		vec3 ext = extinction(d) * dt;
		vec3 light = exp(-depth_to_sun(p, s));
		vec3 seen = exp(-(optical + ext * 0.5)) * dt;
		optical += ext;
		vec3 scatter_r = RAYLEIGH * d.x;
		float scatter_m = MIE_SCATTER * d.y;
		single += seen * light * (scatter_r * phase_r + scatter_m * phase_m);
		// Light scattered more than once arrives from all round, about as bright as the sunlight that got this far.
		multi += seen * light * (scatter_r + scatter_m) * 0.0796;
	}
	return single + multi * MULTI;
}
