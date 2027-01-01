# Model gallery

Developer tooling, not shipped: the world's model files (houses, landmarks, the climbs' villages and features, signs, banners, animals, spectators, trees and rocks) seen one at a time outside a ride, through the ride engine's own renderer, and a few of them kept as reference stills so a change to a model or to the renderer shows.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Ride engine](ride-engine.md), [Island editor](island-editor.md)<br>
**Used by:** none

## Anatomy

Status: observed

1. **Stills** (`zephyr-island assets snapshot <id>`, [Island editor](island-editor.md)): a model file alone through the ride engine's renderer (`viewer::stage`), its levels side by side (near, mid, far), on a patch of grass or against the sky, at an hour and in a weather, from the front, three quarters, the side, the back or above. A model is asked for by its id (`buildings/chapel`) or by the `<kind>-<variant>` it stands in for (`chapel-0`). Since 2026-12-30 every scenery model is a file and Godot's gallery scene is gone with the rest of its project (step 5 of the [Ride engine](ride-engine.md)).
2. **Browsing:** the [island editor app](island-editor-app.md)'s Models tab shows every model and level with its counts and checks, in place of the gallery scene's grid.
3. **Snapshots** (`ride-engine/tools/gallery-snapshots.sh`): five representative models (`house-2`, `climbHouse-1`, `chapel-0`, `windmill-0`, `lighthouse-0`), near level, from three quarters at midday, at 512 × 320, compared with references in `ride-engine/tests/gallery/`.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| A still | The PNG, its path and the assets in it as JSON; MCP returns the image |
| Snapshots match | One `same` line per model with its mean difference |
| A snapshot drifts | A `DRIFT` line naming the model, and the script exits 1 |
| No reference yet | A `NEW` line naming the model; `--update` writes it |

## Rules

Status: observed

- [Mac] Given a model file, when its still is drawn, then it's dressed as the world dresses it: modelled files in the materials of the kind they stand in for, trees as the world grows them, animals and spectators in the life's shaders, by the kind and variant their file names. test `stage.rs#tree_files_name_the_kind_and_variant_the_world_places`, test `stage.rs#life_files_name_the_kind_and_variant_the_world_places`; the stills checked by eye
- [Mac] Given a change to a snapshotted model or to the renderer, when `gallery-snapshots.sh` runs, then a mean colour difference from the reference over 1.5 of 255 fails the script naming it; `--update` takes the new pictures as references. no coverage: rendering needs the GPU, so it runs by hand

### Decided

- The gallery snapshots stay out of CI. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

None: stills and snapshots run from the command line.

## Platform notes

Status: observed

- **Mac:** developer tooling only; nothing of it ships in Zephyr.app.
- **iPhone:** not applicable.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | Stills and snapshots render offscreen through the ride engine, no window; no labels on the stills (assets-show gives the counts) and no wireframe |
| iPhone   | Not applicable | A world tool |
| iPad | Not applicable | A world tool |
| Web | Not applicable | A world tool |

## Open questions

None.

## Implementations

- Mac: `ride-engine/crates/viewer/src/stage.rs`
- Mac: `ride-engine/crates/island/src/assets/snapshot.rs`
- Mac: `ride-engine/crates/render/src/dressing/modelled.rs`
- Mac: `ride-engine/tools/gallery-snapshots.sh`
