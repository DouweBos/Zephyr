# Workout import

How a workout file becomes one of the rider's own workouts: which formats are read, how each one's targets turn into shares of FTP in the catalog's notation, and what's ridden differently from the file.

**Level:** engine<br>
**Used by:** [Workout import](../composites/workout-import.md), [Custom workouts](custom-workouts.md)

## Model

Status: observed

- **One result for every format:** a file is read into a name, a description and a [Workout library](workout-library.md) notation string, the same thing the builder saves ([Custom workouts](custom-workouts.md)), plus a sentence for each thing that wasn't kept as written. Targets end up as whole percentages of FTP, so an imported workout follows the rider's FTP like a built one (convention: Zephyr). The kind of file is known by its extension, or by its first bytes when the extension says nothing.
- **Zwift (.zwo):** XML with a name, description and sport; element and attribute names read regardless of case, as Zwift does. Warmup, Cooldown and Ramp run from PowerLow to PowerHigh (Zwift's reading, and how Zephyr's own .zwo export writes them); a Ramp is a general ramp (`ramp4@60-90`), counted as work, unless it's placed as the warm-up or cool-down (below). SteadyState and SolidState are steady steps, a PowerLow–PowerHigh pair kept as a range. IntervalsT is a repeated on/off pair with Cadence and CadenceResting. FreeRide is a free ride at the builder's 60% expected effort; MaxEffort an all-out step whose expected effort follows its length as the catalog's do. Text events become cues timed from their block's start; in an IntervalsT only the first rep's are kept, and they show every rep. A sport other than bike is refused. Blocks spelled out one by one fold into a set when two to four steps repeat back to back, work first (convention: Zephyr).
- **ERG and MRC:** a course header (`KEY = value` lines and a units line) and course data as time–target points joined by straight lines; a level segment is a steady step, a sloped one a general ramp, placed as for Zwift. Time is minutes unless the units line says seconds or milliseconds. MRC targets are % of FTP; ERG targets are watts, read against the header's FTP, else the rider's (said in a note). Course text (seconds from the start, then the message) becomes cues on the step it falls in. Repeats fold as for Zwift.
- **FIT workouts:** a FIT 2.0 file of type workout, decoded by Zephyr itself with both checksums checked, either byte order, and developer fields skipped. Sport must be cycling or generic. Each workout step becomes a step:
  - Durations: time as written; open (until lap) gets 10 min when it's a warm-up or cool-down and 5 min otherwise; distance is timed at 30 km/h; a heart-rate, power or calorie condition gets the open length.
  - Power: a zone 1–7 rides Coggan's band for it ([Power zones](power-zones.md)); a custom range of 0–1000 is % of FTP and above 1000 is watts plus 1000, read against the rider's FTP, as the FIT profile defines.
  - Heart rate: ridden as a free ride, with the target as a cue ("Heart rate 140–150 bpm") and the expected effort of the matching Friel zone on the rider's threshold heart rate; a custom value up to 100 is % of max heart rate, above it beats plus 100 (FIT profile).
  - Cadence (as the target or the secondary target): the middle of the range as the step's cadence; with no power target it's a free ride.
  - Open, speed, grade and resistance targets: a free ride at an expected 50% for rest and recovery, 55% to warm up or cool down, 60% otherwise.
  - The step's name and notes become its cue.
  - Repeat steps wrap the steps since the step they point back to, nesting when they nest; repeat-until-time divides the time by the set's length, until-distance times it at 30 km/h, and an until-heart-rate or power condition is ridden once.
