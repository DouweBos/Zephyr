// The sea, rivers and lake: swell and ripples running with the wind in the normals, so reflections break up as on
// real water and the sky's cubemap seams never show in a mirror.
shader_type spatial;
render_mode cull_disabled;

global uniform vec4 wind;

uniform vec3 deep : source_color = vec3(0.04, 0.15, 0.2);
uniform vec3 shallow : source_color = vec3(0.08, 0.24, 0.27);

varying vec3 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Sum of travelling waves' slopes: `count` waves from `length0` metres down, fanned about the wind.
vec2 slope(vec2 p, float t, vec2 down, float length0, int count, float steep, float fade) {
	vec2 grad = vec2(0.0);
	float len = length0;
	for (int i = 0; i < count; i++) {
		float spread = (fract(sin(float(i) * 12.9898 + length0) * 43758.5453) - 0.5) * 2.6;
		vec2 dir = vec2(cos(spread) * down.x - sin(spread) * down.y, sin(spread) * down.x + cos(spread) * down.y);
		float k = 6.2831853 / len;
		float w = sqrt(9.81 * k);
		float phase = dot(dir, p) * k - w * t + float(i) * 1.7;
		// Waves finer than a pixel average out to nothing rather than shimmer.
		float keep = clamp(1.0 - fade / len, 0.0, 1.0);
		grad += dir * cos(phase) * steep * keep;
		len *= 0.77;
	}
	return grad;
}

void fragment() {
	vec2 down = length(wind.xy) > 0.01 ? normalize(wind.xy) : vec2(1.0, 0.0);
	float strength = clamp(wind.z, 0.3, 2.5);
	vec2 p = world.xz;
	float pixel = length(fwidth(p)) * 5.0;
	vec2 grad = slope(p, TIME, down, 22.0, 6, 0.018 * strength, pixel);
	grad += slope(p, TIME, down, 3.2, 9, 0.03 * strength, pixel);
	vec3 n = normalize(vec3(-grad.x, 1.0, -grad.y));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float dist = length(world - CAMERA_POSITION_WORLD);
	float facing = clamp(dot(n, normalize(CAMERA_POSITION_WORLD - world)), 0.0, 1.0);
	ALBEDO = mix(deep, shallow, (1.0 - facing) * 0.25);
	ROUGHNESS = mix(0.04, 0.16, clamp(dist / 1500.0, 0.0, 1.0));
	METALLIC = 0.0;
	SPECULAR = 0.6;
}
