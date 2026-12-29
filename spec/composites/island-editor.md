# Island editor

The tool Aeolia is grown with: one edit model in ZephyrKit that changes the island's design (`aeolia.json`) and works out what each change does, driven by a Mac window, a CLI and an MCP server, so a person and agents edit the same file the same way. Douwe asked for it with "proper MCP/CLI integrations so you can keep on driving it" (decision 110).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia world design](aeolia-world-design.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Aeolia world design](aeolia-world-design.md)

## Anatomy

Status: observed

### One model, three front ends

- **The edit model** (`IslandEditor`, ZephyrKit): the design as `aeolia.json` holds it, typed edits (`IslandEdit`), undo and redo, validation (`IslandValidation`) and what the design makes (`IslandPreview`): the ground, the junctions' heights, every road's line and profile, the 26 routes' lengths and climbing, the named segments. It reads and writes the file through `DesignJSON`, which keeps the key order and the original text of everything not edited, so a save changes only the lines an edit touched.
- **The CLI:** `swift run zephyr-island <command> key=value …` (or `--args '<json>'`, or `--args -` for stdin), JSON out. Edits save straight away unless `--dry-run`; undo and redo carry between runs in a journal under the temporary folder, kept only while the file is as the journal left it. Exit codes: 0 done, 1 the command failed, 2 bad usage, 3 `validate` found errors. Each design's ground grid is cached under `~/Library/Caches/zephyr-island/ground`, keyed to the tool's build.
- **The MCP server:** `zephyr-island mcp`, stdio, newline-delimited JSON-RPC 2.0. Every command is a tool (snake case), with its arguments as a JSON schema written for agents: units, ranges and enums in each description. Edits save as they're made (`--no-autosave` to hold them for `save`); `render` returns the PNG as an image content block.
- **The Mac window:** see Interactions; behind the Island Editor item in the app's Develop menu and `-ZephyrIslandEditor YES`.

### Commands

The same table (`IslandCommand.all`) drives the CLI's `help`, MCP's `tools/list` and the window's actions.

