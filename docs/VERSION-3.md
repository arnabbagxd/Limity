# Limity 3: plan

Branch: `version-3`. Nothing here goes to `main` until we are happy with all of it. Written 25 December 2026.

Work that changes how the app looks is designed in Figma and approved first.

## Where each weak point stands

| Weak point | What we do about it | Status |
| --- | --- | --- |
| macOS blocks the first open | Have Apple check (notarize) every installer | Build scripts ready. Needs a paid Apple Developer account |
| One high average hides a tool that is nearly empty | The menu bar shows the lowest tool unless you choose otherwise | Built, in the menu bar and the window's title |
| No Intel download | One installer for Apple silicon and Intel | Built. Not yet opened on an Intel Mac |
| GitHub Copilot had to be typed in | Read it through GitHub's own `gh` command | Built, and checked with a real free account. Paid plans are only tested with sample answers |
| Other tools have to be typed in | Add them one at a time, see 2 | Next |
| Some sign-ins are untested, and web pages change | See 3 | Next |
| No automatic updates | Limity already says when there is a new version. It can now install it too, see 4 | Built. Switches itself on once the app is signed with the Apple account |
| No widgets | See 5 | Designed. Needs the Apple account |
| One account per tool | See 6 | Needs a design |
| No spending | See 7 | Built |
| Not unique | See 8 | To decide |

## Steps, in order

1. **Lowest tool in the window.** Built. The title says "Claude is lowest, with 14% left this week", or whatever the menu bar is set to show. Overview in the sidebar has no number.
2. **More automatic tools.** Only ones Limity can read without handling a password or token, through the tool's own command or a sign-in window. Candidates: Kiro (has a command), Devin and Perplexity (sign-in window). Each needs someone with a real account before it ships.
3. **Reliable readings.** Test Gemini, Claude Duet, Grok Bot and Muse with real accounts and note the date in the README. When a page changes, say so in the app and offer "Track by hand", instead of only failing. That message is built (Figma 19.9). The tests with real accounts are still to do.
4. **Updates that install themselves.** Only safe once installers are signed, so Limity can check that an update really came from us. Homebrew copies keep using `brew upgrade`. Built (Figma 23.1 to 23.4, `UpdateInstall.swift`). A copy without a paid Apple signature keeps the steps by hand, so nothing changes until then. To see it with sample data: `--demo --update --installs`.
5. **Widgets.** Small: the lowest tool. Medium: the four lowest. Glass with a 1 px outline, the only style (Figma section 13). Still to test: whether macOS lets a widget draw this glass on the desktop. A widget is a separate program that shares files with the app, and that sharing needs a signed app.
6. **Two accounts for one tool.** Easiest for the four sign-in window tools, because each account can have its own web storage. Claude and ChatGPT keep one account per command, so they need more work.
7. **Spending.** Start with an estimate from the Claude Code and Codex logs that Limity already counts. Always call it an estimate. Built (Figma 18.8). The prices are in `Prices.swift`. A model without a known price turns "About" into "At least".
8. **A reason to choose Limity.** One idea: when a tool is nearly empty, say which of your other tools has the most left. It uses numbers Limity already has. The cat and the plain design are the other difference.

## Before release

- The version is 3.0 in `build-app.sh` since 26 December 2026. Install test builds only with `app/install-test.sh`: each one gets a new number in Settings, such as "3.0, test build 4". The released 3.0 counts as newer than all of them. `build-dmg.sh` stops when a version is already released.
- Open the installer on an Intel Mac.
- Prices were checked against both pages on 26 December 2026. Check the prices in `Prices.swift` against both price pages, and add new models.
- Once installers are signed, update from one signed version to the next and check that Limity opens again by itself.
- Open a notarized installer on a Mac that has never had Limity.
- Release notes must say that the menu bar number changes from the average to the lowest tool for everyone who never picked one.
- Change the website where it mentions the average, Apple silicon only, or the Terminal command.
- Usage statistics from branch `posthog` are included since 26 December 2026. Test builds send nothing. Change the website's "no account or analytics" line and its "Is my data private?" answer in the same go as the release.
