// Raw carbon: a 2x2 twill of 3 mm tows under a satin lacquer, laid on from the sides.
shader_type spatial;
#include "res://shaders/rider_fade.gdshaderinc"

uniform float tow = 0.003;
varying vec3 obj;
varying vec3 nrm;

void vertex() {
	obj = VERTEX;
	nrm = NORMAL;
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	vec3 a = abs(nrm);
	vec2 q = a.x > max(a.y, a.z) ? obj.zy : (a.y > a.z ? obj.xz : obj.xy);
	vec2 cell = floor(q / tow);
	float twill = mod(cell.x + floor(cell.y / 2.0) * 1.0 + cell.y, 4.0) < 2.0 ? 1.0 : 0.0;
	vec2 f = fract(q / tow);
	float weave = mix(f.x, f.y, twill);
	float shade = 0.018 + 0.02 * twill + 0.01 * sin(weave * 3.14159);
	ALBEDO = vec3(shade);
	ROUGHNESS = 0.38 + 0.1 * twill;
	CLEARCOAT = 0.7;
	CLEARCOAT_ROUGHNESS = 0.15;
}
