<div align="center">

  <img src="docs/images/icon.png" width="128" alt="Limity app icon" />

  <h1>Limity</h1>

  <p><b>See what's left on all your AI tools.</b></p>

  <p>
    A free, open-source Mac menu bar app that shows how much of each AI limit you have left,<br/>
    when it resets, and whether it will last until then.
  </p>

<p>
  <a href="https://github.com/arnabbagxd/Limity/actions/workflows/build.yml"><img src="https://img.shields.io/github/actions/workflow/status/arnabbagxd/Limity/build.yml?branch=main&label=build" alt="Build status" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/arnabbagxd/Limity?color=blue" alt="License: MIT" /></a>
  <a href="https://github.com/arnabbagxd/Limity/releases/latest"><img src="https://img.shields.io/github/v/release/arnabbagxd/Limity?label=latest&color=red" alt="Latest release" /></a>
  <a href="https://github.com/arnabbagxd/Limity/releases"><img src="https://img.shields.io/github/downloads/arnabbagxd/Limity/total?label=downloads&color=orange" alt="Total downloads" /></a>
  <a href="https://github.com/arnabbagxd/Limity"><img src="https://img.shields.io/github/stars/arnabbagxd/Limity?color=yellow" alt="GitHub stars" /></a>
</p>

  <p>
    <a href="https://github.com/arnabbagxd/Limity/releases/latest/download/Limity.dmg"><b>Download</b></a>
    &nbsp;·&nbsp;
    <a href="https://limity.framer.website/">Website</a>
    &nbsp;·&nbsp;
    <a href="#sponsor">Sponsor</a>
    &nbsp;·&nbsp;
    <a href="#installation">Install guide</a>
    &nbsp;·&nbsp;
    <a href="#homebrew">Homebrew</a>
    &nbsp;·&nbsp;
    <a href="#build-from-source">Build from source</a>
    &nbsp;·&nbsp;
    <a href="#privacy">Privacy</a>
  </p>

https://github.com/user-attachments/assets/9f184ef7-0eb6-41e4-99c0-67490de12e6d

</div>

---

Claude, ChatGPT, Gemini and the rest each have their own limits, on their own pages, resetting at their own times. Limity puts them in one list. A small cat in your menu bar shows one number: what's left on the tool closest to running out. Click it to see each tool.

- **See every limit in one place,** with when each one resets.
- **Get a warning early,** when a tool may run out before it resets.
- **Know where to switch.** When a tool is low, Limity shows which one has the most left.

<p align="center">
  <img src="docs/images/overview.png" width="800" alt="The Limity overview, with Claude lowest at 14% left this week, activity for 13 weeks and a row for each tool" />
</p>

