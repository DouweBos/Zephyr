# Hardware shifters

Shifting virtual gears, marking laps, skipping intervals, pausing and changing the camera from hardware: game controllers and Bluetooth remotes, Zwift's Click and Play, and the keyboard. Each button does what the rider bound it to in Settings.

**Level:** component<br>
**Leads:** Mac<br>
**Used by:** [Settings and onboarding](../composites/settings-onboarding.md), [Zephyr Ride](../composites/zephyr-ride.md)

## Anatomy

Status: observed

A Shifters card on Settings' Trainer and sensors page, below [Trainer pairing](trainer-pairing.md):

1. "Shifters" with a controller icon, and a spinner while looking for Zwift's controllers.
2. One paragraph: what can shift (a game controller, a Bluetooth remote, a Zwift Click or Play, - and = on the keyboard), that gears change only while virtual shifting sets the trainer on the road and ERG ignores them, and that Zwift's controllers are best effort.
3. What's connected, by name, or "No controller connected".
4. Search for Zwift Click or Play.
5. One menu per action (Shift up, Shift down, Lap, Skip interval, Pause, Change camera) choosing its button, or None.
6. Keys: a line on remotes that type, then one row per action with its key (and a button clearing it) or Set key, which reads "Press a key" while it waits.
7. Reset buttons and keys, enabled once the bindings differ from the standard ones.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Nothing connected | "No controller connected" |
| Controllers connected | Each name with a check: game controllers by vendor name, Zwift's as Zwift Click, Zwift Play (left), Zwift Play (right) |
| Searching | Spinner beside the title |
| Bluetooth off | "Turn on Bluetooth to find a Zwift Click or Play." |

| Button | Standard action |
| ------ | --------------- |
| Right shoulder, right trigger, d-pad up | Shift up |
| Left shoulder, left trigger, d-pad down, B | Shift down |
| A | Lap |
| Y | Skip interval |
| Menu | Pause |
| X | Change camera (observed) |
| D-pad left and right | None |

Zwift's controllers are read as the same buttons: a Click's + and − as the right and left shoulders; a Play's paddles as the shoulders (right up, left down), its right side's Y, Z, A, B as Y, X, A, B, and its left side's arrows as the d-pad.

## Rules

Status: observed

- [Mac] Given virtual shifting on and the trainer riding the road, when a shift-up or shift-down button goes down, then the gear changes once; in ERG, paused or finished it doesn't, as with the on-screen shifter (see [Zephyr Ride](../composites/zephyr-ride.md)). test `ShifterRideTests.swift#shifterButtonsShiftInSimAndMarkLaps`
- [Mac] Given a ride, when a Lap, Skip interval or Pause button goes down, then the ride does that, in ERG too. test `ShifterRideTests.swift#shifterButtonsShiftInSimAndMarkLaps`
- [Mac] Given a ride in Zephyr World, when the Change camera button (X by default) goes down, then the ride changes to its next camera; unbound buttons do nothing. test `ShifterRideTests.swift#shifterButtonsShiftInSimAndMarkLaps`, test `shifter_rules.rs#standard_bindings_shift_on_the_shoulders_and_the_dpad` (observed)
- [Mac] [iPhone] Given a held button, when the controller keeps reporting it, then it acts once, when it went down. test `shifter_rules.rs#a_held_button_acts_once_when_it_goes_down`
- [Mac] [iPhone] Given a Zwift Click or Play, when it sends its buttons, then they read as the table says. test `shifter_rules.rs#zwift_play_notifications_read_each_sides_buttons`, test `shifter_rules.rs#zwift_click_notifications_read_plus_and_minus`
- [Mac] [iPhone] Given Settings, when the Shifters card shows, then it lists what's connected and a menu per action. preview `Shifter settings`
- [iPhone] Given the companion following the Mac's ride, when a shifter button goes down on the iPhone, then the Mac's ride gets the same command the companion's buttons send. no coverage: needs a Mac hosting a ride on the local network
- [Mac] Given a Zwift Play (or Click v2, Zwift Ride) that doesn't answer the plain handshake, when it pairs, then Zephyr speaks the encrypted handshake and reads its buttons; low priority. no coverage: not built yet (confirmed by the maintainer, 2026-12-29)
- [Mac] Given a Zwift Play, when the gear changes, then the controller gives a short haptic buzz (confirmed by the maintainer, 2026-12-29): the side that shifts that way (right harder, left easier, the other when one is alone) gets op code 0x12 with a four-step wave, as the open implementations send it; a shift at the end of the gears changes nothing and buzzes nothing. test `TrainerDevicesTests.swift#aShiftBuzzesTheZwiftPlayAndAKeyFromARemoteShifts`, test `shifter_rules.rs#a_play_buzzes_with_a_short_wave`; the buzz itself needs a Play

