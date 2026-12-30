# Island editor

The tool Aeolia is grown with: one edit model in ZephyrKit that changes the island's design (`aeolia.json`) and works out what each change does, driven by a CLI and an MCP server, so a person and agents edit the same file the same way; and asset commands that list, vet and render the world's smaller models. Douwe asked for it with "proper MCP/CLI integrations so you can keep on driving it" (decision 110). The Swift model stays this size: the [Ride engine](ride-engine.md) port replaces it, keeping the command names, their JSON schemas and `aeolia.json` as the contract.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Aeolia world design](aeolia-world-design.md), [Ride simulation](../engine/ride-simulation.md)<br>
**Used by:** [Aeolia world design](aeolia-world-design.md), [Island editor app](island-editor-app.md)

## Anatomy

Status: observed

### One model, two front ends

- **The edit model** (`IslandEditor`, ZephyrKit): the design as `aeolia.json` holds it, typed edits (`IslandEdit`), undo and redo, validation (`IslandValidation`) and what the design makes (`IslandPreview`): the ground, the junctions' heights, every road's line and profile, the 31 routes' lengths and climbing, the named segments. It reads and writes the file through `DesignJSON`, which keeps the key order and the original text of everything not edited, so a save changes only the lines an edit touched.
- **The CLI:** `swift run zephyr-island <command> key=value …` (or `--args '<json>'`, or `--args -` for stdin), JSON out. Edits save straight away unless `--dry-run`; undo and redo carry between runs in a journal under the temporary folder, kept only while the file is as the journal left it. Exit codes: 0 done, 1 the command failed, 2 bad usage, 3 `validate` found errors. Each design's ground grid is cached under `~/Library/Caches/zephyr-island/ground`, keyed to the tool's build.
- **The MCP server:** `zephyr-island mcp`, stdio, newline-delimited JSON-RPC 2.0. Every command is a tool (snake case), with its arguments as a JSON schema written for agents: units, ranges and enums in each description. Edits save as they're made (`--no-autosave` to hold them for `save`); `render` returns the PNG as an image content block.
- **No Mac window:** dropped with the Rust port in view. The Rust tool's `zephyr-island serve` is its window instead: the [Island editor app](island-editor-app.md), a local web page driving the same commands, with the world and the models drawn by the Ride engine (observed).

### Commands

The same table (`IslandCommand.all`) drives the CLI's `help` and MCP's `tools/list`; it's the contract the Rust port keeps.

