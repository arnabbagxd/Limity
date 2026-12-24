# Limity 3: plan

Branch: `version-3`. Nothing here goes to `main` until we are happy with all of it. Written 25 December 2026.

Work that changes how the app looks is designed in Figma and approved first.

## Where each weak point stands

| Weak point | What we do about it | Status |
| --- | --- | --- |
| macOS blocks the first open | Have Apple check (notarize) every installer | Build scripts ready. Needs a paid Apple Developer account |
| One high average hides a tool that is nearly empty | The menu bar shows the lowest tool unless you choose otherwise | Built. The window's title still shows the average, see 1 |
| No Intel download | One installer for Apple silicon and Intel | Built. Not yet opened on an Intel Mac |
| GitHub Copilot had to be typed in | Read it through GitHub's own `gh` command | Built, and checked with a real free account. Paid plans are only tested with sample answers |
| Other tools have to be typed in | Add them one at a time, see 2 | Next |
| Some sign-ins are untested, and web pages change | See 3 | Next |
| No automatic updates | Limity already says when there is a new version. Next it installs it too, see 4 | Needs the Apple account |
| No widgets | See 5 | Needs the Apple account and a design |
| One account per tool | See 6 | Needs a design |
| No spending | See 7 | Needs a design |
| Not unique | See 8 | To decide |

## Steps, in order

1. **Lowest tool in the window.** The title and the sidebar say "61% left across your 6 AI tools" while the cat shows 14%. Both should lead with the tool closest to running out. Figma first.
2. **More automatic tools.** Only ones Limity can read without handling a password or token, through the tool's own command or a sign-in window. Candidates: Kiro (has a command), Devin and Perplexity (sign-in window). Each needs someone with a real account before it ships.
3. **Reliable readings.** Test Gemini, Claude Duet, Grok Bot and Muse with real accounts and note the date in the README. When a page changes, say so in the app and offer "Track by hand", instead of only failing.
4. **Updates that install themselves.** Only safe once installers are signed, so Limity can check that an update really came from us. Homebrew copies keep using `brew upgrade`.
5. **Widgets.** Small: the lowest tool. Medium: the four lowest. A widget is a separate program that shares files with the app, and that sharing needs a signed app.
6. **Two accounts for one tool.** Easiest for the four sign-in window tools, because each account can have its own web storage. Claude and ChatGPT keep one account per command, so they need more work.
7. **Spending.** Start with an estimate from the Claude Code and Codex logs that Limity already counts. Always call it an estimate.
8. **A reason to choose Limity.** One idea: when a tool is nearly empty, say which of your other tools has the most left. It uses numbers Limity already has. The cat and the plain design are the other difference.

## Before release

- Open the installer on an Intel Mac.
- Open a notarized installer on a Mac that has never had Limity.
- Release notes must say that the menu bar number changes from the average to the lowest tool for everyone who never picked one.
- Change the website where it mentions the average, Apple silicon only, or the Terminal command.
- Branch `posthog` (usage statistics) is separate and not included here.
