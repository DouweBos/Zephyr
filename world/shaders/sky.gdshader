// The photographed sky, mapped so a direction's azimuth is atan(x, -z): the sun's light is placed to match.
shader_type sky;

uniform sampler2D panorama : filter_linear, repeat_enable;
uniform float exposure = 1.0;
uniform float turn = 0.0;

void sky() {
	vec3 d = normalize(EYEDIR);
	vec2 uv = vec2(atan(d.x, -d.z) / TAU + 0.5 + turn, acos(clamp(d.y, -1.0, 1.0)) / PI);
	COLOR = texture(panorama, uv).rgb * exposure;
}
