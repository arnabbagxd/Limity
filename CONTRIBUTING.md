# Contributing to Limity

Thanks for helping. This page covers how to report a problem, suggest an idea and send a change.

## Reporting a problem

Open a [bug report](https://github.com/arnabbagxd/Limity/issues/new?template=bug_report.yml). Check the [existing issues](https://github.com/arnabbagxd/Limity/issues) first, and add your details there if someone already reported it.

Before you attach a screenshot, hide anything private, such as your email address. Never post cookies, tokens or passwords.

Report security problems privately. [SECURITY.md](SECURITY.md) says how.

## Suggesting an idea

Open a [feature request](https://github.com/arnabbagxd/Limity/issues/new?template=feature_request.yml) and describe the problem you want solved.

A few things are decided:

- The menu bar shows one picture and one number, never one icon per tool.
- Limity shows what's left, not what's used, and says when a number is old, missing or an estimate.
- Limity never asks for passwords, and your readings stay on your Mac.

## Sending a change

1. For anything bigger than a small fix, open an issue first so we can agree on the approach.
2. Fork the repo and make a branch from `main`.
3. Keep it to one fix or feature, and match the style of the code around it.
4. Add or update tests when behavior changes, and run `./test.sh`.
5. Open a pull request that says what changed and why. For visual changes, add screenshots in light and dark.

If your change affects how the app looks or reads, follow the [brand guide](docs/BRAND.md). It has the colors, type, spacing and writing rules.

## Building and testing

You need Xcode 26 or Apple's Command Line Tools for Xcode 26, which need macOS 15.6 or later. The app you build runs on macOS 14 or later. Limity has no other dependencies. Run these from the `app` folder.

| Command | What it does |
| --- | --- |
| `./build-app.sh` | Builds `build/Limity.app` |
| `./test.sh` | Runs all tests |
| `./test.sh --filter LibraryTests` | Runs one group of tests |
| `./build-dmg.sh` | Builds the app and the installer, `build/Limity-<version>.dmg`, with a copy named `build/Limity.dmg` |

The installer runs on Apple silicon and Intel. `build-app.sh` alone builds only for your own Mac, unless you set `ARCHS="arm64 x86_64"`.

With an Apple Developer account, set `SIGN_IDENTITY` to your Developer ID and `NOTARY_PROFILE` to a saved `notarytool` profile before you run `build-dmg.sh`. Apple then checks the installer, and macOS opens Limity without a warning.

`build-dmg.sh` makes Finder open the installer window twice while it saves the layout. macOS may ask you to let your terminal control Finder.

To release, publish `Limity-<version>.dmg`, `Limity-<version>.dmg.sha256` and `Limity.dmg` on GitHub as the latest release. `build-dmg.sh` makes both `.dmg` files, and they are the same. The Download button in the README links to `Limity.dmg`, so keep that name. If it is missing, the `Latest DMG` workflow adds it.

Some tests open windows for a moment. Leave the mouse and keyboard alone until they finish.

If the build can't find the right macOS SDK, set `SDKROOT` to its path before you run a script.

### Sample data

To try a change without connecting real accounts:

```bash
open -n build/Limity.app --args --demo --window
```

Add `--popover` to open the menu bar list, `--alerts` to show the alerts, or `--update` to show the update pop-up (with `--homebrew` for the Homebrew one). Sample data never touches the network or your real settings.

## How the code is organized

| Path | What's there |
| --- | --- |
| `app/Sources/LimitsKit` | How each tool is read: `Claude.swift`, `Codex.swift`, `Gemini.swift`, `Muse.swift`, `GrokBot.swift`, `Antigravity.swift`, `Copilot.swift`, and the shared `Web.swift`, `Command.swift` and `Refresh.swift` |
| `app/Sources/LimitsKit/V2` | The window, menu bar list, cat, alerts, estimates and settings |
| `app/Tests/LimitsKitTests` | Tests |
| `app/Extension` | A browser extension that isn't offered in the app right now |
| `app/scripts` | Scripts that make the app icon and the tool library |
| [`docs/BRAND.md`](docs/BRAND.md) | Colors, type, spacing and writing rules |
| [`docs/tool-library.md`](docs/tool-library.md) | The 100 tools people can add by hand, and how to change the list |
| [`docs/PLAN.md`](docs/PLAN.md) | The first plan, and the decisions made since. Kept for background |
| `docs/images` | Pictures used in the README |

## Code of conduct

Be respectful and constructive. It's fine to disagree about code or design. Personal attacks and harassment aren't welcome, and issues or pull requests that contain them may be closed.
