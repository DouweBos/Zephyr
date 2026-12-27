class_name RiderPose
extends RefCounted
# Moves a rider each frame from the riding pose its body was baked in: the legs to the app's pedals, the hips rocking
# a little with the stroke, and out of the saddle on climbs, the bike swinging under the rider while the hips come
# forward over the cranks, the hands stay on the hoods and the head stays level on the road; sprinting, lower and
# further forward, the bike thrown wider.

const FIRST_LEG := 4
const SHIN_LENGTH := 0.44
const BOTTOM_BRACKET := Vector3(0, 0.27, 0.09)
## Frames scale about the axles' height over the wheelbase's middle (the app's RiderAvatar.sizePivot).
const SIZE_PIVOT := Vector3(0, 0.34, 0)
## Out of the saddle the hips come up off the saddle and forward toward the cranks, the back staying low.
const STAND_SHIFT := Vector3(0, 0.09, -0.2)
const STAND_PITCH := deg_to_rad(-4.0)
## Sprinting the hips stay lower and come further over the bars, the chest dropping toward them.
const SPRINT_SHIFT := Vector3(0, 0.06, -0.27)
const SPRINT_PITCH := deg_to_rad(-16.0)
## The bike swings this far each side under a standing rider, away from the pedal being pushed (further sprinting);
## the body follows a quarter of it.
const ROCK := deg_to_rad(8.0)
const SPRINT_ROCK := deg_to_rad(15.0)
const FOLLOW := 0.25
## Sprinting the hands go from the hoods to the drops, the palms rolled in to wrap them.
const DROPS := Vector3(0, -0.15, 0.06)
const DROP_ROLL := deg_to_rad(55.0)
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
var ankle := Vector3(0, 0.07, 0.04)
## From the body piece back to the rider's own space, whose origin is where the tyres meet the road.
var unsize := Transform3D.IDENTITY


## The app's frame sizing: a scale about the pivot.
static func sizing(size: float) -> Transform3D:
	return Transform3D(Basis.from_scale(Vector3.ONE * size), SIZE_PIVOT * (1.0 - size))


func _init(of: Skeleton3D, size := 1.0) -> void:
	skeleton = of
	bottom_bracket = sizing(size) * BOTTOM_BRACKET
	ankle *= size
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


## The crank's angle for the right leg as the app turns it: 0 at the bottom, pi at the top.
func crank(pieces: Array) -> float:
	var to_body := skeleton.global_transform.affine_inverse()
	var shin: Node3D = pieces[FIRST_LEG + 1]
	var pedal := to_body * (shin.global_transform * Vector3(0, 0, -SHIN_LENGTH)) - ankle
	var d := pedal - bottom_bracket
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
	var pitch := Transform3D(Basis(Vector3.RIGHT, lerpf(STAND_PITCH, SPRINT_PITCH, k) * s), Vector3.ZERO)
	hips = Transform3D(Basis.IDENTITY, pivot) * pitch * Transform3D(Basis.IDENTITY, -pivot) * hips
	hips.origin += STAND_SHIFT.lerp(SPRINT_SHIFT, k) * s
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


## Shoulder to the hood it holds (or the drop, by `drops`), the elbow bending out and down as it was baked.
func _arm(side: String, drops := 0.0) -> void:
	var shoulder := skeleton.get_bone_global_pose(bones["upperarm_" + side]).origin
	var hand: Transform3D = rest["hand_" + side]
	if drops > 0.0:
		var roll := DROP_ROLL * drops * (-1.0 if side == "l" else 1.0)
		hand = Transform3D(Basis(Vector3.BACK, roll) * hand.basis, hand.origin + DROPS * drops)
	var mid: Vector3 = (rest["upperarm_" + side].origin + hand.origin) / 2
	var elbow := _two_bone(shoulder, hand.origin, lengths["upperarm_" + side], lengths["lowerarm_" + side],
		rest["lowerarm_" + side].origin - mid)
	_aim("upperarm_" + side, "lowerarm_" + side, shoulder, elbow)
	_aim("lowerarm_" + side, "hand_" + side, elbow, hand.origin)
	skeleton.set_bone_global_pose(bones["hand_" + side], hand)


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
	var toe := (to_body.basis * shoe.global_transform.basis * Vector3(0, -0.26, -0.966)).normalized()
	_aim("foot_" + side, "ball_" + side, ankle, ankle + toe)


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