| Kind | Commands |
| ---- | -------- |
| Junctions | add-junction, move-junction, rename-junction, set-junction-elevation, remove-junction |
| Roads | add-road, remove-road, set-road (class, radius, wiggle, grade, maxGrade, lift, reach, smoothing, patched, a new name, new ends), move-road-point, insert-road-point, remove-road-point, set-road-point (a corner's radius, a pinned height) |
| Land cover | paint-region, set-region, remove-region, move-region-point, insert-region-point, remove-region-point |
| Towns | set-town, remove-town, set-centre (the paved centre) |
| Landmarks | add-landmark, move-landmark, remove-landmark: at a point, moored, or beside a road a share of the way along it |
| Bridges | set-bridge: a climb island's bridgehead junction, foot, heading, build and name |
| Coast | move-coast-point, insert-coast-point, remove-coast-point (it keeps eight), set-coast-point (beach, cliff with its height, dyke, dune or flat): the land grows or shrinks with it (observed) |
| Flats and lakes | add-flat (ground eased to a level round a point, for a town or harbour), remove-flat, add-lake (still water at a level in a polygon), remove-lake (observed) |
| Islets | add-islet (a name and a ring of coast points of its own, each beach, cliff with its height, dyke, dune or flat), remove-islet; `list islets`. The land is the union of the coast and every islet, so an islet laid over the shore joins the island, as a causeway's strip does (observed) |
| Ridges | add-ridge (a crest line or a knoll, with how steeply its flanks fall), remove-ridge (observed) |
| Queries | summary, list, show-road, routes, profile, coast (the points round the island with their indexes), validate, diff, render |
| Session | batch (several edits, all or none), undo, redo, history, save, reload |
| Assets | assets-list, assets-show, assets-check, assets-snapshot (CLI: `assets list\|show <id>\|check [<id>]\|snapshot <id>`) |

Positions are kilometres (x east, y north from the island's centre), heights, widths and radii metres, as in `aeolia.json`. Landmarks and regions are picked by index or by a unique name.

### What the model needed

- The climb islands' bridges moved from Swift into the design (`bridges`: island, bridgehead, kind, name, foot, heading, foot elevation), so they can be re-anchored (decision 108 needs it).
- Regions carry a `weight`, their say where they overlap (1 unless set); painted land cover takes 4, so the paint rules where it's laid rather than blending half and half with the region under it.
- `ZEPHYR_AEOLIA_DESIGN=<file>` makes the world read another design, so an edited copy can be rendered by the world's own snapshot tests without touching the shipped file.

### Assets

- **What's listed:** the world's model files: the generated ones (`world/assets/generated/`: bike parts, riders, spectators, animals, boats, trees) and modelled ones (`world/assets/models/<category>/<id>.glb`, the home of decision 112's files). `<id>_mid.glb` and `<id>_far.glb` are its levels, `<id>_<word>.glb` its variants, and an optional `<id>.json` sidecar names it, the code model it replaces (`replaces: "house-2"`), whether it floats, how far its foundations reach below ground by design (`foundation`, metres), and other level or variant files. Categories: bikes, riders, spectators, animals, buildings, trees, nature, props. Riders add the app's six kit colours as variants; standing spectators clap, wave, cheer or hold a flag.
- **What's read:** each `.glb` without a renderer (`GLBModel`): triangles and vertices per level, its box in metres as its nodes place it, texture sizes and animations.
- **Checks** (`AssetChecks`, each finding with a severity and stable code): `over-triangles` and `over-vertices` per level against the category's budget (mid levels half of it, far levels 15%); `texture-too-large` and `texture-not-power-of-two`; `missing-lod` where the category is drawn far off (spectators, buildings, trees); `scale` (height outside the category's range, as a model in centimetres would be); `pivot-off-ground` (its base off y = 0; trees and rocks may sink a metre, buildings half one or as far as their sidecar's foundation, boats float) and `pivot-off-centre`; `unreadable`. Budgets are the heaviest shipped model per category with about a quarter's headroom (convention, unreviewed): bikes 120k triangles, riders 125k, spectators 8k, animals 2k, buildings 6k, trees 8k, nature and props 4k.
- **Stills:** `assets-snapshot` renders a model file in Zephyr World (`world/scenes/asset_viewer.tscn`) under the world's own light and shaders: trees in the bark and foliage shaders, spectators and animals in the life shaders (animated, in the gesture or pose asked for), riders as the world's rider body in a kit, modelled buildings and props in the world's materials as a ride dresses them ([Modelled scenery](modelled-scenery.md)), other files in their own glTF materials; its levels side by side (or one), another file beside it with `compare`, from an angle, at a time of day and in a weather, wireframe or on a plain backdrop. A code model (`house-2`) renders through the gallery (`world/scenes/gallery.tscn`) from ModelGalleryTests' models message. MCP returns the still as an image. Opened without a still to save, the viewer is a window to orbit, zoom and turn (T turntable, L levels, 1-4 time, C weather, W wireframe, B backdrop).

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
- [Mac] Given the coast, when a point is moved out to sea, added, retyped and removed, then the land grows where it moved, only cliffs keep a height, unknown kinds and points are refused and `coast` lists the points (observed). test `IslandEditorTests.swift#theCoastIsMovedReshapedAndRetyped`
- [Mac] Given a flat or a lake added, when the ground is read, then it lies at the flat's level, or under the lake's water with that level; an inside-out flat or a two-corner lake is refused and removing them gives back the file (observed). test `IslandEditorTests.swift#flatsAndLakesShapeTheGround`
- [Mac] Given open sea, when an islet is raised there, then the ground rises above the sea inside it with cliffs where it's cliffed, sea stays between it and the coast, `list islets` names it and removing it gives back the file as it was; laid over the shore as a strip, it joins the island as a causeway; a nameless, two-point, heightless-cliff, off-map or duplicate islet is refused (observed). test `IsletTests.swift#anIsletRaisesLandOutAtSeaWithSeaRoundIt`, test `IsletTests.swift#anIsletOverTheShoreJoinsTheIslandAsACauseway`, test `IsletTests.swift#anIsletNeedsANameAndAShore`
- [Mac] Given a knoll added, when the ground is built, then it rises there, a crest without heights or a flat slope is refused, and removing it leaves the file as it was (observed). test `IslandEditorTests.swift#aRidgeRaisesTheGround`
- [Mac] Given any edit, when it's spelled as a command and arguments, then it reads back as the same edit, and unknown or missing arguments are named. test `IslandEditorTests.swift#everyEditReadsBackFromItsCommandAndArguments`
- [Mac] Given the shipped island, when it's validated, then it has no errors, and the preview's roads, route lengths and profiles are the world's. test `IslandValidationTests.swift#theShippedIslandHasNoProblems`, test `IslandValidationTests.swift#thePreviewBuildsTheSameRoadsAsTheWorld`, test `IslandValidationTests.swift#routeLengthsAndClimbingMatchTheRouteLibrary`, test `IslandValidationTests.swift#aProfileFollowsTheRoadFromItsStart`
- [Mac] Given an edit that breaks the island, when it's validated, then it names the routes and segments it broke, a split network, a road out to sea, roads meeting away from a junction, a road over its grade, a flattened climb, a landmark on the road and a bridge onto land. test `IslandValidationTests.swift#removingARoadBreaksTheRoutesThatRideIt`, test `IslandValidationTests.swift#aRoadToNowhereSplitsTheNetwork`, test `IslandValidationTests.swift#aRoadOutToSeaIsCaught`, test `IslandValidationTests.swift#roadsMeetingAwayFromAJunctionAreCaught`, test `IslandValidationTests.swift#aSteepRoadIsCaught`, test `IslandValidationTests.swift#aFlattenedClimbIsCaught`, test `IslandValidationTests.swift#aLandmarkOnTheRoadIsCaught`, test `IslandValidationTests.swift#aBridgeFromNowhereOrOntoLandIsCaught`
- [Mac] Given an edit made, when it answers, then it lists the errors left, the issues it added or fixed and the routes whose length or climbing it changed. test `IslandValidationTests.swift#anEditReportsWhatItChanged`
- [Mac] Given edited JSON, when it's written, then short arrays and objects sit on a line, point lists wrap within 120 columns and longer objects take a member a line. test `DesignJSONTests.swift`
- [Mac] Given the CLI, when a bend is moved, a lane added and a landmark placed, then the file changes by exactly the golden diff and each reply matches its golden. test `IslandCLITests.swift#aScriptedChangeSavesTheExpectedLines`
- [Mac] Given the CLI, when edits are undone and redone in later runs, tried as a dry run, given as JSON or key=value, or fail, then the file and exit code follow. test `IslandCLITests.swift#undoAndRedoWorkBetweenRuns`, test `IslandCLITests.swift#aDryRunSavesNothing`, test `IslandCLITests.swift#argumentsComeAsJSONOrKeyValues`, test `IslandCLITests.swift#failuresSayWhyAndExitNonZero`
- [Mac] Given the CLI's queries, when routes, a road, a profile and a render are asked for, then each answers, the render as a PNG. test `IslandCLITests.swift#queriesAnswerAndRenderDrawsAPNG`, test `IslandCLITests.swift#helpListsEveryCommandWithItsSchema`
- [Mac] Given a model file, when it's read, then its triangles, vertices, box as its nodes place it, textures' sizes and animations are found, and a file that isn't glTF is refused. test `WorldAssetTests.swift#aModelFileIsReadForCountsBoundsAndTextures`
- [Mac] Given model files beside each other, when they're listed, then `_mid` and `_far` files are levels, other suffixes variants, the sidecar names it and what it replaces, and generated files fall into their categories. test `WorldAssetTests.swift#filesGatherTheirLevelsVariantsAndSidecar`, test `WorldAssetTests.swift#generatedFilesFallIntoTheirCategories`
- [Mac] Given a model over its budget, with big or odd textures, without a far level, at the wrong scale or off its pivot, when it's checked, then each is named; trees may sink and boats float. test `WorldAssetTests.swift#checksFlagBudgetsTexturesAndMissingLevels`, test `WorldAssetTests.swift#checksFlagScaleAndPivot`
- [Mac] Given a still asked for, when the viewer's spec is written, then it names each level's file and the variant's. test `WorldAssetTests.swift#theViewerSpecNamesEachLevelAndVariant`; the stills themselves checked by eye (Godot isn't run in tests)
- [Mac] Given the CLI and MCP, when assets are listed, shown and checked, then they answer, a failing check exits 3 and MCP lists the four asset tools. test `IslandAssetCommandTests.swift#theCLIListsShowsAndChecksAssets`, test `IslandAssetCommandTests.swift#anAgentVetsAModelOverMCP`
- [Mac] Given the MCP server, when an agent initializes, lists the tools and calls edits, queries, render and undo, then each answers, errors come back as tool errors, and the edits are saved in the file. test `IslandMCPTests.swift#anAgentEditsTheIslandOverMCP`

## Interactions

Status: observed

- [Mac] Given an agent or person, when they drive the island, then it's through the CLI or MCP commands, or the [Island editor app](island-editor-app.md)'s page posting the same commands (observed). test `IslandMCPTests.swift#anAgentEditsTheIslandOverMCP`, test `serve.rs#commands_answer_as_the_cli_does`

## Platform notes

Status: observed

- **iPhone:** no editor; the iPhone reads the island the editor saves.
- **Web:** a developer tool on the Mac; the Rust tool serves the [Island editor app](island-editor-app.md) to a browser on the same Mac, not from Zephyr for web.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | model, CLI, MCP and asset commands built; no window in Swift (the Rust port replaces the model and serves the [Island editor app](island-editor-app.md)) |
| iPhone | Not applicable | a Mac developer tool |
| Web | Not applicable | a Mac developer tool; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- The asset budgets are conventions from today's models; should they come from a frame-time budget once 112's files land? Owner: Douwe.
- The coast and ridge commands came with decision 108's bigger island, flats, lakes and islets with the west's reshaping; should river and canal edits follow? Owner: Douwe.

## Implementations

- Model: `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEditor.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEditor+Apply.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEditor+Lookup.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEdit.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandEdit+Args.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandCommands.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandValidation.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandPreview.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/IslandQueries.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Editing/DesignJSON.swift`
- CLI and MCP: `Packages/ZephyrKit/Sources/ZephyrIsland/IslandCLI.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/IslandTool.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/MCPServer.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/IslandRenderer.swift`, `Packages/ZephyrKit/Sources/zephyr-island/main.swift`
- Assets: `Packages/ZephyrKit/Sources/ZephyrKit/World/Assets/GLBModel.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Assets/WorldAsset.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Assets/AssetCatalog.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Assets/AssetChecks.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/World/Assets/AssetViewerSpec.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/AssetTool.swift`, `Packages/ZephyrKit/Sources/ZephyrIsland/AssetSnapshot.swift`, `world/scripts/asset_viewer.gd`, `world/scripts/asset_dressing.gd`, `world/scenes/asset_viewer.tscn`
- Tests: `Packages/ZephyrKit/Tests/ZephyrKitTests/WorldAssetTests.swift`, `Packages/ZephyrKit/Tests/ZephyrIslandTests/IslandAssetCommandTests.swift`, `Packages/ZephyrKit/Tests/ZephyrKitTests/IslandEditorTests.swift`, `Packages/ZephyrKit/Tests/ZephyrKitTests/IslandValidationTests.swift`, `Packages/ZephyrKit/Tests/ZephyrKitTests/DesignJSONTests.swift`, `Packages/ZephyrKit/Tests/ZephyrIslandTests/IslandCLITests.swift`, `Packages/ZephyrKit/Tests/ZephyrIslandTests/IslandMCPTests.swift`