| Kind | Commands |
| ---- | -------- |
| Junctions | add-junction, move-junction, rename-junction, set-junction-elevation, remove-junction |
| Roads | add-road, remove-road, set-road (class, radius, wiggle, grade, maxGrade, lift, reach, smoothing, patched, a new name, new ends), move-road-point, insert-road-point, remove-road-point, set-road-point (a corner's radius, a pinned height) |
| Land cover | paint-region, set-region, remove-region, move-region-point, insert-region-point, remove-region-point |
| Towns | set-town, remove-town, set-centre (the paved centre) |
| Landmarks | add-landmark, move-landmark, remove-landmark: at a point, moored, or beside a road a share of the way along it |
| Bridges | set-bridge: a climb island's bridgehead junction, foot, heading, build and name |
| Queries | summary, list, show-road, routes, profile, validate, diff, render |
| Session | batch (several edits, all or none), undo, redo, history, save, reload |

Positions are kilometres (x east, y north from the island's centre), heights, widths and radii metres, as in `aeolia.json`. Landmarks and regions are picked by index or by a unique name.

### What the model needed

- The climb islands' bridges moved from Swift into the design (`bridges`: island, bridgehead, kind, name, foot, heading, foot elevation), so they can be re-anchored (decision 108 needs it).
- Regions carry a `weight`, their say where they overlap (1 unless set); painted land cover takes 4, so the paint rules where it's laid rather than blending half and half with the region under it.
- `ZEPHYR_AEOLIA_DESIGN=<file>` makes the world read another design, so an edited copy can be rendered by the world's own snapshot tests without touching the shipped file.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Unedited | the design as opened; save writes it back byte for byte |
| Edited | the changed lines only; undo steps back through each edit |
| Problems | each issue with its severity, a stable code (`route-broken`, `road-too-steep`, `roads-cross`, …), what it's about and a sentence on why |

## Rules

Status: observed

- [Mac] Given the design opened and saved with no edits, when it's written, then it's the same file byte for byte. test `IslandEditorTests.swift#anUneditedDesignSavesExactlyAsItWasWritten`
- [Mac] Given a road point moved, when the design is saved, then only that line of the file changes and the built road passes the new point. test `IslandEditorTests.swift#movingARoadPointChangesOnlyThatLineAndTheRoadFollows`
- [Mac] Given edits made, when undo and redo are used, then the design steps back and forth through them, and a new edit clears redo. test `IslandEditorTests.swift#undoAndRedoStepThroughTheEdits`
- [Mac] Given an edit that can't be made (an unknown road, a point off the map, a batch with a bad step), when it's tried, then the design stays as it was and the error says why. test `IslandEditorTests.swift#aFailedEditLeavesTheDesignAsItWas`
- [Mac] Given junctions, when they're added, moved, pinned and removed, then ids stay unique and lowercase and a junction a road still uses can't be removed. test `IslandEditorTests.swift#junctionsAreAddedMovedPinnedAndRemoved`
- [Mac] Given roads, when they're added, reshaped point by point and removed, then the file keeps its layout (name and class first) and roads that follow the coast or a river have no points to move. test `IslandEditorTests.swift#roadsAreAddedReshapedAndRemoved`
- [Mac] Given a road renamed, when it's saved, then the landmarks and streets by it follow, and walls stay at 14% at most. test `IslandEditorTests.swift#renamingARoadTakesItsLandmarksAndStreets`
- [Mac] Given land cover painted, when it's laid, then unset ground settings come from the region under it, and its corners can be moved, added and removed down to three. test `IslandEditorTests.swift#landCoverIsPaintedAndReshaped`
- [Mac] Given land cover painted over a region, when the ground is built, then the paint's biome rules there. test `IslandEditorTests.swift#aPaintedRegionChangesTheGround`
- [Mac] Given towns, landmarks and bridges, when they're placed, moved and removed, then the design holds them and a landmark name shared by several must be picked by index. test `IslandEditorTests.swift#townsAndCentresArePlacedAtJunctions`, test `IslandEditorTests.swift#landmarksArePlacedMovedAndRemoved`, test `IslandEditorTests.swift#aBridgeIsReAnchored`, test `IslandEditorTests.swift#theShippedBridgesAreTheOnesTheWorldBuilds`
- [Mac] Given any edit, when it's spelled as a command and arguments, then it reads back as the same edit, and unknown or missing arguments are named. test `IslandEditorTests.swift#everyEditReadsBackFromItsCommandAndArguments`
- [Mac] Given the shipped island, when it's validated, then it has no errors, and the preview's roads, route lengths and profiles are the world's. test `IslandValidationTests.swift#theShippedIslandHasNoProblems`, test `IslandValidationTests.swift#thePreviewBuildsTheSameRoadsAsTheWorld`, test `IslandValidationTests.swift#routeLengthsAndClimbingMatchTheRouteLibrary`, test `IslandValidationTests.swift#aProfileFollowsTheRoadFromItsStart`
- [Mac] Given an edit that breaks the island, when it's validated, then it names the routes and segments it broke, a split network, a road out to sea, roads meeting away from a junction, a road over its grade, a flattened climb, a landmark on the road and a bridge onto land. test `IslandValidationTests.swift#removingARoadBreaksTheRoutesThatRideIt`, test `IslandValidationTests.swift#aRoadToNowhereSplitsTheNetwork`, test `IslandValidationTests.swift#aRoadOutToSeaIsCaught`, test `IslandValidationTests.swift#roadsMeetingAwayFromAJunctionAreCaught`, test `IslandValidationTests.swift#aSteepRoadIsCaught`, test `IslandValidationTests.swift#aFlattenedClimbIsCaught`, test `IslandValidationTests.swift#aLandmarkOnTheRoadIsCaught`, test `IslandValidationTests.swift#aBridgeFromNowhereOrOntoLandIsCaught`
- [Mac] Given an edit made, when it answers, then it lists the errors left, the issues it added or fixed and the routes whose length or climbing it changed. test `IslandValidationTests.swift#anEditReportsWhatItChanged`
- [Mac] Given edited JSON, when it's written, then short arrays and objects sit on a line, point lists wrap within 120 columns and longer objects take a member a line. test `DesignJSONTests.swift`
- [Mac] Given the CLI, when a bend is moved, a lane added and a landmark placed, then the file changes by exactly the golden diff and each reply matches its golden. test `IslandCLITests.swift#aScriptedChangeSavesTheExpectedLines`
- [Mac] Given the CLI, when edits are undone and redone in later runs, tried as a dry run, given as JSON or key=value, or fail, then the file and exit code follow. test `IslandCLITests.swift#undoAndRedoWorkBetweenRuns`, test `IslandCLITests.swift#aDryRunSavesNothing`, test `IslandCLITests.swift#argumentsComeAsJSONOrKeyValues`, test `IslandCLITests.swift#failuresSayWhyAndExitNonZero`
- [Mac] Given the CLI's queries, when routes, a road, a profile and a render are asked for, then each answers, the render as a PNG. test `IslandCLITests.swift#queriesAnswerAndRenderDrawsAPNG`, test `IslandCLITests.swift#helpListsEveryCommandWithItsSchema`
- [Mac] Given the MCP server, when an agent initializes, lists the tools and calls edits, queries, render and undo, then each answers, errors come back as tool errors, and the edits are saved in the file. test `IslandMCPTests.swift#anAgentEditsTheIslandOverMCP`

## Interactions

Status: observed

- [Mac] Given the Island Editor window, when it opens, then the island shows with its roads, junctions, landmarks and regions, a tool bar of tools, the selected road's profile and every route's length. no coverage: the window is the next commit

## Platform notes

Status: observed

- **iPhone:** no editor; the iPhone reads the island the editor saves.
- **Web:** no editor; a developer tool on the Mac.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | model, CLI and MCP built; the window comes next |
| iPhone | Not applicable | a Mac developer tool |
| Web | Not applicable | a Mac developer tool; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- Should the CLI and MCP server grow a `move-coast-point` and ridge, river and flat edits, for decision 108's bigger island? Owner: Douwe.

## Implementations

- Model: `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEditor.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEditor+Apply.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEditor+Lookup.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEdit.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEdit+Args.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandCommands.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandValidation.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandPreview.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandQueries.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/DesignJSON.swift`
- CLI and MCP: `Packages/ZephyrKit/Sources/ZephyrIsland/IslandCLI.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/IslandTool.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/MCPServer.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/IslandRenderer.swift`, `Packages/ZephyrKit/Sources/zephyr-island/main.swift`
- Tests: `Packages/ZephyrKit/Tests/ZephyrKitTests/IslandEditorTests.swift`, `Packages/ZephyrKit/Tests/ZephyrKitTests/IslandValidationTests.swift`, `Packages/ZephyrKit/Tests/ZephyrKitTests/DesignJSONTests.swift`, `Packages/ZephyrKit/Tests/ZephyrIslandTests/IslandCLITests.swift`, `Packages/ZephyrKit/Tests/ZephyrIslandTests/IslandMCPTests.swift`
