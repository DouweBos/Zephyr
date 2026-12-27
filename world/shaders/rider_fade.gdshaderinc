// Another rider's opacity as the camera nears them, set per instance by camera_fade.gd (never on your own rider),
// drawn as a 4x4 ordered dither so the rider stays opaque, sorted and shadowed while fading.
instance uniform float rider_opacity = 1.0;

bool rider_faded(vec2 frag) {
	if (rider_opacity >= 1.0) {
		return false;
	}
	int x = int(frag.x) % 4;
	int y = int(frag.y) % 4;
	const float bayer[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return rider_opacity < (bayer[y * 4 + x] + 0.5) / 16.0;
}
