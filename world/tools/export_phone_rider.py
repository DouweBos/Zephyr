# Bakes Zephyr World's riders and bike for the phone's RealityKit world: each body decimated to about 16k triangles
# with its skeleton, the bike's frame, wheels, crank, pedal and shoe merged per material and decimated, written as USDZ
# into the app's Models/ with phone_models.json naming each model's materials in its parts' order.
# Run: blender -b --factory-startup --python world/tools/export_phone_rider.py
import json
import os
import bpy

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "assets", "generated")
OUT = os.path.join(HERE, "..", "..", "app", "Zephyr", "Zephyr", "Ride", "World", "Models")
BODY_TRIS = 16000
# Triangles per bike piece on the phone; Zephyr World draws the full ones near the camera.
MATERIALS = {}
BIKE_TRIS = {"frame": 9000, "wheel_front": 1500, "wheel_rear": 1800, "crank": 600, "pedal": 120, "shoe": 900}
# Pixel size of the textures the bodies carry (skin, face, hair and brows).
TEXTURE = 512


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def decimate(obj, target):
    tris = sum(len(p.vertices) - 2 for p in obj.data.polygons)
    if tris <= target:
        return
    mod = obj.modifiers.new("phone", "DECIMATE")
    mod.ratio = target / tris
    mod.use_collapse_triangulate = True
    with bpy.context.temp_override(object=obj, active_object=obj, selected_objects=[obj]):
        bpy.ops.object.modifier_apply(modifier=mod.name)


def export(path, armatures):
    bpy.ops.wm.usd_export(filepath=path, export_materials=True, export_armatures=armatures, only_deform_bones=armatures,
                          export_animation=False, export_textures_mode="NEW", usdz_downscale_size="CUSTOM",
                          usdz_downscale_custom_size=TEXTURE, generate_preview_surface=True, triangulate_meshes=True,
                          export_lights=False, export_cameras=False, convert_orientation=True,
                          export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y")


def body(index):
    reset()
    bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "rider", "rider_%d.glb" % index))
    for obj in list(bpy.data.objects):
        if obj.type == "MESH" and obj.parent is None:
            bpy.data.objects.remove(obj)
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            decimate(obj, BODY_TRIS)
            MATERIALS["rider_%d" % index] = [s.material.name for s in obj.material_slots]
    export(os.path.join(OUT, "rider_%d.usdz" % index), True)


def bike():
    for name, target in BIKE_TRIS.items():
        reset()
        bpy.ops.import_scene.gltf(filepath=os.path.join(SRC, "bike", name + ".glb"))
        meshes = [o for o in bpy.data.objects if o.type == "MESH"]
        with bpy.context.temp_override(active_object=meshes[0], selected_editable_objects=meshes, selected_objects=meshes):
            bpy.ops.object.join()
        decimate(meshes[0], target)
        meshes[0].name = name
        MATERIALS["bike_" + name] = [s.material.name for s in meshes[0].material_slots]
        export(os.path.join(OUT, "bike_%s.usdz" % name), False)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for i in range(4):
        body(i)
    bike()
    with open(os.path.join(OUT, "phone_models.json"), "w") as f:
        json.dump(MATERIALS, f, indent=1)
