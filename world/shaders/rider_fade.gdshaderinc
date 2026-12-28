// Another rider's opacity as the camera nears them, set per instance by camera_fade.gd (never on your own rider).
// Dithered per pixel with interleaved gradient noise that moves every frame, so TAA resolves it into a smooth
// see-through fade while the rider stays opaque, sorted and lit; the shadow stays whole until they are half gone.
instance uniform float rider_opacity = 1.0;

bool rider_faded(vec2 frag) {
	if (rider_opacity >= 1.0) {
		return false;
	}
	if (IN_SHADOW_PASS) {
		return rider_opacity < 0.5;
	}
	// Golden-ratio steps through the noise each frame (Jimenez 2014), a new threshold per pixel per frame.
	float step = mod(floor(TIME * 60.0), 64.0);
	vec2 p = frag + 5.588238 * step;
	float noise = fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
	return rider_opacity <= noise;
}
