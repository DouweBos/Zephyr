# Segments

Timed stretches of Zephyr Ride's roads (sprints, climbs and rough sectors), where each route rides them, how a ride times you and the group over them, and the personal records your saved rides keep.

**Level:** engine<br>
**Used by:** [Zephyr Ride](../composites/zephyr-ride.md), [Aeolia world design](../composites/aeolia-world-design.md), [Ride simulation](ride-simulation.md)

## Model

Status: observed

- **Catalog:** each segment is one road between two shares of its length, ridden one way: its start and finish are where the arches stand ([Aeolia world design](../composites/aeolia-world-design.md), Signature climbs). Sprints are flat straights of 200–400 m, about 300 m each, so a 10–20 s all-out sprint ends at the line [E2]: the Havenmouth Sprint on the Promenade, the Saltpans Sprint on Sluice Road, the North Bay Sprint behind the dunes on Dune Road, and the Mills Sprint past the Seven Mills on Mill Dyke, timed both ways (Zwift's run 60–750 m, most 150–500 m and clustered at 200–400 m [E2]). Climbs run from foot to top, only uphill, averaging at least 3% as Garmin counts a climb [E3]: Cobbler's Wall, Chapel Wall, Fort Street, Beacon Hill, the Col du Vent's south, north and east sides, and Heuvelland's walls: the Kalkberg, Dassenberg, Bergrade Wall, Keienberg and the Mergelweg, the Mergelweg timed against its road's direction, up its slabs from Oversloot (observed). Named rough sectors (Harbour Setts, Salters' Pavé, Marsh Boardwalk, Pinewood Gravel, Ridgeway Strade) are timed both ways, "reverse" the other way (convention: Zephyr). Each classic climb island is one climb from its foot to the summit; the Koppenberg over its named cobbles (convention: Zephyr). An imported route times each climb its gradient finds ([Route import](route-import.md); observed). Length, climbing, average grade and main surface come from the road.
- **On routes:** a route rides a segment wherever one of its roads is ridden the segment's way, at the route metres its surfaces are laid at; each loop lists its segments in order round the lap (convention: Zephyr).
- **Timing:** each tick, every rider's crossing of a start or finish line is timed between the tick's two positions, so a pass is timed to well under the 50 ms tick. Only whole passes count: a ride starting part-way along a segment doesn't time it; laps time it again. Each pass keeps its elapsed time at every tenth of the way, its average power, and whether ERG held a workout's target for any of it (convention: Zephyr).
- **The field:** the group's riders are timed the same way; your effort carries everyone who rode the same pass in the same ride, fastest first, including riders who finish after you, and your place among them (convention: Zephyr).
- **Judged on the server:** the efforts saved with a ride are the server's, timed from the uploaded ride's distance stream over the segments of the route it judged the ride to have ridden, each whole pass from its start line to its finish ([Progression](progression.md), Judged rides). The ride's live times are provisional; ERG marks carry over from the device, since only it knows (convention: Zephyr).
- **Records:** efforts are saved on the ride's activity and sync with it. Your personal record on a segment is your fastest saved effort; ERG efforts count, marked as ERG, since their time still comes from your power over the road (convention: Zephyr, see Open questions). A live pass compares your elapsed time with your best's at the same share of the way ("ghost"), and a see-through rider replays that best beside you ([Segment ghost and live results](../composites/segment-ghost.md)): each of your passes keeps its elapsed time at every hundredth of the way (its trace), and the server keeps your best effort on each segment with its trace, timed from the uploaded ride's own distance stream (convention: Zephyr; confirmed by the maintainer, 2026-12-31).
- **Sprint workouts:** an easy workout (under 3 minutes of hard work) with all-out sprints is laid on the flat routes from the start that puts the most sprints at the start of a sprint segment, tried every 100 m; routes landing more sprints rank first ([Ride simulation](ride-simulation.md), Route workouts; convention: Zephyr).


- **Decided:** ERG efforts count as personal records, marked ERG; the arch colours stay as they are. (convention: Zephyr; confirmed by the maintainer (delegated to the lead agent), 2026-12-28)

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Sprint length | 200–400 m (about 300 m), flat (under 1.5% average) and straight | [E2]: where Zwift's cluster, and the library's 10–20 s sprints (150–300 m) finish at the line |
| Climb | foot to top, at least 3% average | [E3], as `Route.climbs` |
| Splits | every tenth of the segment | convention: Zephyr |
| Trace for the ghost | every hundredth of the segment (101 times) | convention: Zephyr |
| The island's riders on a leaderboard | half of those whose favourite route rides it, 4% of the rest | convention: Zephyr |
| An island rider's all-out power | FTP × (3600 s / time)^0.1, between 1 and 2 × FTP, ±6% each | convention: Zephyr, a rough power-duration curve |
| Sprint workout starts tried | every 100 m | convention: Zephyr |

## Rules

Status: observed

