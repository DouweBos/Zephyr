# Block progress card

Where the rider is in the training block: the fitness trend and three rings.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Today screen](../composites/today-screen.md)

## Anatomy

Status: observed

1. A trend arrow and headline ("Your fitness is improving", "holding", "dropping") with the change over four weeks.
2. Three rings: Week load (% of planned done), the phase week ("Base week", 2/4) and TSS to go.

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
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified |       |

## Open questions

- Should the card name the next milestone (recovery week, next test)? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/BlockProgressCard.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/BlockProgressCard.swift`
