# Achievements and levels

The rider's level, achievements and route badges: a level card on Today and Progress and an Achievements page under Progress. All of it rewards training well and riding the plan ([Progression](../engine/progression.md)).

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
   - a **Garage unlocks** row ("14 of 19 kits, paints, lenses and wheels unlocked. Looks only.") opening the [Garage](garage.md);
   - **Training**, **Consistency** and **Challenges**, each with how many are earned ("2 of 4") and a tile per achievement: its symbol in a circle, title, how it's earned, then the date it was earned (with ×N and "Last …" when earned more than once), or a progress bar and count ("3 of 5", "Best 6, next tier 7", "6,240 of 8,848 m") when there's something to count;
   - **Route badges** (Aeolia's routes) and **Classic climbs**, each with "3 of 26" and a grid of seals with the route's name (×N when ridden end to end more than once), and "Ride a whole lap of a route in Zephyr Ride to earn its badge."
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

## Rules

Status: observed

- [Mac] [iPhone] Given the history and plan, when Progress or Today shows, then the level card shows the level, XP to the next, the streak, earned counts and the next unlock. preview `Level card`, test `ProgressionAppTests.swift#theAchievementsPageRenders`; renders to `build/snapshots/progression/level-card-iphone`
- [Mac] [iPhone] Given the Achievements page, when it shows, then it has the level card, how XP works, the Garage unlocks row, the three achievement groups and both badge grids. preview `Achievements`, preview `Achievement tiles`, preview `Route badges`, test `ProgressionAppTests.swift#theAchievementsPageRenders`; renders to `build/snapshots/progression/achievements-mac` and `achievements-iphone`
- [Mac] [iPhone] Given any change to activities or the plan (a ride, an import, a sync, a delete), when it lands, then the level, achievements and badges are recomputed from them; nothing is stored. test `ProgressionAppTests.swift#theMockHasALevelAPlanPastAndRouteBadges`, test `ProgressTests.swift`
- [Mac] [iPhone] Given every achievement, when it's read, then none rewards riding more days in a row, more hours or harder than planned. test `AchievementTests.swift#aMissedSessionBreaksTheStreakAndRidingEveryDayDoesNotBuildOne`, test `ProgressionTests.swift#hammeringARecoveryDayEarnsPlainXPWithNoPenalty`
- [Mac] [iPhone] Given VoiceOver, when a tile, seal or the level card is read, then it says its title, whether it's earned (and how often or how far along) and how to earn it. preview `Achievement tiles`

## Interactions

Status: observed

- [Mac] [iPhone] Given the level card on Today or Progress, when the rider clicks or taps it, then the Achievements page opens. preview `Progress`
- [Mac] [iPhone] Given the Achievements page, when the rider opens Garage unlocks, then the Garage opens with its locks. preview `Achievements`

## Platform notes

Status: observed

- **Mac:** the page is 820 pt wide with tiles two or three across.
- **iPhone:** tiles one across.
- **iPad:** as the Mac in regular width (tiles in a grid), as the iPhone in compact.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      | Level card, page |
| iPhone   | Leads      | Level card, page |
| iPad     | Unverified | Same views, adaptive grid |

## Open questions

- The XP and achievement rules' open questions are in [Progression](../engine/progression.md). Owner: Douwe.

## Implementations

- Mac, iPhone/iPad: `app/Zephyr/Zephyr/Views/AchievementsView.swift`, `app/Zephyr/Zephyr/Components/LevelCard.swift`, `app/Zephyr/Zephyr/Components/AchievementViews.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore.swift`
