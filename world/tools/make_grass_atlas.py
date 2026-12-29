"""Renders Zephyr World's grass-card atlas from Poly Haven's photoscanned plants (Blender, headless).

Each row is a 2 m wide, 1 m tall strip of clumps packed in depth, seen from the front with flat albedo (emission) and
transparent film, so a card drawn with it shades like the plants. Rows: meadow grass, tall seeding grass, meadow with
flowers, roadside weeds. Writes world/assets/generated/foliage/grass_atlas.png (2048 x 4096, RGBA).

    python3 -I world/tools/fetch_assets.py --tools && blender -b -P world/tools/make_grass_atlas.py
"""
import math
import pathlib
import random

import bpy

WORLD = pathlib.Path(__file__).resolve().parent.parent
MODELS = WORLD / "assets/polyhaven/models"
OUT = WORLD / "assets/generated/foliage"
ROW_PX = 1024

# (model, object-name filter, weight, scale range); per row.
ROWS = [
    ("meadow", 150, [("grass_medium_02", "", 3, (1.0, 1.5)), ("grass_medium_01", "small", 2, (1.0, 1.6)),
                     ("grass_medium_01", "mid", 2, (1.0, 1.5)), ("grass_medium_01", "tall", 2, (1.0, 1.4))]),
    ("tall", 120, [("grass_medium_01", "tall", 5, (1.8, 2.6)), ("grass_medium_02", "_e", 2, (1.4, 1.9)),
                   ("grass_medium_02", "_d", 2, (1.3, 1.7))]),
    ("flowers", 150, [("grass_medium_02", "", 3, (1.0, 1.5)), ("grass_medium_01", "tall", 2, (1.2, 1.8)),
                      ("dandelion_01", "_a", 1, (1.4, 1.9)), ("dandelion_01", "_b", 1, (1.4, 1.9)),
                      ("celandine_01", "", 2, (1.0, 1.4)), ("periwinkle_plant", "", 1, (0.9, 1.2))]),
    ("verge", 90, [("weed_plant_02", "", 3, (1.4, 2.2)), ("nettle_plant", "tall", 2, (2.0, 3.0)),
                   ("nettle_plant", "medium", 2, (2.0, 3.0)), ("fern_02", "", 1, (0.5, 0.8)),
                   ("shrub_03", "", 2, (1.2, 1.8)), ("grass_medium_01", "tall", 3, (1.6, 2.4))]),
]


def load(name):
    """A model's mesh objects, imported once and hidden, to copy from."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(next((MODELS / name).glob("*.gltf"))))
    objs = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    for o in bpy.data.objects:
        if o not in before:
            o.hide_render = True
    return objs


def flat(material):
    """The plant's colour as emission, cut out by its alpha, so the render is pure albedo."""
    nodes, links = material.node_tree.nodes, material.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    color = bsdf.inputs["Base Color"].links[0].from_socket if bsdf.inputs["Base Color"].links else None
    alpha = bsdf.inputs["Alpha"].links[0].from_socket if bsdf.inputs["Alpha"].links else None
    out = next(n for n in nodes if n.type == "OUTPUT_MATERIAL")
    emit = nodes.new("ShaderNodeEmission")
    clear = nodes.new("ShaderNodeBsdfTransparent")
    mix = nodes.new("ShaderNodeMixShader")
    if color:
        links.new(color, emit.inputs["Color"])
    # The glTF has no mask (fetch_assets.py fetches it beside the colour), so read it from there.
    diff = color.node if color and color.node.type == "TEX_IMAGE" else None
    mask = pathlib.Path(bpy.path.abspath(diff.image.filepath)) if diff else None
    mask = mask.with_name(mask.name.replace("_diff_", "_alpha_")) if mask else None
    if mask and mask.exists():
        node = nodes.new("ShaderNodeTexImage")
        node.image = bpy.data.images.load(str(mask))
        node.image.colorspace_settings.name = "Non-Color"
        if diff.inputs["Vector"].links:
            links.new(diff.inputs["Vector"].links[0].from_socket, node.inputs["Vector"])
        links.new(node.outputs["Color"], mix.inputs["Fac"])
    elif alpha:
        links.new(alpha, mix.inputs["Fac"])
    else:
        mix.inputs["Fac"].default_value = 1.0
    links.new(clear.outputs[0], mix.inputs[1])
    links.new(emit.outputs[0], mix.inputs[2])
    links.new(mix.outputs[0], out.inputs["Surface"])


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    # Many blades overlap: a low limit turns the deepest ones black.
    scene.cycles.transparent_max_bounces = 256
    scene.cycles.max_bounces = 256
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "Standard"
    scene.render.resolution_x = 2 * ROW_PX
    scene.render.resolution_y = ROW_PX
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.filter_size = 0.8

    names = {m for _, _, items in ROWS for m, _, _, _ in items}
    library = {n: load(n) for n in sorted(names)}
    for material in bpy.data.materials:
        if material.use_nodes:
            flat(material)

    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = 2.0
    cam.location = (0, -6, 0.5)
    cam.rotation_euler = (math.pi / 2, 0, 0)
    scene.collection.objects.link(cam)
    scene.camera = cam

    OUT.mkdir(parents=True, exist_ok=True)
    rng = random.Random(11)
    for row, (name, count, items) in enumerate(ROWS):
        pool = [(o, s) for model, sub, weight, s in items for o in library[model] if sub in o.name for _ in range(weight)]
        placed = []
        for _ in range(count):
            source, scale = rng.choice(pool)
            o = source.copy()
            o.parent = None
            o.hide_render = False
            k = rng.uniform(*scale)
            o.scale = (k, k, k)
            o.rotation_euler = (o.rotation_euler[0], o.rotation_euler[1], rng.uniform(0, 2 * math.pi))
            # Clumps keep inside the strip so a card's sides never cut through one.
            o.location = (rng.uniform(-0.9, 0.9), rng.uniform(-0.5, 0.5), -0.01)
            scene.collection.objects.link(o)
            placed.append(o)
        scene.render.filepath = str(OUT / f"grass_row_{row}.png")
        bpy.ops.render.render(write_still=True)
        for o in placed:
            bpy.data.objects.remove(o)
    stack()


def stack():
    """The rows, top to bottom, as one atlas; the row files go."""
    import numpy as np
    rows = []
    for row in range(len(ROWS)):
        path = OUT / f"grass_row_{row}.png"
        image = bpy.data.images.load(str(path))
        px = np.array(image.pixels[:], dtype=np.float32).reshape(ROW_PX, 2 * ROW_PX, 4)
        # Clear pixels take the plants' mean colour, so filtering doesn't rim the blades with black.
        solid = px[..., 3] > 0.5
        clear = px[..., 3] < 0.05
        px[clear, :3] = px[solid, :3].mean(axis=0)
        rows.append(px)
        bpy.data.images.remove(image)
        path.unlink()
    # Blender's pixels run bottom-up, so the first row goes last.
    pixels = np.concatenate(rows[::-1], axis=0)
    atlas = bpy.data.images.new("grass_atlas", 2 * ROW_PX, ROW_PX * len(ROWS), alpha=True)
    atlas.pixels[:] = pixels.ravel()
    atlas.filepath_raw = str(OUT / "grass_atlas.png")
    atlas.file_format = "PNG"
    atlas.save()


main()
