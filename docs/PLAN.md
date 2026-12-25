# AI usage dashboard: plan

Status: designed and built. This is the first plan, kept for background. Later decisions are listed near the end, and the [README](../README.md) says what Limity does now.
Written 23 December 2026.

## Goal

One screen that shows how much is left on every AI subscription, filtered by hourly, daily or weekly limit, sorted the way you want, with sign-in through your default browser.

## Starting point

**Limits** by adonis-cyril: https://github.com/adonis-cyril/limits-bar
Based on commit `efa8c2f`. Native Swift and SwiftUI, about 1,800 lines plus tests. MIT licence, so we can change and publish it if we keep the licence and the CodexBar credit in `THIRD_PARTY.md`.

### What it does well, and we keep

- Reads Claude and ChatGPT through their own command-line tools, so it never handles those passwords.
- Retries after network failures, and checks again right after a limit resets.
- Treats old, expired and failed readings differently instead of showing a wrong number.
- Knows about banked resets and credits.

### What holds it back

| Problem | Cause in the code |
| --- | --- |
| No filters | A limit's type is only a text name such as "5 hours" (`Model.swift`), so nothing can filter on it reliably |
| No sort choice | Order is fixed to soonest weekly reset (`Lines.swift`) |
| Not everything is visible | 5-hour limits stay hidden until a row is opened, unless 20% or less is left |
| Sign-in ignores your browser | It opens its own web window (`SignIn` in `Web.swift`) |
| Claude and ChatGPT have no sign-in button | They only say to sign in elsewhere, then offer Retry |
| Tools are fixed | Seven services in one list in `Model.swift`; unused ones cannot be hidden |
| No window | It exists only as a 420-point menu bar popover |
| No alerts or history | Only the latest reading is saved |


## Product

### 1. Main window (new)

Every tool is a row and every limit type is a column, so nothing is hidden.

```
 All   Hourly   Daily   Weekly                    Sort: Least left v

 Tool             5 hours          Daily        Weekly           Next reset
 ChatGPT          100%  -----      none         87%  ----        4 h 12 min
 Claude            97%  -----      none         98%  -----       3 h 02 min
 Gemini           Sign in

 Next 7 days
 Today     Thu     Fri     Sat     Sun     Mon     Tue
   |C |G                    |C      |G
```

- **Filter:** All, Hourly, Daily, Weekly. Monthly appears only if a connected tool has one. Choosing a filter hides tools without that limit and says how many were hidden.
- **Sort:** Least left, Runs out first, Resets first, Name, My order. The choice is remembered.
- **Reorder:** drag a row in the window or the popover. The grip shows on hover, the row moves vertically only, and the other rows open a gap where it will land. Dropping it switches the sort to My order, which both places share. Dragging while filtered moves the row among the visible tools and leaves hidden ones where they are. Escape cancels. Option with the up or down arrow moves the focused row, so it works without a mouse.
- **Reset timeline:** one shared 7-day line showing when each allowance comes back.
- **Row detail:** exact reset time, credits, banked resets, account, last checked.

Claude and ChatGPT currently report 5-hour and weekly limits, not daily ones. Daily will look sparse until a tool that has a daily limit is connected.

### 2. Menu bar popover (redesigned)

The quick look: same rows and same filter, compact, with a button that opens the window.

### 3. Connect tools (new)

One list of tools, each with one button and one plain state: Connected, Sign in, Not installed, Needs attention.

### 4. Settings (new)

Show or hide tools, low-limit threshold, alerts, open at login.

### States to design

First run, checking, connected, low, used up, sign-in expired, offline, old reading, tool not installed, empty filter result.

## Sign-in through the default browser

There are three kinds of tool:

| Tool | What happens when you click Sign in |
| --- | --- |
| Claude, ChatGPT | Runs the official command (`claude auth login`, `codex login`), which opens the default browser |
| Antigravity | Uses the Antigravity command on this Mac |
| Gemini, Muse, Grok Bot, Claude Duet | Opens the tool's own login page in a Limity window at once. The window closes when the limits can be read |

Why these four use a window: they have no official way to share limits with another app, and macOS 27 doesn't let apps read a browser's files. An extension was the other way to reach the browser's accounts, but adding it by hand was too hard for most people, so its setup screen is gone.

