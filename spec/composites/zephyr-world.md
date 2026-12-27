# Zephyr World

The renderer behind [Zephyr Ride](zephyr-ride.md) on the Mac: Aeolia drawn by the Godot engine in a full-screen window of its own, with the ride's HUD floating over it. Zephyr launches it when a ride starts and drives it over the local machine; the island, the routes and the ride itself stay in Zephyr.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr Ride](zephyr-ride.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

1. **Zephyr World**, a helper app shipped inside Zephyr.app (built with Godot, MIT licensed). It has no menus or settings of its own and quits when the ride ends or Zephyr quits.
2. **The island stream:** Zephyr keeps generating Aeolia and streams it as it rides: its scenery models once, then each terrain tile with its stretch of road and the placements of the trees, shrubs, rocks, houses, lamp posts, walls and landmarks on it (kind, variant and transform), and drops tiles left behind. The renderer draws the app's terrain and road meshes with its own materials, swaps its own models in for the kinds it has them for (broadleaf trees, poplars, conifers dressed in photographed fir sprays, shrubs, rocks), scaled to the app's, and draws the app's models for the rest. Ground cover it streams itself round the rider in 16 m chunks, the same every ride: dense cards of photoscanned meadow, tall grass, wildflowers and weeds (an atlas rendered in Blender from Poly Haven's plants) out to about 100 m (thinning past 40 m to fewer, wider cards), real grass clumps close in, shrubs along the road and field edges and the odd mossy stone out to about 260 m, woods and lone trees on the open slopes out to about 700 m (conifers taking over with height), trees past about 70 m giving way to impostors the renderer bakes from its own models at start (two crossed cards, lit as the trees are), each tree by its own distance, crossing over in a dithered band that TAA blends, whose cards also cast the nearer trees' shadows, and each polder parcel's own crop, matching the parcels the ground is painted with, kept out of the water-filled ditches round each parcel that mirror the sky. Pastures are fenced along their ditches with weathered posts and wire, and half the hay parcels have a row of wrapped silage bales.
3. **The ride link:** Zephyr sends each rider and bike once, piece by piece (body and frame, wheels, cranks, thighs, shins, shoes) with how each part is painted and which part of the kit it is; then each frame the camera (transform and field of view) and every piece's transform, so the renderer poses the riders exactly as the built-in world does; the renderer sends back the keys pressed in its window. Binary messages (type, length, payload), the same ones a recording holds. Over localhost only.
4. **What it draws**, aiming at the look of a broadcast race in late afternoon:
   - **Light:** a low sun with soft, long shadows; a photographed sky (Poly Haven HDRI) lighting everything it doesn't; real-time global illumination, screen-space ambient occlusion and indirect light; bloom on the brightest highlights only (sunlit kit and helmets stay crisp against the scenery, no halo), filmic tonemapping, a gentle grade, haze in the distance and a thin volumetric air that catches the sun in shafts through the trees.
   - **Assets:** photoscanned and modelled assets with full physically based materials (colour, normal, roughness, ambient occlusion): trees, shrubs, grass, flowers, rocks and buildings from Poly Haven (CC0), simplified for real time by scripts in Blender, their textures mipmapped and block-compressed for the GPU (the grass atlas never blurs past its third mip, so far meadows keep their blades). Nothing is recreated from another game.
   - **Road surfaces:** the app's road mesh carries each vertex's surface in its uv (`RoadProfile.packedU`); the road shader draws asphalt as before and the other surfaces from Poly Haven photographs: granite setts (`cobblestone_floor_001`), clay klinkers (`brick_pavement`), a dusty trail toned to pale limestone for gravel (`rocky_trail_02`), weathered planks across the boardwalk (`weathered_planks`), and chip seal over the asphalt for rough stretches; setts, klinkers, gravel and planks stand out by parallax occlusion from their height maps within 24 m of the camera (6–16 steps by viewing angle), flat beyond.
   - **Riders and bikes:** each rider is one of four real human bodies (MakeHuman, CC0), athletic adults as the peloton is: a lean climber, a tall rouleur, a woman and a compact sprinter, posed on the app's bike sized to their legs (the climber on a 56 cm road frame: 39 cm reach, 57 cm stack, sit bones on the saddle; the rouleur on a 59, the woman and the sprinter on 54s) in the position race photos show: each body leans until its arms reach the hoods at 78% of their length, elbows bent near a right angle (the pelvis tipped forward on the saddle carrying half the lean, the glutes carried by the pelvis rather than the thighs, the back one long rounded line, shoulders shrugged, the head tucked in front of them with the eyes looking up the road from under the helmet, each palm resting on top of its hood, turned down and in, the fingers wrapped round the hood's front and the thumb round its inside), skinned so its knees and ankles bend with the app's legs every frame. It wears the app's kit by region (jersey with a collar and back band, sleeve grippers, bibs, fingerless gloves, socks), its lycra creased where the body bends (belly, hip crease, behind the knee; the bent back stretched smooth), printed with one of six kit designs (panels, sash, hoop, fade, chevron, yoke) under invented sponsor names lettered in a condensed type on the chest, sleeves, flanks and back, reading the right way round on every side, with contrasting cuffs and tall socks, photographed skin chosen and tinted to the rider's skin tone (a kit colour too close to it gives way, so the kit never reads as bare skin) with pores close up, the grooves between muscles shaded from the body's own shape, light glowing through the ears and nose, and pale bands where sleeves, shorts and socks ride up; each face its own, lean and angular (MakeHuman's targets: hollow cheeks, a square jaw, high cheekbones), lips a little parted and eyes narrowed against the wind, the lips redder and glossier, stubble from none to a few days' along the men's jaws in their hair's colour, and eyebrows of their own (fine, arched, bushy), hair under the helmet (MakeHuman's hair cards, tinted in natural colours from dark brown and auburn to blond and black: a crew cut, a longer crop and a tousled one showing at the nape, round the ears and through the vents, and a low ponytail out the back for the woman, laid down the back and swinging across it with the pedal stroke, wider out of the saddle; tucked under the helmet's foam wherever it would show through), a helmet built round its own skull (a foam-thick shell with a clean rim from brow to occiput, a short tail, long vent ports and Y-straps to a chin buckle; colours vary) and wraparound glasses fitted to its eyes (a mirrored lens in varied tints, notched over the nose, on a white or black frame with arms to the ears); kit edges across the limbs (sleeve ends, grippers, sock tops) are clean rings. The bikes are modelled in Blender on the app's geometry (`world/tools/make_bike.py`) and replace the app's: a carbon aero frame fused from tube sections into one moulded shell, painted in the rider's frame colour fading to a second tone at the back with the maker's name lettered along the down and top tubes, a one-piece carbon bar and stem with taped drops and hoods, a shaped saddle on an aero post, 50 mm carbon rims and tyres with lettered sidewalls on 28 mm tyres (some tan-walled), 24 bladed spokes, disc rotors and calipers, 52/36 rings, a cassette, both derailleurs and a chain, and a pedal under each shoe's cleat, simplified with distance (generated levels of detail) so the far bikes and their shadows stay cheap; wheels and cranks turn with the app's. Road shoes from the same script replace the app's: a carbon sole with heel and toe bumpers, an upper open at the ankle with a perforated toe box, a dial on the instep and a strap across the forefoot in the kit's accent. The rest is the app's, each part painted by what it's made of: knitted jersey and lycra weave, skin that light passes into, rubber, lacquered frames and helmets.
5. **The HUD:** Zephyr's own ride overlay (numbers, profile, junction card, controls), in a floating panel over the renderer's window.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Starting | Zephyr's ride screen with a loading state until the renderer's first frame, then the renderer full screen |
| Riding | The world full screen, the HUD over it. Until the HUD floats over the renderer, Zephyr's ride screen keeps the HUD over a card saying the ride is in Zephyr World, and stops drawing its own world |
| Renderer missing or crashed | Zephyr Ride falls back to its built-in RealityKit world in Zephyr's window |
| Ride ended | The renderer quits; Zephyr shows the summary |

## Rules

Status: observed

- [Mac] Given a tile, when Zephyr streams it, then it carries the same terrain, road and scenery placements the built-in world draws, each placement with its kind and variant. test `WorldLinkTests.swift#sceneryRecordsWhatItPlaces`, test `WorldLinkTests.swift#messagesCarryTheirTypeAndLength`, test `WorldLinkTests.swift#meshesPackTight`
- [Mac] Given a ride, when it starts and the renderer is there, then Zephyr listens on a free localhost port, starts the renderer pointed at it, and streams the models, riders, tiles and frames once it connects; when the ride ends the renderer is stopped, and if Zephyr goes the renderer quits. no coverage: needs the renderer running; checked by hand with `-ZephyrWorldProject`
- [Mac] Given a ride the renderer has just connected to, when the first frame and the tiles round the rider are in (the stream quiet for half a second), then its dark cover fades out over 0.6 s onto the road; before that it shows nothing of the half-built world. no coverage: needs the renderer running; checked by hand with `ZEPHYR_WORLD_FILM` stills
- [Mac] Given a ride the renderer is connected to, when Zephyr's ride screen shows, then it stops drawing its built-in world (still building the island to stream) and shows a card saying the ride is in Zephyr World; if the renderer goes, the built-in world comes back. preview `Handed off to Zephyr World`
- [Mac] Given a rider, when Zephyr sends them, then it says which of the four bodies rides and the frame scale their bike was sized by (their inseam over the climber's: 1.05 for the rouleur, 0.96 for the woman, 0.965 for the sprinter), the same sizes the bodies are baked on; frame, cockpit, cranks and legs scale about the axles' height over the middle of the wheelbase, so the 700c wheels stay on the road, and the body keeps its own height with its feet on the pedals and hands on the hoods. test `WorldLinkTests.swift#ridersCarryTheirBuildAndFrameSize`
- [Mac] Given a ride, when a rider climbs steeper than 5%, then they get out of the saddle in bouts (6 to 20 s, every 40 s on a gentle climb down to every 22 s at 12%), each rider on their own rhythm, rising and sitting over 0.7 s, and never on the flat or coasting; each frame carries how far each rider is out of the saddle and how much of that is a sprint. test `SaddlePostureTests.swift#standsMoreTheSteeperTheClimb`, test `SaddlePostureTests.swift#staysSeatedOnTheFlatAndGentleRises`, test `SaddlePostureTests.swift#risesAndSitsSmoothly`, test `WorldLinkTests.swift#framesCarryEachRidersStanding`
- [Mac] Given a ride, when the rider's power jumps to 1.5 times what they've ridden over the last half minute (an exponential average, 30 s) and to at least 150% of FTP (zone 7) at over 50 rpm, then they jump out of the saddle to sprint, rising in 0.35 s, and stay up until power falls under 1.2 times that average or 120% of FTP; a steady hard effort, a step up to threshold or a grind at low cadence stays seated. The group sprints with them, each rider after their own reaction of 0.2 to 1.1 s. test `SaddlePostureTests.swift#jumpsOutOfTheSaddleToSprint`, test `SaddlePostureTests.swift#staysSeatedThroughSteadyAndThresholdEfforts`, test `SaddlePostureTests.swift#sitsDownWhenTheSprintFades`, test `SaddlePostureTests.swift#aLongSurgeSettlesBackIntoTheSaddle`, test `WorldLinkTests.swift#framesCarryEachRidersStanding`
- [Mac] Given a rider out of the saddle, when the renderer draws them, then their hips come up and forward over the cranks with the back kept low, the bike swings up to 8° each side away from the pedal being pushed while the body follows a quarter of it, the hands stay on the hoods and the head stays level; seated, the hips rock slightly with the stroke. Sprinting, as race photos of pro sprints show: the hips up off the saddle and over its nose (12 cm forward, as high as the legs still reach the bottom of the stroke, about 5 cm, the glutes clearing the saddle further as the pelvis tips), the back flat (tipped about 20° more, until the shoulders are 8° above the hips and the arms reach the drops at 82% of their length), elbows bent and out, the hands in the drops' hooks (pointing down and in round the bar, palms in, fingers closed round it with the index at the lever's tip, the forearms rolling with them), the head up looking down the road, and the bike thrown 15° each side. no coverage: motion; checked by hand with `--standing=1` and `--sprint=1` stills and the alpine-climb recording
- [Mac] Given the snapshot views, when the tests run, then each is recorded as link messages to `build/snapshots/world-godot/`, and `world/tools/render-recordings.sh` renders them beside it for inspection. test `WorldLinkTests.swift#recording`

## Interactions

Status: observed

- [Mac] Given the renderer's window is in front, when the rider presses Space, C or an arrow key, then it does what Zephyr Ride's keys do. no coverage: key forwarding lands with the renderer's first version

## Platform notes

Status: observed

- **Mac:** the only platform with the renderer; it needs a GPU with Metal 3.
- **iPhone, iPad:** not applicable; they're the remote, and an iPad that rides keeps the built-in world, whose riders stay seated.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          | In progress: rides stream live to the renderer run from its project (`-ZephyrWorldProject`), with the built-in world still drawn in Zephyr's window; the HUD panel, key forwarding and bundling are to come |
| iPhone   | Not applicable | The remote |
| iPad     | Not applicable | The remote |

## Open questions

- The HUD floats over the renderer in its own panel; does that hold up across Spaces, Stage Manager and AirPlay to an Apple TV, or should the renderer draw the HUD itself? Owner: Douwe.

## Implementations

- Mac: `world/`
- Mac: `app/Zephyr/Zephyr/Ride/ZephyrWorld/ZephyrWorld.swift`
- Mac: `app/Zephyr/Zephyr/Ride/World/WorldLink.swift`
