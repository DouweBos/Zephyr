# Block progress card

Where the rider is in the training block: the fitness trend and three rings.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. A trend arrow and headline ("Your fitness is improving", "holding", "dropping") with the change over four weeks.
2. Three rings: Week load (% of planned done), the phase week ("Base week", 2/4) and TSS to go.
3. The next milestone, whichever comes first: "Next: Recovery week from Monday, January 18, in 20 days." or "Next: Ramp Test on Thursday, December 31, in 2 days." (the recovery week the rider is in doesn't count).

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Improving (more than +2 in four weeks) | Up-right arrow in the success color |
| Holding | Right arrow, secondary color |
| Dropping (more than −2) | Down-right arrow in the warning color |
| Under four weeks of history | "Building your fitness" and "A few more weeks of rides and the trend shows here." |
| No current week | Nothing |

## Rules

Status: observed

- [Mac] [iPhone] Given a week and history, when the card shows, then the trend and all three rings show. preview `Block progress`
- [Mac] [iPhone] Given fitness over 28 days, when the trend is read, then it's improving above +2, dropping below −2, holding between. test `DashboardTests.swift#trendFollowsFitness`
- [Mac] [iPhone] Given a block in progress, when the card shows, then it names the next milestone (the recovery week or the next test) and when it falls. test `ScreensTests.swift#theBlockCardNamesTheNextMilestone`, test `BlockMilestoneTests.swift#aTestBeforeTheRecoveryWeekIsNamedInstead`, test `milestones.test.ts#aTestBeforeTheRecoveryWeekIsNamedInstead`, test `BlockMilestoneTests.swift#inARecoveryWeekTheNextOneIsNamedAndDoneTestsDontCount`, test `milestones.test.ts#inARecoveryWeekTheNextOneIsNamedAndDoneTestsDontCount` (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

Not applicable. Display only.

## Platform notes

Status: observed

None.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| Web | Missing | Not built; see [Zephyr for web](../composites/web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/BlockProgressCard.swift`
- iPhone: `app/Zephyr/Zephyr/Components/BlockProgressCard.swift`
- Shared: `Packages/ZephyrKit/Sources/ZephyrKit/Planning/BlockMilestone.swift`
- Engine: `engine/src/planning/milestone.ts`, `engine/test/milestones.test.ts`
