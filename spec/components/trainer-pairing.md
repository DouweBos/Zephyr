# Trainer pairing

Finding and connecting a smart trainer (FTMS) and a heart-rate strap over Bluetooth, with road feel on trainers that can shake the bike for the surface.

**Level:** component<br>
**Leads:** both<br>
**Used by:** [Indoor ride](../composites/indoor-ride.md)

## Anatomy

Status: observed

1. A title naming the state or the connected trainer, with a spinner while searching.
2. One line of guidance.
3. Found devices: trainer or heart icon, name, Connect or a check.
4. Search for devices, or Disconnect once connected.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Idle | "No trainer connected", wake-and-search hint |
| Searching | "Searching", spinner, devices as they appear |
| Connected | Trainer name, "ERG ready" and the heart-rate source |
| Bluetooth off | "Bluetooth is off" and how to fix it |

## Rules

Status: observed

- [Mac] [iPhone] Given each state, when the card shows, then the title and guidance match the table. preview `Trainer pairing`
- [Mac] [iPhone] Given a connected trainer that offers Tacx's FE-C over BLE service (a Tacx NEO), when a ride sends a road feel, then it's written to the FE-C write characteristic (without response where allowed) only when it changes; trainers without that service get nothing and feel the surface through FTMS Crr. no coverage: needs a NEO; the bytes are proved by `RoadFeelTests.swift#tacxRoadFeelEncodesPageFC`

## Interactions

Status: observed

- [Mac] [iPhone] Given found devices, when the user taps one, then it connects; a strap supplies heart rate. preview `Trainer pairing`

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

- Should the card say "Road feel" when the trainer has it, and offer a strength setting as Zwift and Tacx's app do? Owner: Douwe.
- Should Zephyr remember and auto-connect the last trainer? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/TrainerPairingView.swift`, `app/Zephyr/Zephyr/Domain/Trainer.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Trainer/RoadFeel.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/TrainerPairingView.swift`, `app/Zephyr/Zephyr/Domain/Trainer.swift`
