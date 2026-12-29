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
6. Reset buttons, enabled once the bindings differ from the standard ones.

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
- [Mac] Given a ride in Zephyr World, when the Change camera button (X by default) goes down, then the ride changes to its next camera; unbound buttons do nothing. test `ShifterRideTests.swift#shifterButtonsShiftInSimAndMarkLaps`, test `ShifterTests.swift#standardBindingsShiftOnTheShouldersAndTheDpad` (observed)
- [Mac] [iPhone] Given a held button, when the controller keeps reporting it, then it acts once, when it went down. test `ShifterTests.swift#aHeldButtonActsOnceWhenItGoesDown`
- [Mac] [iPhone] Given a Zwift Click or Play, when it sends its buttons, then they read as the table says. test `ShifterTests.swift#zwiftPlayNotificationsReadEachSidesButtons`, test `ShifterTests.swift#zwiftClickNotificationsReadPlusAndMinus`
- [Mac] [iPhone] Given Settings, when the Shifters card shows, then it lists what's connected and a menu per action. preview `Shifter settings`
- [iPhone] Given the companion following the Mac's ride, when a shifter button goes down on the iPhone, then the Mac's ride gets the same command the companion's buttons send. no coverage: needs a Mac hosting a ride on the local network

## Interactions

Status: observed

- [Mac] [iPhone] Given an action's menu, when the rider picks a button, then that button alone does the action, leaving whatever it did before, and the choice is kept for the next launch; Reset buttons restores the standard ones. test `ShifterRideTests.swift#bindingsAreKeptBetweenLaunches`, test `ShifterTests.swift#bindingAnActionMovesItToOneButton`
- [Mac] [iPhone] Given a Zwift Click or Play in pairing mode, when the rider taps Search for Zwift Click or Play, then Zephyr connects, says "RideOn", and lists it once it answers. no coverage: needs the hardware; the bytes are proved by `ShifterTests.swift#zwiftControllersAreKnownByTheirManufacturerData`
- [Mac] Given a mock ride, when a ride script says `press <button>`, then the button goes through the bindings as a controller's would. test `ShifterRideTests.swift#theScriptPressesAShifterButton`

## Platform notes

Status: observed

- **Mac:** rides happen here; game controllers and Zwift's controllers act on Zephyr Ride and the indoor ride (skip and pause).
- **iPhone:** the same card; a button pressed on the iPhone drives the Mac's ride through the companion when one is followed.
- Bluetooth remotes that present themselves as keyboards (a camera shutter's volume-up) aren't read; those that present as game controllers are.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Matches    |       |

## Open questions

- Zwift Play and newer firmware: the community documents an encrypted handshake (ECDH on P-256, the public keys after "RideOn" and 0x01 0x02, HKDF-SHA256 over the two keys for a 32-byte AES key and a 4-byte nonce prefix, AES-CCM with a 4-byte tag and a 4-byte counter per message) beside the plain "RideOn" one Zephyr speaks ([Makinolo, 2023](https://www.makinolo.com/blog/2023/10/08/connecting-to-zwift-play-controllers/); [ajchellew/zwiftplay](https://github.com/ajchellew/zwiftplay); [jat255/zwift_click_handling](https://github.com/jat255/zwift_click_handling), which drives a Click without encryption). Whether a Play, or a Click v2 and Zwift Ride, answer the plain handshake is unverified without the hardware; speaking the encrypted one needs AES-CCM, which CryptoKit lacks (CommonCrypto's ECB would carry it). Worth building if the plain handshake proves not enough? Owner: Douwe.
- Should Zephyr give haptic feedback on a Play when a gear changes, as the community notes a vibrate command? Owner: Douwe.
- Should a Bluetooth remote that types keys (volume-up) be able to shift, through a key binding? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/ShifterSettingsView.swift`, `app/Zephyr/Zephyr/Domain/HardwareShifters.swift`, `app/Zephyr/Zephyr/Domain/ZwiftControllerLink.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Shifters.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/Shifters.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/ZwiftController.swift`
- iPhone: `app/Zephyr/Zephyr/Components/ShifterSettingsView.swift`, `app/Zephyr/Zephyr/Domain/HardwareShifters.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Shifters.swift`
