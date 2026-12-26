# Limity website design

For anyone changing [limity.framer.website](https://limity.framer.website), including AI tools.

[BRAND.md](BRAND.md) covers the app, the cat and the words. This file covers only the website. Where the two differ, BRAND.md wins for anything that shows the app, and this file wins for the page around it.

## Idea

A quiet dark page where the real app is the most colorful thing on it.

- One idea per section, in this order: what it does, how it looks, why to trust it, how to install it
- Show the app, not icons about the app
- Interface icons are Lucide, the app's library, with its standard line (width 2 on the 24 grid). Logos and the cat keep their own artwork
- The most important thing is the biggest thing

## Colors

| Token in Framer | Value | Use |
|---|---|---|
| Background | `#0A0908` | Page |
| BackgroundRaised | `#171615` | Cards |
| Footer panel | `#0F0F0E` | Footer, with a `#262624` line on top |
| Text | `#FFFFFF` | Headlines, card titles |
| TextWeak | `#858585` | Descriptions |
| Border | `#FFFFFF` 16% | Hairlines around windows |
| Orange | `#FF9D4D` | See below |

Inside pictures of the app: windows `#211F1D`, controls `#2A2927`, edges of keys `#45433F`.

The page is black, white and gray. Orange appears in three places only:

1. In the cat's own artwork: the app icon, the alerts and the installer window
2. On a low limit inside a picture of the app
3. As one streak in the wallpaper behind the top picture and the feature pictures

Never use it as the background of a card, box or section, or for charts, dials, buttons or text that have nothing to do with a low limit. The Install section has no wallpaper: Download is one wide card with the installer window, next to two smaller text cards for Homebrew and Build from source.

## Type

Inter, weights 400 and 500.

| Style in Framer | Size | Use |
|---|---|---|
| Heading 2 | 36, Inter Display | Section headline |
| BodyLarge | 20 | Card titles |
| Body | 16 | Card descriptions |
| BodySmall | 14 | Footer, captions |

Text inside a picture of the app is never smaller than 11 px, also on phones.

## Space and shape

- Grid of 4
- Content is 1080 wide on desktop, with 24 at the sides on tablet and 16 on phones
- Cards: radius 8, padding 20, 12 between them
- Windows inside cards: radius 12
- Buttons: 40 high, radius 8

## Bento grid

Used once, in "Good to know before you install". It suits small, separate facts. The main features have their own full-width rows, so don't move them in here.

**Order is importance.** The first card is the widest. Phones show the same order from top to bottom.

| Order | Card | Desktop, 3 columns | Tablet, 2 columns | Why it is there |
|---|---|---|---|---|
| 1 | No passwords | 2 | 2 | The first worry about an app that reads your accounts |
| 2 | Stays on your Mac | 1 | 1 | The second worry |
| 3 | Refreshes by itself | 1 | 1 | Nothing to look after |
| 4 | 13 weeks of activity | 2 | 2 | Something extra you get |
| 5 | Free and open source | 3 | 2 | Proof, with a link |

Rules:

- 4 to 6 cards, one idea each, with one widest card at the top
- Size follows importance, never decoration
- Leave out small settings like cat colors. If it wouldn't change someone's mind about installing, it doesn't belong here
- Each card shows something from the app or the Mac. It should make sense with the text covered
- Let a window run off the edge of its card. It reads as a real window and can be drawn larger
- Title of up to 4 words, description of up to 2 sentences
- No orange in the cards. The Mac screen is black with a white Apple logo
- Same fill, radius, padding and type on every card. Only the picture changes

## Top picture

The Overview window with the menu bar list open in front of it, on the feature wallpaper, 16:9. It comes from Figma. It is the thumbnail for the launch video, which plays when someone presses the play button.

## Footer

- The sponsor card sits above the footer: dark like the other cards, small white cat, one short reason, white coffee button, outlined GitHub button. Never an orange banner
- Three link columns: Navigation, Get involved, Project. Links to GitHub open in a new tab
- License and trademark note under a thin line, then the large, faint "Limity" cut off at the bottom

## Words

Follow the table in BRAND.md. On the website also:

- One plain headline per section, no small label above it, no full stop
- Only say what the app does today. No invented numbers, reviews or logos
- Since 3.0 the app shares anonymous usage statistics with an off switch. Never write "no analytics", about the app or the website

## Movement

- Cards fade in and rise once as they enter
- No loops, no cards that stack or shrink on scroll, no growing on hover

## Before you publish

- [ ] Checked at 1280, 810, 375 and 320 wide, with nothing running off the side
- [ ] Orange only in the three places above
- [ ] Every claim is true in the README
- [ ] Phone order matches the order of importance
