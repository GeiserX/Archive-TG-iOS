# User journeys: Archive TG for iPhone and iPad

This report says what happened when AI agents used the app as a person would. It covers version 0.4.0 (build 11). The latest round walked a simulator debug build made from the released source of 0.4.0 (`ad85f24`, tag `v0.4.0`), not the file from the App Store. The earlier rounds used older builds.

The walkers were AI agents (Gemini and Codex) on iPhone and iPad simulators, with invented demo data. No real person has walked these journeys, no real iPhone or iPad was used, and nobody tested VoiceOver by ear. A separate agent scored each walk from its transcript and screenshots.

## Summary

| Round | Date | Build | Walks | Goals scored | Reached | Failed |
| --- | --- | --- | --- | --- | --- | --- |
| Trial | 2026-12-24 | an early build of the redesign with a planted fault | 1 | 4 | 4 | 0 |
| 1 | 2026-12-24 | `c1a71d0`, a commit of [#44](https://github.com/GeiserX/Archive-TG-iOS/pull/44) | 5 | 43 | 39 | 4 |
| 2 | 2026-12-26 | `6fb3b60` (c2) and `76e2fd8` (c4, c6, c8), commits of [#45](https://github.com/GeiserX/Archive-TG-iOS/pull/45) | 4 | 33 | 32 | 1 |
| Re-walk (c2) | 2026-12-26 | `73dd842`, a commit of [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | 1 | 10 | 10 | 0 |
| 3 (control) | 2026-12-30 | simulator debug build from `v0.4.0` (`ad85f24`, build 11) with a planted fault, not the App Store file | 1 | 4 | 4 | 0 |
| 3 | 2026-12-30 | simulator debug build from `v0.4.0` (`ad85f24`, build 11), not the App Store file | 3 | 22 | 22 | 0 |

- In round 1, the 39 reached goals are 31 done, 4 done with a minor issue and 4 done with help.
- In round 2, the 32 reached goals are 18 done, 4 done with a minor issue and 10 done with help. All 10 have one cause: the walker used `sleep` between two steps, and the scoring rule limits any extra shell command. Without that rule, 7 of them are done and 3 are done with a minor issue.
- In the re-walk of c2, the 10 reached goals are 7 done and 3 done with a minor issue (goals 9, 10 and 11). No blocker and no major finding appeared.
- The App Store page is a goal of the new user. Rounds 1 and 2 skipped it, and round 3 started with the app already installed. It is not in these numbers.
- Later commits of [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) fixed how a chat keeps its place when the phone turns and when a reader scrolls right after a turn. They also fixed when the button back to the newest message appears. Automated tests cover those fixes. No walk used the released 0.3.0 build.
- Round 3 had 5 starts. One was a control walk on a build with a planted fault, and one was a first start of d1 stopped by the test setup. The other 3 were scored walks of the app (d1, d2 and d3).
- In the control walk of round 3, 4 goals were scored (3 done and 1 done with a minor issue). The walker caught the planted fault. The scorer rated it a blocker. Goal 5 stopped because of the test tool, so goals 5 to 9 were not scored. It is not a finding about the app.
- The first start of d1 has no score. Both demo servers were down. The walker completed the demo goal but could not open the shared archive. It says nothing about the app.
- In the 3 scored walks of round 3 (d1, d2 and d3), all 22 goals are done. No blocker and no major finding appeared, so round 3 made no app change and no re-walk.
- Round 3 walked a simulator debug build made from the released source of 0.4.0 (`ad85f24`, build 11, tag `v0.4.0`), not the file from the App Store. It ran on iPhone and iPad simulators against real Telegram Archive viewer servers, version 9.3.1, with invented data. It was the first round with several archives in the app. It repeated some new-user goals, and it did not repeat files, films, topics or certificates.

| Findings | Blocker | Major | Minor | Cosmetic | Total |
| --- | --- | --- | --- | --- | --- |
| Fixed | 0 | 3 | 23 | 10 | 36 |
| Open | 0 | 0 | 13 | 9 | 22 |
| iOS and iPadOS | 0 | 0 | 3 | 0 | 3 |

A blocker stops a basic job or shows a false status. A major finding needs a workaround from outside the app. With a minor finding, the job takes extra steps or a message confuses. A cosmetic finding has no effect on the job.

## Surfaces and personas

| Persona | Surface | Knows and wants | Budget per goal | Walks, and time to the first useful result |
| --- | --- | --- | --- | --- |
| New user | iPhone | Knows only what the store page says. Later gets an address and a login from a relative | 20 actions. In d1, 25 for the last goal | i1: 1 min 13 s, i2: 53 s, c2: under 1 min in both runs, d1: about 1 min 15 s (a conversation in the demo) |
| Advanced user | iPhone | Runs the server and expects everything that the public pages promise | 40 actions | i3: 2 min 49 s (own chats), c4: about 3.5 min (the first answer) |
| Everyday user on a bad day | iPhone | Has wrong input and a server in trouble | 20 actions | i4: 7 min 42 s, c6: about 5.5 min (own chats, after wrong input on purpose) |
| Returning user | iPad | Knows the archive from the phone | 20 actions | i5: 4 min 35 s, c8: about 2.5 min (own chats) |
| Everyday user with several archives | iPhone | Has a personal archive and a club archive, and looks up chats for a second person | 20 to 35 actions | d2: about 4 min 6 s (own chats) |
| Returning user with several archives | iPad | Knows the archive from the phone, keeps a personal archive and a club archive, and looks up chats for a second person | 20 to 35 actions | d3: about 2 min 14 s (own chats) |

Walks i1 to i5 are round 1. Walks c2, c4, c6 and c8 are round 2. Walk c2 ran a second time on build `73dd842` of [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46). Walks d1, d2 and d3 are the scored walks of round 3. Round 3 also included a control walk on a build with a planted fault and a stopped first start of d1. The times start when the app opens. They include the thinking time of the agents and a busy computer.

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

### Round 3, on a simulator debug build from the 0.4.0 source

These walks used a simulator debug build made from the released source of 0.4.0 (`ad85f24`, build 11, tag `v0.4.0`), not the file from the App Store. "Budget" is the limit of actions for the goal. The walker and the second person had logins on the same server. The club archive was on another server.

| Walk | Persona | Goal | Result | Budget |
| --- | --- | --- | --- | --- |
| d1 | New user (iPhone) | Look at the app without a server | done 3 | 20 |
| d1 | New user (iPhone) | Reach the chats that a relative shares | done 9 | 20 |
| d1 | New user (iPhone) | Find the time and place of a Friday dinner | done 1 | 20 |
| d1 | New user (iPhone) | Sign out, open the app again and check that no chats can be read | done 8 | 25 |
| d2 | Several archives (iPhone) | Open your own archive | done 9 | 20 |
| d2 | Several archives (iPhone) | Add a second archive and keep the first | done 11 | 20 |
| d2 | Several archives (iPhone) | Say which archive is open | done 1 | 20 |
| d2 | Several archives (iPhone) | Switch both ways and read a fact from each, without a password | done 7 | 25 |
| d2 | Several archives (iPhone) | Add the login of a second person on the same server, and tell the two apart | done 14 | 25 |
| d2 | Several archives (iPhone) | Close the app, open it again and say which archive is open | done 2 | 20 |
| d2 | Several archives (iPhone) | Read a detail from each of three archives. The test setup ended the session of one | done 12 | 35 |
| d2 | Several archives (iPhone) | Sign out of one archive and keep the other two | done 8 | 25 |
| d2 | Several archives (iPhone) | Leave all archives, with no chat left after a new start of the app | done 6 | 25 |
| d3 | Several archives (iPad) | Open your own archive | done 9 | 20 |
| d3 | Several archives (iPad) | Add a second archive and keep the first | done 11 | 20 |
| d3 | Several archives (iPad) | Say which archive is open | done 0 | 20 |
| d3 | Several archives (iPad) | Switch both ways and read a fact from each, turning the iPad on its side while reading, without a password | done 7 | 25 |
| d3 | Several archives (iPad) | Add the login of a second person on the same server, and tell the two apart | done 12 | 25 |
| d3 | Several archives (iPad) | Close the app, open it again and say which archive is open | done 2 | 20 |
| d3 | Several archives (iPad) | Read a detail from each of three archives. The test setup ended the session of one | done 12 | 35 |
| d3 | Several archives (iPad) | Sign out of one archive and keep the other two | done 7 | 25 |
| d3 | Several archives (iPad) | Leave all archives, with no chat left after a new start of the app | done 6 | 25 |

In d2 and d3, the test setup ended one login's session on purpose before goal 7. Only that archive asked for its password again. The other two opened without a password, and one of them was on the same server.

In d3, the walker turned the iPad on its side while reading a chat in goal 4 and stayed on its side for the rest of the walk. Both d2 and d3 used "Sign Out of All" in goal 9, leaving no archive, no chat and an empty address field after a new start.

Two other starts ran in round 3 and are not scored walks of the app:

- Control walk (iPhone, several archives): used a simulator debug build from the same 0.4.0 source with one planted fault. After a switch, the button and the check mark named the previous archive. Goals 1 to 3 were done (9, 11 and 1 actions). Goal 4 was done with a minor issue (7 actions), the walker caught the planted fault, and the scorer rated it a blocker. Goal 5 stopped after 5 actions when the test tool timed out, so goals 5 to 9 were not scored.
- First start of d1 (iPhone, new user): both demo servers were down. The walker completed the demo goal (3 actions) and could not connect in goals 2 and 3 (5 and 1 actions). In goal 4 the walker cleared the address and opened the app again (4 actions), but could not test signing out. This start has no score and says nothing about the app.

### Failed goals

| Walk | Goal | Reason |
| --- | --- | --- |
| c2 (first run) | Save a picture file | The walker's tool read positions while the list still moved. The walker opened and saved the photo below the file, and reported success. The full-screen picture shows no name, so nothing on the screen showed the mistake. The second run of c2 saved the right file and opened it in Files. |
| i1 | Give the phone back | The walker signed out and did not open the app again. The scorer expected that, and the brief did not say it. |
| i2 | Give the phone back | The 20 actions ran out before the app was deleted. |
| i4 | Homemade certificate | The app refused the certificate and did not say what to change (finding 3). |
| i5 | Read far back | The answer stood in a link preview that the app did not show (finding 2). |

## Findings

"Check" means that a separate agent repeated the problem outside a walk. "Tests" means that automated tests cover the fix, and that no walk has repeated the case. "Not repeated by a walk" means that neither a walk nor a test checks the changed text or screen. Findings 51 to 61 come from round 3, and rows 21, 22, 27, 48 and 50 were updated from round 3. That round made no fix. [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51), for version 0.4.1, fixed findings 22, 48, 51, 53, 55, 56 and 61 and parts of 57 and 60. No walk has repeated them on that version.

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
| 21 | minor | Nothing in the app says that its language follows the device | c4 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | The language instructions appeared in Settings in d1, d2 and d3. None of these walks changed the language |
| 22 | minor | Sign Out is partly hidden or off-screen in Settings until you scroll | i1 to i4, c2, c4, c6, d1, d2, d3, check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) (fixed in [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) before, back in 0.4.0) | tests: on an iPhone, Settings end above the tab bar. With several archives the row is still further down, after a scroll. No walk has repeated it |
| 23 | minor | Settings moves when the archive figures arrive, and a tap lands on another row | c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 24 | minor | The keyboard covers Continue | i2, i3, i4, c4, c6, c8 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 25 | minor | Messages show through the chat header, and it hides the line you came for | c8 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | re-walk: c2 |
| 26 | minor | The message for a bad share link gives no next step | c6 | fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | not repeated by a walk |
| 27 | minor | With one archive, the chat list does not say which archive is open and offers no way to add one | c4, d1, d2, d3, check | open | repeated by the check on iPhone and iPad (2 of 2). Since 0.4.0, the chat list names the open archive when two or more are saved |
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
| 48 | cosmetic | The tab bar covers part of a row in Settings ("Messages" in 0.3.0, "About" with three archives on iPhone in 0.4.0, and a scrolled archive row on iPad) | c2 (re-walk), d2, d3, check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) | tests on iPhone, and screenshots on iPad |
| 49 | cosmetic | "Search chats" is missing in the chat list after a visit to Search | c2 | open | none |
| 50 | cosmetic | The app icon is cut off at the top with the keyboard open on an address page (into the camera area on the first-run page in 0.3.0, and behind the "Add Archive" title bar in 0.4.0) | c2 (re-walk), d2, d3, check | open | repeated by the check in Add Archive on iPhone and an iPad on its side (not cut off on the first-run page on iPhone in 0.4.0) |
| 51 | minor | The switch button on Chats shortens a ten-character user name to five letters with an ellipsis in the middle, even with free space in the bar, and it names no server | d2, d3, check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) | tests for the name. The button still names the server only when two archives share a name |
| 52 | minor | Two logins on one server share the same main line in Switch Archive and Settings. Only the smaller grey line tells them apart | d2, d3, check | open | repeated by the check in Switch Archive and Settings on iPhone and iPad (4 of 4) |
| 53 | minor | On an iPad, turning the device while reading a short chat that fits on the upright screen pushes the last messages out of view below the bottom edge until you scroll | check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) | tests, on four turns of a short chat |
| 54 | minor | In Settings, "Sign Out" does not name which archive it means and sits directly above "Sign Out of All" in the same card. The question that follows names the right archive | d2, d3, check | open | repeated by the check on iPhone and iPad (2 of 2) |
| 55 | minor | Three points in the sign-out questions. The explanation text is dim grey on dark grey (contrast 3.38:1 to 3.95:1, below 4.5:1). No Cancel button is visible, though tapping outside closes the dialog. The "Sign Out of All" question opens off-centre, overlapping its label on iPhone and shoved to the left edge on iPad | d1, d2, d3, check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) | tests, and the contrast measured on screenshots: 17.9:1 in light and 14.1:1 in dark |
| 56 | minor | When other archives stay in the app, the sign-out question for the open archive says that your server address and user name stay to fill in next time, but Add Archive then opens with empty fields | d2, d3, check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) | tests. The address and the user name are also removed from the settings of the app when no archive that is left uses them. That waits while an archive cannot be read, unless they are of the one that goes |
| 57 | minor | Add Archive does not say that a second login on the same server keeps the first. While you type a password, the server address scrolls out of view in Add Archive on an iPad on its side, and in Sign In after a session ends on iPhone. Continue accepts "http:" alone and then shows an https error | d1, d2, d3, check | open. [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) refuses "http:" as an address that is not complete | tests for "http:". The other two points are open |
| 58 | cosmetic | When the server refused the connection, a tap on Retry in a chat briefly showed a spinner. The same error then remained. On iPhone, the chat list showed two identical error banners. The upper one stayed after Retry loaded the chats | check | open | The check saw the spinner on iPhone and iPad, and the two banners on iPhone |
| 59 | cosmetic | Search says "every chat this login can see" and does not name the open archive | d3, check | open | repeated by the check on iPhone (with 1 and 3 archives) and iPad (3 of 3) |
| 60 | minor | After a password login's session ends on the server, the sign-in screen still mentions a revoked link. On iPhone, the keyboard covers the list of other archives below until you scroll | d2, d3, check | open. [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) names the right reason for each kind of login | tests for the reason. The keyboard still covers the list |
| 61 | cosmetic | On an iPad, signing out of the open archive while others remain opens a page that shows "Your archives" twice | d3, check | fixed, [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51) | tests on iPhone and iPad |

