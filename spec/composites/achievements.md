# Achievements and levels

The rider's level, achievements and route badges: a level card on Today and Progress, an Achievements page under Progress, and a calm moment on the ride summary and the phone when a ride earns something. All of it rewards training well and riding the plan ([Progression](../engine/progression.md)).

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Progression](../engine/progression.md), [Garage](garage.md)<br>
**Used by:** [Today screen](today-screen.md), [Progress screen](progress-screen.md), [Zephyr Ride](zephyr-ride.md)

## Anatomy

Status: observed

1. **Level card** (first on Progress, after the form card on Today, at the top of the Achievements page): a ring filled toward the next level with the level number inside, "Level 17", the XP and how much to the next level ("81,825 XP, 3,175 to level 18"), a bar, then planned days kept in a row ("6 days on plan"), how many achievements and route badges are earned, and the next Garage unlock ("Violet mirror lenses at level 18"). On Today and Progress it opens the Achievements page, with a chevron.
2. **Achievements page** ("Achievements"):
   - the level card;
   - **How XP works**: 10 XP a minute of riding or strength up to five hours a day; half as much again for a planned session done as planned, double when its intervals are on target; riding harder than planned earns the time only, rest days keep the streak, nothing ever costs XP;
   - a **Garage unlocks** row ("14 of 19 kits, paints, lenses and wheels unlocked.") opening the [Garage](garage.md);
   - **Training**, **Consistency**, **Challenges** and **Events** (First race, On the podium, Race winner, Points jersey, Regular; observed), each with how many are earned ("2 of 4") and a tile per achievement: its symbol in a circle, title, how it's earned, then the date it was earned (with ×N and "Last …" when earned more than once), or a progress bar and count ("3 of 5", "Best 6, next tier 7", "6,240 of 8,848 m") when there's something to count;
   - **Route badges** (Aeolia's routes) and **Classic climbs**, each with "3 of 26" and a grid of seals with the route's name (×N when ridden end to end more than once), and "Ride a whole lap of a route in Zephyr Ride to earn its badge."
3. **Ride moment** on the finished ride's summary ([Zephyr Ride](zephyr-ride.md)), on the Mac under the ride's numbers and animated in as the server answers (the XP counting up, the level bar filling, each unlock and badge popping in as a tile; at once with Reduce Motion; observed), elsewhere after what the plan made of it: the level ring, "+1,140 XP" with the bonus ("Nailed it, +570" or "On plan, +300") when there is one, the level bar and "Level 11, 5,500 XP to level 12"; then, only when they happened, "Level 11", each unlock ("Gold mirror lenses"), each new route badge and each new achievement, one line each with its symbol.
4. **In-ride toast** (Mac): as the ride goes, a badge ("Route badge: Polder Ring", "Summit: Mont Ventoux", "Everest climbed") shows as one of the ride's calm glass lines atop the HUD, in workouts too, waiting its turn behind any other line. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28) A new level is a moment of its own rather than a line: a glass card in the upper third with the level large and what it unlocked in the Garage, held 8 s ([Zephyr Ride](zephyr-ride.md)). (observed: QA found the one-line level-up too small, 2026-12-28; awaiting sign-off)
5. **Phone toast**: on the iPhone's [ride companion](ride-companion.md), once the Mac's ride is saved with a level-up or a badge, a glass toast leads the finished screen: "Level 11: Gold mirror lenses unlocked · Polder Ring and 1 more", with a success haptic.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No activities | Level 1, 0 XP, 1,000 to level 2; achievements and badges all unearned, their progress at 0 |
| Top level (50) | "637,000 XP, the top level"; a full ring; no next unlock |
| Achievement earned once | Its date in green |
| Earned several times | ×N beside the title and "Last <date>" |
| Not earned, countable | A bar and its count |
| Not earned, nothing to count | The title and how to earn it |
| Ride with no bonus | "+600 XP" alone |
| Ride with nothing new | The XP line and level bar only; the phone shows no toast |
| Ride not saved (under a minute) | No moment, no toast |

## Rules

Status: observed

- [Mac] [iPhone] Given the history and plan, when Progress or Today shows, then the level card shows the level, XP to the next, the streak, earned counts and the next unlock. preview `Level card`, test `ProgressionAppTests.swift#theAchievementsPageRenders`; renders to `build/snapshots/progression/level-card-iphone`
- [Mac] [iPhone] Given the Achievements page, when it shows, then it has the level card, how XP works, the Garage unlocks row, the four achievement groups (Events among them) and both badge grids. preview `Achievements`, preview `Achievement tiles`, preview `Route badges`, test `ProgressionAppTests.swift#theAchievementsPageRenders`; renders to `build/snapshots/progression/achievements-mac` and `achievements-iphone`
- [Mac] [iPhone] Given any change to activities or the plan (a ride, an import, a sync, a delete), when it lands, then the level, achievements and badges are the backend's, recomputed there from them (`/api/achievements`) and cached on the device for offline (observed). test `SyncTests.swift#progressAndAchievementsComeFromTheBackendAndStayOffline`, test `ProgressionAppTests.swift#theMockHasALevelAPlanPastAndRouteBadges`, test `ProgressTests.swift`
- [Mac] Given a saved Zephyr Ride, when the summary shows, then once the backend has the ride (at once online, later after an offline ride) the ride moment shows its XP and bonus as the backend's answer to the upload worked them out ([Progression](../engine/progression.md), Judged rides), the level bar, and any level-up, unlock, route badge or achievement it earned. test `ProgressionAppTests.swift#aSavedRideComesBackWithItsXPAndBadge`, preview `Progress moment`, test `ProgressionAppTests.swift#theRideMomentRendersOnTheSummaryAndThePhone`; renders to `build/snapshots/progression/ride-summary-moment`
- [Mac] Given a ride under way, when it reaches a new level or earns a badge by the server's ride snapshot ([Progression](../engine/progression.md), During a ride), then the HUD says it once, a badge in a calm line and a level as its level-up moment, in a workout as well as riding free. preview `Ride announcements`; renders to `build/snapshots/progression/ride-progress-toasts`
- [iPhone] Given the Mac's saved ride earned a level or a badge, when the phone reads the finished ride, then the companion leads with a toast naming it. test `ProgressionAppTests.swift#theFinishedRidesProgressGoesToThePhone`, preview `Ride remote, level up`; renders to `build/snapshots/progression/remote-level-up-iphone`
- [Mac] [iPhone] Given every achievement, when it's read, then none rewards riding more days in a row, more hours or harder than planned. test `progress.test.ts#aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne`, test `progress.test.ts#hammeringARecoveryDayEarnsPlainXPWithNoPenalty`
- [Mac] [iPhone] Given VoiceOver, when a tile, seal or the level card is read, then it says its title, whether it's earned (and how often or how far along) and how to earn it. preview `Achievement tiles`
- [iPhone] Given a level or badge earned on a ride while Zephyr was closed on the phone, when the ride finishes, then the phone shows it as a notification. test `history.test.ts#replans from a webhook's ride and tells the rider's phone about the level it earned` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the level card on Today or Progress, when the rider clicks or taps it, then the Achievements page opens. preview `Progress`
- [Mac] [iPhone] Given the Achievements page, when the rider opens Garage unlocks, then the Garage opens with its locks. preview `Achievements`

## Platform notes

Status: observed

- **Mac:** the page is 820 pt wide with tiles two or three across; the ride moment sits inside the glass summary card over the world.
- **iPhone:** tiles one across; the ride moment is the Mac's (Zephyr Ride is on the Mac), so the phone has the toast on the companion.
- **Web:** level and badges; garage unlocks say they're for Zephyr Ride. See [Zephyr for web](web-app.md). (proposed)
- **Web:** a ride ridden in the browser shows the upload answer's ride moment on its summary ([Zephyr Ride](zephyr-ride.md)); there's no in-ride toast yet. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | Level card, page, in-ride toast, ride moment |
| iPhone | Leads | Level card, page, companion toast, and a notification for a level or badge a provider's ride earns while Zephyr is closed (sent by the backend after a webhook ride) |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

### Decided

- A new level or badge also shows on the Mac during the ride, as a calm ride toast in workouts too. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- Classic climbs keep both their route badge and summit achievement. (confirmed by the maintainer (delegated to the lead agent), 2026-12-28)
- The server awards everything here, the in-ride toast included: the Mac only lays the ride against the snapshot the server sent, and the level card's next unlock and the Garage row's count are the server's. (confirmed by the maintainer, 2026-12-31)

## Implementations

- Mac, iPhone: `app/Zephyr/Zephyr/Views/AchievementsView.swift`, `app/Zephyr/Zephyr/Components/LevelCard.swift`, `app/Zephyr/Zephyr/Components/AchievementViews.swift`, `app/Zephyr/Zephyr/Components/ProgressMomentView.swift`, `app/Zephyr/Zephyr/Components/RideAnnouncementToast.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore.swift`
- Mac: `app/Zephyr/Zephyr/Ride/RideSummaryCard.swift`
- iPhone: `app/Zephyr/Zephyr/Ride/Remote/RideRemoteView.swift`
- Backend (the closed-app notification): `backend/src/planning/actions.ts`, `backend/src/push.ts`
