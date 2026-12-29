# Assistant

Claude as a coach beside every screen on the Mac: it reads the rider's plan, rides and form through Zephyr's own tools and changes the plan only through Zephyr's planner. It runs the Claude CLI bundled in Zephyr.app, signed in with Claude accounts the rider adds to Zephyr, never the Mac's own Claude login and never through Zephyr's Worker.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Settings and onboarding](settings-onboarding.md), [Replanning](../engine/replanning.md)<br>
**Used by:** [Settings and onboarding](settings-onboarding.md)

## Anatomy

Status: observed

1. **Claude accounts** (Settings › Claude, signed in): a row per account (initials, name or email, plan, "Sign in again" or "Limit reached" badges), the active one ticked and the others with Use, a menu to Rename, Sign In Again and Remove; Add Claude Account (Claude subscription, or Anthropic Console); a footer saying the assistant runs the bundled CLI as the ticked account, never the Mac's own login, and that each rider has their own accounts and chats, with the CLI's version.
2. **Sign-in sheet:** "Add Claude Account" (or "Sign in again as …"), the CLI's output in a log box, Open Sign-In Page once the CLI prints its link, a field for the code when the CLI asks for one, and Cancel / Try Again / Done.
3. **Onboarding:** the Mac's optional last step, see [Settings and onboarding](settings-onboarding.md).

### Tools

4. **Zephyr's tools**, which Claude calls while it answers. Reads: today (sessions, readiness with every factor, form), the plan by week with each session's note and any swap or move, one session with its steps in watts and zones, why the plan changed (the last replan and every changed session), rides and one ride's stats, laps and bests, fitness, fatigue and form with the forecast, FTP with its estimate and prediction, power and heart-rate zones, the rider's profile, workout search and one workout, and the routes. Actions: ease the next days, ride a session indoors, another workout like it, swap for a library workout, move a session to another day this week, skip a session, schedule a workout on a day, and open something in Zephyr.

## States

Status: observed

| State | What shows |
| ----- | ---------- |
| No account | "No Claude account yet" and Add Claude Account |
| Accounts | A row each, the one running the assistant ticked |
| An account whose run failed to authenticate | "Sign in again" on its row |
| An account over its plan's limit | "Limit reached" on its row |
| A build without the CLI | Add Claude Account disabled, with the reason (Release builds always carry it) |
| Signing in | The sheet: starting, then "Finish signing in in your browser" with Open Sign-In Page, then checking the account |
| Signed in | "Signed in · email · plan" and Done |
| Sign-in failed or cancelled | The CLI's last lines, Try Again |

## Rules

Status: observed

- [Mac] Given any run of the CLI, when it starts, then it gets the account's own CLAUDE_CONFIG_DIR and CLAUDE_SECURESTORAGE_CONFIG_DIR under the rider's Claude folder, and every inherited Claude or Anthropic login, key, token or backend is stripped. test `ClaudeAccountsTests.swift#everyRunGetsTheAccountsOwnFoldersAndNoInheritedLogin`
- [Mac] Given no account in Zephyr, when the assistant would run, then it asks for one and never falls back to the Mac's own login. test `ClaudeAccountsTests.swift#theFirstAccountRunsTheAssistantAndRemovingItTakesItsFolder`
- [Mac] Given the same person signs in twice, when the second sign-in finishes, then one account remains, named from the CLI's identity. test `ClaudeAccountsTests.swift#signingInTwiceAsTheSamePersonKeepsOneAccountWithTheCLIsIdentity`
- [Mac] Given a run's own error says the login expired or the plan's limit is reached, when it ends, then the account is flagged, and a later successful run clears it. test `ClaudeAccountsTests.swift#aRunsOwnErrorsFlagTheAccountAndASuccessClearsThem`
- [Mac] Given a run with Zephyr's tools, when the CLI starts, then it may use Zephyr's tools and Claude's reading, web and to-do tools only: no shell, no file editing, no other MCP servers, no slash commands. test `ClaudeAccountsTests.swift#runsGetZephyrsToolsAndClaudesReadingAndWebToolsButNoShellOrEditing`
- [Mac] Given Settings signed in, when it shows, then the Claude section lists the rider's accounts. preview `Claude accounts`, preview `Claude accounts, none`, test `AssistantSettingsTests.swift#theClaudeSectionListsTheRidersAccounts`
- [Mac] Given a Release build, when it's made, then the pinned CLI (`scripts/claude-version`) is in Contents/Helpers with Anthropic's own signature, or the build fails. no coverage: only the release lane builds Release

