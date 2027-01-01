# Island editor app

The island editor with a window: a local web app that `zephyr-island serve` opens in a browser, where Aeolia's design is edited on its map, its modelled world flown over and ridden in 3D, and every model of the world looked at one by one. The maintainer asked for a level editor with "actual functionality so I can see all of our models and the modelled world". It drives the same command table as the [Island editor](island-editor.md)'s CLI and MCP server, and draws in 3D with the [Ride engine](ride-engine.md)'s renderer in WebAssembly.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Island editor](island-editor.md), [Ride engine](ride-engine.md), [Aeolia world design](aeolia-world-design.md), [Model gallery](model-gallery.md)<br>
**Used by:** none


The World view becomes where the island is edited (picking, moving, adding and deleting models, road points, junction pieces, painting): see [Island level](island-level.md).

## Anatomy

Status: observed

### The server

- `zephyr-island serve [--design <file>] [--port <n>] [--open] [--no-autosave]` (`scripts/zephyr-island serve`, or from `ride-engine/`, `cargo run --release -p island -- serve`; listed in `zephyr-island help`) opens the design as the CLI does and serves the editor on `http://127.0.0.1:<port>/` (8790 unless set; loopback only). It prints the address; `--open` opens it in the default browser.
- **Commands:** `POST /api/run` takes `{command, args}` and answers exactly what the CLI prints for that command, through the same `Tool`: edits save at once (unless `--no-autosave`), undo and redo stay in memory as in the MCP server, and `GET /api/tools` lists the commands as MCP's `tools/list` does. The editor's every change is one of these commands; it has no edits of its own.
- **Design:** `GET /api/design` answers the document as `aeolia.json` holds it, its revision, whether it's edited and can undo or redo, and the summary's issues. A change to the file on disk (the CLI or an agent's MCP server editing the same design) is reloaded on the next poll, as `reload` does.
- **Map:** `GET /api/map.png?center=x,y&span=km&size=px&highlight=id` is the `render` command's PNG, its view box in the `X-View` header.
- **World:** the `meshes` crate builds the modelled world from the open design in the server, in parallel, and streams it as WorldLink: `GET /api/world/base` (hello, every scenery model, the land cover), `POST /api/world/tiles` (`{x, y, have, rebuild}` in map metres: the tiles wanted there that the page doesn't have, nearest level first, and a `TileRemove` for each it has that's no longer wanted) and `GET /api/world/route?id=` (a route as the engine rides it, with a rider for the ride). The world is rebuilt from the document whenever its revision changes.
- **Placed models:** instance edits go through `/api/run` like the rest; each answers with the near tiles it touched (`tiles`), and the page refetches only those and the 1 and 4 km tiles over them (their far twins); `GET /api/world/tiles` builds tiles from the edited level (with the records applied where it's still generated). `GET /api/design` adds `instancesRevision` (a change from another process rebuilds the view) and undo and redo across both histories. `GET /api/instances/models` lists what can be placed: each model file standing in for a kind and variant, and the world's trees, plants and animals (observed).
- **Models:** `GET /api/models` lists every model: the model files the asset catalogue finds (the world builds no model in code since the 2026-12-30 move to asset files; observed) (generated ones under `world/assets/generated/`, modelled ones under `world/assets/models/<category>/` with their `_mid` and `_far` levels and sidecar), each with `assets-check`'s findings. `GET /api/models/stream?id=` is a WorldLink stream standing the model's levels (or variants) side by side against the sky, with no ground and the hello's open sea removed, so a model centred on its origin (a crank, a wheel) shows whole and unmirrored (observed), and `GET /api/models/info?id=` their counts, sizes and findings.
- **Files:** the page from `ride-engine/editor/`, the engine's WebAssembly from `ride-engine/web/pkg/` (`ride-engine/web/build.sh`), and Zephyr World's assets from `world/assets/` to dress the world.

### The page

- **Top bar:** the design's file name, Edited or Saved, Undo and Redo (with the edit they'd undo or redo as their tooltip), the issue count (errors red, warnings amber; it opens the issues), and three views: Map, World and Models.
- **Map:** the design's `render` filling the view, with what can be picked drawn over it: junctions, each road's line through its corners, regions' outlines and landmarks. Scroll zooms round the pointer, drag pans, and the picture is re-rendered sharp for the view once it settles. A tool strip picks Select, Add junction, Add landmark or Paint region. Beside it a sidebar lists junctions, roads, regions, landmarks and routes (a filter on top); a route picked is highlighted on the map.
- **Properties:** what's selected, its fields as the design holds them, and the commands that apply to it as forms built from their schemas (a road: set-road, set-road-point for the corner picked, insert and remove points, show-road, profile, remove-road; a junction: rename, set elevation, set-town, set-centre, add a road from it, remove; a region: set-region, remove; a landmark: move, remove). Running a command shows its answer: the errors it left, the issues it added or fixed and the routes it changed. A command bar runs any command of the table with its form.
- **Issues:** validate's problems with their severity, code and message; picking one selects what it names.
- **World:** the modelled world in the Ride engine's renderer (WebGPU, WebGL2 where there's none), round a point on the ground. While it loads, the status line counts the model files coming in (six at a time, each tried again on a dropped connection; one that won't load is left out with a toast), then says the world is building; a request that still fails names itself in the status line with a Retry that picks up where it stopped, and the small map stays hidden until it has loaded (observed). Once loaded: drag turns, right-drag or shift-drag pans, scroll flies in and out from street level to the whole island, WASD moves. A small map in the corner shows where the view is and jumps there on a click; "Show in 3D" on the map does the same from any point. Routes ride along: the route's line streams in as the rider goes, at a power set on a slider, in the ride's cameras. After an edit the world rebuilds the tiles round the view.
- **Editing in the World view (observed):** a click picks the model under the pointer (the renderer's ray test against each placement's box, then the ground); the renderer draws its box and a gizmo over the frame (arrows east and north, a ring to turn, a post to scale; the centre moves freely), and a panel beside it shows the model, id, variant, source, locked and where it stands, with yaw and scale fields and Duplicate, Lock and Delete. Dragging shows the box where it would go and makes one command on release; Alt snaps the turn to 15°. Delete or Backspace removes, ⌘D duplicates, Esc deselects. Place models opens a palette: a model dragged onto the ground, or picked and then a click on the ground, is placed there; Models' Place in the world does the same for a model file. A baked model's first edit gives it a hand-placed id, and the selection follows it. A click on a road near a junction (within 30 m) shows the junction's panel instead: its name, id, arms and piece, and a picker of the piece types that fit (`auto` names the pick's own); picking one runs `set-junction-piece` and the junction's tiles come back rebuilt with it.
- **Models:** the catalogue grouped by where models come from (generated, modelled) and category, with a search; each row has its triangle count and the check's verdict. The picked model stands in the Ride engine's renderer with its levels side by side (or one level), labelled with triangles and vertices, to orbit and zoom, with its levels, size, budget, variants and findings beside it.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Loading | the views' frames with a progress line while the engine and the world stream in |
| Saved | the design as on disk; Undo off until an edit |
| Edited | Edited in the top bar (with `--no-autosave` until saved), Undo on |
| Problems | the issue count in red or amber; the issues list |
| Command failed | the command's error under its form; the design unchanged |
| Rebuilding | the world's status line counts the tiles coming in after an edit |
| No WebGPU or WebGL2 | the World and Models views say the browser can't draw them; the Map still edits |
| World failed to load | "Couldn't load the world:" with the request that failed and why, and Retry (observed) |
| Tiles failed | the status line says the tiles failed and is retrying, and asks again two seconds later; what arrived whole stays (observed) |
| Server gone | a banner that the server stopped, with how to start it |