- The window keeps its own sign-in on this Mac, separate from the browser's.
- The extension code stays in `app/Extension`, unused unless it is already installed in the default browser. A store listing could bring it back as one click.
- These readings use the sites' internal pages. They can break when a site changes, and each provider's terms need checking before a wide release.

## Design direction (Unslop)

- **Product.** Shows people who pay for several AI tools what is left on each and when it comes back.
- **Character.** Exact, calm, quick to read.
- **World.** Tide tables and harbour instruments. Allowances drain and return on a schedule, like a tide.
- **Moment.** The 7-day reset timeline. It is the one richly drawn element; everything else stays quiet.
- **Signature.** A small tide mark on every meter showing where you would be if you used the allowance evenly. Left of the mark means you are using it too fast.

Rules that follow:

- Graphite neutrals in light and dark. Buoy orange is the only accent and means low, so colour always carries information.
- One interface typeface: the Mac system font, with fixed-width figures so numbers line up.
- Provider logos in one neutral colour, never seven competing brand colours.
- No gradients, glow, glass, emoji or decorative charts.
- Low is never shown by colour alone; the figure and a label say it too.

### Audit of the current interface

Light slop only; it is already restrained. What needs work is structure:

- The name column takes 172 of 420 points while the meter gets very little space.
- Low warnings and banked resets share the same orange, so good news looks like a problem.
- Banked resets sit tight against the next row and read as part of it.
- Refresh, Open at login and Quit have equal weight.
- No tool marks, so rows are told apart only by reading.

## Build order

1. **Figma:** foundations, components, then window, popover, connect and settings in light and dark, with all states.
2. **Foundation:** copy the source here under a new name and app identifier so it runs beside the original. Store limit length as a number. Get the existing tests passing.
3. **Window:** table, filters, sorting, timeline.
4. **Sign-in:** Claude and ChatGPT first, then the Brave route one site at a time.
5. **Popover, settings, alerts.**
6. **More tools**, based on what you pay for.
7. **History,** which the even-pace mark does not need but usage trends do.

## Still to decide

- Which AI subscriptions you pay for. This sets which tools come first.
- Personal tool or public release. Public needs an Apple Developer account and a terms check.
- The name.

## Decisions since the first plan (23 December 2026)

These replace anything above that disagrees.

- Name: Limity. Brand orange is the default cat color, people can change it in Settings.
- Menu bar: one cat and one combined number. When you follow only one tool, its own icon takes the cat's place. Never one icon per tool.
- Activity: a square for each of the last 13 weeks' days, at the top of the Overview and of each tool's page. It is built only from readings Limity made on this Mac, so it fills in over time. "Most used" beside it shows from the first day, once two tools have been used (decided 26 December 2026).
- Most used models: Claude and ChatGPT only, counted from the Claude Code and Codex logs on this Mac. The other tools don't say which model ran, so nothing is shown for them.
- Dock: Limity is in the Dock while its window is open or minimized. Closing the window takes it out of the Dock, and Limity keeps running in the menu bar. A switch in Settings keeps it out of the Dock always.
- Theme: Same as Mac (the default), Light or Dark, first under General in Settings. It changes every window, alert and the pop-up at once. The menu bar item follows the menu bar, and the Dock icon stays the same.
- "Add a tool" is the last row of the list, in the pop-up and the window. It opens Connect tools. Quiet, so it never competes with the numbers.
- One window with a sidebar: Overview, each tool, Connect tools and Settings open in the same window.
- Pop-up: the Mac's own glass in our own panel, like Apple's Wi-Fi panel, with no pointer. The main window, settings and alerts stay solid.
- Main window: small cat and "Limity" at the top of the sidebar, a title that says what is left across your tools with a small line under it, plain column titles, a one-time welcome. No big cat and no colored banner.
- Settings icon: a gear.
- Alerts: Limity's own cards, with the cat's mood on the left.
- Tool library: 100 tools with logos where a proper one exists.

- Tools typed in by hand show their own number, but never count in the average. Hidden tools don't count either.

Still to check: real sign-ins, live refresh, open at login, VoiceOver, the glass pop-up on a real desktop.
