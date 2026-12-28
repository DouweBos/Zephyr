class_name RiderPose
extends RefCounted
# Moves a rider each frame from the riding pose its body was baked in: the legs to the app's pedals, the hips rocking
# a little with the stroke, and out of the saddle on climbs, the bike swinging under the rider while the hips come
# forward over the cranks, the hands stay on the hoods and the head stays level on the road; sprinting, the hips up
# over the saddle's nose, the back flat, the hands in the drops' hooks and the bike thrown wider.

const FIRST_LEG := 4
const SHIN_LENGTH := 0.44
const BOTTOM_BRACKET := Vector3(0, 0.27, 0.09)
## Frames scale about the axles' height over the wheelbase's middle (the app's RiderAvatar.sizePivot).
const SIZE_PIVOT := Vector3(0, 0.34, 0)
## Out of the saddle the hips come up off the saddle and forward toward the cranks, the back staying low.
const STAND_SHIFT := Vector3(0, 0.09, -0.2)
const STAND_PITCH := deg_to_rad(-4.0)
## Sprinting the hips come this far forward, over the saddle's nose, and as high as the legs still reach the pedals.
const SPRINT_FORWARD := 0.12
const SPRINT_LEG := 0.995
## The back drops flat, the shoulders this far above the hips, as long as the arms still reach the drops bent.
const SPRINT_BACK := deg_to_rad(8.0)
const SPRINT_REACH := 0.82
const SPRINT_ELBOWS := 0.6
## The bike swings this far each side under a standing rider, away from the pedal being pushed (further sprinting);
## the body follows a quarter of it.
const ROCK := deg_to_rad(8.0)
const SPRINT_ROCK := deg_to_rad(15.0)
const FOLLOW := 0.25
## The bar on the 56 cm frame (make_bike.py): the hood's top where the palm rests, and the lower bar just behind the
## drop's hook, where a sprinter's fist closes with the index finger at the lever's tip.
const HOOD_TOP := Vector3(0.19, 0.905, -0.462)
const HOOK := Vector3(0.19, 0.75, -0.43)
const CRANK := 0.17
## In the shoe's space (RiderAvatar.foot): the pedal's spindle under the cleat, and the ball of the foot.
const CLEAT := Vector3(0, -0.053, -0.08)
const BALL := Vector3(0, -0.025, -0.115)
## The ankle over the spindle at the bottom of the stroke, toe down 17 degrees.
const ANKLE_LOW := Vector3(0, 0.129, 0.07)
## The forearm takes this share of the hand's roll onto the drops, so the wrist doesn't twist.
const FOREARM_ROLL := 0.6
## Seated, the hips rock this much with the stroke.
const SWAY := deg_to_rad(1.5)
const ARMS := ["upperarm_l", "lowerarm_l", "hand_l", "upperarm_r", "lowerarm_r", "hand_r"]
const LEGS := ["thigh_l", "calf_l", "foot_l", "ball_l", "thigh_r", "calf_r", "foot_r", "ball_r"]

var skeleton: Skeleton3D
var bones := {}
var rest := {}
var lengths := {}
var bottom_bracket := BOTTOM_BRACKET
## The right crank's angle this frame, for what moves with the stroke (a ponytail).
var last_crank := 0.0
var ankle_low := ANKLE_LOW
## From the body piece back to the rider's own space, whose origin is where the tyres meet the road.
var unsize := Transform3D.IDENTITY
## Each hand in the drops, and the sprint's hip shift and back pitch, solved for this body in _init.
var drops := {}
var sprint_shift := Vector3.ZERO
var sprint_pitch := 0.0


## The app's frame sizing: a scale about the pivot.
static func sizing(size: float) -> Transform3D:
	return Transform3D(Basis.from_scale(Vector3.ONE * size), SIZE_PIVOT * (1.0 - size))


func _init(of: Skeleton3D, size := 1.0) -> void:
	skeleton = of
	bottom_bracket = sizing(size) * BOTTOM_BRACKET
	ankle_low *= size
	unsize = sizing(size).affine_inverse()
	for name in LEGS + ARMS + ["pelvis", "head"]:
		bones[name] = skeleton.find_bone(name)
		rest[name] = skeleton.get_bone_global_rest(bones[name])
	for pair in [["thigh", "calf", "foot"], ["upperarm", "lowerarm", "hand"]]:
		for side in ["l", "r"]:
			var a: Vector3 = rest[pair[0] + "_" + side].origin
			var b: Vector3 = rest[pair[1] + "_" + side].origin
			lengths[pair[0] + "_" + side] = a.distance_to(b)
			lengths[pair[1] + "_" + side] = b.distance_to(rest[pair[2] + "_" + side].origin)
	for side in ["l", "r"]:
		var sign := -1.0 if side == "l" else 1.0
		var hood := _hood(sign)
		var hook := _hook(sign)
		var r: Transform3D = rest["hand_" + side]
		var turn: Basis = hook[1] * (hood[1] as Basis).inverse()
		drops[side] = Transform3D(turn * r.basis, r.origin + sizing(size).basis * (hook[0] - hood[0]))
	_solve_sprint(size)