- **Ramps placed:** a general ramp that opens the workout climbing to at most 80% is its warm-up, one that closes it falling from at most 80% its cool-down; any other ramp stays general, named Ramp and counted for the category where it passes (convention: Zephyr; the catalog's warm-ups and cool-downs stay within 75%, [Workout library](workout-library.md)).
- **Open steps flagged:** an import whose steps ran until lap or a condition, and so were given the open length, is marked adjusted, and the preview's Save opens the builder on it.
- **What's said:** a note for each open step given a length, distance timed at 30 km/h, heart-rate target ridden free, repeat condition approximated, message timed past its block or after a set's first rep, cadence on a ramp (the notation has none), block skipped for having no duration or power, and element Zephyr doesn't know.
- **What's refused, with a sentence:** a file that isn't one of the four kinds, broken XML (with its line), no workout section, ERG times going backwards or a data line that isn't a time and a target (with its line), a FIT file that's damaged, cut short or not a workout, another sport's workout, and a file with no steps.

## Parameters

Status: observed

| Parameter | Value | Basis |
| --------- | ----- | ----- |
| Free ride expected effort (Zwift FreeRide, FIT active open target) | 60% | convention: the builder's default ([Custom workouts](custom-workouts.md)) |
| Free ride expected effort, FIT rest / warm-up and cool-down | 50% / 55% | unreviewed |
| All-out expected effort by length | 200% to 15 s, 170% to 30 s, 150% to 1 min, 130% to 3 min, 120% to 5 min, 110% beyond | convention: the catalog's all-out steps ([Workout library](workout-library.md)) |
| FIT power zone bands | Z1 45–55%, Z2 56–75%, Z3 76–90%, Z4 91–105%, Z5 106–120%, Z6 121–149%, Z7 150–170% | convention: Coggan zones ([Power zones](power-zones.md)); Z1 and Z7 given a riding range |
| FIT heart-rate zone expected effort | Z1 50%, Z2 65%, Z3 80%, Z4 92%, Z5 102% | unreviewed |
| FIT custom power encoding | 0–1000 % FTP, > 1000 watts + 1000 | [E1] |
| FIT custom heart-rate encoding | 0–100 % max heart rate, > 100 bpm + 100 | [E1] |
| Open step length | 10 min warm-up and cool-down, 5 min otherwise | unreviewed |
| Distance timed at | 30 km/h | unreviewed |
| Steps folded into a set | runs of 2–4 repeated at least twice, starting with the harder step | convention: Zephyr |
| Highest target of a placed warm-up or cool-down ramp | 80% | convention: Zephyr, above the catalog's 75% tops |

## Rules

Status: observed

- [Engine] Given a Zwift file with every block, case variants, text events and an unknown element, when it's imported, then each block maps as above, the name and description come across, and every message or block not kept is named. test `WorkoutImportTests.swift#aZwiftWorkoutKeepsEveryBlock`, test `workouts.test.ts#aZwiftWorkoutKeepsEveryBlock`
- [Engine] Given sets spelled out step by step in a Zwift or MRC file, when they're imported, then they fold into `Nx(…)`. test `WorkoutImportTests.swift#spelledOutSetsFoldIntoRepeats`, test `workouts.test.ts#spelledOutSetsFoldIntoRepeats`
- [Engine] Given a workout Zephyr exported as .zwo, when it's imported, then it comes back with the same notation, length and load. test `WorkoutImportTests.swift#zwoWrittenByZephyrReadsBackTheSame`, test `workouts.test.ts#zwoWrittenByZephyrReadsBackTheSame`
- [Engine] Given ERG and MRC files in minutes, seconds and milliseconds, with and without an FTP, when they're imported, then ramps and steps come out at the right shares of FTP and course text becomes cues. test `WorkoutImportTests.swift#ergAndMrcFilesTurnPointsIntoSteps`, test `workouts.test.ts#ergAndMrcFilesTurnPointsIntoSteps`
- [Engine] Given a FIT workout with zone, % FTP and watt power targets, a secondary cadence, open, heart-rate and distance steps and a repeat, when it's imported, then each maps as above with a note where it's ridden differently. test `WorkoutImportTests.swift#fitWorkoutsMapEveryTarget`, test `workouts.test.ts#fitWorkoutsMapEveryTarget`
- [Engine] Given a FIT workout with nested repeats, repeat-until-time, a repeat pointing nowhere, big-endian definitions and developer fields, when it's imported, then the sets nest and the bad repeat is skipped with a note. test `WorkoutImportTests.swift#fitRepeatsNestAndBigEndianDefinitionsRead`, test `workouts.test.ts#fitRepeatsNestAndBigEndianDefinitionsRead`
- [Engine] Given any imported workout, when it's saved, then it opens in the builder at the same length and rides with a load like a built one. test `WorkoutImportTests.swift#importedWorkoutsOpenInTheBuilderAndRideLikeBuiltOnes`, test `workouts.test.ts#importedWorkoutsOpenInTheBuilderAndRideLikeBuiltOnes`
- [Engine] Given broken, empty, damaged, cut-short, running, activity and unknown files, when they're imported, then each is refused with its own sentence. test `WorkoutImportTests.swift#badFilesSayWhatsWrong`, test `workouts.test.ts#badFilesSayWhatsWrong`
- [Engine] Given a file without a telling extension, when it's imported, then its first bytes say what it is. test `WorkoutImportTests.swift#filesAreKnownByContentWhenTheExtensionSaysNothing`, test `workouts.test.ts#filesAreKnownByContentWhenTheExtensionSaysNothing`
- [Engine] Given a ramp in the middle of a workout, when it's imported, then the notation writes it as a general ramp, named so and counted for the category. test `WorkoutSetsAndRampsTests.swift#aRampMidWorkoutIsAGeneralRampCountedForTheCategory`, test `workouts.test.ts#aRampMidWorkoutIsAGeneralRampCountedForTheCategory` (confirmed by Douwe, 2026-12-29)
- [Engine] Given FIT steps until lap and files that are all timed, when they're imported, then only the former is marked adjusted. test `WorkoutSetsAndRampsTests.swift#onlyStepsGivenAnOpenLengthMarkTheImportAdjusted`, test `workouts.test.ts#onlyStepsGivenAnOpenLengthMarkTheImportAdjusted`

### Decided

- FIT heart-rate steps stay free rather than ERG at an expected power. (confirmed by Douwe, 2026-12-29)

## Evidence

Status: observed

Last reviewed: never

- [E1] Garmin (2024). FIT SDK profile (Profile.xlsx): workout and workout_step messages, and the Encoding Workout Files cookbook. https://developer.garmin.com/fit/cookbook/encoding-workout-files/. Supports: the FIT step, duration, target and repeat encodings, including the 1000 and 100 offsets for watts and beats. Grade: practice
- [E2] Zwift workout file reference (community documentation of the .zwo format). https://github.com/h4l/zwift-workout-file-reference. Supports: the block elements and attributes read from .zwo files. Grade: practice

Disagreements and gaps:

- No study maps heart-rate zones to power for a free ride's expected effort; the values put each Friel zone inside the Coggan band it usually rides at, and are a guess until reviewed.
- FIT power zones are the rider's own on their Garmin; Coggan's bands are used because Zephyr's targets are written against them.

## Open questions

None.

## Implementations

Runs: on the Mac and iPhone in ZephyrKit today; moves to the backend's TypeScript engine, with its rule proofs moving to TypeScript tests and the Swift deleted when the apps switch to the API ([Zephyr backend](../composites/backend.md); confirmed by @DouweBos, 2026-12-29).

- `Packages/ZephyrKit/Sources/ZephyrKit/Library/WorkoutImport.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/ZwoReader.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/CourseFileReader.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Library/FITWorkoutReader.swift`
- `Packages/ZephyrKit/Sources/ZephyrKit/Sync/FITDecoder.swift`
- `engine/src/library/workoutImport.ts`
- `engine/src/library/importPieces.ts`
- `engine/src/library/zwoReader.ts`
- `engine/src/library/xml.ts`
- `engine/src/library/courseFileReader.ts`
- `engine/src/library/fitWorkoutReader.ts`
- `engine/src/library/fitDecoder.ts`
- `engine/src/library/text.ts`
- `engine/src/delivery/plannedWorkout.ts`
- `engine/test/workouts.test.ts`, `engine/test/workouts.golden.test.ts` (parity with `Packages/ZephyrKit/Tests/ZephyrKitTests/Golden/WorkoutFilesGoldenTests.swift`)
