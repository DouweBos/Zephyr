// A tree photographed for its impostor (impostor.gd): with `bake` 1 the surface shows its own colour, with 2 its normal
// in the model's space, both as emission in an unlit, black world.

uniform int bake = 0;

vec3 bake_srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 bake_emission(vec3 albedo, vec3 normal, bool front, mat4 inv_view) {
	if (bake == 1) {
		return albedo;
	}
	// Unflipped, so a leaf card seen from behind keeps its crown's outward normal; written so the viewport's sRGB output
	// stores it as is.
	vec3 n = normalize((inv_view * vec4(front ? normal : -normal, 0.0)).xyz);
	return bake_srgb_to_linear(n * 0.5 + 0.5);
}
