# Riders on one Mac

Several riders share one Mac and its trainer, each with their own Zephyr account: their own plan, rides, FTP and zones, readiness, custom workouts, imported routes, connections, Garage, badges and personal settings. "Who's riding?" asks at launch, a switcher at the foot of the sidebar and in the app menu changes rider, and Add rider signs in another account. The iPhone stays one person's.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Account sign-in](account-sign-in.md), [Trainer pairing](../components/trainer-pairing.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. **Who's riding?** covers the window at launch while more than one rider is signed in on the Mac: a tile per rider (initials in the accent circle, their name), the rider who rode last outlined and under "Rode last" (Return picks them), a rider whose session has ended dimmed under "Sign in again", and an Add rider tile; under them a "Start as me without asking" switch with a line saying Zephyr opens as the rider picked with it on, and Who's Riding? in the switcher asks again. (confirmed by the maintainer, 2026-12-29)
2. **Rider switcher** at the foot of the Mac's sidebar: the rider's initials and name; its menu lists every rider (the riding one ticked, one needing to sign in again says so), then Add Rider and, with more than one rider, Who's Riding?; while a rider starts without asking, Ask Who's Riding at Launch. (confirmed by the maintainer, 2026-12-29)
3. **App menu:** Switch Rider (each rider, the riding one ticked) and Add Rider, under Check for Updates.
4. **Add a rider:** the [sign-in sheet](account-sign-in.md) titled "Add a rider", saying each rider gets their own plan, rides and settings on this Mac.
5. **What's the rider's and what's the Mac's:**
   - The rider's: their Zwift profile folder (confirmed by the maintainer, 2026-12-29), plan, rides and their streams, FTP and zones, readiness and Health markers, custom workouts, imported routes and their islands, ride galleries, Claude accounts and assistant chats ([Assistant](assistant.md); observed), waiting FIT uploads, sync state, connections (their tokens stay in their account on the Worker), Garage kit, levels and badges, the interrupted-ride checkpoint, and personal settings (trainer feel, HUD layout and name tags, the world's clock, weather and volume, whether the power meter supplies power, the minimap's zoom, the smart fan's mode and curves), and their own heart-rate strap, power meter and cadence sensor.
   - The Mac's: the paired trainer, the smart fan (observed) and the shifters with their buttons, the world, map tile and catalog caches, appearance, rides full screen, beta updates, the Edge remote and the Apple TV's name, window layout.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| One rider signed in | No picker; the switcher shows them, with Add Rider |
| Several riders, at launch | Who's riding?, the last rider outlined |
| `-ZephyrRider <name>` (mock) | That rider at once, no picker |
| A rider chose "Start as me without asking" | That rider at once at every launch, no picker, until Ask Who's Riding at Launch or they sign out (confirmed by the maintainer, 2026-12-29) |
| A rider chosen or switched to | Their shell, rebuilt from their own data; a sync runs |
| A rider whose session ended | Their tile dimmed under "Sign in again"; picked, their (still local) data shows behind "Sign in as <name>" |
| Adding a rider from the picker | Nobody's screens behind the sign-in sheet; closing it leaves the signed-out shell with the switcher |
| Adding a rider from the switcher | The sign-in sheet over the riding rider; once in, Zephyr switches to the new rider |
| Riding (a ride or Zephyr Ride open) | Switching, adding and Who's Riding? are disabled; asked anyway, a toast: "Finish your ride before switching riders." |
| No rider signed in | The read-only shell (sample plans, library, Zephyr Ride offline) with Add Rider in the switcher |

## Rules

Status: observed

