// A 28 mm tyre: a fine file tread on the crown and plain or tan-wall sidewalls with a small label.
shader_type spatial;
#include "res://shaders/print.gdshaderinc"
#include "res://shaders/rider_fade.gdshaderinc"

uniform bool tan_wall = false;
varying vec3 obj;

void vertex() {
	obj = VERTEX;
}

void fragment() {
	if (rider_faded(FRAGCOORD.xy)) {
		discard;
	}
	float r = length(obj.yz);
	float a = atan(obj.z, obj.y);
	float crown = 1.0 - smoothstep(0.006, 0.009, abs(obj.x));
	vec3 wall = tan_wall ? vec3(0.42, 0.3, 0.17) : vec3(0.028);
	vec3 c = mix(wall, vec3(0.022), max(crown, step(r, 0.315)));
	float label = word(vec2(mod(a + 3.14159, 3.14159) * r - 0.3, (r - 0.3225) * (obj.x < 0.0 ? -1.0 : 1.0)), 0.0042, 2, obj.x < 0.0) * (1.0 - crown);
	c = mix(c, tan_wall ? vec3(0.1) : vec3(0.5), label);
	float file = step(0.5, fract(a * r * 900.0 + abs(obj.x) * 300.0)) * crown;
	ALBEDO = c;
	ROUGHNESS = 0.82 - 0.1 * file;
	SPECULAR = 0.35;
}
