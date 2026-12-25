# Zephyr World

The renderer behind [Zephyr Ride](zephyr-ride.md) on the Mac: Aeolia drawn by the Godot engine in a full-screen window of its own, with the ride's HUD floating over it. Zephyr launches it when a ride starts and drives it over the local machine; the island, the routes and the ride itself stay in Zephyr.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr Ride](zephyr-ride.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

1. **Zephyr World**, a helper app shipped inside Zephyr.app (built with Godot, MIT licensed). It has no menus or settings of its own and quits when the ride ends or Zephyr quits.
2. **The island export:** Zephyr writes the island once (its height field, the roads with their cross-section, the scenery's placements and kinds, the junctions and villages) to a file the renderer loads at start, so both draw the same Aeolia.
3. **The ride link:** each frame Zephyr sends the riders' positions on the road (where, heading, lean, crank angle, wheel turn), the camera mode, the sun and the phase; the renderer sends back the keys pressed in its window. Over localhost only.
4. **What it draws**, aiming at the look of a broadcast race in late afternoon:
   - **Light:** a low sun with soft, long shadows; a photographed sky (Poly Haven HDRI) lighting everything it doesn't; real-time global illumination, screen-space ambient occlusion and indirect light; bloom, filmic tonemapping, a gentle grade and haze in the distance.
   - **Assets:** photoscanned and modelled assets with full physically based materials (colour, normal, roughness, ambient occlusion): trees, shrubs, grass, flowers, rocks and buildings from Poly Haven (CC0), simplified for real time by scripts in Blender. Nothing is recreated from another game.
   - **Riders and bikes:** modelled riders in kit on road bikes, pedalling with the cadence, leaning into bends, wheels turning.
5. **The HUD:** Zephyr's own ride overlay (numbers, profile, junction card, controls), in a floating panel over the renderer's window.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Starting | Zephyr's ride screen with a loading state until the renderer's first frame, then the renderer full screen |
| Riding | The world full screen, the HUD over it |
| Renderer missing or crashed | Zephyr Ride falls back to its built-in RealityKit world in Zephyr's window |
| Ride ended | The renderer quits; Zephyr shows the summary |

## Rules

Status: observed

- [Mac] Given the island, when Zephyr exports it, then the export holds the same heights, roads and scenery the built-in world draws. no coverage: the export lands with the renderer's first version
- [Mac] Given the ride link, when frames cross it, then each is one datagram the renderer reads whole, and a late one never moves a rider backwards. no coverage: the link lands with the renderer's first version
- [Mac] Given the renderer, when it renders the snapshot scenes headless, then they land in `build/snapshots/world-godot/` for inspection. no coverage: the snapshot scenes land with the renderer's first version

## Interactions

Status: observed

- [Mac] Given the renderer's window is in front, when the rider presses Space, C or an arrow key, then it does what Zephyr Ride's keys do. no coverage: key forwarding lands with the renderer's first version

## Platform notes

Status: observed

- **Mac:** the only platform with the renderer; it needs a GPU with Metal 3.
- **iPhone, iPad:** not applicable; they're the remote, and an iPad that rides keeps the built-in world.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | In progress |
| iPhone   | Not applicable | The remote |
| iPad     | Not applicable | The remote |

## Open questions

- The HUD floats over the renderer in its own panel; does that hold up across Spaces, Stage Manager and AirPlay to an Apple TV, or should the renderer draw the HUD itself? Owner: Douwe.

## Implementations

- Mac: `world/`