## The crank's angle for the right leg as the app turns it: 0 at the bottom, pi at the top.
func crank(pieces: Array) -> float:
	var to_body := skeleton.global_transform.affine_inverse()
	var shoe: Node3D = pieces[FIRST_LEG + 2]
	var d := to_body * (shoe.global_transform * CLEAT) - bottom_bracket
	return atan2(d.z, -d.y)


func pose(pieces: Array, standing: float, sprint := 0.0) -> void:
	var s := smoothstep(0.0, 1.0, standing)
	var k := smoothstep(0.0, 1.0, sprint)
	var a := crank(pieces)
	last_crank = a
	# The bike leans away from the leg pushing down, most at mid-stroke.
	var roll := -sin(a) * lerpf(ROCK, SPRINT_ROCK, k) * s
	_rock(pieces, roll)
	var hips: Transform3D = rest["pelvis"]
	var pivot: Vector3 = (rest["thigh_l"].origin + rest["thigh_r"].origin) / 2
	var pitch := Transform3D(Basis(Vector3.RIGHT, lerpf(STAND_PITCH, sprint_pitch, k) * s), Vector3.ZERO)
	hips = Transform3D(Basis.IDENTITY, pivot) * pitch * Transform3D(Basis.IDENTITY, -pivot) * hips
	hips.origin += STAND_SHIFT.lerp(sprint_shift, k) * s
	var lean := -roll * (1.0 - FOLLOW) + -sin(a) * SWAY * (1.0 - s)
	hips = Transform3D(Basis(Vector3.BACK, lean), Vector3.ZERO) * hips
	skeleton.set_bone_global_pose(bones["pelvis"], hips)
	# The head keeps its line on the road whatever the bike and hips do.
	var head := skeleton.get_bone_global_pose(bones["head"])
	skeleton.set_bone_global_pose(bones["head"], Transform3D(Basis(Vector3.BACK, -roll) * rest["head"].basis, head.origin))
	for side in ["l", "r"]:
		_arm(side, k * s)
	for leg in 2:
		_leg(pieces, leg)


## Swings every piece of the bike about the line its tyres touch the road along.
func _rock(pieces: Array, roll: float) -> void:
	if is_zero_approx(roll):
		return
	var frame: Node3D = pieces[0]
	var pivot := (frame.global_transform * unsize).origin
	var turn := Transform3D(Basis(frame.global_basis.z.normalized(), roll), Vector3.ZERO)
	var about := Transform3D(Basis.IDENTITY, pivot) * turn * Transform3D(Basis.IDENTITY, -pivot)
	for piece: Node3D in pieces:
		piece.global_transform = about * piece.global_transform


## Shoulder to the hood it holds (or the drop's hook, by `low`), the elbow bending out and down as it was baked,
## further out in the drops.
func _arm(side: String, low := 0.0) -> void:
	var shoulder := skeleton.get_bone_global_pose(bones["upperarm_" + side]).origin
	var hand: Transform3D = rest["hand_" + side]
	if low > 0.0:
		hand = hand.interpolate_with(drops[side], low)
	var mid: Vector3 = (rest["upperarm_" + side].origin + hand.origin) / 2
	var out := Vector3(SPRINT_ELBOWS * low * (-1.0 if side == "l" else 1.0), 0, 0)
	var elbow := _two_bone(shoulder, hand.origin, lengths["upperarm_" + side], lengths["lowerarm_" + side],
		rest["lowerarm_" + side].origin - mid + out)
	_aim("upperarm_" + side, "lowerarm_" + side, shoulder, elbow)
	_aim("lowerarm_" + side, "hand_" + side, elbow, hand.origin)
	if low > 0.0:
		_roll_forearm(side, hand.basis)
	skeleton.set_bone_global_pose(bones["hand_" + side], hand)


## Turns the forearm about itself by part of the hand's roll beyond its baked one.
func _roll_forearm(side: String, hand: Basis) -> void:
	var b: int = bones["lowerarm_" + side]
	var fore := skeleton.get_bone_global_pose(b)
	var now := (fore.basis.orthonormalized().inverse() * hand.orthonormalized()).get_rotation_quaternion()
	var was := ((rest["lowerarm_" + side].basis as Basis).orthonormalized().inverse()
		* (rest["hand_" + side].basis as Basis).orthonormalized()).get_rotation_quaternion()
	var twist := wrapf(2.0 * (atan2(now.y, now.w) - atan2(was.y, was.w)), -PI, PI)
	skeleton.set_bone_global_pose(b, Transform3D(fore.basis * Basis(Vector3.UP, twist * FOREARM_ROLL), fore.origin))