Limity is new, and not every sign-in has been tested with a real account yet. Google may refuse to sign in inside Limity's window. If a sign-in doesn't work for you, please [report it](https://github.com/arnabbagxd/Limity/issues/new?template=bug_report.yml).

## Installation

Limity needs macOS 14 or later. Pick one of these two ways to install it.

### Download

For Macs with Apple silicon or Intel.

1. [Download Limity.dmg](https://github.com/arnabbagxd/Limity/releases/latest/download/Limity.dmg). It is always the newest version.
2. Open it and drag Limity to Applications.
3. macOS blocks Limity the first time, because it isn't notarized by Apple yet. To unblock and open it, open Terminal (press ⌘Space, type Terminal and press Return), paste this and press Return:

   ```bash
   xattr -dr com.apple.quarantine /Applications/Limity.app && open /Applications/Limity.app
   ```

You only do this once for each version you download. The command removes the "downloaded from the internet" mark from Limity and changes nothing else on your Mac. If Limity is in another folder, change the path. If you see "Permission denied", use the way below.

**Without Terminal:** open Limity and close the warning, but don't choose **Move to Trash**. Then go to **System Settings → Privacy & Security**, scroll down and click **Open Anyway**.

This video shows the way without Terminal, from the download to the first look at Limity:

https://github.com/user-attachments/assets/4cbbdb61-4b00-4ecf-8a4d-6cbf504f4208

The [Download page](https://limity.framer.website/download) has all these steps with pictures.

### Homebrew

[Homebrew](https://brew.sh) builds Limity on your Mac in about a minute, so macOS doesn't block it. You need macOS 15.6 or later, and Xcode 26 or its Command Line Tools. If you already have Limity from the download, quit it and move it to the Trash first. Your settings and history are kept.

```bash
brew install arnabbagxd/tap/limity
```

Then open it:

```bash
open "$(brew --prefix limity)/Limity.app"
```

To see Limity with your other apps, run this once:

```bash
[ -e /Applications/Limity.app ] || ln -s "$(brew --prefix limity)/Limity.app" /Applications/Limity.app
```

### First steps

1. Choose **Connect tools** in Limity and sign in to one tool.
2. Choose **Turn on alerts** when Limity offers, then **Allow** when your Mac asks.

## Supported tools

| Tool | How you connect it | What you need |
| --- | --- | --- |
| Claude | Signs in through your browser | [Claude Code](https://claude.com/claude-code), on its own or the copy the Claude app keeps on your Mac |
| ChatGPT | Signs in through your browser | [ChatGPT for Mac](https://chatgpt.com/download) or the Codex command |
| Antigravity | Uses the Antigravity command on your Mac | [Antigravity](https://antigravity.google) |
| GitHub Copilot | Uses the GitHub command on your Mac | [GitHub CLI](https://cli.github.com), signed in with `gh auth login` |
| Gemini | Sign-in window in Limity | A Google account |
| Claude Duet | Sign-in window in Limity | A Claude account |
| Grok Bot | Sign-in window in Limity | A Cursor account |
| Muse | Sign-in window in Limity | A Muse account |
| Any other AI tool | You type in what's left | Nothing |

Gemini, Claude Duet, Grok Bot and Muse have no official way to share limits with other apps, so Limity reads the same pages you would open yourself. If one of those sites changes, its number can stop working until Limity is updated.

GitHub doesn't document where Copilot's limits come from, so that number can stop working too.

## Features

### Menu bar

- One cat and one number: the tool closest to running out, the average left across your tools, or one tool you pick.
- The cat sinks as your limits run down.
- When a tool is low or used up, a line at the top shows which tool has the most left. Click it to open that tool's page.
- Set a keyboard shortcut in Settings to open the list from any app.
- Click the cat for a quick list. Right-click it to refresh, connect a tool or open Settings.

<p align="center">
  <img src="docs/images/menu-bar-popup.png" width="800" alt="The Limity list under the menu bar, with what is left now and this week for each tool" />
</p>

### Overview

- Every tool in one table: what's left now, what's left this week, when each limit resets, and whether it will last.
- Filter by hourly, daily or weekly limits.
- Sort by least left, runs out first, resets first or name, or drag tools into your own order.
- Drag tools in the sidebar too. Both places share your own order.
- Activity shows how much you used your tools on each day of the last 13 weeks. It fills in from the day you start using Limity.
- **Most used** ranks your tools by the number of days you used them.

### A page for each tool

- A chart of the week so far, and an estimate of when the limit may run out.
- Your most used Claude and ChatGPT models in the last 7 days, counted from the Claude Code and Codex logs on your Mac.
- **Cost at API prices:** what those 7 days would have cost if you paid per use. It's an estimate, and not part of your bill.

<p align="center">
  <img src="docs/images/tool-page.png" width="800" alt="The page for Claude, with 14% left this week and a chart showing it may run out on Thursday" />
</p>

### More than one account

- Connect up to four accounts each for Gemini, Claude Duet, Grok Bot and Muse, such as Personal and Work.
- Each account has its own name, number, alerts and history.
- In **Connect tools**, click **…** beside the tool and choose **Add another account**.

### Alerts

- When a tool is low, and when it's used up. You choose what low means: 10, 20, 30 or 50% left.
- When a tool may run out well before it resets.
- When the weekly limit of one Claude model, such as Sonnet, is low or used up.
- When a used-up tool is back.
- Before a banked reset (a spare reset that some plans let you save) expires, and when a tool signs you out.
- A low or used-up alert also names the tool with the most left, with a button to open it.
- They are Mac notifications, so they follow Focus. Your Mac asks for permission when you choose **Turn on alerts**.
- One switch in Settings turns them all off, or choose the ones you want.

<p align="center">
  <img src="docs/images/alerts.png" width="800" alt="Four Limity notifications: Grok Bot may run out early, Claude has 14% left with a button to open Muse, Sonnet has 12% left and Sonnet is used up" />
</p>

### Tools you add yourself

- Pick from a library of 100 AI tools, or type any name.
- Enter what's left and when it resets. These tools stay in your list, but don't count in the average.

<p align="center">
  <img src="docs/images/connect-tools.png" width="800" alt="The Connect tools page with a switch or a button for each tool, and the menu for Gemini open on Add another account and Disconnect" />
</p>

### Make it yours

- Light, dark or the same as your Mac.
- Six colors for the cat.
- Open at login, and show or hide the Dock icon.

## Privacy

The full [privacy policy](PRIVACY.md) covers the app and the website. In short:

- **Your readings stay on your Mac.** Limity keeps 3 months of history for each connected tool in `~/Library/Application Support/Limity`. If you disconnect a tool, its history stays there in case you connect it again.
- **Limity shares anonymous usage, and you can turn it off.** The switch is **Share anonymous usage** in Settings. Limity sends when it was installed, updated and opened, which tools you connect or disconnect, how many tools you added by hand, whether it came from Homebrew, and your Limity and macOS versions. A random number stands for your copy of the app. It never sends your readings, chats, sign-ins, or the names of tools you added by hand.
- **The statistics go to [PostHog](https://posthog.com).** Limity asks PostHog not to store your IP address or look up your location. Limity has no account and no server of its own.
- **It never asks for or saves your passwords.** You sign in on each tool's own page. For the four tools with a sign-in window, the sign-in is kept in Limity's own web storage, separate from your browser, so you stay signed in until you disconnect. To do that, right-click the tool in Connect tools and choose Disconnect.
- **It only contacts the tools you connect,** to read your limits, GitHub, to look for a new version, and PostHog, for the statistics above. The Claude, ChatGPT, Antigravity and GitHub commands do that for their tools.
- **The update check sends nothing about you or your usage.** Limity asks GitHub for the newest version when it opens and once a day. GitHub sees your IP address, as with any download. You can turn this off in Settings.
- **Claude Code and Codex logs are read on your Mac.** Limity uses them to count your models and keep your limits up to date, and doesn't upload them.

Found a security problem? Report it privately through [SECURITY.md](SECURITY.md).

## Keyboard shortcuts

These work while the Limity window is open. You can also set one in Settings that opens Limity's list from any app.

| Shortcut | Action |
| --- | --- |
| ⌘0 | Open the overview |
| ⌘N | Connect a tool |
| ⌘R | Refresh |
| ⌘, | Open Settings |
| ⌘[ | Go back when adding a tool |
| ⌥↑ and ⌥↓ | Move the selected tool up or down |

## FAQ

**How often do the numbers update?**
Codex updates within seconds and Claude Code about once a minute while you use them on this Mac. Limity sees that you're using them from the logs they keep on your Mac.

While you're looking at Limity, tools read through a web page update about every 2 minutes and the others about every minute. Otherwise it's about every 10 minutes while your display is on, or every 3 to 5 minutes for a tool that is low or dropping fast. After a failed check, or in Low Power Mode, Limity checks less often. It also checks when you open Limity, when your Mac wakes, and just after a limit resets. Press ⌘R in the window to refresh at any time.

**How accurate is "May run out"?**
It's an estimate from how fast you've used that limit so far. It gets better as Limity collects more readings, which is why it says "may".

**Why does macOS say it can't check Limity?**
Apple checks apps from developers in its paid program, and Limity isn't in it yet. You can read all of the code here, or [build it yourself](#build-from-source).

**How do I update Limity?**
Limity tells you when there's a new version. Click **Update** and follow the steps, or open **Settings** and click **Check now**. Version 2.1.1 and older can't do this, so download the newest version from [Releases](https://github.com/arnabbagxd/Limity/releases) and replace the old one in Applications. Your settings and history are kept. If you installed it with Homebrew, run `brew update && brew upgrade limity`, then quit Limity and open it again.

**How do I uninstall Limity?**
Quit it and move it from Applications to the Trash. To remove your data and sign-ins too, delete the `Limity` folder in `~/Library/Application Support`, and everything whose name starts with `local.limity` in `~/Library/WebKit`, `~/Library/Caches`, `~/Library/HTTPStorages` and `~/Library/Preferences`. If you installed it with Homebrew, run `brew uninstall limity` instead, and delete the link in Applications if you made one. Your Claude Code, Codex, Antigravity and GitHub sign-ins belong to those tools and stay.

## Build from source

You need Xcode 26 or Apple's Command Line Tools for Xcode 26, which need macOS 15.6 or later. The app you build runs on macOS 14 or later. There is nothing else to install.

```bash
git clone https://github.com/arnabbagxd/Limity.git
cd Limity/app
./build-app.sh
open build/Limity.app
```

To look around with sample data, without connecting anything:

```bash
open -n build/Limity.app --args --demo --window
```

[CONTRIBUTING.md](CONTRIBUTING.md#building-and-testing) covers the tests, the installer and how the code is organized.

## Contributing

Bug reports, ideas and pull requests are welcome. Reports about sign-ins help most right now, because they need real accounts to test. Start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Sponsor

Limity is free and open source. If it helps you, you can support its development with a one-time or monthly amount.

<a href="https://buymeacoffee.com/workwithar7"><img src="https://img.shields.io/badge/Buy_me_a_coffee-FFDD00?style=for-the-badge&logo=buymeacoffee&logoColor=black" alt="Buy me a coffee" /></a>

## License

MIT. See [LICENSE](LICENSE). Third-party credits are in [THIRD_PARTY.md](app/THIRD_PARTY.md).

Tool names and logos are trademarks of their owners. Limity isn't affiliated with them.
