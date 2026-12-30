// The road: its surfaces, classes, lines and verges as clean colour with soft low-frequency wear. Setts, bricks and
// planks are drawn, not photographed: each stone its own shade and a pillowed bump, the joints fading out before
// they're small enough to shimmer. Same packed UVs: UV.x metres across (signed) plus 20 per surface (0 asphalt, 1 rough
// asphalt, 2 cobbles, 3 gravel, 4 bricks, 5 boardwalk) and 160 per road class (0 boulevard, 1 country road, 2 lane, 3
// pass, 4 coast road, 5 dyke, 6 polder road); UV.y metres along.
shader_type spatial;

uniform sampler2D asphalt_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 asphalt : source_color = vec3(0.33, 0.32, 0.3);
uniform vec3 asphalt_patch : source_color = vec3(0.25, 0.245, 0.235);
uniform vec3 line_color : source_color = vec3(0.9, 0.89, 0.85);
// Red asphalt's tint over the grey's own grain: a muted brick red, as Dutch cycle lanes weather to.
uniform vec3 lane_red : source_color = vec3(0.46, 0.255, 0.25);
uniform vec3 brick : source_color = vec3(0.5, 0.36, 0.29);
uniform vec3 sett : source_color = vec3(0.55, 0.54, 0.52);
uniform vec3 gravel : source_color = vec3(0.5, 0.45, 0.37);
uniform vec3 plank : source_color = vec3(0.47, 0.38, 0.3);
uniform vec3 concrete : source_color = vec3(0.78, 0.77, 0.74);
uniform vec3 paver : source_color = vec3(0.52, 0.38, 0.31);
// The terrain's bare earth and verge green (terrain.gdshader's dirt and meadow), so road and ground meet.
uniform vec3 dirt : source_color = vec3(0.47, 0.38, 0.27);
uniform vec3 verge_green : source_color = vec3(0.36, 0.48, 0.16);
uniform vec3 marsh_water : source_color = vec3(0.1, 0.2, 0.18);

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), u.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), u.x), u.y);
}

// Red asphalt: the grey's own grain, patches and wear (`grey` over the base asphalt) tinted brick red, a little uneven
// in hue, darkened along the tyre lines `tyre` metres off and dirtier toward its edges `edge` metres off.
vec3 red_asphalt(vec3 grey, vec3 base, vec3 tint, vec2 rp, float tyre, float edge) {
	vec3 hue = mix(vec3(1.0), vec3(0.93, 1.06, 1.1), noise(rp * vec2(0.12, 0.05) + 3.0));
	// The grain a little stronger than the grey's: red shows the same stone with less light to hide it.
	vec3 c = max(1.0 + (grey / base - 1.0) * 1.4, vec3(0.2)) * tint * hue * mix(0.94, 1.05, noise(rp * 0.3));
	c *= 1.0 - 0.18 * smoothstep(0.3, 0.06, tyre) * (0.6 + 0.4 * noise(vec2(rp.y * 0.2, rp.x * 3.0)));
	float grime = (1.0 - smoothstep(0.04, 0.4, edge)) * (0.55 + 0.45 * noise(vec2(rp.y * 0.3, rp.x * 2.0)));
	return mix(c, c * vec3(0.86, 0.84, 0.76), grime);
}

#include "res://shaders/weather.gdshaderinc"
uniform sampler2D turf_detail : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
vec3 turf_texture(vec2 p) {
	vec3 t = vec3(texture(turf_detail, p / 2.2 + 0.71).r, texture(turf_detail, p / 6.0).r, texture(turf_detail, p / 23.0 + 0.37).r);
	return smoothstep(vec3(0.28), vec3(0.72), t);
}
#include "res://shaders/stylized_paint.gdshaderinc"
#include "res://shaders/stylized_light.gdshaderinc"

// How much of a pattern `freq` cycles per metre to keep: none once a pixel covers more than half a cycle.
float keep(vec2 p, float freq) { return 1.0 - smoothstep(0.2, 0.5, length(fwidth(p)) * freq); }

