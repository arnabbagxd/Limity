# Tool library

The 100 tools the app recognises by name when someone adds a tool it can't read by itself. Checked on 23 December 2026.

The list lives in `app/scripts/make-library.py`. To change a tool, edit it there and run `python3 -I scripts/make-library.py <logo folder>` from the `app` folder. That writes `app/Sources/LimitsKit/V2/LibraryData.swift` and the table below. A logo whose file is not in the folder keeps the drawing it has.

## How the ranking was made

| Mark | Source | Read |
|---|---|---|
| E | Exploding Topics, "80 Most Popular AI Tools", updated 18 November 2026. Semrush visits for October 2026. | Page |
| O | OneLittleWeb AI tools ranking index, visits from November 2025 to October 2026, pulled 4 December 2026. | Page |
| A | a16z Top 100 Gen AI Consumer Apps, 7th edition, 5 October 2026. | Page |
| S | Pragmatic Engineer AI tooling survey, 906 answers, January to February 2026. Share of people who use coding agents regularly. | Page |
| J | Judgement. None of the sources gave a figure. | |

- **E and O are measured.** O covers a year, so it was divided by 12 to place it among the E figures.
- **Whole sites are counted.** Canva, Notion, Zoom, Figma, ClickUp and Airtable have visitors who never use their AI.
- **From GitHub Copilot down, the order is judgement.** These tools are used in an editor, a terminal or an app, so website visits say little. A and S show that a tool belongs on the list, not its exact place.
- The choice of 100 also leans towards tools with a personal plan and a limit, since that is what the app shows.

## Renames and closures

| Now | Before | Since |
|---|---|---|
| Grok Build | Cursor (still uses the Cursor logo) | 30 November 2026 |
| Devin Desktop, listed under Devin | Windsurf | June 2026 |
| Gemini Notebook | NotebookLM | July 2026 |
| Magnific | Freepik | 2026 |
| Mistral Vibe | Le Chat | 2026 |

The old names still work in search. Two tools were left out because they are ending: remove.bg closed on 1 December 2026 and moved into Canva (typing it finds Canva), and Cline closes on 15 January 2027. Muse is Meta's agent at muse.ai. The Meta AI app is a separate product and is not in the list.

## Limits and usage pages

- **Limit** is how often the usual limit starts again. When a tool has several, it is the shortest. `credits` is a balance that doesn't reset. `unknown` means no maker page confirmed one.
- **Usage page** is listed only when the maker's own help or docs link to it. Most need a sign-in, so the page itself was not opened.
- Limits come from the makers' help pages. Many were read through search summaries of those pages, not in full.
- Gemini's help page describes the limits but doesn't link a usage page, so none is listed.
- Gemini Notebook: Google's blog says limits refresh every 5 hours for consumers since September 2026. Some help pages still say daily.
- DeepL's page shows API use. No limit was confirmed for its other plans.

## Logos

- **Lobe Icons** 1.107.0, MIT, copyright (c) 2023 LobeHub. The one-colour versions.
- **Simple Icons** 16.41.0, CC0.
- **Maker's site**: the SVG the maker serves on its own site. Only the symbol was kept where the file also had the name or a background. Overlaid shading was dropped. These have no open licence and remain the maker's trademark.
- **App mark set**: the seven tools the app reads itself. See [THIRD_PARTY.md](../app/THIRD_PARTY.md).

All logos are trademarks of their owners and are used only to identify the tool. They were scaled to a 24 by 24 box and not redrawn. Tools without a proper vector logo show a letter tile.

JetBrains AI uses the JetBrains company logo, and Canva, Jasper and Zoom use their wordmarks, because no separate symbol was found.

<!-- table -->

