// Rain on the ground (atmosphere.gd sets the globals): wet surfaces darken and turn glossy, puddles gather in the
// dips of sealed ground and mirror the sky, and falling rain rings them. Include after a `noise(vec2)` function.
global uniform float wetness;
global uniform float rain_amount;

// `porous` 0 for asphalt and stone, 1 for grass and earth, which soak rain up rather than pooling it.
void wet_ground(vec2 p, float porous, float time, inout vec3 albedo, inout float rough, inout vec3 nmap) {
	if (wetness < 0.002) {
		return;
	}
	albedo *= mix(1.0, mix(0.58, 0.8, porous), wetness);
	rough = mix(rough, mix(0.16, 0.6, porous), wetness);
	nmap = mix(nmap, vec3(0.5, 0.5, 1.0), wetness * (1.0 - porous) * 0.5);
	float dips = noise(p * 0.22) * 0.65 + noise(p * 0.9 + 3.7) * 0.35;
	float puddle = smoothstep(0.6, 0.66, dips + wetness * 0.08 - porous * 0.3) * smoothstep(0.4, 1.0, wetness);
	if (puddle <= 0.0) {
		return;
	}
	albedo = mix(albedo, albedo * 0.55, puddle);
	rough = mix(rough, 0.02, puddle);
	// Rings spreading from drops on a grid of cells, each on its own clock.
	vec2 cell = floor(p * 2.0), f = fract(p * 2.0) - 0.5;
	float phase = fract(time * 1.2 + noise(cell * 7.3) * 9.0);
	float ring = sin((length(f) - phase * 0.5) * 40.0) * (1.0 - phase) * step(length(f), phase * 0.5) * rain_amount;
	vec2 slope = normalize(f + 1e-4) * ring * 0.25;
	nmap = mix(nmap, vec3(0.5 + slope * 0.5, 1.0), puddle);
}