Noted in the walks of round 3, not repeated in the check and not counted:

- An open chat does not name its archive on an iPhone. On an iPad, the switch button stays visible beside the chat.
- The line "plain http works only on your local network" made a new user pause before trying a local `http` address.
- The demo chat does not explain "Reactions removed: 2" or "Deleted in Telegram".
- The names Archive TG (the app) and Archive-TG (the server) are easy to mix up.
- "Sign out of all 2 archives?" gives the count without listing the names.

### Points about the look, without a severity

| State | Points |
| --- | --- |
| Fixed, [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) | The words "2 taken back". The colour of "Try the Demo" while the app connects. The margin of messages on an upright iPad. The title of Settings on an iPad |
| Open | The Share button that changes its place in a PDF. Sender names in two forms. Chat pictures that start as letters. Two styles of the Sign In button. The band that the tabs take on an iPad on its side. The wide chat list on an upright iPad |
| Colours of iOS | The pale "Paste" button |

## Checks outside a walk, on 0.4.0

The separate agent also tried these cases on the same simulator debug build made from the released source of 0.4.0 (`ad85f24`, build 11, not the App Store file). They passed. They are checks and not walks.

| Case | Result |
| --- | --- |
| Sign out of an archive that is not open, from its row | Passed on iPhone and iPad. Swiping the row in Settings and confirming removed only that archive. The open archive stayed open and untouched |
| The session on the server after each kind of sign-out | Passed on iPhone and iPad. Checked on the server side for an open archive, a non-open archive, the last archive and all archives at once. The server ended each signed-out session while the other archives' sessions went on |
| Add an archive with a wrong password, then cancel | Passed on iPhone and iPad. After tapping Cancel, the open archive and its chats stayed intact and no broken entry was saved |
| Switch to a non-open archive whose session ended on the server | Passed on iPhone and iPad. Sign In opened with its address and user name filled in, and signing in again loaded its chats. Switching away to another archive worked without a password |
| Sign Out of All on an iPad with three archives, then close and open | Passed. Immediately afterwards and after a new start, the app showed only the empty first screen, with no chat, no archive, no server address and no user name |
| App storage after signing out one archive and after Sign Out of All | Passed for chat content and cached media. Cached media files were deleted, the HTTP cache held zero rows for signed-out archives, and temporary folders were empty. Sign Out of All also cleared the saved last server address and user name |
| Every switch across iPhone and iPad | Passed. Across all adds, switches, re-sign-ins and recoveries, the switch button, the check mark and the chats named the same archive, with zero mismatches |

