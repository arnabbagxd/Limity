# Privacy policy

Last updated: 27 December 2026

This covers the Limity app for Mac and its website, [limity.framer.website](https://limity.framer.website). Limity is a free, open source project made by [Arnab](https://github.com/arnabbagxd).

## The short version

- Your readings, chats and sign-ins are never sent to us.
- The app shares anonymous usage statistics. You can turn this off in Settings.
- The website uses cookies to count visits and show us what works.
- We don't sell data or show ads.

## What stays on your Mac

- **Your readings.** Limity keeps about 3 months of history in `~/Library/Application Support/Limity`.
- **Your sign-ins.** You sign in on each tool's own page. Limity never asks for or saves your passwords. For Gemini, Claude Duet, Grok Bot and Muse, the sign-in is kept in Limity's own web storage on your Mac until you disconnect the tool.
- **Your chats.** Limity reads Claude Code and Codex log files on your Mac to count which models you use, notice when you use them and read the limits Codex writes there. It doesn't save or send what's in your chats.
- **Tools you add by hand.** Their names and numbers are never sent.

## What the app sends

If **Share anonymous usage** is on, Limity sends this to PostHog, a statistics service:

- when Limity is installed or updated, when you open its pop-up or window, and once on each day it runs
- which supported tools are connected, and when you connect or disconnect one
- how many tools you added by hand, but not their names
- your Limity and macOS versions, and whether Limity came from Homebrew
- a random number that stands for your copy of the app

Limity asks PostHog not to store your IP address or look up your location. The random number isn't linked to your name, email or accounts.

**To turn this off,** open Limity, go to **Settings** and turn off **Share anonymous usage**. Nothing more is sent after that.

## Who else the app contacts

- **The tools you connect,** to read your limits. Their own privacy policies apply.
- **GitHub,** to look for a new version when Limity opens and once a day. GitHub sees your IP address, as with any download. You can turn this off in Settings.

## What the website collects

The website uses Google Analytics and PostHog to see how people find and use it. They collect:

- the pages you visit, what you click and the site you came from
- your browser, device and screen size
- your IP address, and the rough location it gives, such as your city

Both save cookies in your browser, so they can tell if you come back. You can block or delete cookies in your browser's settings, or use a content blocker. The website works the same without them.

The website is hosted by Framer, which also counts visits.

## If you support Limity

Buy Me a Coffee handles the payment under its own privacy policy, and shows us what you enter there. We never see your card details. Our statistics only get the amount, the currency and a payment number, not your name, email or message.

## Where the data goes

PostHog stores its data in the United States. Google and Framer may also handle data outside your country. We use it only to understand and improve Limity.

## Your choices

You can ask what we have about you, or ask us to delete it. App statistics don't say who you are, so we need the random number to find yours. To see it, run this in Terminal:

```bash
defaults read local.limity usageID
```

## Contact

Send a [private report on GitHub](https://github.com/arnabbagxd/Limity/security/advisories/new) for anything personal. For general questions, [open an issue](https://github.com/arnabbagxd/Limity/issues), which everyone can read.

## Changes

If this policy changes, we'll update this page and the date at the top. [Every earlier version](https://github.com/arnabbagxd/Limity/commits/main/PRIVACY.md) stays on GitHub.