- [Mac] Given more than one rider signed in, when Zephyr launches with none named, then Who's riding? shows with the rider who rode last outlined; one rider, or one named with `-ZephyrRider`, goes straight in. test `RidersTests.swift#severalRidersAskWhoIsRidingUnlessOneIsNamed`, preview `Who's riding`
- [Mac] Given two riders, when one switches to the other, then the other's plan, rides, FTP and settings load and none of the first rider's; switching back finds the first rider's changes. test `RidersTests.swift#oneRidersDataNeverLoadsForAnother`
- [Mac] Given a switch, when the next rider's session starts, then every store that is the rider's (plan, connections, account and sync, Health, imported routes, checkpoint, settings) is theirs and the trainer, shifters, catalog and weather are the Mac's. test `RidersTests.swift#switchingSwapsEveryRidersStoreAndKeepsTheMacs`
- [Mac] Given a ride open, when anyone switches rider, then nothing switches and a toast says to finish the ride first. test `RidersTests.swift#switchingWaitsForTheRideToEnd`, preview `Rider switcher`
- [Mac] Given Add rider, when another account signs in, then it joins the riders, Zephyr switches to it and the other riders stay signed in. test `RidersTests.swift#addingARiderSignsThemInAndSwitchesToThem`
- [Mac] [iPhone] Given a rider signs out, when sign-out finishes, then their folder and settings are removed from the device, they leave the riders, and the next rider (or Who's riding?, with several left) follows; the others stay signed in. test `RidersTests.swift#signingOutRemovesTheRidersDataFromTheMac`
- [Mac] Given a ride interrupted for one rider, when another rider rides, then it isn't offered to them; back on the first rider, it is. test `RidersTests.swift#anInterruptedRideOffersItselfOnlyToItsRider`
- [Mac] Given a rider's own heart-rate strap, power meter and cadence sensor connected, when another rider takes the Mac, then they let go and the trainer stays; switching back connects them again; a rider with "Use any connected sensors" on keeps whatever is connected. test `RidersTests.swift#eachRidersOwnSensorsComeAndGoWithThemAndTheTrainerStays`, preview `Rider sensors`
- [Mac] Given several riders, when the Mac hosts a ride for the companion, then it names the rider, and only a phone signed in to that rider's account (or to none) drives it. test `RidersTests.swift#theCompanionNamesTheRiderAndOnlyTheirPhoneDrivesTheRide`
- [Mac] Given sign-in with several sessions allowed, when riders sign in one after another, then each keeps their own session and token; with only one session allowed, a new sign-in replaces the active rider's session, whose data stays on the Mac until they sign in again. test `RiderRosterTests.swift#mockAccountsSignInBesideEachOtherWithTheirOwnTokens`, test `RiderRosterTests.swift#withOneAccountAllowedASignInReplacesTheActiveOne`
- [Mac] Given rider ids from sign-in, when they name folders and settings suites, then only letters, digits, `-` and `_` are kept. test `RiderRosterTests.swift#storageKeysAreSafeFolderNames`
- [Mac] Given several riders with Zwift, when the Zwift folder syncs, then each rider's workouts go into their own Zwift profile folder rather than the active rider's. test `ConnectionsTests.swift#eachRidersWorkoutsGoIntoTheirOwnZwiftProfileFolder`, preview `Zwift profiles` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given Who's riding?, when the user clicks a rider (or presses Return for the outlined one), then that rider's shell opens. preview `Who's riding`
- [Mac] Given the switcher or the app menu, when the user picks another rider, then Zephyr switches to them. no coverage: menus aren't UI-tested
- [Mac] Given the switcher, when the user picks Who's Riding?, then the picker covers the window. no coverage: menus aren't UI-tested
- [Mac] [iPhone] Given Settings, when a rider signs out, then the note under the button has said their plan, rides and settings leave this device and stay in their account. no coverage: settings copy isn't UI-tested
- [Mac] Given the rider picker, when a rider chooses "Start as me without asking", then Zephyr opens as them from then on without the picker. test `RidersTests.swift#startAsMeWithoutAskingSkipsThePickerFromThenOn`, test `RiderRosterTests.swift#aRiderWhoStartsWithoutAskingOpensUntilTheyLeave`, preview `Who's riding` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **iPhone:** one phone is one person's, so there is no picker, switcher or Add rider; signing in as another account replaces the rider and removes the previous rider's data from the phone. The companion still shows who rides on the Mac.
- **Sign-in:** several riders keep their own sessions when the Clerk instance allows several sessions per device (multi-session handling). Without it, adding a rider signs the active one out of Clerk (their data stays) and switching back asks them to sign in again.
- **Upgrading:** data kept before riders were separate isn't moved into the first rider's folder; it syncs down from the Worker (not a production app: no migrations). (confirmed by the maintainer, 2026-12-29)

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac | Leads | |
| iPhone   | Not applicable | One person's phone: sign-out removes local data, signing in as someone else replaces the rider |
| iPad | Not applicable | One person's iPad, as the iPhone |
| Web | Not applicable | One account per browser |

## Open questions

- Should Clerk's multi-session handling be turned on for the production instance (needed for riders to stay signed in side by side)? Owner: the maintainer.

## Implementations

- Mac: `app/Zephyr/Zephyr/Domain/Riders.swift`, `app/Zephyr/Zephyr/Views/RidersRoot.swift`, `app/Zephyr/Zephyr/Components/RiderViews.swift`, `app/Zephyr/Zephyr/Utilities/RiderStorage.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Factories.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Sensors.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Account/RiderRoster.swift`, `Packages/ZephyrAuth/Sources/ZephyrAuth/ClerkAccountAuth.swift`
- iPhone: `app/Zephyr/Zephyr/Domain/Riders.swift`, `app/Zephyr/Zephyr/Utilities/RiderStorage.swift`