## A hand's frame from where it points and its little-finger-to-index line, and where its wrist goes, on the 56 cm
## frame's hood as make_rider.py baked it (palm down and in on the hood's top).
static func _hood(sign: float) -> Array:
	var along := Vector3(sign * 0.12, -0.22, -1).normalized()
	var across := Vector3(-sign * cos(deg_to_rad(35.0)), sin(deg_to_rad(35.0)), 0)
	var f := _frame(along, across)
	var palm := f.z * sign
	if palm.y > 0:
		palm = -palm
	return [Vector3(sign * HOOD_TOP.x, HOOD_TOP.y, HOOD_TOP.z) - palm * 0.02 - along * 0.05, f]


## In the drop's hook: the hand pointing down and in round the bar, its index finger forward along it to the lever,
## the palm facing in and the bar in the curled fingers.
static func _hook(sign: float) -> Array:
	var across := Vector3(0, 0.4, -0.92).normalized()
	var f := _frame(Vector3(-sign * 0.3, -0.92, -0.4), across)
	# The baked hand's palm is -sign of along x across; the turn onto the drops keeps that.
	var palm := -f.z * sign
	return [Vector3(sign * HOOK.x, HOOK.y, HOOK.z) - f.x * 0.065 - palm * 0.025, f]


static func _frame(along: Vector3, across: Vector3) -> Basis:
	var x := along.normalized()
	var y := (across - x * across.dot(x)).normalized()
	return Basis(x, y, x.cross(y))


## The sprint for this body: hips up as far as the legs reach the bottom of the pedal stroke, and the back pitched
## down flat, but not so far the arms can't reach the drops with their elbows bent.
func _solve_sprint(size: float) -> void:
	var pivot: Vector3 = (rest["thigh_l"].origin + rest["thigh_r"].origin) / 2
	var centre := bottom_bracket + ankle_low
	var leg: float = minf(lengths["thigh_l"] + lengths["calf_l"], lengths["thigh_r"] + lengths["calf_r"])
	var dz := pivot.z - SPRINT_FORWARD * size - centre.z
	var reach := SPRINT_LEG * leg - CRANK * size
	var rise := centre.y + sqrt(maxf(0.0, reach * reach - dz * dz)) - pivot.y
	sprint_shift = Vector3(0, clampf(rise, 0.03, 0.15), -SPRINT_FORWARD * size)
	var arm: float = lengths["upperarm_l"] + lengths["lowerarm_l"]
	var shoulder: Vector3 = rest["upperarm_l"].origin
	for deg in range(0, 46):
		var p := deg_to_rad(-float(deg))
		var back := Basis(Vector3.RIGHT, p) * (shoulder - pivot)
		var at := pivot + sprint_shift + back
		sprint_pitch = p
		if atan2(back.y, -back.z) <= SPRINT_BACK and at.distance_to(drops["l"].origin) <= SPRINT_REACH * arm:
			break


## Hip to the app's ankle, the knee solved for the rider's own bones.
func _leg(pieces: Array, leg: int) -> void:
	var to_body := skeleton.global_transform.affine_inverse()
	var side := "r" if leg == 0 else "l"
	var thigh: Node3D = pieces[FIRST_LEG + leg * 3]
	var shin: Node3D = pieces[FIRST_LEG + leg * 3 + 1]
	var shoe: Node3D = pieces[FIRST_LEG + leg * 3 + 2]
	var app_hip := to_body * thigh.global_position
	var app_knee := to_body * shin.global_position
	var ankle := to_body * (shin.global_transform * Vector3(0, 0, -SHIN_LENGTH))
	var hip := skeleton.get_bone_global_pose(bones["thigh_" + side]).origin
	var knee := _two_bone(hip, ankle, lengths["thigh_" + side], lengths["calf_" + side], app_knee - app_hip)
	_aim("thigh_" + side, "calf_" + side, hip, knee)
	_aim("calf_" + side, "foot_" + side, knee, ankle)
	_aim("foot_" + side, "ball_" + side, ankle, to_body * (shoe.global_transform * BALL))


func _aim(bone: String, child: String, from: Vector3, to: Vector3) -> void:
	var r: Transform3D = rest[bone]
	var was: Vector3 = (rest[child].origin - r.origin).normalized()
	var turn := Quaternion(was, (to - from).normalized())
	skeleton.set_bone_global_pose(bones[bone], Transform3D(Basis(turn) * r.basis, from))


static func _two_bone(start: Vector3, end: Vector3, a: float, b: float, bend: Vector3) -> Vector3:
	var d := minf(start.distance_to(end), a + b - 0.002)
	var along := (end - start).normalized()
	var side := (bend - along * bend.dot(along)).normalized()
	var x := (a * a - b * b + d * d) / (2.0 * d)
	return start + along * x + side * sqrt(maxf(0.0, a * a - x * x))
