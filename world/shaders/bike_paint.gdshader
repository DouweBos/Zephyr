// A lacquered carbon frame: the rider's colour fading into a second colour toward the back, a wordmark down each
// side of the down tube and a small one on the top tube, under a deep clearcoat. Positions are the bike's own
// (the app's space: -z forward, +y up).
shader_type spatial;
#include "res://shaders/print.gdshaderinc"
#include "res://shaders/rider_fade.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.8, 0.1, 0.1);
uniform vec3 fade : source_color = vec3(0.02);
uniform vec3 ink : source_color = vec3(1.0);
uniform float metallic_flake = 0.0;

varying vec3 obj;

void vertex() {
	obj = VERTEX;
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	vec3 p = obj;
	vec3 c = mix(paint, fade, smoothstep(0.12, 0.42, p.z));
	// Down tube, bottom bracket to head tube.
	vec3 bb = vec3(0.0, 0.27, 0.09), hb = vec3(0.0, 0.687, -0.347);
	vec3 axis = normalize(hb - bb);
	float u = dot(p - bb, axis);
	vec3 off = p - bb - axis * u;
	float across = dot(off, normalize(cross(axis, vec3(1.0, 0.0, 0.0))));
	float side = step(0.014, abs(p.x));
	c = mix(c, ink, word(vec2(u - 0.33, p.x < 0.0 ? across : -across), 0.019, 0, p.x < 0.0) * side);
	// Top tube, near the head.
	vec3 ht = vec3(0.0, 0.812, -0.288), st = vec3(0.0, 0.765, 0.229);
	vec3 ta = normalize(st - ht);
	float tu = dot(p - ht, ta);
	float ty = dot(p - ht - ta * tu, normalize(cross(ta, vec3(1.0, 0.0, 0.0))));
	c = mix(c, ink, word(vec2(tu - 0.1, p.x < 0.0 ? ty : -ty), 0.0075, 7, p.x < 0.0) * side);
	ALBEDO = c;
	METALLIC = metallic_flake;
	ROUGHNESS = 0.32;
	CLEARCOAT = 1.0;
	CLEARCOAT_ROUGHNESS = 0.06;
}
