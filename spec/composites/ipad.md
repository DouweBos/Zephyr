# iPad

Zephyr on the iPad: its own layouts on the Mac's information architecture, not the iPhone app scaled up. A sidebar with the Mac's screens at full width, the iPhone's tabs when the window is narrow, the Mac's keys on a hardware keyboard and hover under a pointer; it plans as the iPhone does and rides through the ride engine on a stand in front of the trainer ([Riding on iPad and iPhone](ride-on-device.md)).

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [App shell](app-shell.md), [Plan screen](plan-screen.md), [Library screen](library-screen.md), [Progress screen](progress-screen.md), [Zephyr Ride](zephyr-ride.md), [Riding on iPad and iPhone](ride-on-device.md), [Ride companion](ride-companion.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: confirmed by the maintainer (the maintainer), 2027-01-01: iPad is supported with its own layouts, not a scaled iPhone app; riders can ride on an iPad on a stand or an iPhone in a holder, through the ride engine

1. **One binary with the iPhone:** the same app and TestFlight build, for iPhone and iPad, every orientation on the iPad. (observed)
2. **Regular width** (full screen, the wider side of Split View, a large Stage Manager window): the Mac's sidebar, with Today, Plan, Progress, Zephyr Ride, Library, Sample Plans, Connections and Settings; signed out Sample Plans, Library, Zephyr Ride and Settings. No Edge Remote (the Edge pairs with the Mac) and no rider switcher (one person's iPad, as the iPhone). Settings is a sidebar item, since the iPad has no Settings window. (observed)
3. **Compact width** (Slide Over, the narrow side of Split View, a narrow Stage Manager window): the iPhone's tab bar and screens, switching live as the window is resized, keeping the screen that was showing where the tab bar has it (otherwise Today, or Sample Plans signed out). (observed)
4. **Plan, regular width:** the weeks on the left and the open session's detail beside them, the next planned session until one is picked; compact, the detail pushes as on the iPhone. (observed)
5. **Library, regular width:** the workouts on the left and the picked one's detail beside them, the first until one is picked. (observed)
6. **Progress, regular width:** the level and the range picker across the top, then two columns of cards: fitness and form, the power curve, rider profile and FTP history on the left; weekly load, totals, time in zones, records, logged strength sessions, gallery and recent rides on the right. (observed)
7. **Keyboard:** the Mac's keys on a hardware keyboard: ⌘1 to ⌘8 the sidebar's items and the Mac's Training menu (⌘⇧R Start Today's Ride, ⌘⇧I Import Rides, ⌘⌥S Sync Now, and its other items without keys); the ride's keys as on the Mac (space to pause, arrows, C, L, W and the rest; [Zephyr Ride](zephyr-ride.md)). Holding ⌘ lists them. (observed)
8. **Pointer:** the sidebar, cards, the lobby's tiles and the ride's glass buttons lift or highlight under the pointer. (observed)
9. **The Mac too** (confirmed by the maintainer, 2027-01-01: the Mac gets the two-column Plan, Library and Progress, the same layouts as the iPad's regular width in the Mac's window, resizing down to the compact layout as on iPad): the Mac reports no size class, so its window's width alone decides: Plan and Library split from 900 points wide, Progress from 1000; narrower, the single column, pushing details. (observed)
10. **Left out:** the [Assistant](assistant.md)'s docked panel (it runs the Claude CLI, which the iPad can't), the Edge Remote, Sparkle updates and the Zwift folder. As a companion to a Mac ride the iPad has the iPhone's assistant sheet through the Mac. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Regular width, signed in | The sidebar with the eight items above; the last screen |
| Regular width, signed out | The sidebar with Sample Plans, Library, Zephyr Ride and Settings |
| Compact width | The iPhone's tab bar |
| Resized from regular to compact | The tab bar, on the same screen when it has a tab, else Today |
| Riding | The sidebar folds away and the ride takes the window ([Riding on iPad and iPhone](ride-on-device.md)); it comes back when the ride closes |
| A Mac riding nearby, the iPad not riding | The companion's banner and cover, as on the iPhone |
| Plan, no session picked | The next planned session's detail beside the weeks |

