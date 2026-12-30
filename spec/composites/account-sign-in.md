# Account sign-in

Signing in with Apple, Google, an emailed code, or a username and password, through Clerk. Signed out, Zephyr is read only: sample plans and the workout catalog. An account is needed for anything personal: the plan, rides, progress, connections and sync.

**Level:** composite<br>
**Leads:** both<br>
**Used by:** [Settings and onboarding](settings-onboarding.md), [Riders on one Mac](riders.md)

## Anatomy

Status: observed

1. Icon, "Sign in to Zephyr", and what an account adds.
2. Continue with Apple, Continue with Google.
3. "or", then a choice of Email code or Username (observed):
   - Email code: an email field and Email me a code.
   - Username, signing in: username and password fields, Sign in, Forgot password?, and Create an account.
   - Username, creating an account: username, a new password (at least 8 characters), an optional email ("for resetting your password"), Create account, and Sign in instead.
4. After sending a code (to sign in, or to confirm a new account's email): the code field, Verify, Use another email.
5. Resetting a password: a code is emailed to the account's address; the code field, a new password, Reset and sign in, and Back to sign in. (observed)
6. Errors in the danger color below.
7. As a sheet: Not now in the toolbar.
8. Keep which plan? (confirmed by Douwe, 2026-12-29): at this device's first sync, with a plan here and a different one in the account, a card says both exist and Zephyr keeps one with its settings while rides stay either way; a row each ("On this Mac" / "In your account", weeks from when and sessions); Use my account's plan (default) and Keep this Mac's plan ("iPhone" on the phone). It can't be dismissed.
9. Adding a rider on a shared Mac: titled "Add a rider", saying each rider gets their own plan, rides and settings. A rider whose session ended: "Sign in as <name>". (observed)

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| Signed out | Apple, Google, and the Email code / Username choice (Email code first) |
| Signing in | Controls disabled |
| Code sent | Code entry |
| Wrong code / failure | Error text; controls enabled again |
| Username: wrong password | "That username and password don't match." (observed) |
| Username: no such account | "No account has that username. Create one instead?" (observed) |
| Username: taken (creating) | "That username is taken. Try another." (observed) |
| Username: password too short or too common | Clerk's reason, e.g. "Use at least 8 characters." (observed) |
| Username: email required by the account settings | "Add an email: accounts need one to sign up." (observed) |
| Too many attempts | "Too many tries. Wait a minute and try again." (observed) |
| Reset code sent | Reset entry: code, new password (observed) |
| Reset asked for an account with no email | "This account has no email, so its password can't be reset here. Sign in another way or create a new account." (observed) |
| Sign-in not configured (no Clerk key from the Worker) | Browsing works; trying a way in shows "Sign-in isn't available yet." |
| Signed in | "Signed in as …" and Done; the sheet closes and a sync runs |
| Two plans at the first sync | Keep which plan?; nothing syncs until the rider answers (confirmed by Douwe, 2026-12-29) |
| Adding a rider (Mac) | Every way in, though someone is signed in; once in, Zephyr switches to the new rider ([Riders on one Mac](riders.md)) |

## Rules

Status: observed

- [Mac] [iPhone] Given an email, when the user enters the code they received, then they're signed in. test `SettingsTests.swift#emailCodeSignsIn`
- [Mac] [iPhone] Given a wrong code, when the user verifies, then an error shows and they stay signed out. test `SettingsTests.swift#wrongCodeShowsAnError`
- [Mac] [iPhone] Given the sign-in sheet, when it shows, then Apple, Google, email code and username are offered. preview `Sign in`, preview `Sign in with a username`
- [Mac] [iPhone] Given an account with a username and password, when the rider signs in with both, then they're signed in as that account. test `SettingsTests.swift#usernameAndPasswordSignIn`, test `MockAccountAuthTests.swift#aFixtureUsernameSignsInWithItsPassword` (observed)
- [Mac] [iPhone] Given a wrong password, when the rider signs in, then the mismatch error shows and they stay signed out; after five wrong tries in a row the too-many-tries error shows. test `SettingsTests.swift#wrongPasswordShowsAnError`, test `MockAccountAuthTests.swift#wrongPasswordsAreRefusedThenRateLimited` (observed)
- [Mac] [iPhone] Given a free username and a password of at least 8 characters, when the rider creates an account without an email, then they're signed in straight away; with an email, a code confirms it first. test `SettingsTests.swift#creatingAUsernameAccountSignsIn`, test `MockAccountAuthTests.swift#signUpWithAnEmailWaitsForItsCode` (observed)
- [Mac] [iPhone] Given a username already taken, when the rider creates an account with it, then the taken error shows and nothing is created. test `SettingsTests.swift#aTakenUsernameShowsAnError`, test `MockAccountAuthTests.swift#aTakenUsernameIsRefused` (observed)
- [Mac] [iPhone] Given an account with an email, when the rider asks to reset its password, then a code goes to that email and the code with a new password signs them in; an account with no email gets the no-email error instead. test `MockAccountAuthTests.swift#passwordResetGoesThroughTheAccountsEmail`, test `SettingsTests.swift#passwordResetSignsIn` (observed)
- [Mac] [iPhone] Given the username fields, when they show, then username, password and new-password fields carry their content types, so password managers, autofill and passkey suggestions can fill and save them. preview `Sign in with a username`, preview `Create a username account`, test `SignInSnapshotTests.swift#theSignInSheetRenders` (observed)
- [Mac] Given a rider signed in, when Add rider signs in a username account, then it's one more rider like any other, with its own data and token. test `RidersTests.swift#aUsernameAccountIsARiderLikeAnyOther` (observed)
- [Mac] [iPhone] Given a rider signed in, when they sign out, then only their session ends and their local data leaves the device; other riders on the Mac stay signed in. test `RidersTests.swift#signingOutRemovesTheRidersDataFromTheMac` (observed)
- [Mac] Given a rider signed in, when Add rider signs in another account, then both stay signed in, each with their own token. test `RidersTests.swift#addingARiderSignsThemInAndSwitchesToThem`, test `RiderRosterTests.swift#mockAccountsSignInBesideEachOtherWithTheirOwnTokens` (observed)
- [Mac] [iPhone] Given a plan on this device and another already on the server, when the rider signs in, then Zephyr asks which one to keep rather than merging them. test `PlanChoiceAppTests.swift#aPlanHereAndAnotherInTheAccountAsksWhichToKeep`, test `PlanChoiceTests.swift#nothingToAskWithoutTwoDifferentPlans`, test `milestones.test.ts#nothingToAskWithoutTwoDifferentPlans`, preview `Plan choice` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given the plan question, when the rider keeps this device's plan, then it (and its settings) go up and replace the account's, and the question doesn't come back; taking the account's replaces this device's and nothing of it goes up. test `PlanChoiceAppTests.swift#keepingThisDevicesPlanSendsItUpAndDoesNotAskAgain`, test `PlanChoiceAppTests.swift#aPlanHereAndAnotherInTheAccountAsksWhichToKeep`, test `PlanChoiceAppTests.swift#theCardRenders` (confirmed by Douwe, 2026-12-29)
- [Mac] [iPhone] Given the same plan here and in the account, or a plan on only one side, when the first sync runs, then nothing is asked. test `PlanChoiceAppTests.swift#theSamePlanInTheAccountSyncsWithoutAsking` (confirmed by Douwe, 2026-12-29)

## Interactions

Status: observed

- [iPhone] Given the iPhone, when the user taps Continue with Apple, then the system Sign in with Apple sheet runs and its token signs in to Clerk. no coverage: needs a real Apple ID
- [Mac] Given the Mac, when the user taps Continue with Apple or Google, then the browser runs the provider's sign-in. no coverage: needs a real account
- [iPhone] Given the iPhone, when the user taps Continue with Google, then a web authentication sheet runs Google's sign-in and returns to Zephyr; closing it is a cancel, not an error. no coverage: needs a real account (observed)
- [Mac] [iPhone] Given the sign-in sheet, when the rider picks Username, then the email field gives way to username and password; Create an account and Sign in instead switch between signing in and creating one. preview `Sign in with a username`, preview `Create a username account` (observed)
- [Mac] [iPhone] Given a typed username, when the rider taps Forgot password?, then the reset code goes out (or the no-email error shows). test `SettingsTests.swift#passwordResetSignsIn` (observed)

## Platform notes

Status: observed

- **Mac:** Apple sign-in goes through the web, because the Developer ID build carries no Sign in with Apple entitlement.
- Usernames and passwords only exist in Clerk: Zephyr never stores a password, and the platform's password manager offers to save it. (observed)
- An account made with a username and no email can't reset its password; the rider is told so when they ask. (observed)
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

- Mac: `app/Zephyr/Zephyr/Views/SignInView.swift`, `app/Zephyr/Zephyr/Views/UsernameSignInView.swift`, `app/Zephyr/Zephyr/Domain/AccountStore.swift`, `app/Zephyr/Zephyr/Components/PlanChoiceCard.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/PlanChoice.swift`, `app/Zephyr/Zephyr/Domain/Riders.swift`, `Packages/ZephyrAuth/Sources/ZephyrAuth/ClerkAccountAuth.swift`
- iPhone: `app/Zephyr/Zephyr/Views/SignInView.swift`, `app/Zephyr/Zephyr/Views/UsernameSignInView.swift`, `app/Zephyr/Zephyr/Domain/AccountStore.swift`, `app/Zephyr/Zephyr/Components/PlanChoiceCard.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Sync/PlanChoice.swift`, `Packages/ZephyrAuth/Sources/ZephyrAuth/ClerkAccountAuth.swift`
- Engine: `engine/src/planning/planChoice.ts`, `engine/test/milestones.test.ts`
