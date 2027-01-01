# Segment ghost and live results

Racing yourself and the island over Zephyr Ride's segments: a see-through rider replays your best effort beside you through a segment you've ridden before, the HUD says how far ahead or behind it you are and who on the segment's leaderboard you're racing, and at the line it shows your time and place at once.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Segments](../engine/segments.md), [Zephyr backend](backend.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: confirmed by the maintainer (the maintainer), 2026-12-31

1. **The ghost:** riding onto a segment you've ridden before, a see-through rider in your own kit and bike rides your best effort on it, from its start line to its finish, a metre to your left. It's drawn desaturated and translucent (about 45% opaque, fading out toward its outline, a pale cool sheen at its edges), casts no shadow, gives no draft, isn't counted in the group or shown on the minimap, and disappears at the segment's finish line (its own or yours, whichever comes first).
2. **Where it is:** the ghost's place is your best effort's distance over time, kept at every hundredth of the segment (its trace) and read between them, so it speeds up and slows where you did.
3. **Whose best:** the server keeps each rider's best effort on every segment with its trace, timed from the uploaded ride's own distance stream; it hands the ride your bests when it starts, and the app keeps the last answer so an offline ride still has its ghosts. A faster effort earlier in the same ride (an earlier lap) becomes the ghost at once.
4. **The gap:** the live segment card shows the gap to the ghost ("−3.2 s vs PR" green when ahead, "+2.4 s vs PR" amber behind), your elapsed time against the ghost's when it was where you are now.
5. **The leaderboard:** the server keeps each segment's leaderboard: every rider's best on it (real riders by their first name) and the island's own riders, who ride it as online players would: each of the lobby's people has ridden it or not (most whose favourite route rides it, a few in a hundred of the rest), in the time their level holds all out over its road. It's the same for every client; the ride gets it with your bests, and the cached copy offline.
6. **Head-to-head:** before the line, under the live card, a compact card sets you against the next rider ahead on the leaderboard: their name and time, your projected time (from your ghost's pace when you have one, else your pace so far) with the gap to theirs ("+3.2 s" amber behind, "−1.0 s" green ahead), and the place that time would give you. Ahead of everyone, it shows the rider you're beating.
7. **Live result:** crossing the line, the result moment shows at once for 5 s (4 s in a workout): your time in the large numerals, your place on the leaderboard over its size ("20/75"), "PR" when it beats your best (or "First time timed"), and the place among riders who rode it with you as before.

## States

Status: confirmed by the maintainer (the maintainer), 2026-12-31

| State | What shows |
| ----- | ---------- |
| A segment never ridden | No ghost and no gap; the live card as before |
| A segment with a best | The ghost rides from the start line; the card shows the gap |
| Ghost finished first | The ghost vanishes at the line; the gap keeps counting against its time until you finish |
| Offline, answer cached | The cached bests' ghosts |
| Offline, nothing cached | No ghost until a ride on the segment sets one |
| Clean view or a gallery still | The ghost is drawn in the world like any rider would be, the gap with the hidden card |
| No leaderboard yet (offline, nothing cached) | No head-to-head; the result shows your time, PR and the group's place without a leaderboard place |
| Projected faster than everyone | The head-to-head shows the fastest rider you're beating, the gap green, "1st" |
| Too early to project (the first 5% of the way, no ghost) | No head-to-head yet |
| At the line | The result moment: time, "20/75", PR or not, held 5 s |

## Rules

Status: confirmed by the maintainer (the maintainer), 2026-12-31

- [Mac] Given your best effort's trace, when you're part-way along the segment, then the ghost stands where the trace had you at your elapsed time, read between its hundredths, and is gone once its time is up. test `ghost_rules.rs#the_ghost_stands_where_the_trace_had_you`
- [Mac] Given a pass under way, when it's timed, then your effort keeps its elapsed time at every hundredth of the way, 0 first and its time last. test `segment_rules.rs#your_effort_keeps_a_trace_by_the_hundredth`
- [Mac] Given the server's bests handed to the ride and a faster lap in it, when you next enter that segment, then the faster lap is the ghost. test `ghost_rules.rs#a_faster_lap_becomes_the_ghost`
- [Mac] Given a ghost, when the world draws it, then it is in no shadow cascade, no group, and drawn after the temporal resolve without jitter, so it doesn't shimmer. test `ghost_rules.rs#the_ghost_rides_outside_the_group`; motion checked in `scripts/record-clip.sh` chase recordings
- [Mac] Given a pass with a ghost, when the HUD shows the live card, then it shows the gap to the ghost, green ahead and amber behind. test `ZephyrRideSegmentTests.swift#theGhostGapComesFromTheEngine`, preview `Segment live and result`
- [Mac] Given an uploaded ride faster than your stored best on a segment, when the server judges it, then that effort and its trace become your best; a slower one leaves it. test `segments.test.ts#keeps the fastest effort and its trace`
- [Mac] Given a signed-in rider, when the ride asks for their segments, then the server answers each segment's best with its trace and its leaderboard. test `segments.test.ts#answers your bests`
- [Mac] Given a segment, when its leaderboard is asked for twice, then it's the same island riders in the same times, fastest first, with real riders' bests among them and yours marked. test `segments.test.ts#ranks the island and real riders the same for everyone`
- [Mac] Given a leaderboard, when you finish the segment, then your place counts the riders faster than you (not your own old best) over everyone on it, and says whether it's a PR. test `ghost_rules.rs#your_place_on_the_board_counts_who_was_faster`
- [Mac] Given a pass part-way along, when the head-to-head is worked out, then it's the rider just faster than your projected time, with the gap and the place that time would take. test `ghost_rules.rs#the_head_to_head_is_the_next_rider_ahead`
- [Mac] Given the engine's place at the line, when the result moment shows, then it shows the time, the place over the board's size and the PR mark, for 5 s. test `ZephyrRideSegmentTests.swift#theResultShowsYourPlaceOnTheBoard`, preview `Segment live and result`

## Interactions

Status: confirmed by the maintainer (the maintainer), 2026-12-31

Not applicable: the ghost and its gap take no input.

## Platform notes

Status: confirmed by the maintainer (the maintainer), 2026-12-31

- **iPhone:** the companion shows the gap to your PR in its segment card, from the same engine status; it draws no world.
- **iPhone:** the companion's result card keeps the group's place; the leaderboard place and the head-to-head are the Mac's.
- **Web:** the web ride doesn't ask for segment results yet, so it rides without ghosts, head-to-head or a leaderboard place.

## Conformance

Status: confirmed by the maintainer (the maintainer), 2026-12-31

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | Built 2026-12-31 |
| iPhone   | Drift      | The gap in the companion's segment card; no world to draw a ghost in; no leaderboard place or head-to-head yet |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web      | Missing    | The web ride doesn't fetch segment results yet |

## Open questions

- Should the ghost show your best of the last 90 days rather than all time, as Zwift offers? Owner: the maintainer.
- Should the leaderboard also have a today's or this month's board, as Zwift's do? Owner: the maintainer.

## Implementations

- Engine: `ride-engine/crates/sim/src/segments.rs`, `ride-engine/crates/ride_core/src/live/host/segment_boards.rs`, `ride-engine/crates/ride_core/src/live/ghost.rs`, `ride-engine/crates/render/src/ghost.rs`, `ride-engine/crates/render/src/shaders/ghost.wgsl`
- Backend: `backend/src/segments.ts`, `api/src/segments.ts`, `engine/src/ride/segments.ts`
- Backend: `engine/src/world/segmentEfforts.ts`, `engine/src/world/segmentBoard.ts`
- Mac: `app/Zephyr/Zephyr/Ride/ZephyrRideSession+Segments.swift`, `app/Zephyr/Zephyr/Components/SegmentViews.swift`, `app/Zephyr/Zephyr/Components/SegmentRaceViews.swift`, `app/Zephyr/Zephyr/Ride/Engine/EngineSegmentRace.swift`, `app/Zephyr/Zephyr/Ride/HUD/RideMoments.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/ZephyrAPI+Segments.swift`
