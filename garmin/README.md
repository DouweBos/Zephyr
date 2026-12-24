# Zephyr for Garmin Edge

A Connect IQ app that turns an Edge 840 into a remote for Zephyr on the Mac: skip intervals, pause ERG, nudge the intensity, control Zwift, music and the Apple TV, or swap today's ride for strength. Ported from Freewheel; the Edge is a generic renderer, and every page is defined by the Mac.

```
Edge 840 (this app)  ⇄  Bluetooth LE  ⇄  Zephyr for Mac (Edge Remote)
```

## Build and sideload

1. Install the [Connect IQ SDK Manager](https://developer.garmin.com/connect-iq/sdk/), download the latest SDK and the **Edge 840** device, and install the VS Code **Monkey C** extension.
2. Generate a developer key once: `Monkey C: Generate a Developer Key` in VS Code (keep it outside the repository; `garmin/developer_key*` is git-ignored).
3. Open `garmin/` in VS Code and run `Monkey C: Build for Device` → `edge840`. From a terminal:

   ```sh
   monkeyc -f garmin/monkey.jungle -d edge840 -y <path to developer_key.der> -o garmin/bin/Zephyr.prg
   ```

4. Plug the Edge in over USB and copy `garmin/bin/Zephyr.prg` to `GARMIN/APPS/` on the device. Eject; Zephyr shows up under Connect IQ apps.

To try it without a device: `Monkey C: Run` starts the simulator (it can't reach the Mac's Bluetooth; use the device for the real thing).

## Use

1. On the Mac, open Zephyr → **Edge Remote** and turn it on. Allow the **Bluetooth** prompt the first time.
2. On the Edge, open the Zephyr app. It scans for the Mac by service UUID ("Looking for Zephyr...") and connects.
3. Swipe left/right or use the up/down buttons to switch pages; tap a button to press it.

Pages: **Workout** (skip, pause ERG, ±5%), **Zwift** (steer, U-turn, power-up, camera, skip block, bias), **Music** (Spotify or Apple Music, volume), **Apple TV**, **Swap** (today's ride for strength).

## Protocol

Unchanged from Freewheel. UTF-8 text, `|`-separated, split into 20-byte frames whose first byte carries flags (bit 0 marks the last frame).

| Direction  | Message                                       | Meaning                          |
| ---------- | --------------------------------------------- | -------------------------------- |
| Mac → Edge | `L\|<count>`                                  | Number of pages                  |
| Mac → Edge | `G\|<page>\|<title>\|<cols>\|<id>\|<label>…`  | Page layout                      |
| Mac → Edge | `S\|<page>\|<text>`                           | Status text (two lines at most)  |
| Edge → Mac | `H`                                           | Connected, send everything       |
| Edge → Mac | `V\|<page>`                                   | Page now visible                 |
| Edge → Mac | `A\|<page>\|<id>`                             | Button pressed                   |

Service `6e3a0001-5b1f-4c1e-9b8a-2c7d4f3e1a00`; RX (Mac → Edge, notify) `…0002…`; TX (Edge → Mac, write) `…0003…`.
