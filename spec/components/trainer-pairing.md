# Trainer pairing

Finding and connecting a smart trainer (FTMS) and a heart-rate strap over Bluetooth.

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

- Should Zephyr remember and auto-connect the last trainer? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Components/TrainerPairingView.swift`, `app/Zephyr/Zephyr/Domain/Trainer.swift`
- iPhone/iPad: `app/Zephyr/Zephyr/Components/TrainerPairingView.swift`, `app/Zephyr/Zephyr/Domain/Trainer.swift`
