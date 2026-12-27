// A far tree's picture on a card: already lit when it was taken (in the afternoon light), so drawn unshaded under the
// hour's light (atmosphere.gd's far_light, 1 in the afternoon), cut out by its alpha.
shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://shaders/tree_lod.gdshaderinc"

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform float gain = 2.0;
global uniform vec3 far_light;

varying float full;

void vertex() {
	full = lod_distance > 0.0 ? lod_full(INSTANCE_CUSTOM.xyz, CAMERA_POSITION_WORLD) : 0.0;
	if (full >= 1.0) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	if (lod_dither(FRAGCOORD.xy, TIME) < full) {
		discard;
	}
	vec4 c = texture(picture, UV);
	ALBEDO = c.rgb * gain * far_light;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
