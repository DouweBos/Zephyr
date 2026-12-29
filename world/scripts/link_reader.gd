# Reads the messages Zephyr sends (the app's Ride/World/WorldLink.swift): a type byte, a little-endian u32 payload
# length, then the payload. Feed it bytes as they arrive; it hands back whole messages.
class_name LinkReader
extends RefCounted

enum { HELLO = 1, MODEL, TILE, TILE_REMOVE, FRAME, RIDER, VIEW, LOOK, TAGS, ATMOSPHERE, LAND_COVER, COURSE, SNAP }
## What the renderer sends back, framed the same way: the layer it draws into; whether it dresses the riders with its
## own bodies and bikes (so Zephyr sends their parts' paint without their meshes); how many tiles it has built; that
## the road is in and its cover lifting; and that a gallery still is written.
enum Reply { SURFACE = 1, DRESSING, PROGRESS, READY, SNAPPED }


## A reply to Zephyr: its type, the payload's length, then the payload.
static func reply(type: int, payload: PackedByteArray) -> PackedByteArray:
	var out := PackedByteArray([type, 0, 0, 0, 0])
	out.encode_u32(1, payload.size())
	out.append_array(payload)
	return out

var _buffer := PackedByteArray()
## Where the next message starts: the buffer is cut back only once it's all read, not after each message, which
## copied the rest of a burst of tiles once per message.
var _at := 0


func feed(bytes: PackedByteArray) -> void:
	if _at > 0:
		_buffer = _buffer.slice(_at)
		_at = 0
	_buffer.append_array(bytes)


## The next whole message as [type, payload], or [] until one has arrived.
func next() -> Array:
	if _buffer.size() - _at < 5:
		return []
	var length := _buffer.decode_u32(_at + 1)
	if _buffer.size() - _at < 5 + length:
		return []
	var message := [_buffer[_at], _buffer.slice(_at + 5, _at + 5 + length)]
	_at += 5 + length
	return message


## A cursor over one payload.
class Payload:
	var bytes: PackedByteArray
	var at := 0

	func _init(data: PackedByteArray) -> void:
		bytes = data

	func u8() -> int:
		at += 1
		return bytes[at - 1]

	func u32() -> int:
		at += 4
		return bytes.decode_u32(at - 4)

	func u16() -> int:
		at += 2
		return bytes.decode_u16(at - 2)

	func i32() -> int:
		at += 4
		return bytes.decode_s32(at - 4)

	func f32() -> float:
		at += 4
		return bytes.decode_float(at - 4)

	func text() -> String:
		var n := u8()
		at += n
		return bytes.slice(at - n, at).get_string_from_utf8()

	func colour() -> Color:
		return Color(f32(), f32(), f32())

	func key() -> Vector3i:
		var level := u8()
		var x := i32()
		return Vector3i(level, x, i32())

	func transform() -> Transform3D:
		var f := bytes.slice(at, at + 48).to_float32_array()
		at += 48
		return Transform3D(Vector3(f[0], f[1], f[2]), Vector3(f[3], f[4], f[5]), Vector3(f[6], f[7], f[8]),
			Vector3(f[9], f[10], f[11]))

	## A mesh's arrays for ArrayMesh, wound the way Godot faces front; empty if the mesh has no triangles.
	func mesh() -> Array:
		var n := u32()
		var positions := bytes.slice(at, at + n * 12).to_vector3_array()
		at += n * 12
		var normals := bytes.slice(at, at + n * 12).to_vector3_array()
		at += n * 12
		var uvs := bytes.slice(at, at + n * 8).to_vector2_array()
		at += n * 8
		var count := u32()
		var indices := bytes.slice(at, at + count * 4).to_int32_array()
		at += count * 4
		if count == 0:
			return []
		# RealityKit fronts counter-clockwise triangles, Godot clockwise; reversing the list flips every one.
		indices.reverse()
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = positions
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays
