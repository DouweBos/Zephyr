# Progress screen

How the rider is developing: their level, fitness, fatigue and form, the power curve with critical power, their rider profile, eFTP by week, weekly load against plan, and recent activities.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Fitness chart](../components/fitness-chart.md), [Power curve chart](../components/power-curve-chart.md)<br>
**Used by:** [App shell](app-shell.md)

## Anatomy

Status: observed

1. Level card, opening Achievements and badges ([Achievements and levels](achievements.md); observed).
2. Range picker: 6 weeks, 3 months, 6 months.
3. Fitness chart.
4. Power curve chart.
5. Rider profile card ([Rider profile](../engine/rider-profile.md)), with:
   - A header with the confidence.
   - The rider type with its symbol and a one-line explanation.
   - Four bars for sprint (5 s), anaerobic (1 min), VO2max (5 min) and threshold (FTP). Each bar is a score out of 100 with its watts, W/kg and multiple of FTP; threshold says "set by you" when it reads a newer hand-set FTP. Strengths are in full accent and the limiter in the warning colour.
   - Strength and limiter lines.
   - A Train my limiter toggle with what it leans towards for this block and, once it switched itself off at a block's end, a note saying so. (confirmed by the maintainer, 2026-12-29)
   - A caption saying how the scores are made, naming the women's or men's table. (observed)
