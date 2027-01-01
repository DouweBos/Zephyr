# Workout import

Bringing a workout file from Zwift, TrainerRoad-style ERG and MRC files or a Garmin FIT workout into Your workouts, through a preview that shows what it parsed to and what it couldn't keep as written.

**Level:** composite<br>
**Leads:** both<br>
**Uses:** [Workout profile](../components/workout-profile.md), [Workout import engine](../engine/workout-import.md)<br>
**Used by:** [Library screen](library-screen.md)

## Anatomy

Status: observed

### Starting an import

1. Library toolbar: Import workout (tray with arrow), beside New workout. It opens the system file picker filtered to Zwift workouts (.zwo), ERG and MRC files, and FIT files.
2. Mac: a workout file dragged from Finder onto the library list; while it hovers, a dashed accent outline marks the list as the drop target.
3. From outside Zephyr: a workout file opened with Zephyr (Finder's Open With, or a tap in Files), or shared to Zephyr from another app's share sheet on iPhone, opens the preview over whatever screen is showing. Zephyr is offered as an alternate viewer for .zwo, .erg, .mrc and .fit files, never claiming them as their default app.

### Import preview (a sheet)

1. Toolbar: Cancel, Save (enabled while the workout has a name). Title "Import workout". Save opens the builder on the new workout when steps the file left open (until lap, or a heart-rate, power or calorie condition) were given a length, so the rider can set them; otherwise it just saves.
2. Summary card: the file's kind and name ("Zwift workout · Over-unders.zwo"), the profile, then Duration, Load (TSS), IF and Kind (the category it's named as, in its colour), and a line that targets are % of FTP with the watts shown at the rider's FTP.
3. Name and Notes fields, filled from the file's name and description (the file name when it has none), and a line that it's saved to Your workouts, where it can be edited, swapped into the plan and ridden.
4. What wasn't kept as written: a caution panel "Not kept as written" with one line per thing the file asked for that Zephyr rides differently (an open step given a length, a heart-rate target ridden as a free ride, a message after the first interval, a block Zephyr doesn't know); or, when everything came across, "Every step came across as written."
5. Step by step: the [Library screen](library-screen.md)'s step breakdown of the parsed workout at the rider's FTP.

### When it can't be read

A red banner above Your workouts on the library, with the reason, dismissable.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Everything came across | "Every step came across as written." under the fields |
| Some of it ridden differently | The "Not kept as written" panel, a line each |
| Name cleared | Save disabled |
| Signed out | Import workout, a drop and a file opened with Zephyr ask the rider to sign in first, as New workout does |
| Opened from outside, can't be read | The reason as a toast over the current screen |
| Not a workout file | Banner: the file isn't one Zephyr reads, naming the four kinds it does |
| Broken file | Banner naming the file and why: broken XML at a line, no workout section, times going backwards at a line, a line that isn't a time and a target, a damaged or cut-short FIT file |
| Another sport | Banner: it's a running (or other sport's) workout; Zephyr imports cycling workouts |
| A FIT file that isn't a workout | Banner: it's a FIT file but not a workout, such as a recorded ride |
| No steps | Banner: the file has no steps to ride |
| Can't be opened | Banner: Zephyr couldn't open it; check it's downloaded |

## Rules

Status: observed

