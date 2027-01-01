# Anonymous usage data

What Zephyr sends to PostHog about how it's used, behind the rider's consent, on the Mac and the iPhone. It works the way Argus's does: a random install id, two consent levels, and a fixed catalog of events with no personal data in it.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Settings and onboarding](settings-onboarding.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. **The install id:** a random UUID kept in the Mac's or iPhone's own settings. It belongs to the device, not to a rider: every rider on a shared Mac gets the same one. It's never linked to an account, and no event identifies anyone.
2. **The consent:** one per install, shared by every rider. "Just count me" (the default) or "Share anonymous data". Onboarding asks once, and Settings › Privacy changes it ("Anonymous usage & crash reports").
3. **The heartbeat:** one `$pageview` per launch, carrying only `product` (`zephyr`) and the app version. It's sent even under "Just count me", which is what lets installs be counted, as Argus does.
4. **The catalog** (only with "Share anonymous data"). Every event carries `product` (`zephyr`: the PostHog project, Houwert, is shared by all of the maintainer's apps), `app_version`, `build_number`, `platform` and `client` (`macos` or `ios`), `os_version`, `device_model` (the hardware id, `Mac15,3`, never the name the rider gave the device), and `is_testflight` on the iPhone.

| Event | When | Properties |
| ----- | ---- | ---------- |
| `app_launched` | Each launch | none |
| `$screen` | A tab is chosen, or a session's detail opens | `$screen_name`: the tab's route name (`today`, `plan`, `progress`, `library`, `connections`, `remote`, `settings`, `samplePlans`, `zephyrRide`) or `session`, never a title or an id |
| `action_performed` | A menu, shortcut, button or launch action goes through the app's one action handler | `action`: the action's name (`startRide`, `replanTired`, `syncNow`, …) |
| `ride_started` | A ride's clock starts | `kind`: `indoor`, `route`, `free_ride`, `workout` or `event`; `planned`: whether it rides a planned session |
| `ride_ended` | A ride is saved, or closed unsaved after it started | `kind`; `saved`; `duration_bucket`: `<15m`, `15-30m`, `30-60m`, `60-90m` or `90m+` |
| `strength_logged` | A strength session is logged | `planned` |
| `onboarding_completed` | Build my plan | `from_sample`: whether it began from a sample plan |
| `signed_in` | A rider signs in (not at launch) | none |
| `session_shuffled` | Shuffle on a session | `found`: whether something similar fitted |
| `activity_rated` | A ride's effort is rated | none |
| `ftp_accepted` | A test's FTP is accepted | none |
| `telemetry_enabled`, `telemetry_disabled` | The consent changes, sent while sharing is still on | none |
| `$exception` | A sync, sign-in or connection fails; an Objective-C exception; a crash or hang that MetricKit reports on the next launch | `$exception_type` (the error's domain and code), `$exception_message` (paths and emails stripped, at most 2,000 characters), `$exception_level`, `source` (`sync`, `sign_in`, `connections`, `uncaughtException`, `metrickit`); crashes add the scrubbed stack and `crashed_app_version` |

5. **Never sent:** names, emails, account or rider ids, anything typed, health data (HRV, resting heart rate, sleep, how the rider feels, soreness, effort ratings' values), GPS or any location, power, heart rate, cadence, speed, distance, TSS, FTP or weight, ride files (FIT, GPX, .zwo), route names, plan or workout contents, Claude chats. No autocapture, no screen swizzling, no session replay, no app-lifecycle events, no feature flags: everything sent is in the table above.

## States

Status: observed

| State | What's sent |
| ----- | ----------- |
| No key built in (every local build, and any build without `ZEPHYR_POSTHOG_KEY`) | Nothing at all |
| Mock (`-ZephyrMock YES`), previews and tests | Nothing at all, even with a key |
| Debug build with a key | Nothing, unless launched with `-ZephyrTelemetry YES` |
| Release build, "Just count me" (default) | The launch heartbeat only |
| Release build, "Share anonymous data" | The heartbeat and the catalog |

## Rules

Status: observed

- [Mac] [iPhone] Given "Just count me", when Zephyr launches and is used, then only the launch heartbeat with the app version is sent: no catalog event, screen or error. test `TelemetryTests.swift#presenceSendsOnlyTheLaunchHeartbeatWithTheVersion`
- [Mac] [iPhone] Given "Share anonymous data", when Zephyr is used, then catalog events, screens and errors are sent with the base properties. test `TelemetryTests.swift#fullSendsTheCatalogScreensAndErrorsWithBaseProperties`
- [Mac] [iPhone] Given sharing, when an action runs through the app's handler or a tab or session opens, then `action_performed` and `$screen` carry the action's and screen's route names only. test `TelemetryAppTests.swift#actionsAndScreensAreRoutedThroughTheSession`
- [Mac] [iPhone] Given sharing, when a ride starts and ends, then it reports its kind, whether it was planned, whether it was saved and a duration bucket, and no power, heart rate, distance, load or exact time. test `TelemetryAppTests.swift#aRideStartsAndEndsWithItsKindAndABucketOnly`, test `TelemetryTests.swift#ridesLeaveWithBucketsNotNumbers`
- [Mac] [iPhone] Given a ride opened and closed without its clock starting, when it closes, then no ride is reported. test `TelemetryAppTests.swift#aRideNeverStartedIsNoRide`
- [Mac] [iPhone] Given sharing, when the session's functions rate a ride or finish onboarding, then their events are sent. test `TelemetryAppTests.swift#theSessionsFunctionsReportWhatTheyDid`
- [Mac] [iPhone] Given a store fails, when the error is reported, then it goes with its type and source, its message stripped of paths and emails. test `TelemetryAppTests.swift#storeErrorsArriveWithTheirTypeAndSource`, test `TelemetryTests.swift#scrubbingTakesOutPathsAndEmails`
- [Mac] [iPhone] Given the mock, previews, tests, no key, or Debug without `-ZephyrTelemetry YES`, when anything happens, then nothing is sent. test `TelemetryAppTests.swift#theMockAndTestsNeverSend`, test `TelemetryTests.swift#onlyAReleaseBuildWithAKeySendsAndTheMockNever`, test `TelemetryTests.swift#noSinkSendsNothingInAnyMode`
- [Mac] [iPhone] Given a crash or hang, when Zephyr next launches, then MetricKit's report is sent as `$exception` with a scrubbed stack, while sharing. no coverage: MetricKit delivers nothing in tests or the simulator

## Interactions

Status: observed

- [Mac] [iPhone] Given sharing, when the rider turns "Anonymous usage & crash reports" off, then `telemetry_disabled` is sent and flushed, and after it nothing but the next launch's heartbeat. test `TelemetryAppTests.swift#optingOutStopsEverythingButTheSwitchItself`, test `TelemetryTests.swift#optingOutRecordsItselfThenStopsEverything`
- [Mac] [iPhone] Given the choice is made, when Zephyr relaunches, then it's kept and onboarding doesn't ask again. test `TelemetryTests.swift#theChoiceIsKeptAndAnsweredOnce`
- [Mac] [iPhone] Given Settings › Privacy, when it shows, then the toggle and what off and on send are there. preview `Settings`

## Platform notes

Status: observed

- **Mac and iPhone:** the same events, properties and consent; `client` and `platform` tell them apart. `is_testflight` is iPhone-only (the Mac ships through Sparkle).
- **Shared Mac:** the consent and install id are the Mac's, not a rider's, like the appearance setting: a rider switch neither asks again nor sends anything.
- **Key:** `ZEPHYR_POSTHOG_KEY` in the xcconfig is empty; the release lane passes the `POSTHOG_KEY` secret to both builds on the command line. PostHog's EU host.
- **Web:** follows these rules and event names with `client` `web` ([Zephyr for web](web-app.md)), sending nothing until the build has a PostHog key. (observed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| iPad | Matches | As the iPhone |
| Web | Matches | Built (`web/src/app/lib/telemetry.ts`), inert until `VITE_POSTHOG_KEY` is set; see [Zephyr for web](web-app.md) |

## Open questions

- Whether to add per-feature events (Zephyr Ride's route picker, the workout builder, the companion) as those features are next touched, as Argus's "a feature ships with its events" rule asks. Owner: the maintainer.

## Implementations

- Mac: `Packages/ZephyrKit/Sources/ZephyrKit/Telemetry/Telemetry.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Telemetry/TelemetryEvent.swift`, `app/Zephyr/Zephyr/Telemetry/AppTelemetry.swift`, `app/Zephyr/Zephyr/Telemetry/PostHogTelemetrySink.swift`, `app/Zephyr/Zephyr/Telemetry/CrashDiagnostics.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Telemetry.swift`, `app/Zephyr/Zephyr/Views/OnboardingPrivacyStep.swift`
- iPhone: `Packages/ZephyrKit/Sources/ZephyrKit/Telemetry/Telemetry.swift`, `app/Zephyr/Zephyr/Telemetry/AppTelemetry.swift`, `app/Zephyr/Zephyr/Telemetry/PostHogTelemetrySink.swift`, `app/Zephyr/Zephyr/Domain/AppSession+Telemetry.swift`, `app/Zephyr/Zephyr/Views/OnboardingPrivacyStep.swift`