| Rank | Tool | Category | Evidence | Limit | Usage page | Logo from | Licence |
|---|---|---|---|---|---|---|---|
| 1 | ChatGPT | chat | E 4.99B | hours | https://chatgpt.com/codex/settings/usage | App mark set | see THIRD_PARTY.md |
| 2 | Gemini | chat | E 1.18B | hours | not confirmed | App mark set | see THIRD_PARTY.md |
| 3 | Claude | chat | E 1.15B | hours | https://claude.ai/settings/usage | App mark set | see THIRD_PARTY.md |
| 4 | Canva | design | E 867M | monthly | not confirmed | Maker's site | maker's trademark |
| 5 | DeepSeek | chat | E 295.9M | unknown | not confirmed | Lobe Icons | MIT |
| 6 | Character.ai | chat | E 286.1M | unknown | not confirmed | Maker's site | maker's trademark |
| 7 | Grok | chat | E 165.5M | weekly | https://grok.com/?_s=billing | Lobe Icons | MIT |
| 8 | DeepL | writing | E 157.7M | unknown | https://www.deepl.com/your-account/usage | Simple Icons | CC0 |
| 9 | CapCut | video | E 108.4M | monthly | not confirmed | Lobe Icons | MIT |
| 10 | Magnific | images | O 1.26B | monthly | not confirmed | Maker's site | maker's trademark |
| 11 | Perplexity | chat | E 97.9M | weekly | https://www.perplexity.ai/account/usage | Lobe Icons | MIT |
| 12 | Microsoft Copilot | chat | E 91.5M | monthly | not confirmed | Lobe Icons | MIT |
| 13 | Gemini Notebook | research | E 77.7M | hours | not confirmed | Lobe Icons | MIT |
| 14 | Grammarly | writing | E 77.5M | monthly | not confirmed | Simple Icons | CC0 |
| 15 | Suno | audio | E 75.1M | monthly | https://suno.com/account | Lobe Icons | MIT |
| 16 | Google AI Studio | coding | E 63.2M | daily | https://aistudio.google.com/rate-limit | Lobe Icons | MIT |
| 17 | ElevenLabs | audio | E 61.1M | monthly | https://elevenlabs.io/app/subscription | Lobe Icons | MIT |
| 18 | Notion | productivity | O 724M | monthly | not confirmed | Lobe Icons | MIT |
| 19 | Doubao | chat | O 712M | unknown | not confirmed | Lobe Icons | MIT |
| 20 | Higgsfield | video | E 57.5M | monthly | not confirmed | Maker's site | maker's trademark |
| 21 | Zoom | meetings | O 654M | monthly | not confirmed | Simple Icons | CC0 |
| 22 | QuillBot | writing | E 53.2M | daily | not confirmed | None, letter tile |  |
| 23 | Hugging Face | coding | E 48.1M | monthly | https://huggingface.co/settings/billing | Lobe Icons | MIT |
| 24 | ClickUp | productivity | O 534M | monthly | not confirmed | Simple Icons | CC0 |
| 25 | TurboScribe | audio | O 420M | daily | not confirmed | None, letter tile |  |
| 26 | Lovable | coding | E 33.3M | monthly | https://lovable.dev/settings/billing | Lobe Icons | MIT |
| 27 | Grok Build | coding | E 29.4M | weekly | https://grok.com/dashboard/usage | Lobe Icons | MIT |
| 28 | Airtable | productivity | O 351M | monthly | https://airtable.com/account | Simple Icons | CC0 |
| 29 | Manus | chat | E 24.5M | monthly | https://manus.im/app#settings/usage | Lobe Icons | MIT |
| 30 | Photoroom | images | E 24.2M | monthly | not confirmed | Maker's site | maker's trademark |
| 31 | Gamma | design | E 21.8M | monthly | not confirmed | Maker's site | maker's trademark |
| 32 | SeaArt | images | E 21.7M | daily | not confirmed | None, letter tile |  |
| 33 | Kling | video | E 19.7M | monthly | not confirmed | Lobe Icons | MIT |
| 34 | OpenRouter | coding | E 19.4M | credits | https://openrouter.ai/activity | Lobe Icons | MIT |
| 35 | Muse | chat | O 218M | weekly | not confirmed | App mark set | see THIRD_PARTY.md |
| 36 | OpenArt | images | E 18.1M | monthly | https://openart.ai/subscriptions | None, letter tile |  |
| 37 | Qwen | chat | E 17.6M | unknown | not confirmed | Lobe Icons | MIT |
| 38 | Base44 | coding | O 176M | monthly | https://app.base44.com/billing | Maker's site | maker's trademark |
| 39 | VEED | video | O 174M | monthly | not confirmed | Simple Icons | CC0 |
| 40 | Adobe Firefly | images | O 168M | monthly | not confirmed | Lobe Icons | MIT |
| 41 | HeyGen | video | E 13.6M | monthly | not confirmed | Maker's site | maker's trademark |
| 42 | Replit | coding | E 12.1M | monthly | https://replit.com/usage | Lobe Icons | MIT |
| 43 | Kimi | chat | E 11.0M | monthly | https://www.kimi.ai/membership/subscription?tab=quota | Lobe Icons | MIT |
| 44 | Meshy | images | O 120M | monthly | not confirmed | Lobe Icons | MIT |
| 45 | Ollama | coding | O 118M | monthly | https://ollama.com/settings | Lobe Icons | MIT |
| 46 | InVideo | video | E 9.4M | monthly | not confirmed | Maker's site | maker's trademark |
| 47 | Midjourney | images | E 9.2M | monthly | not confirmed | Lobe Icons | MIT |
| 48 | Zapier | automation | E 9.0M | monthly | https://zapier.com/app/settings/usage | Simple Icons | CC0 |
| 49 | Leonardo.ai | images | E 8.7M | monthly | not confirmed | None, letter tile |  |
| 50 | Runway | video | E 8.0M | monthly | not confirmed | Lobe Icons | MIT |
| 51 | Z.ai | chat | E 8.0M | hours | https://z.ai/manage-apikey/coding-plan/personal/usage | Lobe Icons | MIT |
| 52 | Poe | chat | E 6.6M | monthly | not confirmed | Lobe Icons | MIT |
| 53 | n8n | automation | E 6.0M | monthly | not confirmed | Lobe Icons | MIT |
| 54 | OpusClip | video | E 5.7M | monthly | not confirmed | Maker's site | maker's trademark |
| 55 | Speechify | audio | E 5.3M | monthly | not confirmed | Maker's site | maker's trademark |
| 56 | Otter | meetings | E 5.2M | monthly | not confirmed | Maker's site | maker's trademark |
| 57 | Consensus | research | E 5.0M | monthly | not confirmed | Maker's site | maker's trademark |
| 58 | Descript | video | E 3.2M | monthly | https://web.descript.com/view/settings/account?active=usage | Maker's site | maker's trademark |
| 59 | Luma | video | E 2.9M | monthly | not confirmed | Lobe Icons | MIT |
| 60 | Synthesia | video | E 2.8M | monthly | not confirmed | Maker's site | maker's trademark |
| 61 | Jasper | writing | E 668K | monthly | not confirmed | Maker's site | maker's trademark |
| 62 | Writesonic | writing | E 653K | monthly | not confirmed | Maker's site | maker's trademark |
| 63 | GitHub Copilot | coding | S 46% | monthly | https://github.com/settings/billing | Lobe Icons | MIT |
| 64 | OpenCode | coding | S about 10% | hours | https://opencode.ai/console | Lobe Icons | MIT |
| 65 | Antigravity | coding | S about 10% | hours | not confirmed | App mark set | see THIRD_PARTY.md |
| 66 | Figma | design | A top 15 | monthly | not confirmed | Lobe Icons | MIT |
| 67 | Venice | chat | A 43rd | monthly | https://venice.ai/subscription | Lobe Icons | MIT |
| 68 | Genspark | chat | A listed | monthly | https://www.genspark.ai/credit-usage | None, letter tile |  |
| 69 | Picsart | images | A listed | monthly | not confirmed | Simple Icons | CC0 |
| 70 | Fireflies | meetings | A listed | monthly | not confirmed | Maker's site | maker's trademark |
| 71 | Plaud | meetings | A listed | monthly | not confirmed | None, letter tile |  |
| 72 | MiniMax | chat | A listed | hours | https://platform.minimax.io/console/usage | Lobe Icons | MIT |
| 73 | Topaz Labs | images | A listed | monthly | https://app.topazlabs.com/account | Lobe Icons | MIT |
| 74 | Devin | coding | A listed | daily | https://app.devin.ai/settings/usage | Lobe Icons | MIT |
| 75 | Claude Duet | chat | J | hours | https://claude.ai/settings/usage | App mark set | see THIRD_PARTY.md |
| 76 | Grok Bot | chat | J | weekly | https://cursor.com/dashboard | App mark set | see THIRD_PARTY.md |
| 77 | Bolt | coding | J | monthly | not confirmed | Maker's site | maker's trademark |
| 78 | v0 | coding | J | monthly | https://v0.app/settings/usage | Lobe Icons | MIT |
| 79 | Granola | meetings | J | unknown | not confirmed | Maker's site | maker's trademark |
| 80 | Wispr Flow | audio | J | weekly | not confirmed | Maker's site | maker's trademark |
| 81 | Warp | coding | J | monthly | not confirmed | Simple Icons | CC0 |
| 82 | Kiro | coding | J | monthly | not confirmed | Lobe Icons | MIT |
| 83 | JetBrains AI | coding | J | monthly | https://account.jetbrains.com/licenses | Simple Icons | CC0 |
| 84 | Amp | coding | J | credits | https://ampcode.com/settings | Lobe Icons | MIT |
| 85 | Kilo Code | coding | J | monthly | https://app.kilo.ai/usage | Lobe Icons | MIT |
| 86 | Zed | coding | J | monthly | https://dashboard.zed.dev | Simple Icons | CC0 |
| 87 | Factory | coding | J | hours | not confirmed | Maker's site | maker's trademark |
| 88 | Trae | coding | J | monthly | not confirmed | Lobe Icons | MIT |
| 89 | Raycast | productivity | J | monthly | not confirmed | Simple Icons | CC0 |
| 90 | Fathom | meetings | J | monthly | not confirmed | Maker's site | maker's trademark |
| 91 | Make | automation | J | monthly | not confirmed | Lobe Icons | MIT |
| 92 | Miro | productivity | J | monthly | not confirmed | Simple Icons | CC0 |
| 93 | Framer | design | J | monthly | not confirmed | Simple Icons | CC0 |
| 94 | Krea | images | J | monthly | https://www.krea.ai/manage/usage | Lobe Icons | MIT |
| 95 | Ideogram | images | J | monthly | not confirmed | Lobe Icons | MIT |
| 96 | Recraft | images | J | monthly | not confirmed | Lobe Icons | MIT |
| 97 | Elicit | research | J | monthly | https://elicit.com/settings?tab=usage | Maker's site | maker's trademark |
| 98 | Pika | video | J | monthly | https://pika.art/credits | Lobe Icons | MIT |
| 99 | Udio | audio | J | monthly | https://www.udio.com/account | Lobe Icons | MIT |
| 100 | Mistral Vibe | chat | J | monthly | not confirmed | Lobe Icons | MIT |
