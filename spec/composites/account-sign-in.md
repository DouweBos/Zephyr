# Account sign-in

Signing in with Apple, Google or an emailed code, through Clerk. Signed out, Zephyr is read only: sample plans and the workout catalog. An account is needed for anything personal: the plan, rides, progress, connections and sync.

**Level:** composite<br>
**Leads:** both<br>
**Used by:** [Settings and onboarding](settings-onboarding.md), [Riders on one Mac](riders.md)

## Anatomy

Status: observed

1. Icon, "Sign in to Zephyr", and what an account adds.
2. Continue with Apple, Continue with Google.
3. "or", an email field and Email me a code.
4. After sending: the code field, Verify, Use another email.
5. Errors in the danger color below.
6. As a sheet: Not now in the toolbar.
7. Keep which plan? (confirmed by Douwe, 2026-12-29): at this device's first sync, with a plan here and a different one in the account, a card says both exist and Zephyr keeps one with its settings while rides stay either way; a row each ("On this Mac" / "In your account", weeks from when and sessions); Use my account's plan (default) and Keep this Mac's plan ("iPhone" on the phone). It can't be dismissed.
8. Adding a rider on a shared Mac: titled "Add a rider", saying each rider gets their own plan, rides and settings. A rider whose session ended: "Sign in as <name>". (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Signed out | The three ways in |
| Signing in | Controls disabled |
| Code sent | Code entry |
| Wrong code / failure | Error text; controls enabled again |
| Sign-in not configured (no Clerk key from the Worker) | Browsing works; trying a way in shows "Sign-in isn't available yet." |
| Signed in | "Signed in as …" and Done; the sheet closes and a sync runs |
| Two plans at the first sync | Keep which plan?; nothing syncs until the rider answers (confirmed by Douwe, 2026-12-29) |
| Adding a rider (Mac) | The three ways in, though someone is signed in; once in, Zephyr switches to the new rider ([Riders on one Mac](riders.md)) |

## Rules

Status: observed

- [Mac] [iPhone] Given an email, when the user enters the code they received, then they're signed in. test `SettingsTests.swift#emailCodeSignsIn`
- [Mac] [iPhone] Given a wrong code, when the user verifies, then an error shows and they stay signed out. test `SettingsTests.swift#wrongCodeShowsAnError`
- [Mac] [iPhone] Given the sign-in sheet, when it shows, then Apple, Google and email are offered. preview `Sign in`
- [Mac] [iPhone] Given a rider signed in, when they sign out, then only their session ends and their local data leaves the device; other riders on the Mac stay signed in. test `RidersTests.swift#signingOutRemovesTheRidersDataFromTheMac` (observed)
- [Mac] Given a rider signed in, when Add rider signs in another account, then both stay signed in, each with their own token. test `RidersTests.swift#addingARiderSignsThemInAndSwitchesToThem`, test `RiderRosterTests.swift#mockAccountsSignInBesideEachOtherWithTheirOwnTokens` (observed)
- [Mac] [iPhone] Given a plan on this device and another already on the server, when the rider signs in, then Zephyr asks which one to keep rather than merging them. test `PlanChoiceAppTests.swift#aPlanHereAndAnotherInTheAccountAsksWhichToKeep`, test `PlanChoiceTests.swift#nothingToAskWithoutTwoDifferentPlans`, preview `Plan choice` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given the plan question, when the rider keeps this device's plan, then it (and its settings) go up and replace the account's, and the question doesn't come back; taking the account's replaces this device's and nothing of it goes up. test `PlanChoiceAppTests.swift#keepingThisDevicesPlanSendsItUpAndDoesNotAskAgain`, test `PlanChoiceAppTests.swift#aPlanHereAndAnotherInTheAccountAsksWhichToKeep`, test `PlanChoiceAppTests.swift#theCardRenders` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given the same plan here and in the account, or a plan on only one side, when the first sync runs, then nothing is asked. test `PlanChoiceAppTests.swift#theSamePlanInTheAccountSyncsWithoutAsking` (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

- [iPhone] Given the iPhone, when the user taps Continue with Apple, then the system Sign in with Apple sheet runs and its token signs in to Clerk. no coverage: needs a real Apple ID
- [Mac] Given the Mac, when the user taps Continue with Apple or Google, then the browser runs the provider's sign-in. no coverage: needs a real account

## Platform notes

Status: observed

- **Mac:** Apple sign-in goes through the web, because the Developer ID build carries no Sign in with Apple entitlement.
- **Mac:** several accounts can be signed in at once for [riders sharing the Mac](riders.md); with Clerk in single-session mode a new sign-in replaces the active session. (observed)
- **Web:** the same methods through Clerk JS: Apple, Google, an email code, and username and password. See [Zephyr for web](web-app.md). (proposed)

## Conformance

Status: observed

| Platform | Status     | Notes |
| -------- | ---------- | ----- |
| Mac | Leads | |
| iPhone | Leads | |
| Web | Missing | Not built; see [Zephyr for web](web-app.md) |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Views/SignInView.swift`, `app/Zephyr/Zephyr/Domain/AccountStore.swift`, `app/Zephyr/Zephyr/Components/PlanChoiceCard.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/PlanChoice.swift`, `app/Zephyr/Zephyr/Domain/Riders.swift`, `Packages/ZephyrAuth/Sources/ZephyrAuth/ClerkAccountAuth.swift`
- iPhone: `app/Zephyr/Zephyr/Views/SignInView.swift`, `app/Zephyr/Zephyr/Domain/AccountStore.swift`, `app/Zephyr/Zephyr/Components/PlanChoiceCard.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/PlanChoice.swift`, `Packages/ZephyrAuth/Sources/ZephyrAuth/ClerkAccountAuth.swift`