// Laid units of `size` metres in running bond, `irregular` 1 for hand-laid courses of uneven length: x the unit's shade (0-1), y how far into a joint (1 in it, faded with
// distance), zw the bump's tilt across and along.
vec4 units(vec2 p, vec2 size, float joint_width, float irregular) {
	float row = floor(p.y / size.y);
	// Each course its own length of unit and its own offset, so the bond never reads as a grid.
	size.x *= mix(1.0, mix(0.8, 1.25, hash(vec2(row, 5.0))), irregular);
	vec2 q = vec2(p.x / size.x + 0.5 * mod(row, 2.0) + hash(vec2(row, 3.0)) * mix(0.2, 1.0, irregular), p.y / size.y);
	vec2 cell = floor(q), f = fract(q);
	vec2 d = min(f, 1.0 - f) * size;
	float fade = keep(p, 1.0 / min(size.x, size.y));
	float joint = (1.0 - smoothstep(joint_width * 0.5, joint_width, min(d.x, d.y))) * fade;
	vec2 tilt = (f - 0.5) * 2.0;
	tilt = tilt * tilt * tilt * fade;
	return vec4(hash(cell), joint, tilt);
}

void fragment() {
	float surface = floor((UV.x + 10.0) / 20.0);
	float x = UV.x - 20.0 * surface;
	int cls = int(floor((surface + 0.5) / 8.0));
	bool lane_road = cls != 0;
	int kind = int(mod(surface, 8.0) + 0.5);
	float hw = cls == 0 ? 4.6 : cls == 1 ? 3.0 : cls == 2 ? 2.1 : cls == 3 ? 2.9 : cls == 4 ? 3.3 : cls == 5 ? 2.9 : 3.0;
	bool kerbed = cls == 0 ? (kind != 3 && kind != 5) : ((cls == 1 || cls == 6) && (kind == 2 || kind == 4));
	float across = abs(x), along = UV.y;
	vec2 rp = vec2(x, along);
	float dist = length(VERTEX);
	float close = 1.0 - smoothstep(8.0, 30.0, dist);
	vec3 flat_n = vec3(0.5, 0.5, 1.0);

	// Asphalt: roller streaks along the lane and older and newer stretches, flecked with aggregate as the eye comes
	// close, each band gone before it's small enough to shimmer; a cool tint so it reads as stone, not paint.
	float px = pixel_metres(rp);
	float rollers = noise(vec2(x * 0.6, along * 0.05)) - 0.5;
	float age = noise(vec2(x * 0.3, along * 0.03) + 5.0) - 0.5;
	float fleck = 0.36 * (noise(rp * 45.0) - 0.5) * (1.0 - smoothstep(0.004, 0.016, px))
		+ 0.22 * (noise(rp * 13.0 + 3.0) - 0.5) * (1.0 - smoothstep(0.012, 0.05, px));
	// Stretches laid at different times, tens of metres long, and a mottle a stride across: tonal variation that still
	// reads from the saddle, where the fine fleck has long gone.
	float stretch = noise(vec2(x * 0.08, along * 0.018) + 11.0) - 0.5;
	float mottle = noise(rp * vec2(0.7, 0.35) + 2.0) - 0.5;
	vec3 albedo = asphalt * (0.93 + rollers * 0.3 + age * 0.2 + stretch * 0.26 + mottle * 0.14 + fleck);
	// Tyres polish two paths down each lane lighter and smoother; oil darkens a band down the lane's middle.
	float lane_w = cls == 0 ? 2.84 : (cls == 2 || cls == 5 ? hw * 2.0 : hw);
	float lane_x = cls == 2 || cls == 5 ? across : abs(across - lane_w * 0.5);
	float tracks = smoothstep(0.55, 0.15, abs(lane_x - 0.8)) * (0.55 + 0.45 * noise(vec2(along * 0.1, x)));
	float drips = smoothstep(0.45, 0.05, lane_x) * (0.45 + 0.55 * smoothstep(0.3, 0.7, noise(vec2(along * 0.4, x * 3.0))));
	albedo *= (1.0 + 0.16 * tracks) * (1.0 - 0.17 * drips);
	vec3 nmap = mix(flat_n, texture(asphalt_normal, rp / 3.5).rgb, close * 0.35);
	float rough = 0.82 - 0.12 * tracks;
	float wear = noise(rp * 0.6);
	bool paved = kind == 0 || kind == 1 || kind == 4;
	if (kind <= 1 && across < hw) {
		// Repairs: patches of newer, darker tar in the lanes, their edges wandering and feathered over a hand's width
		// (raked tar, not a cut rectangle), with no sealed rim to outline them.
		vec2 pcell = floor(vec2(along / 7.0, (x + 10.0) / (lane_w * 0.5)));
		vec2 pf = vec2(fract(along / 7.0) * 7.0, fract((x + 10.0) / (lane_w * 0.5)) * lane_w * 0.5);
		float pick = hash(pcell + 17.0);
		vec2 lo = vec2(0.6 + 2.0 * hash(pcell + 3.0), 0.2), hi = vec2(4.0 + 2.6 * hash(pcell + 5.0), lane_w * 0.5 - 0.2);
		float fray = (noise(rp * 1.1) - 0.5) * 0.35 + (noise(rp * 4.0) - 0.5) * 0.1;
		vec2 inside = min(pf - lo, hi - pf) + fray;
		float in_patch = step(0.86, pick) * smoothstep(-0.06 - px, 0.1 + px, min(inside.x, inside.y));
		albedo = mix(albedo, albedo * mix(0.86, 0.93, hash(pcell + 8.0)) * (0.96 + 0.08 * noise(rp * 0.8)), in_patch);
		// Crack seals: tar run along the centre joint, across the lane here and there, and in a loose network,
		// shiny black up close, fading to a faint darkening before they could shimmer.
		float seal_k = 1.0 - smoothstep(0.02, 0.06, px);
		if (seal_k > 0.0) {
			float joint = abs(x + (noise(vec2(along * 0.2, 1.0)) - 0.5) * 0.12);
			float cross_at = abs(fract(along / 13.0 + noise(vec2(x * 0.3, floor(along / 13.0))) * 0.08) - 0.5) * 13.0;
			float cross_on = step(0.55, hash(vec2(floor(along / 13.0 + 0.5), 9.0)));
			// Fatigue cracking in the odd patch, mostly in the wheel paths: the edges of irregular cells under a metre
			// across, each sealed or not.
			vec2 q = rp * vec2(1.4, 0.9);
			vec2 qc = floor(q), qf = fract(q);
			float f1 = 8.0, f2 = 8.0;
			vec2 near_cell = vec2(0.0);
			for (int j = -1; j <= 1; j++) {
				for (int i = -1; i <= 1; i++) {
					vec2 o = vec2(float(i), float(j));
					vec2 r = o + vec2(hash(qc + o), hash(qc + o + 4.1)) * 0.9 - qf;
					float dd = dot(r, r);
					if (dd < f1) { f2 = f1; f1 = dd; near_cell = qc + o; } else if (dd < f2) { f2 = dd; }
				}
			}
			float net = (sqrt(f2) - sqrt(f1)) * 0.5 / 1.15;
			float net_on = smoothstep(0.7, 0.8, noise(rp * 0.06 + 7.0)) * step(0.35, hash(near_cell + 9.0)) * (0.3 + 0.7 * tracks)
				* (kind == 1 ? 1.25 : 1.0) * 0.7;
			float w = 0.014;
			float seal = max(max(smoothstep(w + px, w - px * 0.5, joint) * step(0.6, noise(vec2(along * 0.05, 3.0))),
				smoothstep(w + px, w - px * 0.5, cross_at) * cross_on),
				smoothstep(w + px, w - px * 0.5, net) * min(net_on, 1.0));
			seal *= seal_k * clamp(2.0 * w / max(px, 1e-4), 0.0, 1.0);
			albedo = mix(albedo, asphalt * 0.55, seal * 0.6);
			rough = mix(rough, 0.5, seal);
		}
		// Road grime toward the edge: dust and leaf litter a brown shade over the last half metre.
		float grime = (1.0 - smoothstep(0.15, 0.7, hw - across)) * (0.6 + 0.4 * noise(vec2(along * 0.25, x * 2.0)));
		albedo = mix(albedo, albedo * vec3(1.08, 1.0, 0.86) * 0.92, grime * 0.6);
	}

	if (kind == 1) {
		// Rough asphalt: darker, patched in squares, tar in its cracks.
		albedo = mix(albedo, asphalt_patch, 0.45);
		vec2 cell = floor(vec2(along / 6.0, (x + 8.0) / 2.2));
		vec2 cf = vec2(fract(along / 6.0) * 6.0, fract((x + 8.0) / 2.2) * 2.2);
		float wander = (noise(rp * 1.2 + 3.0) - 0.5) * 0.3;
		float edge = min(min(cf.x - 0.9, 6.0 - cf.x), min(cf.y, 1.87 - cf.y)) + wander;
		float patch = step(0.6, hash(cell)) * smoothstep(-0.05 - px, 0.12 + px, edge);
		albedo = mix(albedo, asphalt_patch * mix(0.84, 0.94, hash(cell + 2.0)), patch);
		float crack = smoothstep(0.03, 0.0, abs(noise(rp * 1.3) - 0.5)) * step(across, 4.4) * keep(rp, 6.0);
		albedo *= 1.0 - 0.45 * crack;
		rough = 0.9;
	}

	if (kind == 4 && across < hw - 0.06) {
		// Bricks: klinkers in one warm colour, each a shade off its neighbours, the joints only a hint.
		vec4 b = units(vec2(along, x), vec2(0.21, 0.1), 0.012, 0.0);
		float near_bricks = 1.0 - smoothstep(6.0, 18.0, dist);
		albedo = brick * mix(1.0, mix(0.84, 1.1, b.x), keep(rp, 5.0) * mix(0.4, 1.0, near_bricks)) * mix(1.0, 0.62, b.y * near_bricks);
		albedo = paint_strokes(albedo, rp, px * 4.0) * mix(0.94, 1.04, noise(rp * 0.25));
		nmap = mix(flat_n, normalize(vec3(b.w, b.z, 6.0)) * 0.5 + 0.5, close);
		rough = 0.85 - 0.08 * tracks;
	} else if (paved && lane_road) {
		float lined = cls == 3 || cls == 4 ? 1.0 : 0.0;
		float centre = smoothstep(0.07, 0.055, across) * step(fract(along / (cls == 1 ? 6.0 : 9.0)), cls == 1 ? 0.3 : 0.45)
			* (cls == 1 ? 0.5 + 0.3 * wear : lined * (0.85 + 0.15 * wear));
		// A crisp edge line on every lined lane, 11 cm wide, a hand's width in from the edge; a polder road's dashed
		// (3 m on, 3 m off) and no centre line, as Dutch 60 km/h roads are marked; none beside a dyke's red strips.
		float edge_line = smoothstep(hw - 0.29, hw - 0.27, across) * smoothstep(hw - 0.16, hw - 0.18, across) * (0.9 + 0.1 * wear);
		edge_line *= cls == 5 ? 0.0 : (cls == 6 ? step(fract(along / 6.0), 0.5) : 1.0);
		if (cls == 5) {
			// A dyke's red cycle strips (fietsstroken) from 1.45 m out to the edge, split from the grey middle by a
			// short dashed line, 1 m on and 1 m off.
			float strip = smoothstep(1.44, 1.48, across);
			vec3 red = red_asphalt(albedo, asphalt, lane_red, rp, abs(across - 2.2), min(across - 1.46, hw - across));
			albedo = mix(albedo, red, strip);
			rough = mix(rough, rough + 0.04, strip);
			float dash = smoothstep(1.34, 1.36, across) * smoothstep(1.46, 1.44, across) * step(fract(along / 2.0), 0.5);
			edge_line = max(edge_line, dash * (0.85 + 0.15 * wear));
		}
		albedo = mix(albedo, line_color, max(centre, edge_line));
		rough = mix(rough, 0.6, max(centre, edge_line));
		// The tarmac's last few centimetres darker, loose grit just inside it.
		float in_edge = hw - across;
		albedo *= 1.0 - 0.45 * (1.0 - smoothstep(0.0, 0.08 + 0.1 * noise(vec2(along * 0.4, x)), in_edge));
		float grit = (1.0 - smoothstep(0.03, 0.25 * noise(vec2(along * 0.43, sign(x) * 4.0)) + 0.05, in_edge)) * step(0.0, in_edge);
		albedo = mix(albedo, dirt * 0.45, grit * 0.5);
		// Grass reaching over the edge in runs and tufts, a blade's jitter up close.
		float run = noise(vec2(along / 4.5, sign(x) * 3.0 + 3.0));
		float tuft = noise(vec2(along / 0.7, sign(x) * 3.0 + 9.0));
		float blade = (noise(vec2(along / 0.05, across / 0.09)) - 0.5) * (1.0 - smoothstep(0.005, 0.03, px));
		float reach = 0.22 * smoothstep(0.55, 0.9, run) * (0.35 + 0.65 * tuft) + 0.06 * blade - 0.02;
		float aa = max(px, 0.01);
		float grass = smoothstep(-reach - aa, -reach + aa, -in_edge);
		vec2 tilt = vec2(0.0);
		vec3 turf = verge_green;
		if (grass > 0.0) {
			turf = turf_paint(world_pos.xz, art_green(verge_green), dist, 1.0, 0.0, vec4(0.86, 0.8, 0.3, 0.16), turf_texture(world_pos.xz), tilt);
		}
		vec3 verge = turf;
		if (cls == 3 || cls == 4) {
			// A pass's or coast road's gravel shoulder before the grass.
			float shoulder = smoothstep(hw + 0.9, hw + 1.6, across + (noise(vec2(along * 0.5, x * 1.3)) - 0.5) * 0.7);
			verge = mix(paint_strokes(gravel * 0.72 * (0.9 + 0.15 * noise(rp * 0.8)), rp * 1.5, px), turf, shoulder);
		}
		albedo = mix(albedo, verge, grass);
		nmap = mix(nmap, normalize(vec3(tilt * 0.6, 1.0)) * 0.5 + 0.5, grass);
		rough = mix(rough, 0.95, grass);
		if (cls == 6 && x > 5.2) {
			// A polder road's two-way fietspad on its right, 5.5 to 8 m out: red asphalt, a darker worn edge and the
			// verge's grass creeping over it in runs.
			float into = min(x - 5.5, 8.0 - x);
			float prun = noise(vec2(along / 3.5, x > 6.75 ? 7.0 : 5.0));
			float creep = 0.18 * smoothstep(0.5, 0.9, prun) + 0.05 * blade - 0.02;
			float on_path = smoothstep(-creep - aa, -creep + aa, into);
			vec3 grey = asphalt * (0.93 + rollers * 0.3 + age * 0.2 + stretch * 0.26 + mottle * 0.14 + fleck);
			vec3 red = red_asphalt(grey, asphalt, lane_red, rp, min(abs(x - 6.15), abs(x - 7.35)), into);
			red *= 1.0 - 0.25 * (1.0 - smoothstep(0.0, 0.1, into));
			albedo = mix(albedo, red, on_path);
			nmap = mix(nmap, mix(flat_n, texture(asphalt_normal, rp / 3.5).rgb, close * 0.3), on_path);
			rough = mix(rough, 0.86, on_path);
		}
	} else if (paved) {
		// Red cycle lanes, flat through; crisp edge lines and a dashed centre.
		float lane = smoothstep(3.02, 3.06, across) * smoothstep(4.53, 4.5, across);
		albedo = mix(albedo, red_asphalt(albedo, asphalt, lane_red, rp, abs(across - 3.77), min(across - 3.04, 4.5 - across)), lane);
		rough = mix(rough, rough + 0.04, lane);
		float edge = smoothstep(2.84, 2.86, across) * smoothstep(3.0, 2.98, across);
		float centre = smoothstep(0.075, 0.06, across) * step(fract(along / 9.0), 0.4);
		float paint = max(edge, centre) * (0.88 + 0.12 * wear) * (kind == 1 ? 0.7 : 1.0);
		albedo = mix(albedo, line_color, paint);
		rough = mix(rough, 0.6, paint);
	}

	if (kind == 2 && across < hw - 0.06) {
		// Cobbles: grey setts, each its own shade, pillowed, darker toward the gutters.
		vec4 s = units(vec2(x, along), vec2(0.2, 0.14), 0.025, 1.0);
		float k = keep(rp, 6.0);
		vec3 shade = mix(vec3(0.97, 0.99, 1.03), vec3(1.05, 1.0, 0.93), fract(s.x * 7.0));
		albedo = sett * mix(vec3(1.0), shade * mix(0.66, 1.2, s.x), k) * mix(1.0, 0.5, s.y);
		albedo *= mix(0.88, 1.06, noise(rp * 0.25));
		nmap = mix(flat_n, normalize(vec3(s.z, s.w, 2.5)) * 0.5 + 0.5, min(close + 0.3, 1.0) * k);
		rough = mix(0.72, 0.95, s.y) - 0.1 * tracks;
		float gutter = smoothstep(hw - 0.7, hw - 0.25, across);
		albedo = mix(albedo, albedo * vec3(0.72, 0.76, 0.6), gutter * 0.6);
	}

	if (kind == 3) {
		// Gravel: pale packed track, two darker wheel tracks, loose stones lighter in drifts, fraying into grass.
		albedo = paint_strokes(gravel * mix(0.86, 1.02, noise(rp * 0.35)), rp * 1.5, px) * (1.0 + 0.1 * (noise(rp * 4.0) - 0.5) * keep(rp, 4.0));
		float wobble = (noise(vec2(along * 0.15, 2.0)) - 0.5) * 0.25;
		float ruts = smoothstep(0.32, 0.08, abs(abs(x + wobble) - 0.8));
		albedo = mix(albedo, albedo * 0.72, ruts * 0.9);
		nmap = flat_n;
		rough = 0.92 - 0.1 * ruts;
		float edge = across + (noise(vec2(along * 0.3, x)) - 0.5) * 0.6;
		float drift = smoothstep(0.35, 0.7, noise(vec2(x * 1.5, along * 0.35)));
		float loose = max(smoothstep(0.4, 0.15, across) * 0.7, smoothstep(1.35, 1.9, edge)) * (1.0 - ruts) * mix(0.55, 1.0, drift);
		albedo = mix(albedo, gravel * 1.08, loose * 0.6);
		float tufts = smoothstep(0.45, 0.75, noise(rp * 0.8));
		vec3 verge = mix(gravel * 0.82, verge_green, 0.4 + tufts * 0.5);
		float shoulder = smoothstep(2.15, 2.7, edge);
		albedo = mix(albedo, verge, shoulder);
		rough = mix(rough, 0.97, shoulder);
	}

	if (kind == 5) {
		// The boardwalk: planks across the deck, each its own shade, a dark edge beam, still marsh water below.
		vec4 b = units(vec2(x, along), vec2(2.4, 0.2), 0.01, 0.0);
		albedo = plank * mix(0.86, 1.1, b.x * keep(rp, 5.0) + 0.5 * (1.0 - keep(rp, 5.0))) * mix(1.0, 0.6, b.y);
		nmap = flat_n;
		rough = 0.85;
		albedo = mix(albedo, plank * 0.45, smoothstep(2.12, 2.16, across));
		float water = smoothstep(2.31, 2.36, across);
		vec3 pond = mix(marsh_water, verge_green * 0.6, smoothstep(0.55, 0.75, noise(rp * 0.9)) * 0.7);
		float mud = smoothstep(4.8, 5.9, across + (noise(vec2(along * 0.4, 7.0)) - 0.5) * 1.2);
		pond = mix(pond, mix(dirt * 0.6, verge_green * 0.8, smoothstep(5.8, 6.5, across)), mud);
		albedo = mix(albedo, pond, water);
		rough = mix(rough, mix(0.1, 0.9, mud), water);
	}

	if (lane_road && !kerbed && (kind == 2 || kind == 4)) {
		float fray = smoothstep(hw - 0.1, hw + 0.2, across + (noise(vec2(along * 0.7, x * 2.0)) - 0.5) * 0.3);
		albedo = mix(albedo, verge_green * (0.85 + 0.2 * wear), fray);
		nmap = mix(nmap, flat_n, fray);
		rough = mix(rough, 0.95, fray);
	}

	if (kerbed) {
		// Kerb: pale concrete blocks brushed on, each its own shade, a lit arris on the road side and road grime at its
		// foot; footpath: clay pavers in one colour, a faint grid up close.
		float kerb = step(hw - 0.06, across) * step(across, hw + 0.24);
		float joint = smoothstep(0.48, 0.495, abs(fract(along) - 0.5)) * keep(rp, 1.0);
		float k_in = across - (hw - 0.06);
		vec3 kerb_col = paint_strokes(concrete * mix(0.92, 1.05, hash(vec2(floor(along), sign(x)))), rp * 2.0, px);
		kerb_col *= 1.0 + 0.1 * smoothstep(0.03, 0.0, abs(k_in - 0.05)) * keep(rp, 8.0);
		kerb_col = mix(kerb_col, kerb_col * vec3(0.74, 0.73, 0.7), (1.0 - smoothstep(0.0, 0.05, k_in)) * 0.7);
		albedo = mix(albedo, kerb_col * (1.0 - 0.35 * joint), kerb);
		nmap = mix(nmap, flat_n, kerb);
		rough = mix(rough, 0.8, kerb);
		float path_end = lane_road ? 4.4 : 6.9;
		float path = step(hw + 0.24, across) * step(across, path_end);
		vec4 pv = units(vec2(along, across), vec2(0.3, 0.3), 0.012, 0.0);
		albedo = mix(albedo, paint_strokes(paver, rp, px * 4.0) * mix(1.0, 0.78, pv.y), path);
		nmap = mix(nmap, flat_n, path);
		rough = mix(rough, 0.85, path);
		float verge = step(path_end, across);
		albedo = mix(albedo, dirt * (0.85 + 0.2 * wear), verge);
		rough = mix(rough, 0.95, verge);
	}

	wet_ground(rp, kind == 3 ? 0.55 : 0.0, TIME, albedo, rough, nmap);
	ALBEDO = albedo;
	NORMAL_MAP = nmap;
	ROUGHNESS = rough;
	SPECULAR = 0.4;
}