## Interactions

Status: observed

- [Mac] [iPhone] Given an action's menu, when the rider picks a button, then that button alone does the action, leaving whatever it did before, and the choice is kept for the next launch; Reset buttons restores the standard ones. test `ShifterRideTests.swift#bindingsAreKeptBetweenLaunches`, test `ShifterTests.swift#bindingAnActionMovesItToOneButton`
- [Mac] [iPhone] Given a Zwift Click or Play in pairing mode, when the rider taps Search for Zwift Click or Play, then Zephyr connects, says "RideOn", and lists it once it answers. no coverage: needs the hardware; the bytes are proved by `ShifterTests.swift#zwiftControllersAreKnownByTheirManufacturerData`
- [Mac] Given a mock ride, when a ride script says `press <button>`, then the button goes through the bindings as a controller's would. test `ShifterRideTests.swift#theScriptPressesAShifterButton`
- [Mac] Given a Bluetooth remote that types keys (volume-up and the like), when the rider binds its key to a shift and presses it, then the gear shifts (confirmed by the maintainer, 2026-12-29): Set key on an action takes the next key typed (any keyboard's, read through GCKeyboard, or a media key's); a key does one action, beside the buttons that do it; none is bound by default, so typing does nothing; Reset clears them. test `TrainerDevicesTests.swift#aShiftBuzzesTheZwiftPlayAndAKeyFromARemoteShifts`, test `ShifterTests.swift#aKeyBindsBesideTheButtonsAndIsKept`, preview `Shifter settings`; it renders to `build/snapshots/devices/trainer-card.png`

## Platform notes

Status: observed

- **Mac:** rides happen here; game controllers and Zwift's controllers act on Zephyr Ride and the indoor ride (skip and pause).
- **iPhone:** the same card; a button pressed on the iPhone drives the Mac's ride through the companion when one is followed.
- **Mac:** Bluetooth remotes that present themselves as keyboards (a camera shutter's volume-up) are read through their bound keys; a volume key still changes the Mac's volume as well, since the system acts on it first.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Not built yet: Zwift Play encrypted handshake (decided 2026-12-29; not pinned from public sources, see Open questions) |
| iPhone   | Matches    |       |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](../composites/ipad.md)); checked on the simulator (observed) |
| Web | Not applicable | Riding stays on the Mac and iPhone; the web is planning only ([Zephyr for web](../composites/web-app.md)) |

## Open questions

- The encrypted handshake (Zwift Play, Click v2, Zwift Ride) isn't built: the public write-up (Makinolo, "Connecting to Zwift Play controllers", 2023, https://www.makinolo.com/blog/2023/10/08/connecting-to-zwift-play-controllers/) gives P-256 ECDH, HKDF-SHA256 to 36 bytes salted with both public keys and AES-CCM with a 4-byte tag and counter nonce, but not the HKDF info or how the 36 bytes split into key and nonce, and says itself it may be wrong; the most used open implementation (BikeControl/SwiftControl, https://github.com/jonasbark/swiftcontrol) speaks only the plain "RideOn" to the Play, Ride and Click v2 and reads their buttons. Building it blind can't be checked without a controller that refuses the plain handshake. Decide whether to buy one to test against.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ShifterSettingsView.swift`, `app/Zephyr/Zephyr/Domain/HardwareShifters.swift`, `app/Zephyr/Zephyr/Domain/ZwiftControllerLink.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Shifters.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/Shifters.swift`, `app/Zephyr/Zephyr/Domain/RideDevices.swift`, `ride-engine/crates/sim/src/trainer/shifters.rs`, `ride-engine/crates/sim/src/trainer/zwift.rs`, `ride-engine/crates/ffi/src/devices.rs`
- iPhone: `app/Zephyr/Zephyr/Components/ShifterSettingsView.swift`, `app/Zephyr/Zephyr/Domain/HardwareShifters.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Shifters.swift`
