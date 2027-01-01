# Assistant

Claude as a coach beside every screen on the Mac, and on the iPhone through the Mac while it's awake: it reads the rider's plan, rides and form through Zephyr's own tools and changes the plan only through Zephyr's planner. It runs the Claude CLI bundled in Zephyr.app, signed in with Claude accounts the rider adds to Zephyr, never the Mac's own Claude login and never through Zephyr's Worker.

**Level:** composite<br>
**Leads:** Mac<br>
**Uses:** [Settings and onboarding](settings-onboarding.md), [Replanning](../engine/replanning.md), [Ride companion](ride-companion.md)<br>
**Used by:** [Settings and onboarding](settings-onboarding.md), [App shell](app-shell.md), [Session detail](session-detail.md), [Progress](progress-screen.md)

## Anatomy

Status: observed

1. **Claude accounts** (Settings › Claude, signed in): a row per account (initials, name or email, plan, "Sign in again" or "Limit reached" badges), the active one ticked and the others with Use, a menu to Rename, Sign In Again and Remove; Add Claude Account (Claude subscription, or Anthropic Console); a footer saying the assistant runs the bundled CLI as the ticked account, never the Mac's own login, and that each rider has their own accounts and chats, with the CLI's version.
2. **Sign-in sheet:** "Add Claude Account" (or "Sign in again as …"), the CLI's output in a log box, Open Sign-In Page once the CLI prints its link, a field for the code when the CLI asks for one, and Cancel / Try Again / Done.
3. **Onboarding:** the Mac's optional last step, see [Settings and onboarding](settings-onboarding.md).

### Tools

4. **Zephyr's tools**, which Claude calls while it answers. Reads: today (sessions, readiness with every factor, form), the plan by week with each session's note and any swap or move, one session with its steps in watts and zones, why the plan changed (the last replan and every changed session), rides and one ride's stats, laps and bests, fitness, fatigue and form with the forecast, FTP with its estimate and prediction, power and heart-rate zones, the rider's profile, workout search and one workout, and the routes. Actions: ease the next days, ride a session indoors, another workout like it, swap for a library workout, move a session to another day this week, skip a session, schedule a workout on a day, shape the training (the [Shape your training](shape-training.md) nudges, for this block or until changed, or cleared), and open something in Zephyr.

### Panel

