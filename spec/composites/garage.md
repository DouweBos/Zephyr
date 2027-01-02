# Garage

Where the rider makes their Zephyr Ride rider their own: body, skin, hair, kit, gloves, helmet, glasses, frame and wheels, on a live 3D rider turning on a stand. Looks are looks only, but the frame and wheels ride differently: each has an aero and a weight the ride's physics rides, staged frames upgrade with the kilometres ridden on them, and a shop sells frames, wheels and kit for drops earned by riding ([Equipment](../engine/equipment.md)). Levels earned by training unlock kits, paints, lenses and wheels ([Progression](../engine/progression.md)). (confirmed by the maintainer, 2026-12-31, after seeing Zwift's garage)

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Progression](../engine/progression.md), [Equipment](../engine/equipment.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Settings and onboarding](settings-onboarding.md), [Achievements and levels](achievements.md)

## Anatomy

Status: observed

1. **Entry:** from the Achievements page's Garage unlocks row on every platform (observed); on the Mac a Garage card in the rail of Zephyr Ride's lobby, under Next events (observed) ("Your rider, kit and bike, and the drops you’ve earned to spend on them."), and a Garage row in Settings' Zephyr Ride section; on iPhone (signed in) a Garage row in Settings' Zephyr Ride section.
2. **Stage:** the rider on their bike, lit by Zephyr Ride's sky and low sun, standing on a disc of road and turning slowly; dragging spins it. On the Mac it's drawn by the ride engine (Rust): the rider standing at the roadside on Polder Loop, 3 km in, with Zephyr Ride's body, printed kit, rims and fade, the camera circling them; on the iPhone a RealityKit turntable of Zephyr's own code-built rider and bike in the look's colours, on a disc of road (confirmed by the maintainer, 2026-12-28 scope decision; Mac stage observed, 2026-12-30). Beside the options on the Mac, above them on the iPhone (300 pt).
3. **Drops and unlocks** (observed), first in the form: the drop balance (a drop symbol, "Drops", "12,400") (confirmed by the maintainer, 2026-12-31); then "Level 4" with "3 of 19 unlocked", the next unlock ("Next: 80 mm rims at level 5") and a footer: "XP from training unlocks kits, paints, lenses and wheels. Riding the plan as planned earns the most. Drops from riding in Zephyr Ride buy frames, wheels and kit."
4. **Options**, in a grouped form, each choice taking effect on the stage at once:
   - **Rider:** body (Climber, Rouleur, Woman, Sprinter: Zephyr World's four bodies, each on a bike sized to their legs), skin (five tones), hair colour (six), hair style (Crew cut, Swept crop, Tousled crop, Bob, Ponytail: a card each, the body's own style chosen until the rider picks one, which then stays whatever body follows). Zephyr World cuts the chosen style; the stage keeps its own code-built hair.
   - **Frame and wheels** (confirmed by the maintainer, 2026-12-31): a card per frame (Allround, Ascent, Gale, and the Gravel with its 40 mm tyres, kind "Gravel", observed) and per wheelset (Alloy 30, Carbon 50, Climb 30, Deep 80), each with its name, its kind ("Climbing", "Aero", "All-round"), a row of aero stars and a row of weight stars, and its state: ridden (ringed in the accent, "Riding"), owned ("Owned", tap to ride it), for sale (its price in drops and a Buy button, disabled with "Level N" below its level or "N more drops" short of the price), and its real numbers ("−0.008 m² CdA · 6.90 kg") in its help and on hover. A staged frame shows "Stage 3/5", a progress bar of the kilometres toward the next stage ("212/300 km") and what that stage gives ("Next: −0.001 m² CdA"), or "Fully upgraded". A footer: "Frames and wheels change your speed in the world, never the trainer's resistance. Staged frames upgrade with the kilometres you ride on them."
   - **Kit:** design (Side panels, Sash, Chest hoop, Halftone, Chevron, Yoke, and the shop's Hoops and Split), sponsor (Polderwind, Klimmer, Noordkaap, Dijkzicht: invented names, chest and back), jersey and accent colours, gloves (confirmed by the maintainer, 2026-12-31), socks, shoes (twelve paints each). A shop design not yet bought reads "<name>, <price> drops" with a cart and is bought from its card under Shop kit (footer: "Drops are earned by riding in Zephyr Ride: 20 a km and 2 a metre climbed.") before it can be chosen.
   - **Helmet and glasses:** helmet colour, lens tint (smoke, or blue, fire, gold or violet mirror).
   - **Paint:** frame colour and the colour it fades into toward the back, tan walls; the rims' depth comes from the wheels.
5. **Swatches:** each colour choice is a row of round swatches with its title and the chosen colour's name; the chosen swatch is ringed in the accent. A swatch the rider's level hasn't unlocked is faded with a lock and can't be picked; its help and VoiceOver say "Locked until level N". Locked designs, sponsors and rims read "<name>, level N" with a lock in their menus and can't be chosen; Tan walls reads "Tan walls, level 10" and its switch is off and disabled. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Never visited | The standard look: a climber in a mint kit with white side panels, white helmet, blue mirror lenses, a black Allround frame fading to navy on Carbon 50 wheels, 0 drops |
| Drops short | Items above the balance show their price with "N more drops" and Buy disabled (confirmed by the maintainer, 2026-12-31) |
| Bought | The item shows Owned and is ridden at once; the balance drops by its price (confirmed by the maintainer, 2026-12-31) |
| Staged frame fully upgraded | "Stage 5/5", a full bar, "Fully upgraded" (confirmed by the maintainer, 2026-12-31) |
| Offline | The shop shows the last answer; Buy is disabled with "Buying needs a connection" (confirmed by the maintainer, 2026-12-31) |
| No shop answer yet (signed out, or a cache from before the shop) | No drops row or Frame, Wheels and Shop kit sections; Paint keeps a Rims picker; rides ride the standard bike (observed) |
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
- [Mac] [iPhone] Given a look choice (body, colours, kit, helmet, glasses), when the rider rides, then nothing about their speed, the physics or the trainer changes. no coverage: the ride's physics takes no look, so there's nothing to vary
- [Mac] Given the frame and wheels ridden, when a ride starts, then the ride engine rides their drag and mass, owned items only (the standard bike otherwise), and the saved ride names them for the server. test `GarageTests.swift#theRideTakesTheChosenBikesNumbers`, test `sim_equipment.rs#a_ride_rides_the_bike_it_was_set_up_with` (confirmed by the maintainer, 2026-12-31)
- [Mac] [iPhone] Given the server's shop, when the Garage shows, then each frame and wheelset shows its aero and weight stars, its numbers in its help, owned, ridden or its price and level, and a staged frame its stage, kilometres and next gain. test `GarageTests.swift#theShopShowsStarsStagesAndPrices`, preview `Garage shop`, test `GarageTests.swift#theShopRenders` (confirmed by the maintainer, 2026-12-31)
- [Mac] [iPhone] Given the drop balance, when the Garage shows, then it's first in the form, as the server answered it. preview `Garage shop` (confirmed by the maintainer, 2026-12-31)
- [Mac] Given the Gravel frame ridden, when the rider rides gravel, then its tyres roll easier than the road bike's (about 0.75× its Crr on hardpack, fine and forest, 0.7× on chunky and sand) and harder on paved roads (1.25× on asphalt), with a little more drag, the same numbers going to the trainer in SIM. test `sim_equipment.rs#the_gravel_bike_rolls_easier_on_gravel_and_harder_on_asphalt`, test `equipment.test.ts#theGravelFrameIsSoldWithItsTyres` (observed)
- [Mac] Given gloves chosen, when Zephyr World draws the rider, then the hands wear that colour. test `GarageTests.swift#theLookDressesTheRiderAndThePacersWearTheirLooks` (confirmed by the maintainer, 2026-12-31)
- [Mac] Given a frame ridden, when Zephyr World draws the rider, then it draws that frame's own model: the Allround's, the Ascent's slim round tubes, the Gale's deep aero tubes or the Gravel's sloping top tube and fat tyres. no coverage: a render check, with the Garage open in the Mac app (confirmed by the maintainer, 2026-12-31)
- [Mac] Given the ride engine is available (a Mac with Metal), when the Garage shows, then its stage is rendered by the ride engine with the printed design, sponsor and rim depth, the camera circling the rider, and a new look re-dresses them in place, the RealityKit turntable staying for the iPhone. no coverage: the engine draws into a Metal layer the snapshot tests don't capture; checked by eye in the app (confirmed by the maintainer, 2026-12-29; built observed, 2026-12-30)
- [Mac] [iPhone] Given any body, when the Garage shows, then hair style is a choice of its own, a card per style, and Zephyr World cuts the chosen one. preview `Choice cards`, test `RiderLookTests.swift#hairStyleIsAChoiceOfItsOwnForAnyBody`, test `link_tests.rs#a_garage_look_carries_its_design_sponsor_colours_rims_and_hair_style`, test `GarageTests.swift#theLookDressesTheRiderAndThePacersWearTheirLooks` (confirmed by the maintainer, 2026-12-29)


### Decided

- Frames and wheels change speed, as Zwift's do, with modest, plausible differences; staged frames upgrade with kilometres ridden; a drop shop sells frames, wheels and kit. This replaces the 2026-12-28 decision that equipment is cosmetic only. (confirmed by the maintainer, 2026-12-31)

## Interactions

Status: observed

- [Mac] [iPhone] Given the stage, when the rider drags across it, then the rider turns with the drag, and keeps turning slowly after. no coverage: gestures aren't driven in unit tests
- [Mac] [iPhone] Given a swatch, when the rider taps it, then it's chosen, ringed, its name shows beside the row's title and the stage re-dresses. preview `Swatch picker`
- [Mac] [iPhone] Given a hair style card, when the rider taps it, then it's chosen, filled and ringed in the accent, and VoiceOver reads it as selected. preview `Choice cards` (observed)
- [Mac] [iPhone] Given an owned frame or wheelset card, when the rider taps it, then it's ridden from the next ride and the stage re-dresses (the wheels set the rims' depth). preview `Garage shop` (confirmed by the maintainer, 2026-12-31)
- [Mac] [iPhone] Given an item for sale the rider can afford at their level, when they press Buy, then the server buys it, the balance and the card update, and it's ridden; a refusal (drops spent elsewhere, offline) shows its reason under the card. test `garage.test.ts#buys an item with enough drops and the level`, preview `Garage shop` (confirmed by the maintainer, 2026-12-31)
- [Mac] [iPhone] Given an item card, when the rider hovers it (Mac) or VoiceOver reads it, then its real numbers show: "Aero 4 of 5 stars, −0.008 m² CdA; weight 1.5 of 5 stars, 6.90 kg". preview `Garage shop` (confirmed by the maintainer, 2026-12-31)