- [Mac] [iPhone] Given a Zwift or a FIT workout file, when the preview shows, then its kind and file name, profile, duration, load, IF and kind sit above the name and notes, then what wasn't kept as written, then its steps. preview `Workout import, FIT with notes`
- [Mac] [iPhone] Given a Zwift and a FIT file, when the snapshot tests run, then the preview renders at the Mac's and iPhone's widths to `build/snapshots/import/` (`import-zwo-mac`, `import-zwo-iphone`, `import-fit-mac`, `import-fit-iphone`). test `WorkoutImportTests.swift#theImportPreviewRendersForZwiftAndFIT`
- [Mac] [iPhone] Given a file that came across whole, when the preview shows, then it says every step came across as written. preview `Workout import, Zwift`
- [Mac] [iPhone] Given an imported workout, when it's saved under a new name and notes, then it's one of Your workouts like a built one: found by id, opening in the builder at the same length (an on/off set as one intervals block, a set that recovers free as its steps), and syncing as the builder's do. test `WorkoutImportTests.swift#anImportedWorkoutSavesEditsAndSyncsLikeABuiltOne`
- [Mac] [iPhone] Given a file that can't be imported, when the rider picks it, then the banner says why in a sentence and nothing is saved. test `WorkoutImportTests.swift#unreadableFilesSayWhy`
- [Mac] [iPhone] Given the file picker, when it opens, then it offers .zwo, .erg, .mrc and .fit files, declared as imported types by their extensions. test `WorkoutImportTests.swift#unreadableFilesSayWhy`
- [Mac] [iPhone] Given an imported file, when the rider saves it, then the builder opens on the new workout only when its open steps were adjusted. test `WorkoutImportTests.swift#savingOpensTheBuilderOnlyWhenOpenStepsWereAdjusted` (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] [iPhone] Given the library signed in, when the rider taps Import workout and picks a file, then the import preview opens on it. no coverage: the system file picker isn't driven in unit tests
- [Mac] Given the library, when the rider drops a workout file from Finder on the list, then the import preview opens on it, the outline showing while it hovers. no coverage: drag and drop isn't driven in unit tests
- [Mac] [iPhone] Given the preview, when the rider taps Save, then the workout lists under Your workouts; Cancel saves nothing. test `WorkoutImportTests.swift#anImportedWorkoutSavesEditsAndSyncsLikeABuiltOne`
- [Mac] [iPhone] Given the error banner, when the rider dismisses it, then it's gone. no coverage: a banner dismiss isn't UI-tested
- [Mac] [iPhone] Given a workout file, when the rider opens it with Zephyr from Finder or Files, or shares it to Zephyr from another app, then the import opens on it. test `WorkoutImportTests.swift#aWorkoutFileOpenedWithZephyrOpensItsImport` (confirmed by the maintainer, 2026-12-29)

## Platform notes

Status: observed

- **Mac:** drop from Finder and Open With as well as the picker; the preview opens at least 620 × 720. The Mac's share menu doesn't list Zephyr (that would need a share extension); Open With covers files.
- **iPhone:** the Files picker, a file tapped in Files and the share sheet, as iPhone has no Finder to drag from; files open in place, and a shared copy iOS puts in Documents/Inbox is removed once read. The preview fills the screen.
- **Web:** files come from the browser's file picker or a drop, and the backend parses them. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | Open With checked through the open-URL handler and the declared document types, not by Finder |
| iPhone | Leads | Checked in snapshot renders at 390 pt, not on a device; Files and the share sheet not tried on a device |
| iPad | Matches | The Mac's layout at regular width, the iPhone's at compact ([iPad](ipad.md)); checked on the simulator (observed) |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/WorkoutImportSheet.swift`, `app/Zephyr/Zephyr/Domain/WorkoutImportModel.swift`, `app/Zephyr/Zephyr/Domain/AppSession+WorkoutFiles.swift`, `app/Zephyr/Zephyr/Views/RootView.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+CustomWorkouts.swift`, `app/Zephyr/Zephyr/Info.plist`
- iPhone: `app/Zephyr/Zephyr/Views/LibraryView.swift`, `app/Zephyr/Zephyr/Views/WorkoutImportSheet.swift`, `app/Zephyr/Zephyr/Domain/WorkoutImportModel.swift`, `app/Zephyr/Zephyr/Domain/AppSession+WorkoutFiles.swift`, `app/Zephyr/Zephyr/Views/RootView.swift`, `app/Zephyr/Zephyr/Domain/TrainingStore+CustomWorkouts.swift`, `app/Zephyr/Zephyr/Info.plist`
