// A deep carbon rim with its maker's wordmark round both sidewalls; the wheel's own space has the axle along x.
shader_type spatial;
#include "res://shaders/print.gdshaderinc"
#include "res://shaders/rider_fade.gdshaderinc"

uniform vec3 ink : source_color = vec3(1.0);
// Mid-rim radius, where the wordmark runs, and its row on the lettering sheet: the depth sets both.
uniform float mid = 0.2865;
uniform int row = 1;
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
	// Twice round the wheel, on each side.
	float s = mod(a + 3.14159, 3.14159) * r;
	float mark = word(vec2(s - 0.48, (r - mid) * (obj.x < 0.0 ? -1.0 : 1.0)), 0.0105, row, obj.x < 0.0) * step(0.0105, abs(obj.x));
	ALBEDO = mix(vec3(0.02), ink, mark);
	ROUGHNESS = mix(0.35, 0.5, mark);
	CLEARCOAT = 0.8;
	CLEARCOAT_ROUGHNESS = 0.12;
}