## Platform notes

Status: observed

- **Mac:** reached from Zephyr Ride's route picker as well as Settings, since that's where rides start.
- **iPhone:** reached from Settings (Zephyr Ride has no tab on the iPhone); the look carries to the Mac's rides through sync.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Route picker card and Settings; the stage is drawn by the ride engine; rides take the frame and wheels' numbers |
| iPhone | Drift | Settings; the stage is now drawn by the ride engine as on the Mac (`RustGaragePreview`), not the RealityKit turntable the Stage line and the ride-engine rule confirm; awaiting re-confirmation. The shop and stages show and buy as on the Mac; the iPhone doesn't ride, so the bike's numbers only matter on the Mac |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](web-app.md)) |

## Open questions

- Helmets, glasses and shoes as items with models of their own (an aero helmet, other frames of glasses, other shoes) need new rider and shoe models; today those slots are colours and lens tints. Owner: the maintainer.
- The bike counting in races: see [Equipment](../engine/equipment.md). Owner: the maintainer.

## Implementations

- Mac, iPhone: `Packages/ZephyrKit/Sources/ZephyrKit/Progress/Progression.swift` (the server's `GarageProgress`), `Packages/ZephyrKit/Sources/ZephyrKit/Progress/GarageShop.swift`, `app/Zephyr/Zephyr/Ride/Garage/GarageView.swift`, `app/Zephyr/Zephyr/Ride/Garage/GarageShopSection.swift`, `app/Zephyr/Zephyr/Ride/Garage/RustGaragePreview.swift`, `app/Zephyr/Zephyr/Components/SwatchPicker.swift`, `app/Zephyr/Zephyr/DesignSystem/Theme+RiderLook.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Models/RiderLook.swift`
- Mac, iPhone: `ride-engine/crates/ride_core/src/dress.rs`, `ride-engine/crates/render/src/dressing/rider.rs`, `ride-engine/crates/render/src/dressing/bike.rs`, `world/tools/make_bike.py`
