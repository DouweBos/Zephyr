# Ride gallery

Photos of the ride: Zephyr World takes stills at the moments that matter (a climb's top, a sprint or race finish, a new level or badge, a few landmarks on the way) and whenever the rider presses P, keeps them with the saved activity, and shows them in the ride's summary on the Mac and, as thumbnails, on the companion.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Zephyr World](zephyr-world.md), [Achievements and levels](achievements.md)<br>
**Used by:** [Zephyr Ride](zephyr-ride.md), [Ride companion](ride-companion.md)

## Anatomy

Status: observed

1. **The stills:** 1600 × 900 JPEGs at 85%, drawn by Zephyr World off screen from a camera framed for the moment, without any panel over them:
   - **Top of a climb or KOM:** from ahead and to the side, a little above, the rider and the road climbing behind them.
   - **Sprint or race finish:** head on and low, 16 m ahead, long lens.
   - **Level up or badge:** side on, beside the rider.
   - **Landmark** (a windmill, lighthouse, belfry, chapel, beacon, fort, refuge, market hall or moored boat within about 110 m ahead): from beyond the rider looking past them to it, wide.
   - **The rider's shot (P):** through the camera showing; through the rider's eye it shows the bars and hands as on screen, without the rider's head.
2. **Hero still** across the top of the Mac's summary: as the summary of a saved ride opens Zephyr World takes a finish still ("The finish", a `finish` moment kept like the others), shown once written; before then the ride's latest still (observed). **Gallery strip** in the ride's summary, under the route: "Gallery", then the stills as rounded thumbnails, each with its moment's symbol and caption: the climb's, sprint's or event's name, "Level 7", the badge's title, the landmark's name, or "Your shot at 0:42:10".
3. **Still viewer**, a sheet from a thumbnail: the still full size, its caption, Share (the system share sheet: save to Photos, Messages, Mail, AirDrop and the rest), Show in Finder, and Done.
4. **Take a photo** in the ride's controls (`camera.aperture`) and in the companion's More menu, beside the cameras.
5. **Companion strip** in the companion's summary: the stills as small thumbnails with their captions.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No stills (no moment, or the flat view) | No gallery strip on either summary |
| Taking | Nothing on screen; the still is drawn off screen while the ride carries on |
| Stills taken | The strip, in the order taken |
| Gallery full (8) | A milestone takes the place of a landmark, then of a shot of the rider's own; a shot takes a landmark's; otherwise nothing more is taken |
| Ride discarded | The stills go with it |
| Too many for the phone | The phone gets as many thumbnails as fit in 36 KB, in order |

## Rules

Status: observed

- [Mac] Given a ride, when moments pass, then at most 8 stills are kept: milestones (tops, sprints, finishes, levels, badges) each once and never two of a kind within a minute, at most 3 landmarks at least 45 s and 2 km apart, the rider's shots at most one every 2 s, milestones and shots taking the place of landmarks when it's full. test `gallery.rs#a_full_gallery_gives_up_scenes_then_shots_for_milestones`, test `gallery.rs#milestones_are_taken_once_and_never_twice_in_a_minute`, test `gallery.rs#scenic_stills_are_few_and_spread_out`, test `gallery.rs#shots_come_at_most_every_two_seconds`
- [Mac] Given a landmark, when it is within about 110 m ahead of the rider, then it's a moment for a still; landmarks behind or far off aren't. test `gallery.rs#scenic_landmarks_are_near_and_not_behind`
- [Mac] Given a still asked for, when the engine writes it, then it joins the gallery with its thumbnails; one that gave way to a later moment while it was drawn is deleted. test `RideGalleryStoreTests.swift#aStillThatGaveWayWhileDrawnIsDeleted`
- [Mac] Given a ride, when Zephyr World draws a still, then it draws on targets and a history of its own, so the ride's frame neither hitches to resize nor loses its temporal history, and the world's clock doesn't jump (observed). test `still.rs#a_still_leaves_the_windows_targets_and_history_as_they_were`
- [Mac] Given a saved ride, when it's kept, then its stills stay in a folder with a manifest naming its activity, found again by the activity, and only the newest 100 rides' galleries are kept. test `RideGalleryStoreTests.swift#aSavedRidesGalleryIsFoundByItsActivity`, test `RideGalleryStoreTests.swift#onlyTheNewestGalleriesAreKept`
- [Mac] Given a still asked for, when the ride engine draws it, then it renders the still camera offscreen at the gallery's size (through the rider's eye or not) and writes the JPEG to the still's file, telling the gallery whether it was written. no coverage: needs the engine on a GPU; checked with `-ZephyrRideScript "20 snap" -ZephyrGalleryFolder <dir>`
- [Mac] Given stills, when the ride's summary shows, then the gallery strip shows them. preview `Ride gallery strip`
- [Mac] Given the camera's frame, when a still is framed, then it's over the ground and clear of the hillside. no coverage: the camera rig's lift is proved for the ride's cameras (`camera_tests.rs#no_camera_goes_under_the_ground_or_behind_a_hill`, test `tests.rs#every_camera_keeps_over_the_ground_it_knows`); stills share it (observed)
- [iPhone] Given stills on the Mac, when the ride's summary reaches the companion, then it shows their thumbnails, within the stream's size limit. test `RideGalleryTests.swift#thumbnailsCrossToThePhoneWithinTheStreamsLimit`, preview `Companion gallery`
- Stills are kept on the Mac in Application Support, beside the activity; they don't sync or upload to Strava.
- [Mac] [iPhone] Given past activities with stills, when the rider opens Progress, then a gallery of them shows there. test `RideGalleryStoreTests.swift#progressShowsTheNewestSavedRidesStills`, preview `Progress gallery` (confirmed by the maintainer, 2026-12-29)

