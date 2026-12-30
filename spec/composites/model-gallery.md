# Model gallery

Developer tooling, not shipped: the scenery models the ride engine builds (once Zephyr's Swift, now the `meshes` crate) (houses, landmarks, the climbs' villages and features, signs, banners, animals, trees and rocks), seen one by one outside a ride, in Zephyr World's own gallery scene or as files for Quick Look and Blender.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md)<br>
**Used by:** none

## Anatomy

Status: observed

1. **The models recording:** the models message alone (every code-built model the ride engine's `meshes` crate builds, by kind and variant, part by part) with the hello, written by `cd ride-engine && cargo run -p meshes --example models` to `app/Zephyr/build/snapshots/models/models.zwl.gz` (the app's tests wrote it until its Swift builders went, 2026-12-30).
2. **The gallery scene** (`world/scenes/gallery.tscn`): every model of a recording, and the [modelled files](modelled-scenery.md) in place of the code models they replaced (labelled with their file, near, mid and far side by side), standing on a plain grey ground in shelves left to right, rows going back, in the world's own materials and light (sky, sun, global illumination, the climbs' stone, timber and clay, house fronts in a limewash). Each model's other levels stand beside it: a house's and a climb house's far model, the renderer's own ice beside the app's serac. Over each level a label: its name (`kind-variant`, then `far` or `drawn`), triangles and vertices.
3. **The report:** printed as the gallery opens, a row per model and level with triangles, vertices and size in metres, then the total and the eight heaviest.
4. **Exported files:** gone with the Swift builders (2026-12-30): the `.usdz` and `.glb` exports were written by the app's tests; the [island editor app](island-editor-app.md)'s Models tab shows each model and level instead.
5. **Snapshots** (`world/tools/gallery-snapshots.sh`): a few representative models at the three-quarter angle, compared with references in `world/tests/gallery/`.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Interactive | A window with the whole grid framed from three-quarters, controls and the model count in the corner |
| One model selected (N / P) | The camera framed on it; the corner lists each level's triangles and vertices |
| `--model=<name>` | Only the models matching: one (`house-2`), a kind with its far models (`house`), or a raw kind (`5`) |
| `--shot=<png>` | One picture per angle (front, three-quarter, side, top) saved beside `<png>` as `<name>-<angle>.png`, or just `<png>` with `--angle=`, then it quits |
| No models match, or no recording | An error naming the file, and it quits with status 1 |

## Rules

Status: observed

- [Mac] Given `cargo run -p meshes --example models`, when it finishes, then `models.zwl.gz` holds every model the engine builds, so the gallery shows the same meshes as a ride. test `models.rs#every_model_has_geometry`
- [Mac] Given a new kind of scenery in the app, when the tests run, then the kind names the gallery and the modelled files' sidecars go by (`modelled.gd`) must name it in the app's order, or the test fails. test `models.rs#the_gallery_names_every_kind`
- [Mac] Given every model and level, when exported, then each part's triangles index its own vertices. test `models.rs#every_model_has_geometry`
- [Mac] Given the gallery opens, when its models are laid out, then each label and the report give the triangles and vertices the world draws for that level. no coverage: Godot scenes aren't run by the unit tests
- [Mac] Given a change to a snapshotted model, when `gallery-snapshots.sh` runs, then its mean pixel difference from the reference passes 0.5% and the script fails naming it; `--update` takes the new pictures as references. no coverage: rendering needs a window, so it runs by hand

### Decided

- The gallery snapshots stay out of CI. (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given the gallery is open, when the developer drags, right-drags or scrolls, then the camera turns round, pans across or zooms into the grid. no coverage: Godot scenes aren't run by the unit tests
- [Mac] Given the gallery is open, when the developer presses N or P (or the arrow keys), then the camera frames the next or previous model; A frames them all; 1 to 4 turn to the front, three-quarter, side and top angles. no coverage: Godot scenes aren't run by the unit tests

## Platform notes

Status: observed

- **Mac:** developer tooling only; nothing of it ships in Zephyr.app or Zephyr World's export.
- **iPhone:** not applicable; the phone never renders the world.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Rendering the gallery opens a Godot window briefly |
| iPhone   | Not applicable | The ride companion has no world |
| Web | Not applicable | A world tool |

## Open questions

None.

## Implementations

- Mac: `world/scripts/gallery.gd`
- Mac: `world/scripts/modelled.gd`
- Mac: `world/scenes/gallery.tscn`
- Mac: `world/tools/gallery-snapshots.sh`
- Mac: `ride-engine/crates/meshes/examples/models.rs`, `ride-engine/crates/meshes/tests/models.rs`
