# Model gallery

Developer tooling, not shipped: the scenery models Zephyr builds for [Zephyr World](zephyr-world.md) (houses, landmarks, the climbs' villages and features, signs, banners, animals, trees and rocks), seen one by one outside a ride, in Zephyr World's own gallery scene or as files for Quick Look and Blender.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md)<br>
**Used by:** none

## Anatomy

Status: observed

1. **The models recording:** the models message alone (every model Zephyr sends Zephyr World when a ride connects, by kind and variant, part by part) with the hello and a clear midday, written by the app's tests to `app/Zephyr/build/snapshots/models/models.zwl.gz` on every test run (a few MB, so no ride view is needed).
2. **The gallery scene** (`world/scenes/gallery.tscn`): every model of a recording, and the [modelled files](modelled-scenery.md) in place of the code models they replaced (labelled with their file, near, mid and far side by side), standing on a plain grey ground in shelves left to right, rows going back, in the world's own materials and light (sky, sun, global illumination, the climbs' stone, timber and clay, house fronts in a limewash). Each model's other levels stand beside it: a house's and a climb house's far model, the renderer's own ice beside the app's serac. Over each level a label: its name (`kind-variant`, then `far` or `drawn`), triangles and vertices.
3. **The report:** printed as the gallery opens, a row per model and level with triangles, vertices and size in metres, then the total and the eight heaviest.
4. **Exported files** (`app/Zephyr/build/snapshots/models/`, with `TEST_RUNNER_ZEPHYR_MODELS`): each model and level as `<kind>-<variant>[-mid|-far].usdz` (Finder's Quick Look turns it round) and `.glb` (Blender), every part its own material coloured roughly as Zephyr World paints it; the trees' and rocks' lighter mid and far models, and, when asked for by name, each rider build with their bike at rest (`rider-<build>`); `counts.tsv` with every file's triangles and vertices.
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

- [Mac] Given the app's tests run, when they finish, then `models.zwl.gz` holds every model the ride sends, so the gallery shows the same meshes as a ride. test `ModelGalleryTests.swift#modelsRecording`
- [Mac] Given a new kind of scenery in the app, when the tests run, then the kind names the gallery and the modelled files' sidecars go by (`modelled.gd`) must name it in the app's order, or the test fails. test `ModelGalleryTests.swift#theGalleryNamesEveryKind`
- [Mac] Given every model and level, when exported, then each part's triangles index its own vertices. test `ModelGalleryTests.swift#everyModelHasGeometry`
- [Mac] Given `TEST_RUNNER_ZEPHYR_MODELS=1` (or a list of kinds such as `house,windmill,rider`), when the tests run, then each model and level of those kinds is written as `.usdz` and `.glb`. test `ModelGalleryTests.swift#exportModels`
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
| Mac      | Leads          | Rendering the gallery opens a window briefly, as `render-recordings.sh` does |
| iPhone   | Not applicable | The ride companion has no world |
| Web | Not applicable | A world tool |

## Open questions

None.

## Implementations

- Mac: `world/scripts/gallery.gd`
- Mac: `world/scripts/modelled.gd`
- Mac: `world/scenes/gallery.tscn`
- Mac: `world/tools/gallery-snapshots.sh`
- Mac: `app/Zephyr/ZephyrTests/ModelGalleryTests.swift`
- Mac: `app/Zephyr/ZephyrTests/ModelExport.swift`
