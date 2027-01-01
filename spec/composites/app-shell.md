# App shell

The frame around every screen: a tab bar on iPhone, a sidebar on the Mac and on a wide iPad (the iPhone's tab bar on a narrow one), and the sheets any screen can raise (indoor ride, strength session, sign-in, onboarding), plus the toast that confirms actions. Signed out it's read only: sample plans and the workout catalog; everything personal needs an account.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [iPad](ipad.md), [Riding on iPad and iPhone](ride-on-device.md), [Sample plans](sample-plans.md), [Today screen](today-screen.md), [Session detail](session-detail.md), [Plan screen](plan-screen.md), [Library screen](library-screen.md), [Indoor ride](indoor-ride.md), [Strength session](strength-session.md), [Progress screen](progress-screen.md), [Connections screen](connections-screen.md), [Settings and onboarding](settings-onboarding.md), [Edge remote](edge-remote.md), [Riders on one Mac](riders.md)

## Anatomy

Status: observed

- Signed in, iPhone: tab bar with Today, Plan, Progress, Zephyr Ride, Settings. Library, Sample plans and Connections are reached from Plan and Settings. While the Mac rides, the [ride companion](ride-companion.md) covers the tabs, unless the phone is riding itself. (confirmed by the maintainer, 2026-12-28 scope decision; Zephyr Ride on the phone confirmed by the maintainer, 2027-01-01: iPad is supported with its own layouts, not a scaled iPhone app; riders can ride on an iPad on a stand or an iPhone in a holder, through the ride engine)
- Signed in, iPad at regular width: the Mac's sidebar without the Edge Remote, with Settings as an item; at compact width the iPhone's tab bar ([iPad](ipad.md)). (observed)
- Signed in, Mac: sidebar with Today, Plan, Progress, Zephyr Ride, Library, Sample Plans, Connections, Edge Remote; settings in the Settings window (⌘,).
- Mac, signed in or out: the [rider switcher](riders.md) at the foot of the sidebar, and "Who's riding?" over the window at launch while several riders are signed in. (observed)
- Signed in, Mac: the [Assistant](assistant.md) docked on the right of every screen, full height, toggled by the toolbar's sparkles button; it stays put as the rider moves between screens and makes way while Zephyr Ride rides. (observed)
- Signed out, iPhone: tab bar with Sample Plans, Library, Zephyr Ride, Settings (sign-in and appearance only). (observed)
- Signed out, iPad at regular width: sidebar with Sample Plans, Library, Zephyr Ride and Settings. (observed)
- Signed out, Mac: sidebar with Sample Plans, Library and Zephyr Ride (offline, no account needed); the Settings window offers sign-in and appearance.
- A toast floats over the bottom edge, in glass.
- Full-screen covers (iPhone) or large sheets (Mac) for the indoor ride and onboarding; a sheet for the strength session and sign-in.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Account loading | A spinner, so neither shell flashes |
| Several riders signed in, at launch (Mac) | Who's riding? until a rider is picked; then that rider's shell (observed) |
| Signed out | The read-only shell, on Sample Plans |
| Signed in, not onboarded | Onboarding covers everything until finished |
| Signed in, onboarded | The last selected tab, Today on launch |
| A ride in progress | The ride cover; the tabs stay underneath |
| A ride on the Mac nearby (iPhone, iPad), not riding itself | The ride companion covers the tabs as the ride opens; closed, a banner at the top brings it back (confirmed by the maintainer, 2026-12-28 scope decision) |
| An action finished (swap, import, save) | A toast for three seconds, dismissible |

## Rules

Status: observed

- [Mac] [iPhone] Given a signed-in rider who hasn't finished onboarding, when the app opens, then onboarding shows first. test `TodayTests.swift#notOnboardedShowsOnboarding`
- [Mac] [iPhone] Given signed out, when the app opens, then the read-only tabs show and onboarding doesn't. test `AccessTests.swift#signedOutIsReadOnly`
- [Mac] [iPhone] Given signed out, when a personal action runs (a ride, strength, sync, replan), then sign-in opens instead. test `AccessTests.swift#personalActionsAskToSignIn`
- [Mac] [iPhone] Given a rider signs in for the first time, when sign-in finishes, then onboarding starts; signing out returns to the read-only shell. test `AccessTests.swift#signingInStartsOnboardingAndSigningOutReturnsToBrowsing`
- [Mac] [iPhone] [iPad] Given any screen, when the shell shows, then the tabs or sidebar items are the ones listed above. preview `Root`, preview `Root, iPad`, test `DeviceShellTests.swift#regularWidthIPadGetsTheMacsSidebarWithoutTheEdgeRemote`, test `DeviceShellTests.swift#compactWidthGetsThePhonesTabs`
- [Mac] Given the Mac, when the user opens the Training menu, then it offers start ride, start strength, ease the next days, import, send workouts, sync and refresh weather. no coverage: menus aren't UI-tested

### Decided

- Library gets no iPhone tab of its own; it stays reached from Plan. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPad] Given the Mac, or an iPad with a keyboard, when the user presses ⌘1 to ⌘8, then the matching sidebar item opens. no coverage: menus aren't UI-tested
- [Mac] Given the Mac signed in, when the user presses ⌃⌘A or clicks the toolbar's sparkles, then the assistant shows or hides beside the screen. test `AssistantChatTests.swift#theToolbarToggleShowsAndHidesThePanel` (observed)
- [Mac] [iPhone] Given a toast, when the user taps its close button, then it goes away. preview `Root`

## Platform notes

Status: observed

- **Mac:** settings live in the Settings window, as on every Mac app; the Edge Remote is Mac-only because the Edge pairs with the Mac over Bluetooth.
- **iPad:** the Mac's sidebar where the window is wide and the iPhone's tabs where it's narrow; Settings is a sidebar item, there's no Edge Remote, rider switcher or docked assistant ([iPad](ipad.md)). (observed)
- **Web:** phone widths get the iPhone's tab bar (Today, Plan, Progress, Settings), wide ones the Mac's sidebar without Zephyr Ride or the Edge Remote; no rider switcher or assistant. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad | Matches | Sidebar at regular width, tabs at compact ([iPad](ipad.md)) (observed) |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/RootView.swift`, `app/Zephyr/Zephyr/Commands/ZephyrCommands.swift`
- iPhone: `app/Zephyr/Zephyr/Views/RootView.swift`
- iPad: `app/Zephyr/Zephyr/Views/RootView.swift`, `app/Zephyr/Zephyr/Views/RootView+Shell.swift`