## Rules

Status: observed

- [iPad] Given a regular-width window, when the shell shows, then it's the Mac's sidebar without the Edge Remote, with Settings as an item. test `DeviceShellTests.swift#regularWidthIPadGetsTheMacsSidebarWithoutTheEdgeRemote`, preview `Root, iPad`
- [iPad] Given a compact-width window, when the shell shows, then it's the iPhone's tab bar. test `DeviceShellTests.swift#compactWidthGetsThePhonesTabs`
- [iPad] Given signed out, when the shell shows, then it offers Sample Plans, Library, Zephyr Ride and Settings. test `DeviceShellTests.swift#signedOutKeepsBrowsingAndZephyrRide`
- [iPad] Given the window shrinks to compact on a screen the tab bar lacks, when the shell switches, then it lands on Today. test `DeviceShellTests.swift#aScreenTheTabsLackFallsBackToToday`
- [Mac] Given the Mac, when the shell shows, then its sidebar is unchanged and keeps the Edge Remote. test `DeviceShellTests.swift#theMacKeepsItsSidebar`
- [Mac] Given Plan, Library and Progress in a Mac window, when it's at least 900 points wide (Progress 1000), then they use the iPad's two columns; narrower, the single column. test `DeviceShellTests.swift#theMacSplitsPlanLibraryAndProgressByItsWindowsWidth` (observed)
- [iPad] Given Plan, Library and Progress at regular width, when they show, then they use two columns. test `IPadSnapshotTests.swift#theIPadScreensRender`; it renders to `build/snapshots/ipad/`

## Interactions

Status: observed

- [iPad] Given a hardware keyboard, when the rider presses ⌘1 to ⌘8, then the matching sidebar item opens. no coverage: key commands aren't UI-tested
- [iPad] Given Plan at regular width, when the rider taps a session, then its detail replaces the one beside the weeks rather than pushing. test `DeviceShellTests.swift#planOpensASessionBesideTheWeeks`
- [iPad] Given a pointer, when it passes over a sidebar row, card or the ride's buttons, then it highlights. no coverage: hover effects show only on a device or the simulator with a pointer

## Platform notes

Status: observed

- **iPad:** the Mac's sidebar and keys where the window is wide, because the iPad on a desk is used like the Mac; the iPhone's tabs where it's narrow, because Slide Over and a third of the screen are phone-sized.
- **Mac:** takes the two-column Plan, Library and Progress by its window's width, with no size class to go by; its sidebar and Edge Remote are its own. (observed)
- **iPhone:** unchanged, apart from Zephyr Ride joining the tabs ([Riding on iPad and iPhone](ride-on-device.md)).

## Conformance

Status: observed

| Platform | Status | Notes |
| -------- | ------ | ----- |
| Mac | Matches | The two-column Plan, Library and Progress in a wide window, resizing down to one column (observed); otherwise the Mac leads the screens the iPad follows |
| iPhone | Not applicable | This spec is the iPad's; at compact width the iPad is the iPhone |
| iPad | Matches | Checked on the iPad simulator in landscape, portrait and Split View; Stage Manager resizing checked by resizing the simulator's window (observed) |
| Web | Not applicable | This spec is the iPad's |

## Open questions

None.

## Implementations

- iPad: `app/Zephyr/Zephyr/Views/RootView.swift`, `app/Zephyr/Zephyr/Views/RootView+Shell.swift`, `app/Zephyr/Zephyr/Models/AppTab.swift`, `app/Zephyr/Zephyr/Views/PlanView.swift`, `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/ProgressScreen.swift`, `app/Zephyr/Zephyr/Commands/PadCommands.swift`