### Decided

- Zephyr World draws stills, not the window: off screen, at a fixed size, without panels and from a camera chosen for the moment, so the gallery looks the same whatever the window and camera (observed).
- JPEG at 85%, 8 stills a ride and the newest 100 rides keep it to a few megabytes a ride and well under half a gigabyte in all (observed).
- Stills aren't attached to the activity on Strava. (confirmed by the maintainer, 2026-12-29)

## Interactions

Status: observed

- [Mac] Given riding in Zephyr World, when the rider presses P or clicks Take a photo, then a still is taken through the camera showing. test `RideGalleryStoreTests.swift#theScriptAndPTakeAShot`
- [iPhone] Given a ride on the Mac, when the rider chooses Take a photo in the companion's More menu, then the Mac takes a still. test `RideGalleryStoreTests.swift#theCompanionTakesAShot`
- [Mac] Given a thumbnail in the summary, when the rider clicks it, then the still viewer opens with Share and Show in Finder. no coverage: the sheet and share sheet aren't UI-tested
- [Mac] Given `snap` in a `-ZephyrRideScript` (Debug), when its second comes, then a still is taken as with P; `-ZephyrGalleryFolder <path>` keeps the mock's stills there. test `RideGalleryStoreTests.swift#theScriptAndPTakeAShot`

## Platform notes

Status: observed

- **iPhone:** shows the thumbnails in the companion's summary and takes a shot from the More menu; the full stills stay on the Mac.

## Conformance

Status: observed

| Platform | Status  | Notes |
| -------- | ------- | ----- |
| Mac | Leads | Observed through Zephyr World's off-screen stills (observed) |
| iPhone | Matches | Thumbnails and Take a photo by design; the full stills stay on the Mac; drift: so Progress on the iPhone has no gallery to show (observed) |
| iPad | Matches | Rides through the ride engine as the Mac ([Riding on iPad and iPhone](ride-on-device.md)); checked on the simulator (observed) |
| Web | Not applicable | Ride stills |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Ride/RideGallery.swift`, `app/Zephyr/Zephyr/Ride/RideGalleryStore.swift`, `app/Zephyr/Zephyr/Ride/ZephyrRideSession+Gallery.swift`
- Mac: `ride-engine/crates/ride_core/src/live/host/gallery.rs`, `app/Zephyr/Zephyr/Components/RideGalleryViews.swift`, `app/Zephyr/Zephyr/Components/ProgressGalleryCard.swift`
- Mac: `ride-engine/crates/ride_core/src/still.rs`
- Shared: `Packages/ZephyrKit/Sources/ZephyrKit/Ride/RideGallery.swift`
