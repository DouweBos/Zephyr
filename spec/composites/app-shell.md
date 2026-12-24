# App shell

The frame around every screen: a tab bar on iPhone, a sidebar on the Mac and iPad, and the sheets any screen can raise (indoor ride, strength session, sign-in, onboarding), plus the toast that confirms actions.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Today screen](today-screen.md), [Session detail](session-detail.md), [Plan screen](plan-screen.md), [Library screen](library-screen.md), [Indoor ride](indoor-ride.md), [Strength session](strength-session.md), [Progress screen](progress-screen.md), [Connections screen](connections-screen.md), [Settings and onboarding](settings-onboarding.md), [Edge remote](edge-remote.md)

## Anatomy

Status: observed

- iPhone: tab bar with Today, Plan, Progress, Settings. Library and Connections are reached from Plan and Settings.
- Mac: sidebar with Today, Plan, Progress, Library, Connections, Edge Remote; settings in the Settings window (⌘,).
- A toast floats over the bottom edge, in glass.
- Full-screen covers (iPhone) or large sheets (Mac) for the indoor ride and onboarding; a sheet for the strength session and sign-in.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| First launch, not onboarded | Onboarding covers everything until finished |
| Onboarded | The last selected tab, Today on launch |
| A ride in progress | The ride cover; the tabs stay underneath |
| An action finished (swap, import, save) | A toast for three seconds, dismissible |

## Rules

Status: observed

- [Mac] [iPhone] Given the rider hasn't finished onboarding, when the app opens, then onboarding shows first. test `TodayTests.swift#notOnboardedShowsOnboarding`
- [Mac] [iPhone] Given any screen, when the shell shows, then the tabs or sidebar items are the ones listed above. preview `Root`
- [Mac] Given the Mac, when the user opens the Training menu, then it offers start ride, start strength, ease the next days, import, send workouts, sync and refresh weather. no coverage: menus aren't UI-tested

## Interactions

Status: observed

- [Mac] Given the Mac, when the user presses ⌘1 to ⌘6, then the matching sidebar item opens. no coverage: menus aren't UI-tested
- [Mac] [iPhone] Given a toast, when the user taps its close button, then it goes away. preview `Root`

## Platform notes

Status: observed

- **Mac:** settings live in the Settings window, as on every Mac app; the Edge Remote is Mac-only because the Edge pairs with the Mac over Bluetooth.
- **iPad:** follows the Mac's sidebar in regular width, with Settings as a sidebar item instead of the Edge Remote.

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac      | Leads      |       |
| iPhone   | Leads      |       |
| iPad     | Unverified | Sidebar in regular width, tabs in compact (Slide Over) |

## Open questions

- Should Library get its own iPhone tab? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/RootView.swift`, `app/Zephyr/Zephyr/Commands/ZephyrCommands.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Views/RootView.swift`