- [Engine] Given Aeolia, when its segments are placed, then every planned segment and every classic climb is on its road with a unique id, with sprints, climbs and sectors among them. test `SegmentTests.swift#everyPlannedSegmentIsOnItsRoad`
- [Engine] Given the sprints, when they're measured, then each is 200–400 m, flat and straight. test `SegmentTests.swift#sprintsAreShortFlatStraights`
- [Engine] Given the climbs, when they're measured, then each climbs at least 3% from foot to top, the Col du Vent's north side against its road, the classic climbs within 5% of their published climbing and the Koppenberg on its cobbles. test `SegmentTests.swift#climbsGoUpFromFootToTop`
- [Engine] Given every route, when its segments are listed, then each sits where its road does, climbs go up, and a classic climb's route times the way up, not back down. test `SegmentTests.swift#routesRideTheirSegmentsTheRightWay`
- [Engine] Given a steady rider over two laps, when the segment is timed, then it's timed once a lap to its length over their speed, with their average power and splits. test `segment_rules.rs#a_steady_rider_is_timed_over_the_segment`
- [Engine] Given a ride starting part-way along a segment, when it's ridden, then that pass isn't timed. test `segment_rules.rs#a_pass_started_before_the_ride_isnt_timed`
- [Engine] Given an uploaded ride on a route, when the server times its segments, then each lap's whole pass counts from the ride's distance and a pass begun before the ride doesn't. test `judge.test.ts#counts each lap's pass`
- [Engine] Given riders ahead and behind, when they finish the same pass, then your effort ranks you among them, a later finisher still joins, and an effort with ERG on is marked. test `segment_rules.rs#the_group_is_ranked_against_you_and_erg_is_flagged`
- [Engine] Given your record's splits, when you're part-way along, then the ghost says how far ahead or behind you are. test `SegmentTests.swift#theGhostSaysHowFarAheadYouAre`
- [Engine] Given a pass under way, when it's timed, then your effort keeps its elapsed time at every hundredth of the way for the ghost, 0 first and its time last. test `segment_rules.rs#your_effort_keeps_a_trace_by_the_hundredth`
- [Engine] Given an uploaded ride, when the server times its segments, then each effort carries its trace at every hundredth, which the backend keeps with the rider's best. test `judge.test.ts#keeps the route when the heights follow it`
- [Engine] Given saved rides, when the history is read, then your record is your fastest effort, from its ride, and efforts travel with the activity. test `SegmentTests.swift#personalRecordsComeFromSavedRides`
- [Engine] Given a route and a place on it, when the next segment is asked for, then it's the first start line ahead, and round a loop past the last one the first comes round again. test `RideRemoteTests.swift#theNextSegmentComesRoundALoop` (observed)
- [Engine] Given an easy workout with sprints, when routes are suggested, then the top route starts it where its sprints land on sprint segments. test `RouteSuggestionTests.swift#sprintSessionsPutTheirSprintsOnSprintSegments`

### Decided

- Each segment has a leaderboard on the server: every rider's best and the island's own riders in the times their level holds over its road, the same for every client; personal records still travel with the activities that carry them ([Segment ghost and live results](../composites/segment-ghost.md)). (confirmed by the maintainer, 2026-12-31; replaces no server-side leaderboard, 2026-12-29)
- Strava segments are dropped; Zephyr times its own ([Route import](route-import.md)). (confirmed by the maintainer, 2026-12-29)

## Evidence

Status: observed

Last reviewed: 2026-12-27

- [E1] Zwift Insider, "Sprint and KOM segments" and the Watopia route pages: sprint banners mark 200–500 m flat sprints, KOMs run foot to summit, each with a leaderboard and a personal best. https://zwiftinsider.com. Supports: the catalog's shape. Grade: practice
- [E2] Zwift Insider. A complete list of Zwift sprint segments. https://zwiftinsider.com/sprints/. Supports: sprint length; 71 sprints (reverses included) from 60 m to 750 m, most 150–500 m and clustered at 200–400 m. Grade: practice
- [E3] Garmin. Edge 1040 owner's manual, Climb categories (ClimbPro). https://www8.garmin.com/manuals/webhelp/GUID-0083D0A0-EA6E-41F0-8207-3F1498875E61/EN-US/GUID-913F9C1F-7348-4BEB-8382-6699DB1E3DE3.html. Supports: a climb averages at least 3% (over at least 500 m). Grade: practice

Disagreements and gaps: segments are a game convention, not a training model; no literature applies. The library's all-out sprints mostly last 10–20 s (5–40 s), about 150–300 m at sprint speed; Aeolia's sprints were shortened from 300–600 m to about 300 m so they end at the line, where most of Zwift's sit [E2].

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone, and stays there: a ride needs it live and offline ([Zephyr backend](../composites/backend.md); confirmed by the maintainer, 2026-12-29). Timing a ride over its segments now runs in the Rust ride engine's `sim` crate, driven by the app through `ffi`; its goldens in `ride-engine/tests/golden/sim/` are frozen, written by the Swift suites before they were deleted, and the rules' tests were ported from those suites (observed, 2026-12-30; [Ride engine](../composites/ride-engine.md)).

- `Packages/ZephyrKit/Sources/ZephyrKit/World/Segments.swift`
- `ride-engine/crates/sim/src/segments.rs`
- `engine/src/ride/segments.ts` (the server's timing of an uploaded ride; segment geometry from `engine/catalog/world.json`)
- `backend/src/segments.ts` (each rider's best per segment with its trace)
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/SegmentEffort.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RouteSuggestion.swift`
