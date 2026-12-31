# Garage

Where the rider makes their Zephyr Ride rider their own: body, skin, hair, kit, helmet, glasses and bike, on a live 3D rider turning on a stand. It's for looks only: no choice here changes the rider's speed or the trainer. Levels earned by training unlock kits, paints, lenses and wheels ([Progression](../engine/progression.md)).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Progression](../engine/progression.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Settings and onboarding](settings-onboarding.md), [Achievements and levels](achievements.md)

## Anatomy

Status: observed

1. **Entry:** from the Achievements page's Garage unlocks row on every platform (observed); on the Mac a Garage card in the rail of Zephyr Ride's lobby, under Next events (observed) ("Your rider, kit and bike: looks only, never your speed."), and a Garage row in Settings' Zephyr Ride section; on iPhone (signed in) a Garage row in Settings' Zephyr Ride section.
2. **Stage:** the rider on their bike, lit by Zephyr Ride's sky and low sun, standing on a disc of road and turning slowly; dragging spins it. On the Mac it's drawn by the ride engine (Rust): the rider standing at the roadside on Polder Loop, 3 km in, with Zephyr Ride's body, printed kit, rims and fade, the camera circling them; on the iPhone a RealityKit turntable of Zephyr's own code-built rider and bike in the look's colours, on a disc of road (confirmed by @DouweBos (owner), 2026-12-28 scope decision; Mac stage observed, 2026-12-30). Beside the options on the Mac, above them on the iPhone (300 pt).
3. **Unlocks** (observed), first in the form: "Level 4" with "3 of 19 unlocked", the next unlock ("Next: 80 mm rims at level 5") and a footer: "XP from training unlocks kits, paints, lenses and wheels. Riding the plan as planned earns the most."
4. **Options**, in a grouped form, each choice taking effect on the stage at once:
   - **Rider:** body (Climber, Rouleur, Woman, Sprinter: Zephyr World's four bodies, each on a bike sized to their legs), skin (five tones), hair colour (six), hair style (Crew cut, Swept crop, Tousled crop, Bob, Ponytail: a card each, the body's own style chosen until the rider picks one, which then stays whatever body follows). Zephyr World cuts the chosen style; the stage keeps its own code-built hair.
   - **Kit:** design (Side panels, Sash, Chest hoop, Halftone, Chevron, Yoke), sponsor (Polderwind, Klimmer, Noordkaap, Dijkzicht: invented names, chest and back), jersey and accent colours, socks, shoes (twelve paints each).
   - **Helmet and glasses:** helmet colour, lens tint (smoke, or blue, fire, gold or violet mirror).
   - **Bike:** frame colour and the colour it fades into toward the back, rims (30, 50 or 80 mm deep), tan walls; a footer saying it's looks only; on the iPhone it adds that the Mac's rides show the design, sponsor, rims and fade while its stage shows the colours.
5. **Swatches:** each colour choice is a row of round swatches with its title and the chosen colour's name; the chosen swatch is ringed in the accent. A swatch the rider's level hasn't unlocked is faded with a lock and can't be picked; its help and VoiceOver say "Locked until level N". Locked designs, sponsors and rims read "<name>, level N" with a lock in their menus and can't be chosen; Tan walls reads "Tan walls, level 10" and its switch is off and disabled. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Never visited | The standard look: a climber in a mint kit with white side panels, white helmet, blue mirror lenses, a black frame fading to navy on 50 mm rims |
| Level 1 | The standard look's choices (six paints, side panels, Polderwind, smoke and blue lenses, 30 and 50 mm rims) and every body, skin and hair; the rest locked (observed) |
| Wearing a locked choice | It stays chosen and shows unlocked, so a look kept from before levels, or synced from another device, is never stripped (observed) |
| Top level | Everything unlocked, no next unlock (observed) |
| A choice made | The stage re-dresses the rider where the turntable has got to; the profile saves and syncs |
| Signed out (Mac) | The Garage still works from the route picker; the look stays on this Mac until the rider signs in |

## Rules

Status: observed