6. eFTP card: current eFTP (or "set by you"), a weekly step line, and how it's estimated. Below the line, a prediction for about four weeks out if the plan is ridden ([FTP prediction](../engine/ftp-prediction.md)): a faded wedge on the chart from today's FTP to the predicted range, and a row labelled "Prediction for <date>" with the range in watts and what it rests on. (observed)
7. Weekly load: done bars over planned bars for the last nine weeks and the next three.
8. Totals card.
9. Time in zones card.
10. New bests card.
10a. Strength: sessions in the last 28 days, then the latest three strength sessions (name, day, sets, volume and load), each opening its activity detail; hidden until a strength session is logged (observed).
11. Gallery: the stills Zephyr Ride kept from the latest six rides, each opening its ride's detail; hidden without stills ([Ride gallery](ride-gallery.md)).
12. Activity detail, from a still or an activity row (a strength session adds a Sets card: each exercise in the variant done, "for Back Squat" when swapped in, "Skipped" when skipped, then its sets ("8 × 22.5 kg", "8 reps", "45 s"), and the session's sets done and volume; observed): date and source, name, time, load, NP, distance and heart rate, the planned session it completed, "View on Strava" for a ride from Strava, the stills, a map of the GPS track, a chart per stream (power, heart rate, cadence, speed, elevation) with its average and highest, time in zones and the laps. A strength session or ride has "How hard was it?" (session RPE 1–10) under its header. (observed)
13. Recent: the last eight activities as an [Activity list](../components/activity-list.md), then All activities.
14. Toolbar (Mac, signed in): Ask Claude About Fitness, opening the [Assistant](assistant.md) on fitness and form. (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No activities | "No rides yet" with Import rides |
| History | Every card filled |
| Strength logged | The Strength card, and strength sessions in Recent opening with their sets (observed) |
| FTP set by hand | eFTP card reads "(set by you)"; the prediction applies to that FTP |
| Enough history and plan ahead | The prediction wedge and row (observed) |
| Too little history or plan | "No prediction yet", with what it needs (observed) |
| Recent all-out effort at all four profile durations | Rider type, explanation, confidence, strengths and limiter (observed) |
| A profile duration missing or not all-out | No type. Missing bars are dashed and read "No recent effort" or "not all-out", and a note names the efforts that would complete the profile (observed) |
| Scores within 6 points | "No limiter stands out". Train my limiter waits for a limiter (observed) |
| Offline | The numbers the backend last computed (`/api/progress`, `/api/achievements`), with "Updated 2 hours ago" under the range picker; Train my limiter disabled with "Needs a connection" ([Zephyr backend](backend.md)) (observed) |

## Rules

Status: observed

- [Mac] [iPhone] Given the rider's history and plan, when Progress shows, then the level card leads and opens the Achievements page. preview `Progress`, test `ProgressionAppTests.swift#theAchievementsPageRenders` (observed)
- [Mac] [iPhone] Given enough power data, when Progress shows, then eFTP comes from a critical-power fit of 3–20 minute bests. test `ProgressTests.swift#eftpComesFromCriticalPower`
- [Mac] [iPhone] Given an FTP set in settings, when Progress shows, then that FTP is used everywhere. test `ProgressTests.swift#ftpOverrideWins`
- [Mac] [iPhone] Given a recent all-out effort at 5 s, 1 min, 5 min and 20 min, when the rider profile card shows, then it shows the type with its explanation, four scores out of 100 with watts, W/kg and multiple of FTP, strengths, limiter and confidence. preview `Rider profile`, preview `Rider profile types`, test `RiderProfileAppTests.swift#theCardRenders` (observed)
- [Mac] [iPhone] Given a profile duration with no recent all-out effort, when the card shows, then there's no type and a note names the efforts that would complete it. preview `Rider profile, not enough data` (observed)
- [Mac] [iPhone] Given VoiceOver, when a profile bar is focused, then it reads the dimension, its score out of 100, watts, W/kg and whether it's a strength or the limiter. preview `Rider profile` (observed)
- [Mac] [iPhone] Given six weeks of power data and a plan ahead, when the eFTP card shows, then it shows a predicted range labelled as a prediction, never a single number, and zones and the plan keep using today's FTP. test `ProgressTests.swift#ftpPredictionIsARangeAndNeverTheFTP`, preview `eFTP` (observed)
- [Mac] [iPhone] Given VoiceOver, when the prediction is focused, then it reads the date, the range in watts and what it rests on. preview `eFTP` (observed)
- [Mac] [iPhone] Given history and a plan, when the weekly load card shows, then it covers twelve weeks with the next three planned. test `ProgressTests.swift#weeklyLoadCoversTwelveWeeks`
- [Mac] [iPhone] Given history, when Progress shows, then all cards show. preview `Progress`
- [Mac] [iPhone] Given a period, when the totals card shows, then it counts activities, time, distance, climbing and load in it, and the streak counts finished weeks in a row at 75% of planned load or more. test `metrics-profile.test.ts#totalsAndTimeInZones`, test `metrics-profile.test.ts#streakCountsWeeksOnPlan`
- [Mac] [iPhone] Given rides in the last four weeks, when time in zones shows, then power streams count by the second, rides without one by their planned workout, else by their intensity. test `metrics-profile.test.ts#totalsAndTimeInZones`, test `metrics-profile.test.ts#heartRateTimeInZonesIsSummedAndRidesWithoutPowerCountByHeartRateAlone`
- [Mac] [iPhone] Given the last four weeks, when new bests show, then only durations that beat every earlier ride are listed. test `DashboardTests.swift#recordsBeatEarlierRidesOnly`

## Interactions

Status: observed

- [Mac] Given Progress, when the user picks Ask Claude About Fitness, then the assistant opens with fitness and form mentioned and "How's my fitness trending?" ready to send. preview `Ask Claude` (observed)
- [Mac] [iPhone] Given the rider profile card, when the rider turns on Train my limiter, then the plan re-plans from today leaning one step towards the limiter's focus. When new rides change the limiter, the plan follows it. Turning it off re-plans without it. test `RiderProfileAppTests.swift#trainMyLimiterIsOffByDefaultAndFollowsTheLimiter` (observed)
- [Mac] [iPhone] Given Train my limiter on, when its block ends, then it switches off and the card says so beside the toggle to turn it back on; turning it on clears the note. test `RiderProfileAppTests.swift#trainMyLimiterRunsForTheBlockThenSwitchesOffWithANote`, test `RiderProfileAppTests.swift#theCardRenders`, preview `Train my limiter` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a woman's profile, when the card shows, then the scores read against the women's table and the caption says so. test `RiderProfileAppTests.swift#sexInTheProfilePicksTheWomensTable`, preview `Rider profile` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given a hand-set FTP newer than the 20-minute best, when the card shows, then threshold reads it, marked "set by you". test `RiderProfileAppTests.swift#aHandSetFTPIsStampedAndReadWhenNewerThanTheTwentyMinuteBest` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given the totals card, when the user picks 7 days, 4 weeks or Year, then the totals follow. preview `Totals`
- [Mac] [iPhone] Given the range picker, when the user picks a range, then the fitness chart and eFTP history follow it. preview `Progress`
- [Mac] [iPhone] Given a recent activity, when the user picks Delete (right-click on the Mac, long press on iPhone) and confirms, then it leaves history and load, and a provider import doesn't bring it back. test `SyncTests.swift#aDeletedActivityStaysDeleted`
- [Mac] [iPhone] Given an activity deleted on another device, when this one refreshes, then it's removed here too: the history comes from the backend, which keeps the deletion. test `SyncTests.swift#aDeletedActivityStaysDeleted` (confirmed by the maintainer)
- [Mac] [iPhone] Given Progress, when it shows, then its fitness, power curve, rider profile, eFTP, weekly load, totals, zones and bests are the backend's, cached for offline. test `SyncTests.swift#progressAndAchievementsComeFromTheBackendAndStayOffline` (observed)
- [Mac] [iPhone] Given a ride recorded offline, when this device refreshes, then it stays in the history while it waits to go up, and goes up first. test `SyncTests.swift#aRideRecordedOfflineWaitsThenGoesUp` (observed)
- [Mac] [iPhone] Given an activity, when the rider opens it, then a detail shows its streams (power, heart rate, cadence, speed, elevation). test `ScreensTests.swift#anActivityOpensWithItsStreamsAndAStravaLink`, test `ActivitySeriesTests.swift#everyStreamBecomesABoundedChartLine`, preview `Activity detail` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given strength sessions logged, when Progress shows, then the Strength card counts the last 28 days and lists the latest three from `/api/strength`, cached for offline. test `StrengthLibraryTests.swift#progressListsTheRecentStrengthSessions` (observed)
- [Mac] [iPhone] [Web] Given a logged strength session, when its detail opens, then each exercise shows its sets as done (swapped and skipped ones named), with the sets done and volume; it counts toward load and XP as any activity. test `StrengthLibraryTests.swift#aStrengthActivityShowsItsSets`, test `progress.test.tsx#a strength session's detail shows its sets` (observed)
- [Mac] [iPhone] Given a strength session or ride, when the rider rates it in its detail, then a strength rating sets its load and ride ratings with power count towards calibrating RPE to load, the card saying how many of 20 there are ([Strength load](../engine/strength-load.md)). test `EffortRatingTests.swift#ratedRidesWithPowerCalibrateStrengthLoad`, preview `Effort rating` (confirmed by the maintainer, 2026-12-29)
- [Mac] [iPhone] Given an activity that came from Strava or was uploaded to it, when its detail shows, then it links out with "View on Strava" ([Route import](../engine/route-import.md)). test `ScreensTests.swift#anActivityOpensWithItsStreamsAndAStravaLink`, test `ActivitySeriesTests.swift#onlyStravaRidesLinkToStrava` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

None.

- **Web:** no ride gallery or Ask Claude. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Zephyr doesn't upload to Strava, so only rides imported from Strava link there (observed); two columns of cards from 1000 points wide, as on iPad ([iPad](ipad.md); confirmed by the maintainer, 2027-01-01; details observed) |
| iPhone | Leads | No gallery: stills stay on the Mac (observed) |
| iPad | Matches | Two columns at regular width ([iPad](ipad.md)); the gallery shows the iPad's own rides' stills (observed) |
| Web | Drift | Built on the backend; what differs and what's left is in [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/ProgressScreen.swift`, `app/Zephyr/Zephyr/Views/AchievementsView.swift`, `app/Zephyr/Zephyr/Components/RiderProfileCard.swift`, `app/Zephyr/Zephyr/Components/TrainMyLimiterToggle.swift`, `app/Zephyr/Zephyr/Views/ActivityDetailView.swift`, `app/Zephyr/Zephyr/Components/EffortRatingCard.swift`, `app/Zephyr/Zephyr/Components/ActivityStreamCharts.swift`, `app/Zephyr/Zephyr/Components/ProgressGalleryCard.swift`, `app/Zephyr/Zephyr/Components/StrengthHistoryViews.swift`
- iPhone: `app/Zephyr/Zephyr/Views/ProgressScreen.swift`, `app/Zephyr/Zephyr/Components/RiderProfileCard.swift`, `app/Zephyr/Zephyr/Components/TrainMyLimiterToggle.swift`, `app/Zephyr/Zephyr/Views/ActivityDetailView.swift`, `app/Zephyr/Zephyr/Components/EffortRatingCard.swift`, `app/Zephyr/Zephyr/Components/ActivityStreamCharts.swift`, `app/Zephyr/Zephyr/Components/StrengthHistoryViews.swift`
- Shared: `Packages/ZephyrKit/Sources/ZephyrKit/Metrics/ActivitySeries.swift`