5. **Docked panel:** a full-height panel on the right of every screen behind a draggable hairline, toggled from the toolbar's sparkles button, View › Show Assistant or ⌃⌘A.
6. **Tabs:** a chip per open chat (a dot for running or a problem, its first question as the name, a close button), then Chat History (a searchable popover of saved chats, each deletable) and New Chat.
7. **Greeting** (an empty chat): what Claude can do, four questions to start from, and a hint about `@` and `/`.
8. **Transcript:** the rider's messages on the right, Claude's answers as Markdown with their links, each tool call as one line ("Reading your plan", then "Read your plan", with a tick, a cross, or a raised hand while it waits for the rider's yes) that expands to its result, a change row with Undo under every plan change, and a quiet time and cost footer per turn.
9. **Composer:** follow-up chips above it while empty, the `/` menu while a command is typed, messages queued behind a running turn, the field with Send (or Stop while Claude answers), and a footnote naming the Claude account and model.

### Cards, mentions and Ask Claude

10. **Reference cards** under an answer for what it links to, up to four: a session or workout with its profile, minutes and TSS (and Key), a ride with its time, TSS, power and distance, a route with its length, climbing and elevation profile. Each opens where it lives.
11. **Mention picker** above the composer while `@` is typed: this week's and next week's sessions, recent rides, the library's workouts and the routes, best matches first, with a symbol and a second line each.
12. **Ask Claude:** a sparkles button on a session's detail, the ride summary and Progress (fitness), and Training › Ask Claude About Today.

### iPhone through the Mac

Status: observed

13. **Where it lives:** an Assistant row in the iPhone's Settings, and the same sparkles Ask Claude buttons as the Mac's on a session's detail and Progress, each opening the assistant as a sheet with the item mentioned. (confirmed by the maintainer, 2026-12-29)
14. **The link:** the [ride companion](ride-companion.md)'s local-network link, nothing else: the phone asks, the Mac runs the turn as its rider's own Claude account with Zephyr's tools and streams each line back. No Worker, no cloud relay, no Claude login on the phone. (confirmed by the maintainer, 2026-12-29)
15. **The sheet:** a header naming the Mac and the account ("On the maintainer's MacBook · rider@example.com"), Chat History and New Chat; the greeting with its four questions; the transcript as the Mac draws it (the rider's messages, Claude's answers with their links, a line per tool call with the raised hand while it waits for the rider's yes, change rows with Undo, the time footer); the same reference cards under an answer, built on the phone from its own synced plan, rides, library and routes; follow-up chips; the composer with `@` mentions and Send or Stop.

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

### Panel

| State | What shows |
| ----- | ---------- |
| Signed out of Zephyr | No panel and no toggle |
| Hidden | The screen alone; the toolbar's toggle off |
| Riding in Zephyr Ride | No panel, so the world has the window; it comes back after the ride (the iPhone's sheet still works then) |
| Empty chat | The greeting |
| Claude answering | The tab's dot in the accent, a spinner under the transcript, Stop instead of Send |
| A plan change done | Its change row with Undo |
| A plan change undone | The row struck through, "Undone: …" |
| A destructive action asked for | The tool line with a raised hand; Claude asks the rider in one line |
| No Claude account | A banner: add one, never the Mac's own login, with Add Account |
| An account to sign in again | A banner with Sign In |
| Limit reached | A banner to try later or switch accounts |
| No CLI in this build | A banner saying so |
| A turn failed | A banner with the error |

### iPhone through the Mac

| State | What shows |
| ----- | ---------- |
| The Mac awake, signed in as this rider, with a Claude account | The sheet, ready; the header names the Mac and account |
| No Mac found (asleep, off, Zephyr closed or another network) | "Your Mac runs the assistant. Open Zephyr on your Mac, on this Wi-Fi, and keep it awake." and no composer |
| The Mac goes to sleep or away mid-turn | "Lost your Mac" over the transcript so far, the composer off; the turn finishes on the Mac and is in Chat History next time |
| The Mac signed in as another rider, or signed out | "Zephyr on your Mac is open as someone else." and no composer |
| No Claude account on the Mac for this rider | "Add a Claude account in Zephyr on your Mac." |
| The account needs signing in again, or its limit is reached | The Mac's banner wording, with "on your Mac" |
| A link to something the phone hasn't synced yet | No card for it; the link stays in the text |

### Cards and mentions

| State | What shows |
| ----- | ---------- |
| A link to something that no longer exists | No card for it; the link stays in the text |
| `@` with nothing typed after it | The sessions nearest today |
| `@` matching nothing | "Nothing matches." |

## Rules

Status: observed

- [Mac] Given any run of the CLI, when it starts, then it gets the account's own CLAUDE_CONFIG_DIR and CLAUDE_SECURESTORAGE_CONFIG_DIR under the rider's Claude folder, and every inherited Claude or Anthropic login, key, token or backend is stripped. test `ClaudeAccountsTests.swift#everyRunGetsTheAccountsOwnFoldersAndNoInheritedLogin`
- [Mac] Given no account in Zephyr, when the assistant would run, then it asks for one and never falls back to the Mac's own login. test `ClaudeAccountsTests.swift#theFirstAccountRunsTheAssistantAndRemovingItTakesItsFolder`
- [Mac] Given the same person signs in twice, when the second sign-in finishes, then one account remains, named from the CLI's identity. test `ClaudeAccountsTests.swift#signingInTwiceAsTheSamePersonKeepsOneAccountWithTheCLIsIdentity`
- [Mac] Given a run's own error says the login expired or the plan's limit is reached, when it ends, then the account is flagged, and a later successful run clears it. test `ClaudeAccountsTests.swift#aRunsOwnErrorsFlagTheAccountAndASuccessClearsThem`
- [Mac] Given a run with Zephyr's tools, when the CLI starts, then it may use Zephyr's tools and Claude's reading, web and to-do tools only: no shell, no file editing, no other MCP servers, no slash commands. test `ClaudeAccountsTests.swift#runsGetZephyrsToolsAndClaudesReadingAndWebToolsButNoShellOrEditing`
- [Mac] Given Settings signed in, when it shows, then the Claude section lists the rider's accounts. preview `Claude accounts`, preview `Claude accounts, none`, test `AssistantSettingsTests.swift#theClaudeSectionListsTheRidersAccounts`
- [Mac] Given several riders on one Mac, when one adds a Claude account, then it's in that rider's own Claude folder only: another rider never sees it, uses it or its chats, and Zephyr has no Mac-wide Claude folder to fall back to, so a session with no rider gets an empty one of its own. test `AssistantSettingsTests.swift#aClaudeAccountBelongsToOneRiderAndIsNeverShared`, test `ClaudeAccountsTests.swift#everyRunGetsTheAccountsOwnFoldersAndNoInheritedLogin` (confirmed by the maintainer, 2026-12-29)
- [Mac] Given a Release build, when it's made, then the pinned CLI (`scripts/claude-version`) is in Contents/Helpers with Anthropic's own signature, or the build fails. no coverage: only the release lane builds Release

### Tools

- [Mac] Given Zephyr's tools, when Claude lists or calls them, then they answer over JSON-RPC on a loopback port, only with the run's own bearer token. test `AssistantMCPTests.swift#theDispatcherListsAndCallsToolsOverJSONRPC`, test `AssistantMCPTests.swift#onlyRequestsWithTheTokenReachTheTools`
- [Mac] Given the mock rider, when Claude calls any read, then it answers from the rider's own plan, rides and fitness. test `ZephyrToolsTests.swift#everyReadAnswersFromTheRidersStores`
- [Mac] Given a plan action, when Claude calls it, then it goes through Zephyr's planner like the app's own buttons, says what changed with the planner's warnings, and returns a change the rider can undo, by its revision (refused with the planner's reason when a later change touched the same sessions; observed). test `ZephyrToolsTests.swift#skippingWaitsForTheRidersYesThenUndoes`, test `AssistantChatTests.swift#aPlanChangeGoesThroughThePlannerAndUndoPutsItBack`
- [Mac] Given the rider asks for more or less of a kind of training, when Claude shapes it, then the nudges replace the current ones and re-plan from today within the planner's safety rules, with its notes as warnings, and Undo puts the old nudges back. test `ZephyrToolsTests.swift#shapingTrainingWaitsForTheRidersYesThenReshapesAndUndoes`
- [Mac] Given a destructive action (ease the next days, skip, shape the training), when Claude calls it, then nothing changes until the rider says yes in their next message; Claude can't confirm its own question. test `ZephyrToolsTests.swift#skippingWaitsForTheRidersYesThenUndoes`, test `AssistantMCPTests.swift#aChangeUndoesOnceAndADestructiveOneWaitsForTheRidersNextMessage`
- [Mac] Given a move, when the session is a hard one, then it never lands next to another hard day, in the past or in another week. test `replanning.test.ts#aHardSessionNeverMovesNextToAnotherOne`
- [Mac] Given the rider is signed out of Zephyr, when Claude calls a tool, then there's nothing to read or change. test `ZephyrToolsTests.swift#signedOutThereIsNothingToReadAndOpeningGoesThroughTheSession`

### Panel

- [Mac] Given a question, when it's sent, then the turn streams into the transcript: its tool calls, then the answer with its links, then follow-up suggestions. test `AssistantChatTests.swift#aQuestionRunsTheScriptThroughTheRealToolsAndLinksTodaysSession`, preview `Assistant transcript`
- [Mac] Given no Claude account, when the rider asks, then the chat asks for one and nothing runs. test `AssistantChatTests.swift#withoutAnAccountTheChatAsksForOneAndNeverRuns`, preview `Assistant panel, no account`
- [Mac] Given a chat, when it changes, then it's saved in the rider's Claude folder, and reopening it resumes its Claude session only under the account it ran as. test `AssistantChatTests.swift#chatsSaveAndReopenResumingOnlyUnderTheSameAccount`
- [Mac] Given the panel, when it's open, then it sits beside the screen at the width it was left at, and the screen keeps at least its minimum width. preview `Docked panel split`, test `AssistantChatTests.swift#thePanelSitsBesideAScreen`
- [Mac] Given an empty chat, when it shows, then the greeting offers questions to start from. preview `Assistant panel`
- [Mac] Given the system prompt, when a run starts, then it frames Claude as the rider's coach working through Zephyr's tools, with the engine's rules for load, FTP, zones, periodization, the week planner, replanning, readiness and weather. test `AssistantChatKitTests.swift#slashCommandsExpandOrActLocallyAndFollowUpsAreCleaned`

### iPhone through the Mac

- [Mac] [iPhone] Given the companion's link, when the assistant crosses it, then its requests and transcript lines are small versioned messages beside the ride's, each fitting in one message, with links as zephyr:// URLs; an older peer skips them and keeps the ride. test `AssistantRemoteTests.swift#assistantMessagesCrossTheCompanionsLinkWithTheirLinks`, test `AssistantRemoteTests.swift#anOlderPhoneSkipsAssistantMessagesAndKeepsTheRide`, test `AssistantRemoteTests.swift#everyItemFitsInOneMessage`
- [Mac] [iPhone] Given a phone, when it asks the Mac's assistant, then only a phone signed in to the Mac's active rider gets an answer; another rider's phone or one signed out gets "open as someone else" and nothing of the chats or plan. test `AssistantRemoteTests.swift#onlyAPhoneSignedInAsTheMacsRiderReachesTheAssistant` (confirmed by the maintainer, 2026-12-29)
- [Mac] Given Zephyr open and a rider signed in, when the Mac is awake, then it advertises the companion's service with or without a ride open; when it sleeps it stops, and it advertises again on waking. test `PhoneAssistantTests.swift#theMacAdvertisesWhileAwakeAndSignedInWithOrWithoutARide` (confirmed by the maintainer, 2026-12-29)
- [iPhone] Given the Mac's assistant ready, when the rider asks, then the turn streams into the sheet as on the Mac, a plan change is the Mac's planner command with its Undo, and a destructive action waits for the rider's yes in their next message. test `PhoneAssistantTests.swift#aPhonesQuestionRunsOnTheMacAndStreamsBackAsTheMacDrawsIt`, test `PhoneAssistantTests.swift#aPlanChangeFromThePhoneIsTheMacsPlannerCommandWithItsUndo`, test `AssistantRemoteTests.swift#thePhoneKeepsTheOpenChatAsTheMacStreamsIt` (confirmed by the maintainer, 2026-12-29)
- [iPhone] Given no Mac on the link, another rider's Mac, no Claude account or a link lost mid-turn, when the sheet shows, then it says why in the States table's words and the composer is off. preview `Phone assistant, no Mac`, preview `Phone assistant, another rider`, test `PhoneAssistantTests.swift#thePhoneSaysWhyTheMacCantAnswer`
- [iPhone] Given an answer linking sessions, workouts, rides or routes, when it shows on the phone, then the same reference cards sit under it and open where they live on the phone. preview `Phone assistant`, test `PhoneAssistantTests.swift#thePhonesSheetRenders` (confirmed by the maintainer, 2026-12-29)

### Cards, mentions and Ask Claude

- [Mac] Given an answer linking sessions, workouts, rides or routes, when it shows, then a card for each sits under it. preview `Reference cards`, test `AssistantLinksTests.swift#aCardAndTheMentionPicker`
- [Mac] Given a mention picked with `@`, when the message is sent, then Claude gets it as a zephyr:// link and the bubble shows its name. test `AssistantChatKitTests.swift#mentionsAreSentAsZephyrLinksAndShownByName`, test `AssistantMCPTests.swift#zephyrLinksRoundTripAndComeOutOfAnswers`, test `AssistantLinksTests.swift#linksOpenWhereTheyLiveAndAskClaudeMentionsTheItem`
- [Mac] Given `@` and some letters, when the picker shows, then it finds sessions, workouts, rides and routes, each repeated name once. test `AssistantLinksTests.swift#atFindsSessionsWorkoutsRidesAndRoutes`, preview `Mention picker`

## Interactions

Status: observed

- [Mac] Given Settings › Claude, when the user picks Add Claude Account, then the sign-in sheet runs `claude auth login` for a new account of this rider's, which becomes the active one once signed in. preview `Claude sign-in`
- [Mac] Given an account, when the user picks Remove, then Zephyr signs it out of the CLI and deletes its folder and chats. test `ClaudeAccountsTests.swift#theFirstAccountRunsTheAssistantAndRemovingItTakesItsFolder`
- [Mac] Given the mock, when the user adds an account, then a fixture account appears without running the CLI. test `AssistantSettingsTests.swift#theMockAddsAFixtureAccountWithoutTheCLI`

### Panel

- [Mac] Given any screen, when the user clicks the toolbar's sparkles, picks View › Show Assistant or presses ⌃⌘A, then the panel shows or hides. test `AssistantChatTests.swift#theToolbarToggleShowsAndHidesThePanel`
- [Mac] Given the hairline, when the user drags it, then the panel resizes and keeps that width. preview `Docked panel split`
- [Mac] Given a plan change in the transcript, when the user clicks Undo, then the plan is as it was. test `AssistantChatTests.swift#aPlanChangeGoesThroughThePlannerAndUndoPutsItBack`
- [Mac] Given the composer, when the user types `/`, then the commands show (today, why, week, tired, find, ftp, clear, model); `/clear` starts a new chat and `/model` switches the model without reaching Claude. test `AssistantChatTests.swift#slashCommandsActInZephyrAndTabsComeAndGo`, preview `Slash commands`
- [Mac] Given follow-up chips, when the user picks one or presses Tab in an empty composer, then it fills the composer and isn't sent. preview `Assistant composer`
- [Mac] Given Chat History, when the user picks a chat, then it opens in its tab or a new one. preview `Assistant tabs`
- [Mac] Given a turn running, when the user sends another message, then it waits under the composer and goes once the turn ends; Stop ends the turn and keeps the queue. test `AssistantChatTests.swift#aMessageSentDuringATurnWaitsForIt`

### Cards, mentions and Ask Claude

- [Mac] Given a card or a link in an answer, when the user clicks it, then a session opens in Plan (or Today, if it's today's), and a workout, ride or route opens in a sheet over the screen; the panel stays. test `AssistantLinksTests.swift#linksOpenWhereTheyLiveAndAskClaudeMentionsTheItem`
- [Mac] Given the mention picker, when the user clicks a row, presses Return or Tab, then its `@name` goes in the composer. preview `Mention picker`
- [Mac] Given a session's detail, the ride summary, Progress or the Training menu, when the user picks Ask Claude, then the panel opens on a chat with the item mentioned, ready for the question. test `AssistantLinksTests.swift#linksOpenWhereTheyLiveAndAskClaudeMentionsTheItem`, preview `Ask Claude`

## Platform notes

Status: observed

- **iPhone:** the CLI runs only on the Mac, so the phone reaches the assistant through it over the ride companion's local-network link, only while the Mac is awake with Zephyr open and the same rider signed in. The chats live on the Mac; the phone keeps none. Plan changes sync like any other (confirmed by the maintainer, 2026-12-29).
- **Accounts per rider:** one Claude account per rider, never shared between riders (confirmed by the maintainer, 2026-12-29). A Claude account belongs to the rider who added it, in a Claude folder inside that rider's own folder, with their chats and panel width; switching rider stops the last rider's chats, and signing a rider out of Zephyr deletes their Claude folder with the rest of their data.
- **No cloud model:** nothing goes through Zephyr's Worker; the CLI talks to Anthropic as the rider's own account.
- **Mock:** `-ZephyrMock` never runs the CLI: it starts with a fixture account (`-ZephyrClaudeAccount NO` for none) and adding one adds another fixture account. Turns replay a script that calls Zephyr's real tools on the fixture rider, so cards, changes and Undo all work offline.
- **The planner decides:** the assistant never edits the plan itself; every change is one of the app's own plan commands, so the planner's rules (no hard days back to back, enough time on the day) hold for it too.
- **Debug:** a build without `scripts/fetch-claude.sh` can run another CLI with `-ZephyrClaudeCLI <path>`.

## Conformance

Status: observed

| Platform | Status         | Notes |
| -------- | -------------- | ----- |
| Mac      | Leads          |       |
| iPhone   | Matches        | Through the Mac (decided 2026-12-29). The sheet's states are proved on the Mac's render of the shared view only; no iOS simulator snapshot |
| iPad | Not applicable | No docked panel: it runs the Claude CLI, which the iPad can't; as a companion to a Mac ride, the iPhone's sheet through the Mac (observed) |
| Web | Not applicable | Runs on the Mac through the rider's own Claude accounts; Zephyr has no cloud AI |

## Open questions

None.

## Implementations

- Mac: `app/Zephyr/Zephyr/Assistant/AssistantController.swift`, `app/Zephyr/Zephyr/Assistant/ClaudeLoginSession.swift`, `app/Zephyr/Zephyr/Views/Assistant/ClaudeAccountsSection.swift`, `app/Zephyr/Zephyr/Views/Assistant/ClaudeLoginSheet.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Assistant/ClaudeEnvironment.swift`, `scripts/fetch-claude.sh`
- Tools: `app/Zephyr/Zephyr/Assistant/ZephyrTools.swift`, `app/Zephyr/Zephyr/Assistant/ZephyrToolCatalog.swift`, `app/Zephyr/Zephyr/Assistant/MCPServer.swift`, `app/Zephyr/Zephyr/Domain/AppSession+PlanCommands.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Assistant/MCPDispatcher.swift`
- Panel: `app/Zephyr/Zephyr/Assistant/AssistantViewModel.swift`, `app/Zephyr/Zephyr/Assistant/AssistantTabs.swift`, `app/Zephyr/Zephyr/Views/Assistant/AssistantPanel.swift`, `app/Zephyr/Zephyr/Views/Assistant/DockedPanelSplit.swift`, `app/Zephyr/Zephyr/Mocks/MockAssistantScript.swift`
- iPhone through the Mac: `Packages/ZephyrKit/Sources/ZephyrKit/Remote/AssistantRemote.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Remote/AssistantRemoteTranscript.swift`, `Packages/ZephyrKit/Sources/ZephyrKit/Remote/RideRemote.swift`, `app/Zephyr/Zephyr/Assistant/AssistantRemoteRelay.swift`, `app/Zephyr/Zephyr/Assistant/PhoneAssistant.swift`, `app/Zephyr/Zephyr/Views/Assistant/PhoneAssistantSheet.swift`, `app/Zephyr/Zephyr/Views/Assistant/PhoneAssistantTranscript.swift`
- Cards and mentions: `app/Zephyr/Zephyr/Views/Assistant/AssistantReferenceCards.swift`, `app/Zephyr/Zephyr/Views/Assistant/MentionPicker.swift`, `app/Zephyr/Zephyr/Components/AskClaudeButton.swift`