## Rules

Status: observed

- [Mac] Given the server, when a command is posted, then it answers exactly as the CLI's `Tool` does for it, saves the edit to the design and undo steps it back. test `serve.rs#commands_answer_as_the_cli_does`
- [Mac] Given the server, when the tools are asked for, then they're MCP's list, so the page's forms are built from the same schemas. test `serve.rs#the_tools_are_the_command_table`
- [Mac] Given a point on the island, when its tiles are asked for, then the wanted tiles the page doesn't have stream in as WorldLink, and those it has that aren't wanted any more are removed. test `serve.rs#tiles_stream_round_a_point`
- [Mac] Given an edit, when the world is asked for again, then it's rebuilt from the edited design. test `serve.rs#an_edit_rebuilds_the_world`
- [Mac] Given an instance edit posted, when the page asks for the tiles it lacks, then only the touched tile comes again, built with the edit, and the design's undo names it (observed). test `serve.rs#an_instance_edit_rebuilds_only_its_tile`
- [Mac] Given the catalogue, when it's listed, then every model file is there with its triangle counts and the asset check's findings, and none is built in code. test `serve.rs#every_model_is_catalogued`
- [Mac] Given a model file, when it's streamed, then each level stands side by side in WorldLink the engine reads, with its own colours. test `serve.rs#a_model_streams_its_levels`
- [Mac] Given the map, when it's drawn, then it's the render command's PNG with its view box. test `serve.rs#the_map_is_the_render_command`
- [Mac] Given the design changed on disk, when the page polls, then the server reloads it. test `serve.rs#a_change_on_disk_is_reloaded`
- [Mac] Given a request for a file outside the editor's folders, when it's asked for, then it's refused. test `serve.rs#files_stay_inside_their_folders`
- [Web] Given the page in a browser, when it opens each view, then the map, the world and a model draw. no coverage: checked by eye in a browser (screenshots under the agent's scratch folder)
- [Web] Given requests failing as the World view loads, when one drops, then it's tried again, a model file that won't load is left out, and a step that still fails names itself with Retry, never "can't draw" (observed). no coverage: checked in a browser with a tenth of requests failed on purpose, and the base refused until Retry
- [Web] Given a WorldLink response cut short, when it's fed to the engine, then only whole messages reach it, so the next stream isn't garbled (observed). no coverage: `MessageFramer` checked against every chunking of a sample stream in node
- [Web] Given the Map view, when the island's picture first arrives, then the view fits its real box (the isles off the west included) unless it was panned or zoomed; a hidden map fits once it shows (observed). no coverage: checked in a browser

## Interactions

Status: observed

- [Web] Given the map, when a junction, road corner, region corner or point landmark is dragged, then it's moved with move-junction, move-road-point, move-region-point or move-landmark on release, and the map redraws. no coverage: checked by eye in a browser
- [Web] Given a road selected, when its line is double-clicked, then a corner is inserted there; alt-clicking a corner removes it. no coverage: checked by eye in a browser
- [Web] Given the Add junction, Add landmark or Paint region tool, when the map is clicked, then the command's form opens with the point filled in (Paint region: click the corners, then Finish). no coverage: checked by eye in a browser
- [Web] Given ⌘Z or ⇧⌘Z, when pressed outside a text field, then the design undoes or redoes. no coverage: checked by eye in a browser
- [Web] Given the world, when a route is ridden, then the rider rides it at the slider's power and the tiles follow. no coverage: checked by eye in a browser
- [Web] Given the world, when Whole island is pressed or the camera flies out past 1.5 km, then the ride's haze thins with the distance (the renderer's `air_scale`) so the island shows from high up; riding keeps the ride's air. no coverage: checked by eye in a browser
- [Web] Given the World view, when a model is clicked, then its box and the gizmo draw over it and its properties show; dragging the gizmo moves, turns or scales it with one command on release, and the touched tile comes back rebuilt (observed). no coverage: checked in a browser on WebGPU and WebGL2
- [Web] Given the palette, when a model is dropped on the ground or picked and the ground clicked, then add-instance places it there and selects it (observed). no coverage: checked in a browser
- [Web] Given a click on a road by a junction, when another piece is picked in its panel, then set-junction-piece names it and the junction's tiles come back rebuilt with it; undo and redo update the panel, and a ride starting closes it (observed). test `level_edits.rs#a_junction_piece_is_named_rebuilt_and_undone`; the panel checked in a browser
- [Web] Given a model picked, when a level is chosen, then only that level stands; All shows them side by side. no coverage: checked by eye in a browser
- [Web] Given a trackpad pinch or a wheel scrolling by lines, when the Map or World zooms, then it zooms at the pace of a pixel scroll (observed). no coverage: checked in a browser

