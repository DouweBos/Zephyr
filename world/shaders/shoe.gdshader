// A road shoe's microfibre upper: perforated over the toes and along the sides, a seam where the toe cap joins.
shader_type spatial;
#include "res://shaders/rider_fade.gdshaderinc"

uniform vec3 colour : source_color = vec3(0.95);
varying vec3 obj;

void vertex() {
	obj = VERTEX;
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	vec3 c = colour;
	// Perforations: a hex grid of 1.5 mm holes over the toe box.
	vec2 q = vec2(obj.x * 260.0, obj.z * 260.0);
	q.x += mod(floor(q.y), 2.0) * 0.5;
	float hole = 1.0 - smoothstep(0.18, 0.26, length(fract(q) - 0.5));
	float toe = smoothstep(-0.11, -0.14, obj.z) * step(obj.z, -0.12);
	c = mix(c, c * 0.25, hole * toe);
	float seam = 1.0 - smoothstep(0.0005, 0.0012, abs(obj.z + 0.112));
	c = mix(c, c * 0.6, seam);
	ALBEDO = c;
	ROUGHNESS = 0.42;
	CLEARCOAT = 0.4;
	CLEARCOAT_ROUGHNESS = 0.25;
}
