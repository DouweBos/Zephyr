// A far tree's picture on a card: already lit when it was taken, so drawn unshaded, cut out by its alpha.
shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D picture : source_color, filter_linear_mipmap, repeat_disable;
uniform float gain = 2.0;

void fragment() {
	vec4 c = texture(picture, UV);
	ALBEDO = c.rgb * gain;
	ALPHA = c.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
}