### Tools

- [Mac] Given Zephyr's tools, when Claude lists or calls them, then they answer over JSON-RPC on a loopback port, only with the run's own bearer token. test `AssistantMCPTests.swift#theDispatcherListsAndCallsToolsOverJSONRPC`, test `AssistantMCPTests.swift#onlyRequestsWithTheTokenReachTheTools`
- [Mac] Given the mock rider, when Claude calls any read, then it answers from the rider's own plan, rides and fitness. test `ZephyrToolsTests.swift#everyReadAnswersFromTheRidersStores`
- [Mac] Given a plan action, when Claude calls it, then it goes through Zephyr's planner like the app's own buttons, says what changed with the planner's warnings, and returns a change the rider can undo. test `ZephyrToolsTests.swift#skippingWaitsForTheRidersYesThenUndoes`
- [Mac] Given a destructive action (ease the next days, skip), when Claude calls it, then nothing changes until the rider says yes in their next message; Claude can't confirm its own question. test `ZephyrToolsTests.swift#skippingWaitsForTheRidersYesThenUndoes`, test `AssistantMCPTests.swift#aChangeUndoesOnceAndADestructiveOneWaitsForTheRidersNextMessage`
- [Mac] Given a move, when the session is a hard one, then it never lands next to another hard day, in the past or in another week. test `PlanEditsTests.swift#aHardSessionNeverMovesNextToAnotherOne`
- [Mac] Given the rider is signed out of Zephyr, when Claude calls a tool, then there's nothing to read or change. test `ZephyrToolsTests.swift#signedOutThereIsNothingToReadAndOpeningGoesThroughTheSession`

## Interactions

Status: observed

- [Mac] Given Settings › Claude, when the user picks Add Claude Account, then the sign-in sheet runs `claude auth login` for a new account of this rider's, which becomes the active one once signed in. preview `Claude sign-in`
- [Mac] Given an account, when the user picks Remove, then Zephyr signs it out of the CLI and deletes its folder and chats. test `ClaudeAccountsTests.swift#theFirstAccountRunsTheAssistantAndRemovingItTakesItsFolder`
- [Mac] Given the mock, when the user adds an account, then a fixture account appears without running the CLI. test `AssistantSettingsTests.swift#theMockAddsAFixtureAccountWithoutTheCLI`

## Platform notes

Status: observed

- **iPhone:** no assistant: the CLI runs only on the Mac, and a phone has no place for it. Nothing the assistant does is iPhone-specific; plan changes it makes sync like any other.
- **Accounts per rider:** a Claude account belongs to the rider who added it, in a Claude folder inside that rider's own folder; switching rider stops their tool server, and signing a rider out of Zephyr deletes their Claude folder with the rest of their data.
- **No cloud model:** nothing goes through Zephyr's Worker; the CLI talks to Anthropic as the rider's own account.
- **Mock:** `-ZephyrMock` never runs the CLI: it starts with a fixture account (`-ZephyrClaudeAccount NO` for none) and adding one adds another fixture account.
- **The planner decides:** the assistant never edits the plan itself; every change is one of the app's own plan commands, so the planner's rules (no hard days back to back, enough time on the day) hold for it too.
- **Debug:** a build without `scripts/fetch-claude.sh` can run another CLI with `-ZephyrClaudeCLI <path>`.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          |       |
| iPhone   | Not applicable | The CLI runs only on the Mac |

## Open questions

- Should a Claude account be shareable between riders on one Mac, or stay strictly per rider? Owner: Douwe.
- Should the iPhone get the assistant by asking the Mac over the companion link? Owner: Douwe.

## Implementations

- Mac: `app/Zephyr/Zephyr/Assistant/AssistantController.swift`, `app/Zephyr/Zephyr/Assistant/ClaudeLoginSession.swift`, `app/Zephyr/Zephyr/Views/Assistant/ClaudeAccountsSection.swift`, `app/Zephyr/Zephyr/Views/Assistant/ClaudeLoginSheet.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Assistant/ClaudeEnvironment.swift`, `scripts/fetch-claude.sh`
- Tools: `app/Zephyr/Zephyr/Assistant/ZephyrTools.swift`, `app/Zephyr/Zephyr/Assistant/ZephyrToolCatalog.swift`, `app/Zephyr/Zephyr/Assistant/MCPServer.swift`, `app/Zephyr/Zephyr/Domain/AppSession+PlanCommands.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Assistant/MCPDispatcher.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Planning/PlanEdits.swift`
