# Limity brand guide

For designers, developers and AI tools. The visual version is the "Brand book" page in the
[Figma file](https://www.figma.com/design/pBmBMnnix5tj6w3XPY5eJv/limit-bar-software?node-id=29-2), which may need access.
If the two disagree, Figma wins for looks and `app/Sources/LimitsKit/V2/Theme.swift` for values in code. Fix the other one.

Name: Limity. Capital L, the rest lowercase, never "LIMITY" or "Limity app" inside the interface.

## For AI tools: read this first

1. Use only the tokens below. Never invent a color, size, radius or font.
2. Orange has one meaning inside the app: a limit is low. The brand orange only appears behind the cat in the app icon, our own alert card and empty screens. Never use it for banners, headers or large blocks.
3. One picture and one number in the menu bar. It is the cat, or the tool's own icon when the person follows only one tool. Never one icon per tool.
4. Say what is left, never what is used. Mark estimates with "may". Say when a number is old, missing or typed in by hand.
5. Reuse the components. Never draw or trace a logo. No proper logo means a letter tile.
6. Every screen works in light and dark, which people can choose in Settings, with the keyboard and with VoiceOver.
7. Glass is only for the menu bar pop-up and the desktop widgets. No gradients, glows, emoji, exclamation marks, all caps or italics.

## Idea

A calm Mac app that shows what is left on every AI tool you pay for.

- Answer first: a title with a small line under it at the top, then one row per tool that says what is left, if it will last and when it resets
- Quiet until it matters: everything is neutral until a limit is low
- Honest numbers: never fill a gap with a guess
- One cat: it carries the personality, the interface stays calm

Character: calm, friendly, exact, a little curious.

## The cat

The same black cat everywhere. Only its eyes and ears change. No mouth, tears or props.

| Mood | When |
|---|---|
| Happy | A limit has reset. Also the app icon |
| Worried | A tool is running low |
| Sad | A tool is used up. Also the pop-up when no tool is connected |
| Curious | Something to use soon, like a banked reset |
| Asleep | Signed out, no number |

In the menu bar it is plain black or white and sinks as limits run down: more than 60%, 21 to 60%, 20% or less, used up (ears only).

In the menu bar it makes one small movement every 6 to 12 seconds: mostly a blink, sometimes a glance, and a wink or a tight squeeze every few minutes. It smiles when you refresh or a limit resets. At 20% or less it only blinks and glances.

The window has no big cat except on the first-launch welcome, because the numbers come first. The small menu bar cat beside the name "Limity" is enough.

App icon: clear space of a quarter of its size, at least 16 px, corner radius 22.5%. Don't stretch, tilt, fade it or recolor the cat. Keep the light edge, at least one pixel wide at every size: without it, macOS turns the background black when the Mac's icon style is Dark. Leave the 16 and 32 px pictures out of the icon file, or macOS frames them in black.

## Brand colors

Only behind the cat. The app icon and all moods share the one color the person picked. One exception: the sad cat in the pop-up with no tools sits on white.

| Name | Hex |
|---|---|
| Orange, default | `#FF9D4D` |
| Yellow | `#FFD23F` |
| Lime | `#C4F04C` |
| Blue | `#7CC7FF` |
| Pink | `#FF9EC4` |
| Gray | `#B8B9C2` |
| Cat black | `#17181A` |
| Eyes | `#FFFFFF` |

In code: `CatColor`, `CatFace`, `AppIconArt`.

## Interface colors

| Token | Light | Dark | Use |
|---|---|---|---|
| surface/desktop | `#DCDCDE` | `#0C0C0D` | Backdrop in mockups |
| surface/window | `#FAFAFA` | `#19191B` | Windows, pop-up |
| surface/raised | `#FFFFFF` | `#242427` | Menus, alerts, lifted rows |
| surface/control | `#ECECEE` | `#2E2E32` | Secondary buttons, filter track |
| surface/selected | `#FFFFFF` | `#46464C` | Chosen filter |
| line/hairline | `#171717` 9% | `#EDEDED` 9% | Lines between rows |
| line/strong | `#171717` 18% | `#EDEDED` 18% | Edges of menus and fields |
| text/primary | `#171717` | `#EDEDED` | Names, numbers, titles |
| text/secondary | `#525256` | `#A9A9AE` | Supporting text |
| text/muted | `#5F5F64` | `#8C8C92` | Table headings, captions |
| level/track | `#171717` 11% | `#EDEDED` 13% | Empty part of a bar |
| level/current | `#2B2B2E` | `#DCDCE0` | What is left |
| low/fill | `#DD6510` | `#F58A35` | Bars at 20% or less |
| low/text | `#AE4A05` | `#FF9F54` | Low numbers and warnings |
| action/fill | `#1D1D1F` | `#EDEDED` | The one main button |
| action/text | `#FAFAFA` | `#19191B` | Text on it |

The menu bar pop-up is the Mac's own glass, in a plain panel right under the menu bar like Apple's Wi-Fi panel (`MenuPanel`). Never paint a background or tint over it. Its text uses the system label colors, its buttons and tabs are the text color at 12%, and only low limits use `low/text`. It has no pointer. Windows, settings and alerts stay solid. macOS makes the pop-up solid by itself when Reduce Transparency is on.

The desktop widgets use the same glass with a 1 px outline in `line/strong`. Small text on them is always `text/primary`, because gray and orange are hard to read over a bright wallpaper. Orange stays on the warning icon, the low bar and the small widget's big number.

Text needs a contrast of at least 4.5 to 1. A warning always has an icon and words, not only color.

### Activity squares

One square for each day, 12 points with a radius of 3 and a gap of 4. The shades are the primary text color at 10, 25, 45, 70 and 100%: 10% is a day without use, 100% is close to the busiest day. A day Limity knows nothing about is a 4-point dot, never an empty square. Orange stays reserved for low limits.

## Typography

SF Pro, the system font. Tabular figures for numbers.

| Style | Size / line | Weight | Use |
|---|---|---|---|
| Title | 26 / 32 | Medium | The first line of the header, on the Overview and on a tool's page. Also the title on the welcome and add-a-tool pages |
| Figure | 18 / 24 | Medium | Percentages in the main window |
| Heading | 15 / 20 | Semibold | Section titles, the name at the top of the pop-up |
| Body medium | 13 / 18 | Medium | Tool names, buttons |
| Body | 13 / 18 | Regular | The line under the title, settings, menus |
| Meta medium | 12 / 16 | Medium | Small labels that need weight |
| Meta | 12 / 16 | Regular | Reset times, table headings |

## Spacing and shape

- Grid of 4: 4, 8, 12, 16, 20, 24, 32. Use 2, 6 and 10 only inside small controls
- Dividers in the pop-up stop 12 px short of the edges
- Edges: pop-up 12, window pages 24
- Corners: rows and bars 4, menu items 6, buttons and fields 8, pop-up and window 16, alerts 20, pop-up buttons and tabs fully round
- Heights: button 28, filter 24, switch 20, pop-up row 40, pop-up button 24, settings row 44 or 52, limit bar 4
- Widths: window 1008 by 860 and at least 780 by 480, sidebar 208, pop-up 320 and at most 460 high, then it scrolls
- Alerts are Mac notifications, so macOS decides their size, place and look, and the icon is always the app icon. Our own card (344 by 58, or 74 with two lines, with a 32-point cat) is only for when macOS can’t show them
- Logos 20, icons 16 with 1.5 px lines

## Words

| Say | Not |
|---|---|
| Claude is used up | Oops! You hit your limit!! |
| May run out Thu morning | Runs out Thu at 9:42 AM |
| 14% left | 86% consumed |
| Offline, last read 9:10 AM | Error 503 |
| Sign in | Authenticate now |

Sentence case. Name the tool first. No full stop on short lines.

Main window columns: Left now, Left this week, Will it last?

The Overview and a tool’s page share the same header, a Title line and a Body line under it:

- Title names the tool closest to running out: Claude is lowest, with 14% left this week
- Body says what may run out, and when: It may run out Thursday morning, and Grok Bot on Friday or Saturday

The Overview title is about the same thing as the menu bar. With “All tools together” it says 61% left across your 6 AI tools, and with “One tool” it says 71% left on ChatGPT. Overview has no number in the sidebar.

Leave everything else to the rows.

## Movement

0.15 seconds for feedback, 0.25 for things that enter. Nothing loops. Only the cat moves with personality. Respect Reduce Motion.

## Before you ship a screen

- [ ] The title at the top answers the question on its own
- [ ] Orange only where a limit is low, or behind the cat
- [ ] Warnings have an icon and words
- [ ] Only tokens, checked in light and dark
- [ ] Sizes and gaps are on the grid
- [ ] At most one main button
- [ ] Old, missing and estimated numbers say so
- [ ] Works with the keyboard and VoiceOver
- [ ] Real logos only