- [Mac] [iPhone] Given a choice in the Garage, when it's made, then it saves to the rider's profile, which syncs, and the plan isn't re-planned. test `GarageTests.swift#aChoiceSavesToTheProfileWithoutReplanning`
- [Mac] [iPhone] Given a profile saved before the Garage, when it loads, then the rider has the standard look. test `RiderLookTests.swift#aProfileSavedBeforeTheGarageHasTheStandardLook`
- [Mac] [iPhone] Given a look, when the stage or a ride dresses the rider, then their body, skin, hair, jersey, accent, helmet, lenses, socks, shoes and frame take its colours, the bots keeping their own. test `GarageTests.swift#theLookDressesTheRider`, test `link_tests.rs#a_garage_look_carries_its_design_sponsor_colours_rims_and_hair_style`, test `GarageTests.swift#theLookDressesTheRiderAndThePacersWearTheirLooks`
- [Mac] Given a look, when Zephyr World draws the rider, then it prints the chosen kit design and sponsor (chest and back), paints the helmet, lenses and hair, fades the frame into the chosen colour and fits the chosen rims and tan walls; riders of the group keep the renderer's own variety. no coverage: a render check, with the Garage open in the Mac app
- [Mac] [iPhone] Given the options, when the snapshot tests run, then they render to `build/snapshots/world/` (`garage-options`); the stage, drawn by the ride engine, has no snapshot of its own. test `GarageTests.swift#theOptionsRender`, preview `Garage`, preview `Garage options` (observed)
- [Mac] [iPhone] Given the rider's level, when the Garage shows, then the choices the server's answer lists as locked (`GET /api/achievements`, cached for offline) are locked with the level that unlocks them, the worn ones stay choosable, and the unlocks row says how many are open and what's next. preview `Garage options, locked`, preview `Swatch picker`, test `ProgressionAppTests.swift#theGarageUnlocksRender`, test `ProgressionAppTests.swift#levelsLockGarageChoicesUntilTheyreReached`; renders to `build/snapshots/progression/garage-options-locked` (observed)
- [Mac] [iPhone] Given the standard look, when levels are read, then all of it is open at level 1. test `progress.test.ts#levelsUnlockGarageItemsAndTheStandardLookIsFree` (observed)
- [Mac] [iPhone] Given any choice, when the rider rides, then nothing about their speed, the physics or the trainer changes: equipment is cosmetic. no coverage: the ride's physics takes no look, so there's nothing to vary
- [Mac] Given the ride engine is available (a Mac with Metal), when the Garage shows, then its stage is rendered by the ride engine with the printed design, sponsor and rim depth, the camera circling the rider, and a new look re-dresses them in place, the RealityKit turntable staying for the iPhone. no coverage: the engine draws into a Metal layer the snapshot tests don't capture; checked by eye in the app (confirmed by Douwe, 2026-12-29; built observed, 2026-12-30)
- [Mac] [iPhone] Given any body, when the Garage shows, then hair style is a choice of its own, a card per style, and Zephyr World cuts the chosen one. preview `Choice cards`, test `RiderLookTests.swift#hairStyleIsAChoiceOfItsOwnForAnyBody`, test `link_tests.rs#a_garage_look_carries_its_design_sponsor_colours_rims_and_hair_style`, test `GarageTests.swift#theLookDressesTheRiderAndThePacersWearTheirLooks` (confirmed by Douwe, 2026-12-29)


### Decided

- Equipment is cosmetic only: no frame, wheel or tyre changes speed, so training stays first and a virtual watt advantage teaches nothing. (confirmed by Douwe (delegated to the lead agent), 2026-12-28)

## Interactions

Status: observed

- [Mac] [iPhone] Given the stage, when the rider drags across it, then the rider turns with the drag, and keeps turning slowly after. no coverage: gestures aren't driven in unit tests
- [Mac] [iPhone] Given a swatch, when the rider taps it, then it's chosen, ringed, its name shows beside the row's title and the stage re-dresses. preview `Swatch picker`
- [Mac] [iPhone] Given a hair style card, when the rider taps it, then it's chosen, filled and ringed in the accent, and VoiceOver reads it as selected. preview `Choice cards` (observed)

## Platform notes

Status: observed

- **Mac:** reached from Zephyr Ride's route picker as well as Settings, since that's where rides start.
- **iPhone:** reached from Settings (Zephyr Ride has no tab on the iPhone); the look carries to the Mac's rides through sync.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Route picker card and Settings; the stage is drawn by the ride engine |
| iPhone | Drift | Settings; the stage is now drawn by the ride engine as on the Mac (`RustGaragePreview`), not the RealityKit turntable the Stage line and the ride-engine rule confirm, and the Bike footer still says this stage shows only the colours; awaiting re-confirmation |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

None.

## Implementations

- Mac, iPhone: `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Progression.swift` (the server's `GarageProgress`), `app/Zephyr/Zephyr/Ride/Garage/GarageView.swift`, `app/Zephyr/Zephyr/Ride/Garage/RustGaragePreview.swift`, `app/Zephyr/Zephyr/Components/SwatchPicker.swift`, `app/Zephyr/Zephyr/DesignSystem/Theme+RiderLook.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Models/RiderLook.swift`
- Mac, iPhone: `ride-engine/crates/ride_core/src/dress.rs`, `ride-engine/crates/render/src/dressing/rider.rs`, `ride-engine/crates/render/src/dressing/bike.rs`, `world/tools/make_bike.py`