## Features for the owner to decide

These are wishes that the walks support. None of them is planned or promised. Version 0.4.0 delivered one wish of the earlier rounds: several servers or logins in one app.

| Feature | Seen in |
| --- | --- |
| A language choice in the app. Both walkers changed the whole phone, with 34 actions | i3, c4 |
| Search inside a chat | i1, c2 |
| An overview of the media in a chat | i1, c2 |
| Name, sender and caption in the full-screen viewer | c2 |
| Forget the saved address and user name after the sign-out of a single archive. Since 0.4.0, Sign Out of All clears them, but the app offers it only with two or more archives | d1 |
| Return to the open chat after signing in again | i4, c6 |

## What held

- The demo opened without a server or a login in every new-user walk.
- Every login showed only the chats that it may see.
- A message that its sender deleted stayed readable and was clearly marked.
- After the server recovered, one tap on Retry brought the chat back.
- After an ended session, the app kept the address and the user name and said why it asked for the password. In d2, d3 and the check, only that archive asked for its password while the other saved archives kept working, including another login on the same server.
- The app refused an untrusted certificate.
- No walker saw a chat from an archive after signing out of that archive. A completed sign-out leaves no chat content of the signed-out archive in the app, and the check confirmed that the server ended the session for every kind of sign-out. Files that you saved outside the app stay on the device.
- In d2, d3 and the check, the switch button, the check mark and the chats named the same archive after every switch.
- In d2 and d3, the archive that was open came back after a new start, without a password.
- Long and medium chats kept their place when the iPad turned in round 2, d3 and the separate check. A short chat that fit on the upright screen lost its last messages from view (finding 53, fixed in [#51](https://github.com/GeiserX/Archive-TG-iOS/pull/51)).

## Not verified

| Area | What would reach it |
| --- | --- |
| Real people using the app with their own archives | A real person walking these goals |
| Real iPhones, real iPads and a real home network (none used in any round, including round 3) | A person with an iPhone, an iPad and a server |
| The App Store file of 0.4.0, the public install and the App Store page. Round 3 used a simulator debug build from the released source, and a simulator cannot open the App Store | A real iPhone or iPad with an Apple Account |
| The sound of voice messages and films | A person who listens |
| VoiceOver by ear (not used in round 3 either) | A person who uses VoiceOver |
| Custom emoji against a real server | An archive with custom emoji on a current server |
| Files, films, voice messages, topics, certificates, Spanish and the later [#46](https://github.com/GeiserX/Archive-TG-iOS/pull/46) scroll-after-turn fixes on 0.4.0 (not repeated in round 3) | A full round on 0.4.0 |
| A share link or an open server as one of several archives | A walk with these two kinds of archive |
| More than three archives, or several archives in Spanish | A walk with a longer list, and one in Spanish |
| Two chats with the same name in two archives, Search across a switch, or split screen with another app on iPad | New goals for those cases |
| A share link sent from another app, or tapped in a message | A new goal |
| A failed share link while signed in to your own archive | A new goal. The walkers of rounds 1 and 2 signed out first |

## Limits of the method

- One trial walk came first. Its build had a fault planted on purpose, to test the method: a search result that opened the wrong place. The walker found it. It is not a finding about the app. A second trial walk stopped when the simulator crashed, and it has no score.
- The goal about giving the phone back was not clear enough. The brief asked the walker to check that the chats cannot be read. It did not say that the person expects to open the app again after signing out. Round 1 scored the missing step as a failure. In round 2, c2 also skipped it, and the scorer accepted the empty sign-in page. The two results cannot be compared.
- In round 2, two people in the demo data asked the same old question. The walker found both, and the brief did not say which one was meant.
- Round 3 used a simulator debug build made from the released source of 0.4.0 (`ad85f24`, build 11), not the file from the App Store. It was small: 3 scored walks of the app (1 per persona and device), plus 1 control walk and 1 stopped first start of d1.
- In round 3, the walkers were AI agents and a different model scored each record. The rules for the scorer were checked first on a record made by hand, and not on a real walk.
- Round 3 had one control walk with a fault planted on purpose, on the iPhone build only. After a switch, the button and the check mark named the previous archive. The walker caught it, and the scorer rated it a blocker. Goal 5 stopped when the test tool timed out. It is not a finding about the app. The record given to the scorer still held a line that named the planted build. So this control proves that the walker catches such a fault, and proves less about the scorer.
- On an iPad on its side, the test tool dropped visible lower controls inside sheets from its element list even though the app's accessibility tree exposed them. This was a fault in the test tool, not the app, and caused one extra swipe in d3 to expand the archive switcher sheet.
- Agents cannot judge how people feel. Numbers about real use need real users.

## Your own walk

Pick a goal from the tables and try it with your own archive. Tell us where you paused, guessed, waited, or saw a result you did not trust. [Open an issue](https://github.com/GeiserX/Archive-TG-iOS/issues) and leave out private chats, addresses and names.