## Platform notes

Status: observed

- **Web:** the editor is a web page because the Ride engine already draws in a browser; it's served from the Mac by the CLI, not from zephyr.houwert.dev, and isn't part of Zephyr for web.
- **Mac:** no native window; the browser is the window (the island editor's "no Mac window" stands for the app itself).
- **iPhone:** no editor.

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Leads | the server: commands, map, world and model streams |
| iPhone | Not applicable | a Mac developer tool |
| iPad | Not applicable | a Mac developer tool |
| Web | Leads | the page: map editing, the world in 3D with its models picked, moved, turned, scaled, placed and deleted, and the model catalogue, drawn by the Ride engine in WebAssembly |

## Open questions

- Coast and ridge edits are in the command table (CLI and MCP), but the map shows the coast without dragging it. Owner: the maintainer.
- Model files show in their own glTF colours (a colour per material or vertex-colour group), not Zephyr World's foliage, bark and life shaders; should the catalogue use the world's dressing for trees and spectators? Owner: the maintainer.
- Should the editor also run in the Mac app (a Develop menu window hosting the same page), or stay a browser tab? Owner: the maintainer.

## Implementations

- Server: `ride-engine/crates/island/src/serve/` (HTTP, the API, the world and model streams), `ride-engine/crates/island/src/cli.rs` (`serve`)
- Page: `ride-engine/editor/` (map, properties, world and models views; `place.js` edits placed models), `ride-engine/crates/web/src/editor.rs` (the engine's free camera and reset for the editor), `ride-engine/crates/web/src/picking.rs` (picking and the editor's lines)
- Tests: `ride-engine/crates/island/tests/serve.rs`
