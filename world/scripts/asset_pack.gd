# Mounts the Poly Haven assets, exported to a pack of their own beside the world's (tools/export.sh) so an update that
# leaves them alone leaves that file byte for byte the same, and Sparkle's delta skips it. Run from the project, a no-op.
extends Node

const PACK := "Zephyr World Assets.pck"


func _init() -> void:
	if OS.has_feature("editor"):
		return
	var path := OS.get_executable_path().get_base_dir().path_join("../Resources/" + PACK).simplify_path()
	if not ProjectSettings.load_resource_pack(path, false):
		push_error("Zephyr World: couldn't mount %s" % path)
