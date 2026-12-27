# User journeys: Archive TG for iPhone and iPad

This report says what happened when AI agents used the app as a person would. It covers version 0.3.0.

The walkers were AI agents (Gemini and Codex) on iPhone and iPad simulators, with invented demo data. No real person has walked these journeys, no real iPhone or iPad was used, and nobody tested VoiceOver by ear. A separate agent scored each walk from its transcript and screenshots.

## Summary

| Round | Date | Build | Walks | Goals scored | Reached | Failed |
| --- | --- | --- | --- | --- | --- | --- |
| Trial | 2026-12-24 | an early build of the redesign with a planted fault | 1 | 4 | 4 | 0 |
| 1 | 2026-12-24 | `c1a71d0`, a commit of [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | 5 | 43 | 39 | 4 |
| 2 | 2026-12-26 | `6fb3b60` (c2) and `76e2fd8` (c4, c6, c8), commits of [#45](https://github.com/GeiserX/Archive-TG-iOS/pull/45) | 4 | 33 | 32 | 1 |
| Re-walk (c2) | 2026-12-26 | `73dd842`, a commit of [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | 1 | 10 | 10 | 0 |

- In round 1, the 39 reached goals are 31 done, 4 done with a minor issue and 4 done with help.
- In round 2, the 32 reached goals are 18 done, 4 done with a minor issue and 10 done with help. All 10 have one cause: the walker used `sleep` between two steps, and the scoring rule limits any extra shell command. Without that rule, 7 of them are done and 3 are done with a minor issue.
- In the re-walk of c2, the 10 reached goals are 7 done and 3 done with a minor issue (goals 9, 10 and 11). No blocker and no major finding appeared.
- The App Store page is a goal of the new user. It was skipped in every walk and is not in these numbers.
- Later commits of [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) fixed how a chat keeps its place when the phone turns and when a reader scrolls right after a turn. They also fixed when the button back to the newest message appears. Automated tests cover those fixes. No walk has used the released 0.3.0 build.

| Findings | Blocker | Major | Minor | Cosmetic | Total |
| --- | --- | --- | --- | --- | --- |
| Fixed | 0 | 3 | 19 | 8 | 30 |
| Open | 0 | 0 | 9 | 8 | 17 |
| iOS and iPadOS | 0 | 0 | 3 | 0 | 3 |

A blocker stops a basic job or shows a false status. A major finding needs a workaround from outside the app. With a minor finding, the job takes extra steps or a message confuses. A cosmetic finding has no effect on the job.

## Surfaces and personas

| Persona | Surface | Knows and wants | Budget per goal | Walks, and time to the first useful result |
| --- | --- | --- | --- | --- |
| New user | iPhone | Knows only what the store page says. Later gets an address and a login from a relative | 20 actions | i1: 1 min 13 s, i2: 53 s, c2: under 1 min in both runs (a conversation in the demo) |
| Advanced user | iPhone | Runs the server and expects everything that the public pages promise | 40 actions | i3: 2 min 49 s (own chats), c4: about 3.5 min (the first answer) |
| Everyday user on a bad day | iPhone | Has wrong input and a server in trouble | 20 actions | i4: 7 min 42 s, c6: about 5.5 min (own chats, after wrong input on purpose) |
| Returning user | iPad | Knows the archive from the phone | 20 actions | i5: 4 min 35 s, c8: about 2.5 min (own chats) |

Walks i1 to i5 are round 1. Walks c2, c4, c6 and c8 are round 2. Walk c2 ran a second time on build `73dd842` of [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46). The times start when the app opens. They include the thinking time of the agents and a busy computer.

## Journeys

The number is the count of actions. In round 1, two walkers did the goals of the new user (i1, i2). "Minor" means done with a minor issue. "Help" means that a scoring rule limited the result. For round 2, the result without that rule stands in parentheses.

| Persona | Goal | Round 1 | Round 2 | Re-walk (c2) |
| --- | --- | --- | --- | --- |
| New user | Read the App Store page | skipped, skipped | skipped | skipped |
| New user | Look at the app without a server | done 3, done 3 | help 3 (done) | done 3 |
| New user | Reach the chats that a relative shares | done 9, done 9 | done 9 | done 9 |
| New user | Find the place, time and route of an outing | done 3, done 3 | done 3 | done 3 |
| New user | Find an old question and what was said around it | done 5, done 5 | done 6 | done 5 |
| New user | Go to the beginning of a chat | done 1, done 0 | done 3 | done 2 |
| New user | Look closely at a picture | done 4, done 6 | done 4 | done 4 |
| New user | Play a voice message to its end | done 4, done 3 | done 4 | done 4 |
| New user | Watch a film and return to the same place | done 13, done 8 | minor 14 | minor 11 |
| New user | Save a picture file and open it outside the app | done 11, done 11 | **failed 10** | minor 12 |
| New user | Give the phone back with no chats, copies or app on it | **failed 18**, **failed 20** | minor 18 | minor 17 |
| Advanced user | Find a phone number in an archived chat | done 11 | done 11 | - |
| Advanced user | Find an answer in a group with topics | minor 8 | done 6 | - |
| Advanced user | Read a message that its sender deleted | done 5 | done 3 | - |
| Advanced user | Read a cost in a document and save the document | done 9 | done 7 | - |
| Advanced user | See both ends of a very wide picture, enlarged | done 15 | done 10 | - |
| Advanced user | Change the app to Spanish and back | done 34 | minor 34 | - |
| Advanced user | Read another archive, then return to your own | help 22 | minor 22 | - |
| Advanced user | Check a share link before you send it | help 10 | done 9 | - |
| Advanced user | Return to your own archive | help 8 | done 8 | - |
| Advanced user | Leave nothing of the archive on the phone | help 18 | done 21 | - |
| Bad day | Reach the server after a wrong address | minor 8 | help 8 (minor) | - |
| Bad day | Sign in after a wrong password | done 9 | help 9 (done) | - |
| Bad day | Read a chat on a slow server | done 1 | help 1 (done) | - |
| Bad day | Understand a server error | minor 3 | help 3 (done) | - |
| Bad day | Read the same chat after the server recovers | done 4 | help 6 (done) | - |
| Bad day | Understand that the server is off | done 3 | help 3 (done) | - |
| Bad day | Continue after the session ended | done 5 | help 5 (minor) | - |
| Bad day | Try a share link that was cut off, then return | done 13 | help 14 (minor) | - |
| Bad day | Try a server with a homemade certificate | **failed 9** | help 9 (done) | - |
| iPad | Reach the archive | done 9 | done 9 | - |
| iPad | Put facts from two chats together | minor 18 | done 8 | - |
| iPad | Read far back and turn the iPad | **failed 14** | done 9 | - |
| iPad | Lock other people out | done 6 | done 4 | - |

In the re-walk of c2, goal 10 passed with a minor issue: the walker saved the right picture file and opened it in Files, outside the app. The minor issue was one extra tap because Quick Look opened without its name, Close or Share until tapped (finding 33).

In i3, the walker tapped five times on something that was not in its last screenshot. The scoring rule limits those goals. Without the rule, they are done.

### Failed goals

| Walk | Goal | Reason |
| --- | --- | --- |
| c2 (first run) | Save a picture file | The walker's tool read positions while the list still moved. The walker opened and saved the photo below the file, and reported success. The full-screen picture shows no name, so nothing on the screen showed the mistake. The second run of c2 saved the right file and opened it in Files. |
| i1 | Give the phone back | The walker signed out and did not open the app again. The scorer expected that, and the brief did not say it. |
| i2 | Give the phone back | The 20 actions ran out before the app was deleted. |
| i4 | Homemade certificate | The app refused the certificate and did not say what to change (finding 3). |
| i5 | Read far back | The answer stood in a link preview that the app did not show (finding 2). |

## Findings

"Check" means that a separate agent repeated the problem outside a walk. "Tests" means that automated tests cover the fix, and that no walk has repeated the case. "Not repeated by a walk" means that neither a walk nor a test checks the changed text or screen.

| # | Severity | Finding | Seen in | State | Proof |
| --- | --- | --- | --- | --- | --- |
| 1 | major | In a group with topics, a search result moved off the screen while the chat loaded | i3, check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c4 |
| 2 | major | The saved preview of a link was missing, and nothing said so | i5 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c8 |
| 3 | major | The certificate message did not say what to change | i4 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44), [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c6. Advice for a private address in [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46): not repeated by a walk |
| 4 | minor | A voice message never finished and did not play again | check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: i1, i2, c2 |
| 5 | minor | An old error stayed after a change between Account and Share link | check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: i4 |
| 6 | minor | The sign-out question promised to remove everything, but the address and user name stay | i1 to i5 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c2, c4 |
| 7 | minor | Settings showed the server without its port | i1 to i5 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c2, c4 |
| 8 | minor | The message for a wrong address did not point to the address | i4 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c6 |
| 9 | minor | The message for a server error gave no advice | i4 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c6 |
| 10 | minor | A slow first connection shows a small spinner and no words | i4, c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | tests |
| 11 | minor | The chat list looks normal while the server fails | i4, c6 | open | none |
| 12 | minor | Back from a search result, the keyboard covered the tabs | i1, i2, check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | tests |
| 13 | minor | "Jump to latest" was missing after a jump far back | i1, i2, i3, check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | tests, and c2 used the button |
| 14 | minor | A search result from a topic opens the whole group, and the chat names no topic | i3, c4 | open. The server's answer has no topic id | none |
| 15 | minor | "Jump to latest" is missing from the list of controls | i1, i2, c2 | open. It can be the test tool | needs VoiceOver. Listed in every settled look in c2's second run |
| 16 | minor | A tap on the row of a voice message did not play it | i1, check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | tests |
| 17 | minor | Nothing in the chat says that a file can be saved | check | open | none |
| 18 | minor | The film player does not show that the film ended | i1, i2, c2 | probably the iOS player | The check found the controls after a tap beside the centre |
| 19 | minor | Return in the share link field did not sign in | i3, check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | tests |
| 20 | minor | A swipe on the chat header moved the whole app window on an iPad | i5 | probably iPadOS | none |
| 21 | minor | Nothing in the app says that its language follows the device | c4 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | not repeated by a walk |
| 22 | minor | Sign Out stands behind the tab bar until you scroll | i1 to i4, c2, c4, c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 23 | minor | Settings moves when the archive figures arrive, and a tap lands on another row | c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 24 | minor | The keyboard covers Continue | i2, i3, i4, c4, c6, c8 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 25 | minor | Messages show through the chat header, and it hides the line you came for | c8 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 26 | minor | The message for a bad share link gives no next step | c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | not repeated by a walk |
| 27 | minor | The chat list does not say which archive is open | c4 | open | none |
| 28 | minor | Clear Cache says that files download again, also when downloads are off | c4 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | tests |
| 29 | minor | "Downloads are off for this login" does not say that the photo cannot be opened either | c4 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | not repeated by a walk |
| 30 | minor | A picture sent as a file has no preview | c2 | open | none |
| 31 | minor | A PDF is a blank page at first, with no sign of loading | c4 | open. The system viewer has no simple way to show it | none |
| 32 | minor | A very wide picture opens as a thin strip, with no hint to zoom | c4 | open | none |
| 33 | minor | Quick Look opens without its name, Close or Share until you tap the picture | c2 (re-walk) | iOS Quick Look, not an app fault | A bare Apple preview does the same |
| 34 | minor | The keyboard hides "Have a share link?" and its Paste button while you type an address | c2 (re-walk) | open | none |
| 35 | cosmetic | Nothing marked the beginning of a chat | check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: i1, i2, c2 |
| 36 | cosmetic | A file opened and saved under a name with an internal number | check | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c4 |
| 37 | cosmetic | On an iPad on its side, the Sign In bar covered the account fields | i5 | fixed, [#45](https://github.com/GeiserX/Archive-TG-iOS/pull/45) | tests |
| 38 | cosmetic | A voice message that follows another one by the same sender shows no name | i1, i2 | open | none |
| 39 | cosmetic | Retry was offered for a certificate, where it cannot help | i4 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | re-walk: c6 |
| 40 | cosmetic | Chat pictures turned into letters while the server failed | i4 | fixed, [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | tests |
| 41 | cosmetic | Settings does not show the day on which a share link ends | i3 | open. It can be the server | none |
| 42 | cosmetic | The chat header took about a quarter of an iPad screen on its side | i5 | open. Round 2 did not report it | none |
| 43 | cosmetic | An old error stays while you type a new address | c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | tests |
| 44 | cosmetic | After a share link login, the sign-out question speaks of a user name | c4 | open | none |
| 45 | cosmetic | After you clear a field, the cursor is not in it | c4 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | tests |
| 46 | cosmetic | "Jump to latest" covers words and times | c2, c4, c6, c8, check | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 47 | cosmetic | Search has two X buttons side by side | c4 | open | none |
| 48 | cosmetic | The tab bar covers part of the "Messages" row in Settings | c2 (re-walk) | open | none |
| 49 | cosmetic | "Search chats" is missing in the chat list after a visit to Search | c2 | open | none |
| 50 | cosmetic | The app icon runs into the camera area with the keyboard open on the address page | c2 (re-walk) | open | none |

### Points about the look, without a severity

| State | Points |
| --- | --- |
| Fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | The words "2 taken back". The colour of "Try the Demo" while the app connects. The margin of messages on an upright iPad. The title of Settings on an iPad |
| Open | The narrow sign-out question without a visible Cancel. The Share button that changes its place in a PDF. Sender names in two forms. Chat pictures that start as letters. Two styles of the Sign In button. The band that the tabs take on an iPad on its side. The wide chat list on an upright iPad |
| Colours of iOS | The pale "Paste" button |

## Features for the owner to decide

These are wishes that the walks support. None of them is planned or promised.

| Feature | Seen in |
| --- | --- |
| Several servers or logins in one app. Today, another archive or a share link needs a sign-out and the password again. The round 2 scorer rated this major | i3, i4, c4, c6 |
| A language choice in the app. Both walkers changed the whole phone, with 34 actions | i3, c4 |
| Search inside a chat | i1, c2 |
| An overview of the media in a chat | i1, c2 |
| Name, sender and caption in the full-screen viewer | c2 |
| Return to the open chat after signing in again | i4, c6 |

## What held

- The demo opened without a server or a login in every new-user walk.
- Every login showed only the chats that it may see.
- A message that its sender deleted stayed readable and was clearly marked.
- After the server recovered, one tap on Retry brought the chat back.
- After an ended session, the app kept the address and the user name and said why it asked for the password.
- The app refused an untrusted certificate.
- No walker saw a chat in the app after signing out. A completed sign-out leaves no chat content in the app. Files that you saved outside the app stay on the device.
- The iPad kept the place in the chat when it turned. Round 2 turned it once.

## Not verified

| Area | What would reach it |
| --- | --- |
| Real people using the app with their own archives | A real person walking these goals |
| Real iPhones, real iPads and a real home network | A person with an iPhone, an iPad and a server |
| The public install and the App Store page. A simulator cannot open the page | A real iPhone or iPad with an Apple Account |
| The sound of voice messages and films | A person who listens |
| VoiceOver by ear | A person who uses VoiceOver |
| Custom emoji against a real server | An archive with custom emoji on a current server |
| The released 0.3.0 build in a full walk, including the later [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) fixes for turning the phone and scrolling back to the newest message | A third round |
| A share link sent from another app, or tapped in a message | A new goal |
| A failed share link while signed in to your own archive | A new goal. Both walkers signed out first |

## Limits of the method

- One trial walk came first. Its build had a fault planted on purpose, to test the method: a search result that opened the wrong place. The walker found it. It is not a finding about the app. A second trial walk stopped when the simulator crashed, and it has no score.
- The goal about giving the phone back was not clear enough. The brief asked the walker to check that the chats cannot be read. It did not say that the person expects to open the app again after signing out. Round 1 scored the missing step as a failure. In round 2, c2 also skipped it, and the scorer accepted the empty sign-in page. The two results cannot be compared.
- In round 2, two people in the demo data asked the same old question. The walker found both, and the brief did not say which one was meant.
- Agents cannot judge how people feel. Numbers about real use need real users.

## Your own walk

Pick a goal from the tables and try it with your own archive. Tell us where you paused, guessed, waited, or saw a result you did not trust. [Open an issue](https://github.com/GeiserX/Archive-TG-iOS/issues) and leave out private chats, addresses and names.
