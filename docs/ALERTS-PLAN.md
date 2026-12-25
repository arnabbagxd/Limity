# Limity 3: earlier alerts, better suggestions and two accounts

Branch: `version-3`. Written 25 December 2026. The designs are section 14 on the "Limity design" page in Figma.
Nothing people can see is built until its design is approved. This adds to [VERSION-3.md](VERSION-3.md) and replaces its steps 6 and 8.

Built on 26 December 2026, steps 1 to 7, not released. Still open:
- A second Claude or ChatGPT account, which needs a test with two real accounts first.
- Two real accounts for Gemini, Claude Duet, Grok Bot and Muse. So far tested with made-up answers and separate web storage.
- Permission after a real update from the DMG, the in-app update and Homebrew. Replacing the app by hand with a new build kept it.
- Clicking a real alert, and its "Open" button. A real alert was sent and reached Notification Center on 26 December 2026.
- VoiceOver, listened to by a person.
- The README picture of the alerts and the website text, together with the release.

Added while building: "Rename" in the … menu, and the alerts strip waits until the menu bar introduction is closed.

## Order

| Step | What | Design | Size |
| --- | --- | --- | --- |
| 1 | Check more often when a tool is low | None, nothing to see | Small |
| 1b | Use Mac notifications | 14.1, 14.5b, 14.9, 14.10 | Medium |
| 2 | Warn before a tool runs out | 14.1, 14.3 | Medium |
| 3 | Suggest another tool sooner | 14.1, 14.2 | Small |
| 4 | Alerts for one model's limit | 14.1, 14.3 | Small |
| 5 | Choose the alert level | 14.3 | Small |
| 6 | Shortcut from any app | 14.3, 14.5 | Small |
| 7 | Two accounts for one tool | 14.6 to 14.8 | Large |

Step 1 comes first because the early warning is only as good as the readings behind it. Step 7 is last and separate, because it changes how every tool is saved.

## Alerts become Mac notifications

Decided on 26 December 2026, after a test. This replaces the glass alert cards. Designs 14.1, 14.5b, 14.9 and 14.10.

What the test showed, on one Mac with a small app signed the same way as Limity (no paid Apple signature):
- macOS asked for permission, and after it was allowed, showed the notification.
- Permission stayed on after the app was replaced by a changed version.
- From a temporary folder macOS refused at once, without asking. From an Applications folder it asked.
- "Not asked yet" is also what macOS answers when it refuses an app, so that status alone proves nothing.

How it works:
- Uses `UNUserNotificationCenter`. Focus, Notification Center and the banner style are left to macOS.
- Limity explains first (14.9), once: after the first tool is connected, or after updating. macOS asks only when someone clicks "Turn on alerts". "Not now" doesn't ask, and the choice stays in Settings.
- Never shown together with the usage statistics notice. That one goes first, and this one waits for the next time the window opens.
- Only asks when Limity runs from an Applications folder.
- After a "no", no alerts are shown in any other way. Settings says so, with a button to the right page in System Settings. The status is read again when Limity comes to the front.
- Our own alert card stays only for when macOS refuses without asking.
- "Open Muse" opens the suggested tool: its app if it is installed, otherwise its website. Clicking the notification itself opens the low tool's page in Limity.
- Several alerts at once are still merged into one, as today.
- The icon is always the Limity app icon. The cat's mood and color no longer show in alerts.
- No "Pause alerts": Focus does that.
- Code: `AlertCard.swift`, `Alerts.swift`, `App.swift`, `SettingsPage.swift`. Built before step 2.
- To check with a real build: permission after an update from the DMG, from the in-app update and from Homebrew.
- BRAND.md describes the alert card, its size and its cat. Change that part when this is built.

## Clearer permission (built 26 December 2026)

Design 14.11. In the first real try, on 26 December 2026, the macOS message was closed with its delete button, which macOS saves as a "no".
- Before asking: the strip as it is now.
- While macOS is asking: the strip stays and says "Choose Allow at the top right of your screen". No buttons.
- After a "no", or a closed message: the strip says notifications are off, with "Not now" and "Open System Settings".
- After a yes the strip goes away. After "Not now" it never comes back, and the choice stays in Settings. It also stays away once notifications were allowed, so turning them off in System Settings later is respected.
- To check on a real Mac: that the macOS message really says "Options" and "Allow".

