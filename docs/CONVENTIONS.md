# Zephyr — Development Conventions

The patterns, naming rules and constraints every change follows. Deviating from them creates merge conflicts and
architectural drift.

---

## 1. Protocol-First Development

Every feature starts with the protocol, not the concrete type.

- Views and ViewModels reference protocol types (`any AccountAuthenticating`, `any ConnectionProvider`,
  `any WeatherProviding`, `any TrainerControlling`), never concrete implementations.
- Each protocol has a `Mock*` implementation for previews, tests and `-ZephyrMock YES`.
- Engine protocols live in `Packages/ZephyrKit`; app-only ones (Bluetooth, WeatherKit) in `Domain/`.

```swift
// Correct — depends on the protocol
@MainActor @Observable final class RideViewModel {
    let trainer: any TrainerControlling
}

// Wrong — depends on the concrete type
@MainActor @Observable final class RideViewModel {
    let trainer: BluetoothTrainer
}
```

---

## 2. Observable ViewModels

All ViewModels and stores use the `@Observable` macro. Do **not** use `ObservableObject` / `@Published`.
Inject them with `.environment()` and read them with `@Environment(Type.self)`, not `@StateObject` or
`@EnvironmentObject`. Prefer ViewModel functions (`swap(_:)`, `logSet(_:)`) over writing properties from views.

---

## 3. MainActor Isolation

- ViewModels, stores and providers are `@MainActor` (the packages and the app default to main-actor isolation).
- Heavy pure computations (power curve, NP) are `nonisolated` functions; call them from a detached task when a
  view would otherwise wait.
- Never `DispatchQueue.main.async` — use `await MainActor.run { }` when returning from a background context.
  CoreBluetooth delegates hop to the main actor before touching state.

---

## 4. Async / Await Everywhere

- `async throws` for everything that touches I/O: the Worker, providers, WeatherKit, Bluetooth writes, files.
- Never block the main thread.
- Use structured concurrency (`async let`, `TaskGroup`) for parallel loads in one refresh.
- Support `Task.isCancelled` in long operations (activity imports, rides).

---

## 5. Value Types for Data

Model types crossing protocol boundaries are `struct` or `enum` and `Sendable`: `Activity`, `PlannedSession`,
`TrainingWeek`, `WorkoutTemplate`, `StrengthLog`, `HourlyForecast`. Never expose mutable reference types from
protocol methods. Workouts are data: `WorkoutNotation` strings in `worker/catalog/catalog.json`, loaded into `WorkoutLibrary` from `/v1/catalog`.

---

## 6. Error Handling

Domain errors conform to `LocalizedError` with a sentence a rider understands:

```swift
enum TrainerError: LocalizedError {
    case bluetoothOff
    case controlRefused

    var errorDescription: String? {
        switch self {
        case .bluetoothOff: "Turn on Bluetooth to connect your trainer."
        case .controlRefused: "The trainer didn't accept ERG control. Close other apps using it."
        }
    }
}
```

Errors propagate to ViewModels, which expose `errorMessage: String?` for a `Banner`.

---

## 7. SwiftUI Patterns

- Keep views thin; logic belongs in ViewModels and ZephyrKit.
- Every view and design-system component has a `#Preview` using `MockData` / `AppSession.preview()`.
- State ownership:

| State type | Owned by |
|---|---|
| Transient UI state (selection, expansion) | `@State` in the view |
| Shared domain state | Stores and ViewModels (`@Observable`) owned by `AppSession` |
| Persisted data | `LocalStore` (JSON in Application Support), synced through the Worker |
| Preferences | `@AppStorage` (`ZephyrPreferences`) |

- Platform differences go behind `#if os(macOS)` / `#if os(iOS)` at the smallest scope. iPhone uses a tab bar,
  the Mac a sidebar and toolbar; the iPad follows the Mac where it shows a sidebar.

---

## 8. Naming Conventions

| Category | Convention | Example |
|---|---|---|
| Protocols | Capability noun or `*Protocol` | `ConnectionProvider`, `WeatherProviding` |
| ViewModels / stores | `*ViewModel` / `*Store` | `RideViewModel`, `TrainingStore` |
| Views | Descriptive noun phrase | `SessionDetailView` |
| Mocks | `Mock*` prefix | `MockTrainer` |
| Value types | Plain noun | `PlannedSession` |
| Actions | Verb phrase | `ZephyrAction.startRide` |
| Errors | Plain enum | `TrainerError` |

File names match the primary type they declare.

---

## 9. Directory Ownership

| Directory | Holds |
|---|---|
| `Packages/ZephyrKit` | Engine, models, protocols, fixtures |
| `Packages/ZephyrAuth` | Clerk |
| `Commands/` | Menus, shortcuts, `ZephyrAction` |
| `Components/` | Zephyr-specific reusable views (session card, charts, zone bar) |
| `DesignSystem/` | Tokens and primitives |
| `Domain/` | `AppSession`, stores, platform services (Bluetooth, WeatherKit, Edge remote) |
| `Models/` | App-only value types |
| `Mocks/` | Mock services for previews and `-ZephyrMock` |
| `Views/<Feature>/` | Screens |
| `Updates/` | Sparkle (macOS only) |

---

## 10. Xcode Project — Folder References

The Xcode project uses `PBXFileSystemSynchronizedRootGroup` (Xcode 16 folder references). Any `.swift` file added
inside `app/Zephyr/Zephyr/` is compiled automatically without touching `project.pbxproj`.

This keeps parallel branches merge-conflict-free. Never revert to explicit file references.

---

## 11. Keyboard Shortcuts and Menu Commands

Menu bar commands and global shortcuts live in `Commands/` and dispatch `ZephyrAction`s through
`AppSession.handle(_:)`. Button-level shortcuts internal to a view (Return to log a set, Space to pause a ride)
belong to that view.

---

## 12. Platforms

One multiplatform target: macOS 15 and iOS 18 (`TARGETED_DEVICE_FAMILY = 1,2`). Sparkle is macOS only. No platform
frameworks in packages, no platform colors in views. After any Swift change, build for the iOS simulator too.

---

## 13. Testing

- Engine tests live in `Packages/ZephyrKit/Tests` (Swift Testing); app tests in `app/Zephyr/ZephyrTests`.
- Use the `Mock*` services and `Fixtures` for ViewModel tests; never the network.
- UI tests live in `ZephyrUITests/` and run only on request.
- Spec lines cite their tests (`test \`File.swift#name\``), so a test's name says what it proves.
