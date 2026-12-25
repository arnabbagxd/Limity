# Security

## Reporting a problem

Please report security problems privately, not in a public issue. Open a [private security report](https://github.com/arnabbagxd/Limity/security/advisories/new) on GitHub.

Say what you found, how to repeat it, and which version of Limity and macOS you use. Don't include real passwords, cookies or tokens.

Fixes go into the latest version only.

## What Limity can access

- **Claude, ChatGPT and Antigravity:** Limity runs their own commands (`claude`, `codex`, `agy`) to sign in and read limits. Those commands keep your sign-in, not Limity.
- **Gemini, Claude Duet, Grok Bot and Muse:** you sign in on the tool's own page in a Limity window. The sign-in is kept in Limity's web storage in your Library folder. Limity uses it to read your limits from that same site.
- **Claude Code and Codex logs:** Limity reads them on your Mac to count which models you use. It doesn't save or upload what's in your chats.
- **Your readings:** kept in `~/Library/Application Support/Limity`. Limity has no server and never sends your readings anywhere.
- **Anonymous usage:** Limity sends basic statistics to PostHog, such as its version and which tools are connected, unless you turn off **Share anonymous usage** in Settings. The [README](README.md#privacy) lists everything it sends.

## Downloads

Releases aren't notarized by Apple yet, so macOS blocks Limity the first time you open it. The [README](README.md#download) says how to open it. Only get Limity from [this repo's Releases page](https://github.com/arnabbagxd/Limity/releases), with `brew install arnabbagxd/tap/limity`, or by building it from source.
