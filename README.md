# Limity

See how much is left on all your AI tools, in one place.

Limity is a Mac menu bar app. A small cat shows one number: the average left across the tools you connect. Click it for a quick list, or open the window for forecasts, sorting and settings.

## What it does

- Shows short and weekly limits for Claude, ChatGPT, Gemini, Claude Duet, Grok Bot, Muse and Antigravity
- Filters by hourly, daily or weekly limits, sorts them, and lets you drag tools into your own order
- Estimates whether a tool will run out before it resets
- Shows your activity for the last 13 weeks, a square for each day
- Gives each tool its own page with a chart of its week
- Shows which Claude and ChatGPT models you use most, from the Claude Code and Codex logs on your Mac
- Can follow one tool in the menu bar, with that tool's own icon
- Lets you add any other AI tool and type in what's left, with 100 to pick from
- Alerts you when a tool is low, used up or back
- Keeps your readings on your Mac

Claude and ChatGPT sign in through your default browser. Gemini, Muse, Grok Bot and Claude Duet open their own login page in a Limity window, which closes by itself once you're signed in. You stay signed in there, on this Mac. Limity doesn't read or save your passwords.

Limity is new. Not every sign-in has been tested with a real account yet.

## Build it

You need macOS 14 or later and Apple's Command Line Tools with the macOS 26.5 SDK. If yours is different, change the path in `app/env.sh`.

```bash
cd app
./build-app.sh
open build/Limity.app
```

To make the installer, `build/Limity-2.0.dmg`:

```bash
./build-dmg.sh
```

Finder opens the installer window twice while it saves the layout. macOS may ask you to let your terminal control Finder.

To look around with sample data:

```bash
open -n build/Limity.app --args --demo --window
```

Run the tests with `./test.sh`.

## Design

[BRAND.md](BRAND.md) has the colors, type, spacing and writing rules. [PLAN.md](PLAN.md) has the product decisions.

## Credits

Limity is based on [Limits](https://github.com/adonis-cyril/limits-bar) by adonis-cyril. Other credits are in [app/THIRD_PARTY.md](app/THIRD_PARTY.md).

The code is under the [MIT License](LICENSE). Tool names and logos are trademarks of their owners, and Limity isn't affiliated with them.