## Back arrow (built 26 December 2026)

Designs 20.1 to 20.4 and 20.8, the only pages with a Back button.
- A left arrow in a 28-point button replaces "Back". Its help text and VoiceOver name are "Back". ⌘[ and Esc go back.
- The small page name beside it goes away, because the large heading says it already.

## One switch for all alerts

- A main switch next to the "Alerts" heading in Settings. Designs 14.3 to 14.5b.
- Off: no alert of any kind is shown, and the other alert rows hide. Their choices are kept and come back when it is turned on.
- On at first, but nothing shows until macOS has permission.
- Turning it back on never sends alerts for things that happened while it was off.
- Built together with step 2.

## 1. Check more often when it matters

- Now: every 10 minutes for every tool.
- New: every 3 minutes for a tool that has 30% or less left, or that lost 5 points or more since the last reading. The others stay at 10.
- Tools read through a sign-in window load a whole web page, so they go to 5 minutes, not 3.
- A used-up tool is not checked faster. Its reset time already triggers a check.
- Back to 10 minutes when the display sleeps, in Low Power Mode, or after a failed reading. Asking too often can get an account blocked for a while.
- Code: the timers in `App.swift`, `Store.refresh` in `Refresh.swift`.

## 2. Warn before a tool runs out

- Uses the estimate Limity already has (`Forecast.outlook`). It only alerts on "May run out", never on "Could go either way".
- Only when there is something to do about it: at least 12 hours before a weekly reset, or 30 minutes before a 5-hour reset.
- Two readings in a row must agree, so one busy moment doesn't cause an alert.
- Once per limit and period. Not sent if the tool is already at the low level, because that alert says the same.
- Words: "Grok Bot may run out early. It may run out Friday or Saturday, about 2 days before it resets".
- Its own switch, on for everyone.

## 3. Suggest another tool sooner

- "Used up" already names the tool with the most left. The low alert does the same: "Muse has the most left, 88%".
- The pop-up gets one line above the list, only while a tool is low or used up: "Muse has the most left, 88%". Clicking it opens the suggested tool's page.
- Never suggests a tool that is low, may run out itself, has an old reading, or is hidden. With nothing good to suggest, there is no line.
- No switch. It is part of the alert.

## 4. Alerts for one model's limit

- Limity reads Claude's weekly limit for a single model, but `Alerts.limits` only looks at the main two.
- Low and used up, once each per period. Never changes the menu bar number, because the tool still works.
- Words: "Sonnet has 12% left this week. It resets Thursday 1:30 PM. Other Claude models still work".
- "Other Claude models still work" is only added when the tool's main limits have something left.
- Its own switch, on for everyone.

## 5. Choose the alert level

- 10, 20, 30 or 50% left. 20% stays the default.
- Only changes when the alert comes. Orange still means 20% or less everywhere, so the colors keep one meaning.
- Raising the level never sends alerts for limits that were already below it.

## 6. Shortcut from any app

- Opens and closes the pop-up.
- Empty until someone sets one, because any default would take a shortcut away from another app.
- Needs Control, Option or Command. Says so when macOS or another app already uses it.
- Uses the system's hot key function, which needs no extra permission.

## 7. Two accounts for one tool

- Added from a new … button on each row in Connect tools, which also holds Disconnect.
- Each account is its own row, with its own history, alerts and number. People name them, for example Gemini Personal and Gemini Work.
- First for Gemini, Claude Duet, Grok Bot and Muse: each account gets its own web storage, which macOS 14 supports.
- Then Claude and ChatGPT. Both commands can use a second settings folder (`CLAUDE_CONFIG_DIR` and `CODEX_HOME`). To test first: that both sign-ins stay separate and neither signs the other out.
- Copilot and Antigravity keep one account for now.
- Today a tool is saved by its name only (`Service`). It has to become tool plus account, in readings, history, order, hidden tools and alerts. Existing data becomes the first account and nothing is lost.
- At most 4 accounts for one tool.

## Done when

- Each rule above has a test, including "no alert" cases.
- An existing person's settings and history survive the update.
- Checked in light and dark, with the keyboard and with VoiceOver.
- Processor use stays near zero while nothing changes, measured before and after step 1.
- README, BRAND.md and the website say what the alerts do.
