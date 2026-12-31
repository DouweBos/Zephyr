# Segment ghost and live results

Racing yourself and the island over Zephyr Ride's segments: a see-through rider replays your best effort beside you through a segment you've ridden before, and the HUD says how far ahead or behind it you are.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Segments](../engine/segments.md), [Zephyr backend](backend.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: confirmed by @DouweBos (Douwe), 2026-12-31

1. **The ghost:** riding onto a segment you've ridden before, a see-through rider in your own kit and bike rides your best effort on it, from its start line to its finish, a metre to your left. It's drawn desaturated and translucent (about 45% opaque, fading out toward its outline, a pale cool sheen at its edges), casts no shadow, gives no draft, isn't counted in the group or shown on the minimap, and disappears at the segment's finish line (its own or yours, whichever comes first).
2. **Where it is:** the ghost's place is your best effort's distance over time, kept at every hundredth of the segment (its trace) and read between them, so it speeds up and slows where you did.
3. **Whose best:** the server keeps each rider's best effort on every segment with its trace, timed from the uploaded ride's own distance stream; it hands the ride your bests when it starts, and the app keeps the last answer so an offline ride still has its ghosts. A faster effort earlier in the same ride (an earlier lap) becomes the ghost at once.
4. **The gap:** the live segment card shows the gap to the ghost ("−3.2 s vs PR" green when ahead, "+2.4 s vs PR" amber behind), your elapsed time against the ghost's when it was where you are now.

## States

Status: confirmed by @DouweBos (Douwe), 2026-12-31

| State | What shows |
| ----- | ---------- |
| A segment never ridden | No ghost and no gap; the live card as before |
| A segment with a best | The ghost rides from the start line; the card shows the gap |
| Ghost finished first | The ghost vanishes at the line; the gap keeps counting against its time until you finish |
| Offline, answer cached | The cached bests' ghosts |
| Offline, nothing cached | No ghost until a ride on the segment sets one |
| Clean view or a gallery still | The ghost is drawn in the world like any rider would be, the gap with the hidden card |

## Rules

Status: confirmed by @DouweBos (Douwe), 2026-12-31

- [Mac] Given your best effort's trace, when you're part-way along the segment, then the ghost stands where the trace had you at your elapsed time, read between its hundredths, and is gone once its time is up. test `ghost_rules.rs#the_ghost_stands_where_the_trace_had_you`
- [Mac] Given a pass under way, when it's timed, then your effort keeps its elapsed time at every hundredth of the way, 0 first and its time last. test `segment_rules.rs#your_effort_keeps_a_trace_by_the_hundredth`
- [Mac] Given the server's bests handed to the ride and a faster lap in it, when you next enter that segment, then the faster lap is the ghost. test `ghost_rules.rs#a_faster_lap_becomes_the_ghost`
- [Mac] Given a ghost, when the world draws it, then it is in no shadow cascade, no group, and drawn after the temporal resolve without jitter, so it doesn't shimmer. test `ghost_rules.rs#the_ghost_rides_outside_the_group`; motion checked in `scripts/record-clip.sh` chase recordings
- [Mac] Given a pass with a ghost, when the HUD shows the live card, then it shows the gap to the ghost, green ahead and amber behind. test `ZephyrRideSegmentTests.swift#theGhostGapComesFromTheEngine`, preview `Segment live and result`
- [Mac] Given an uploaded ride faster than your stored best on a segment, when the server judges it, then that effort and its trace become your best; a slower one leaves it. test `segments.test.ts#keeps the fastest effort and its trace`
- [Mac] Given a signed-in rider, when the ride asks for their segments, then the server answers each segment's best with its trace. test `segments.test.ts#answers your bests`

## Interactions

Status: confirmed by @DouweBos (Douwe), 2026-12-31

Not applicable: the ghost and its gap take no input.

## Platform notes

Status: confirmed by @DouweBos (Douwe), 2026-12-31

- **iPhone:** the companion shows the gap to your PR in its segment card, from the same engine status; it draws no world.
- **Web:** the web ride doesn't ask for segment bests yet, so it rides without ghosts.

## Conformance

Status: confirmed by @DouweBos (Douwe), 2026-12-31

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | Built 2026-12-31 |
| iPhone   | Matches    | The gap in the companion's segment card; no world to draw a ghost in |
| Web      | Missing    | The web ride doesn't fetch segment bests yet |

## Open questions

- Should the ghost show your best of the last 90 days rather than all time, as Zwift offers? Owner: Douwe.

## Implementations

- Engine: `ride-engine/crates/sim/src/segments.rs`, `ride-engine/crates/ride_core/src/live/host/segment_boards.rs`, `ride-engine/crates/ride_core/src/live/ghost.rs`, `ride-engine/crates/render/src/ghost.rs`, `ride-engine/crates/render/src/shaders/ghost.wgsl`
- Backend: `backend/src/segments.ts`, `api/src/segments.ts`, `engine/src/ride/segments.ts`
- Mac: `app/Zephyr/Zephyr/Ride/ZephyrRideSession+Segments.swift`, `app/Zephyr/Zephyr/Components/SegmentViews.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Segments.swift`
