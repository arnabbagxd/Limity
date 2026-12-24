#!/usr/bin/env python3
"""Writes Sources/LimitsKit/V2/LibraryData.swift and the table in ../docs/tool-library.md.

  python3 -I scripts/make-library.py <logo folder>

The logo folder holds downloaded files: lobe/<slug>.svg, si/<slug>.svg and site/<name>.svg.
They are treated as untrusted. Only path data, circles and simple transforms are read. A chosen
part that needs anything else (images, scripts, links) stops the run.
A logo whose file isn't in the folder keeps the path data already in LibraryData.swift.
"""
import math, pathlib, re, sys
import xml.etree.ElementTree as ET

ROOT = pathlib.Path(__file__).resolve().parent.parent  # The app folder
BOX = 24

# id | name | other names | category | website | usage page | limit | logo | evidence
# In rank order. Evidence: E = visits in October 2026 (Exploding Topics), O = visits from November
# 2025 to October 2026 (OneLittleWeb), S = Pragmatic Engineer survey, A = a16z list, J = judgement.
TOOLS = """
chatgpt|ChatGPT|OpenAI, Codex, Chat GPT, GPT, ChatGTP, Sora|chat|https://chatgpt.com|https://chatgpt.com/codex/settings/usage|hours|app|E 4.99B
gemini|Gemini|Google Gemini, Bard, Google AI, Gemini CLI, Geminii|chat|https://gemini.google.com||hours|app|E 1.18B
claude|Claude|Anthropic, Claude Code, Claude AI, Claud, Cluade|chat|https://claude.ai|https://claude.ai/settings/usage|hours|app|E 1.15B
canva|Canva|Canva AI, Magic Studio, Canva Pro, remove.bg|design|https://www.canva.com||monthly|site:canva-1|E 867M
deepseek|DeepSeek|Deep Seek|chat|https://chat.deepseek.com||unknown|lobe:deepseek|E 295.9M
character-ai|Character.ai|Character AI, c.ai, CharacterAI|chat|https://character.ai||unknown|site:characterai-0:1|E 286.1M
grok|Grok|xAI, SpaceXAI, SuperGrok, X AI, Grock|chat|https://grok.com|https://grok.com/?_s=billing|weekly|lobe:grok|E 165.5M
deepl|DeepL|Deep L, DeepL Write, DeepL Translate|writing|https://www.deepl.com|https://www.deepl.com/your-account/usage|unknown|si:deepl|E 157.7M
capcut|CapCut|Cap Cut, ByteDance|video|https://www.capcut.com||monthly|lobe:capcut|E 108.4M
magnific|Magnific|Freepik, Magnific AI, Free pik|images|https://www.magnific.com||monthly|site:magnific-0:0|O 1.26B
perplexity|Perplexity|Perplexity AI, Comet, Perplexity Pro, Perplexty|chat|https://www.perplexity.ai|https://www.perplexity.ai/account/usage|weekly|lobe:perplexity|E 97.9M
microsoft-copilot|Microsoft Copilot|Copilot, Bing Chat, Microsoft 365 Copilot, Bing AI|chat|https://copilot.com||monthly|lobe:copilot:0+2|E 91.5M
gemini-notebook|Gemini Notebook|NotebookLM, Notebook LM, Google NotebookLM|research|https://notebook.google.com||hours|lobe:notebooklm|E 77.7M
grammarly|Grammarly|Superhuman, Superhuman Go, Grammerly, Grammarly Pro|writing|https://www.grammarly.com||monthly|si:grammarly|E 77.5M
suno|Suno|Suno AI, Sunno|audio|https://suno.com|https://suno.com/account|monthly|lobe:suno|E 75.1M
google-ai-studio|Google AI Studio|AI Studio, Gemini API, MakerSuite|coding|https://aistudio.google.com|https://aistudio.google.com/rate-limit|daily|lobe:aistudio|E 63.2M
elevenlabs|ElevenLabs|Eleven Labs, 11Labs, ElevenReader|audio|https://elevenlabs.io|https://elevenlabs.io/app/subscription|monthly|lobe:elevenlabs|E 61.1M
notion|Notion|Notion AI, Notion Agent|productivity|https://www.notion.com||monthly|lobe:notion|O 724M
doubao|Doubao|豆包, ByteDance Doubao, Dola, Cici|chat|https://www.doubao.com||unknown|lobe:doubao|O 712M
higgsfield|Higgsfield|Higgsfield AI, Higgs field|video|https://higgsfield.ai||monthly|site:higgsfield-1:-1|E 57.5M
zoom|Zoom|Zoom AI Companion, Zoom Workplace|meetings|https://www.zoom.com||monthly|si:zoom|O 654M
quillbot|QuillBot|Quill Bot, Quilbot|writing|https://quillbot.com||daily||E 53.2M
hugging-face|Hugging Face|HuggingFace, HF, HuggingChat, ZeroGPU|coding|https://huggingface.co|https://huggingface.co/settings/billing|monthly|lobe:huggingface|E 48.1M
clickup|ClickUp|Click Up, ClickUp Brain|productivity|https://clickup.com||monthly|si:clickup|O 534M
turboscribe|TurboScribe|Turbo Scribe|audio|https://turboscribe.ai||daily||O 420M
lovable|Lovable|Lovable.dev, GPT Engineer, Loveable|coding|https://lovable.dev|https://lovable.dev/settings/billing|monthly|lobe:lovable|E 33.3M
grok-build|Grok Build|Cursor, Cursor AI, Anysphere, Curser, Grok CLI|coding|https://cursor.com|https://grok.com/dashboard/usage|weekly|lobe:cursor|E 29.4M
airtable|Airtable|Air table, Airtable AI, Omni|productivity|https://www.airtable.com|https://airtable.com/account|monthly|si:airtable|O 351M
manus|Manus|Manus AI, Butterfly Effect|chat|https://manus.im|https://manus.im/app#settings/usage|monthly|lobe:manus|E 24.5M
photoroom|Photoroom|Photo Room, PhotoRoom AI|images|https://www.photoroom.com||monthly|site:photoroom-6|E 24.2M
gamma|Gamma|Gamma app, Gamma AI|design|https://gamma.app||monthly|site:gamma-0:1|E 21.8M
seaart|SeaArt|Sea Art, SeaArt AI|images|https://www.seaart.ai||daily||E 21.7M
kling|Kling|Kling AI, Kuaishou, Klingai|video|https://kling.ai||monthly|lobe:kling|E 19.7M
openrouter|OpenRouter|Open Router|coding|https://openrouter.ai|https://openrouter.ai/activity|credits|lobe:openrouter|E 19.4M
muse|Muse|Meta Muse, Muse Spark, Muse AI|chat|https://muse.ai||weekly|app|O 218M
openart|OpenArt|Open Art, OpenArt AI|images|https://openart.ai|https://openart.ai/subscriptions|monthly||E 18.1M
qwen|Qwen|Qwen Chat, Tongyi Qianwen, Alibaba, Qwen Code|chat|https://chat.qwen.ai||unknown|lobe:qwen|E 17.6M
base44|Base44|Base 44, Wix Base44|coding|https://base44.com|https://app.base44.com/billing|monthly|site:base44-2:5,6|O 176M
veed|VEED|VEED.IO, Veed video|video|https://www.veed.io||monthly|si:veed|O 174M
firefly|Adobe Firefly|Firefly, Adobe, Photoshop AI, Generative Fill, Creative Cloud|images|https://firefly.adobe.com||monthly|lobe:adobefirefly|O 168M
heygen|HeyGen|Hey Gen, Hey Jen|video|https://www.heygen.com||monthly|site:heygen-0:1,8,15,23|E 13.6M
replit|Replit|Repl.it, Replit Agent|coding|https://replit.com|https://replit.com/usage|monthly|lobe:replit|E 12.1M
kimi|Kimi|Moonshot, Moonshot AI, Kimi Code, Kimi K2|chat|https://www.kimi.com|https://www.kimi.ai/membership/subscription?tab=quota|monthly|lobe:kimi|E 11.0M
meshy|Meshy|Meshy AI|images|https://www.meshy.ai||monthly|lobe:meshy|O 120M
ollama|Ollama|Ollama Cloud, Olama|coding|https://ollama.com|https://ollama.com/settings|monthly|lobe:ollama|O 118M
invideo|InVideo|InVideo AI, In Video|video|https://invideo.io||monthly|site:invideo-0:invideo|E 9.4M
midjourney|Midjourney|Mid Journey, MJ, Midjorney|images|https://www.midjourney.com||monthly|lobe:midjourney|E 9.2M
zapier|Zapier|Zapier Agents, Zaps, Zappier|automation|https://zapier.com|https://zapier.com/app/settings/usage|monthly|si:zapier|E 9.0M
leonardo|Leonardo.ai|Leonardo AI, Leonardo|images|https://leonardo.ai||monthly||E 8.7M
runway|Runway|RunwayML, Runway ML, Runway Gen|video|https://runway.com||monthly|lobe:runway|E 8.0M
zai|Z.ai|GLM, Zhipu, ChatGLM, GLM Coding Plan, Zai|chat|https://z.ai|https://z.ai/manage-apikey/coding-plan/personal/usage|hours|lobe:zai|E 8.0M
poe|Poe|Quora Poe, Quora|chat|https://poe.com||monthly|lobe:poe|E 6.6M
n8n|n8n|n8n Cloud, nodemation|automation|https://n8n.io||monthly|lobe:n8n|E 6.0M
opusclip|OpusClip|Opus Clip, Opus Pro|video|https://www.opus.pro||monthly|site:opusclip-2|E 5.7M
speechify|Speechify|Speechify Studio, Speachify|audio|https://speechify.com||monthly|site:speechify-0:0|E 5.3M
otter|Otter|Otter.ai, Otter AI|meetings|https://otter.ai||monthly|site:otter-6|E 5.2M
consensus|Consensus|Consensus AI, Consensus app|research|https://consensus.app||monthly|site:consensus-0|E 5.0M
descript|Descript|Descript Underlord, Discript|video|https://www.descript.com|https://web.descript.com/view/settings/account?active=usage|monthly|site:descript-1:0|E 3.2M
luma|Luma|Luma AI, Dream Machine, Luma Agents|video|https://lumalabs.ai||monthly|lobe:luma:0+1|E 2.9M
synthesia|Synthesia|Synthesia AI, Synthesya|video|https://www.synthesia.io||monthly|site:synthesia-12:1|E 2.8M
jasper|Jasper|Jasper AI, Jarvis AI|writing|https://www.jasper.ai||monthly|site:jasper-i4|E 668K
writesonic|Writesonic|Write Sonic, Chatsonic|writing|https://writesonic.com||monthly|site:writesonic-3|E 653K
github-copilot|GitHub Copilot|Copilot, GH Copilot, GitHub, Copilot CLI|coding|https://github.com/features/copilot|https://github.com/settings/billing|monthly|lobe:githubcopilot|S 46%
opencode|OpenCode|Open Code, OpenCode Go, OpenCode Zen, SST|coding|https://opencode.ai|https://opencode.ai/console|hours|lobe:opencode|S about 10%
antigravity|Antigravity|Google Antigravity, Anti gravity, agy|coding|https://antigravity.google||hours|app|S about 10%
figma|Figma|Figma Make, Figma AI, FigJam|design|https://www.figma.com||monthly|lobe:figma|A top 15
venice|Venice|Venice AI|chat|https://venice.ai|https://venice.ai/subscription|monthly|lobe:venice|A 43rd
genspark|Genspark|Gen Spark, Genspark AI|chat|https://www.genspark.ai|https://www.genspark.ai/credit-usage|monthly||A listed
picsart|Picsart|Pics Art, Picsart AI|images|https://picsart.com||monthly|si:picsart|A listed
fireflies|Fireflies|Fireflies.ai, Fireflies AI, Fred|meetings|https://fireflies.ai||monthly|site:fireflies-0:0,1,2,3|A listed
plaud|Plaud|Plaud Note, Plaud AI|meetings|https://www.plaud.ai||monthly||A listed
minimax|MiniMax|Mini Max, Hailuo, Hailuo AI, M Plan|chat|https://www.minimax.io|https://platform.minimax.io/console/usage|hours|lobe:minimax|A listed
topaz|Topaz Labs|Topaz, Gigapixel, Topaz Photo, Topaz Video|images|https://www.topazlabs.com|https://app.topazlabs.com/account|monthly|lobe:topazlabs|A listed
devin|Devin|Windsurf, Codeium, Cognition, Devin Desktop, Wind Surf|coding|https://devin.ai|https://app.devin.ai/settings/usage|daily|lobe:devin|A listed
claude-duet|Claude Duet|Duet, Anthropic Duet|chat|https://claude.ai|https://claude.ai/settings/usage|hours|app|J
grok-bot|Grok Bot|GrokBot, Grok agent|chat|https://grok.com|https://cursor.com/dashboard|weekly|app|J
bolt|Bolt|Bolt.new, StackBlitz, Bolt new|coding|https://bolt.new||monthly|site:bolt-0:0|J
v0|v0|v0.dev, v0 by Vercel, Vercel|coding|https://v0.app|https://v0.app/settings/usage|monthly|lobe:v0|J
granola|Granola|Granola AI, Granola notes|meetings|https://www.granola.ai||unknown|site:granola-i0:granola|J
wispr-flow|Wispr Flow|Whisper Flow, Wispr, Flow dictation|audio|https://wisprflow.ai||weekly|site:wispr-2:0,1,2,3,4|J
warp|Warp|Warp terminal, Warp.dev|coding|https://www.warp.dev||monthly|si:warp|J
kiro|Kiro|AWS Kiro, Amazon Q Developer, Amazon Q|coding|https://kiro.dev||monthly|lobe:kiro|J
jetbrains-ai|JetBrains AI|JetBrains, Junie, IntelliJ AI, AI Assistant, PyCharm AI|coding|https://www.jetbrains.com/ai/|https://account.jetbrains.com/licenses|monthly|si:jetbrains|J
amp|Amp|Amp Code, Sourcegraph, Cody, Ampcode|coding|https://ampcode.com|https://ampcode.com/settings|credits|lobe:amp|J
kilo-code|Kilo Code|Kilo, Kilocode|coding|https://kilo.ai|https://app.kilo.ai/usage|monthly|lobe:kilocode|J
zed|Zed|Zed editor, Zed Industries|coding|https://zed.dev|https://dashboard.zed.dev|monthly|si:zedindustries|J
factory|Factory|Factory AI, Droid, Factory Droid|coding|https://factory.com||hours|site:factory-3:0|J
trae|Trae|Trae AI, Trae IDE, ByteDance Trae|coding|https://www.trae.ai||monthly|lobe:trae|J
raycast|Raycast|Raycast AI, Ray cast|productivity|https://www.raycast.com||monthly|si:raycast|J
fathom|Fathom|Fathom AI, Fathom Notetaker|meetings|https://www.fathom.ai||monthly|site:fathom-1|J
make|Make|Make.com, Integromat|automation|https://www.make.com||monthly|lobe:make|J
miro|Miro|Miro AI, RealtimeBoard|productivity|https://miro.com||monthly|si:miro|J
framer|Framer|Framer AI, Framer sites|design|https://www.framer.com||monthly|si:framer|J
krea|Krea|Krea AI, Kria|images|https://www.krea.ai|https://www.krea.ai/manage/usage|monthly|lobe:krea|J
ideogram|Ideogram|Ideogram AI, Ideagram|images|https://ideogram.ai||monthly|lobe:ideogram|J
recraft|Recraft|Recraft AI, Re craft|images|https://www.recraft.ai||monthly|lobe:recraft|J
elicit|Elicit|Elicit AI, Ought|research|https://elicit.com|https://elicit.com/settings?tab=usage|monthly|site:elicit-0|J
pika|Pika|Pika Labs, Pika Art|video|https://pika.art|https://pika.art/credits|monthly|lobe:pika|J
udio|Udio|Udio AI, Udio music|audio|https://www.udio.com|https://www.udio.com/account|monthly|lobe:udio|J
mistral|Mistral Vibe|Mistral, Le Chat, Mistral AI, LeChat, Vibe|chat|https://chat.mistral.ai||monthly|lobe:mistral|J
"""

SOURCES = {"app": ("App mark set", "see THIRD_PARTY.md"), "lobe": ("Lobe Icons", "MIT"),
           "si": ("Simple Icons", "CC0"), "site": ("Maker's site", "maker's trademark")}


# --- Reading the SVG files -------------------------------------------------------------------

TOKEN = re.compile(r"[a-zA-Z]|[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?")


def tokens(d):
    """Splits path data, reading arc flags as single digits because they can touch what follows."""
    out, i, command, count = [], 0, "", 0
    while i < len(d):
        if d[i] in " ,\t\r\n":
            i += 1
            continue
        if command in "aA" and command and count % 7 in (3, 4) and d[i] in "01":
            out.append(d[i]); count += 1; i += 1
            continue
        m = TOKEN.match(d, i)
        if not m:
            sys.exit(f"bad path data near {d[i:i + 20]!r}")
        out.append(m[0]); i = m.end()
        if m[0].isalpha():
            command, count = m[0], 0
        else:
            count += 1
    return out


def arc(p, rx, ry, turn, large, sweep, q):
    """An SVG arc as cubic curves."""
    if p == q:
        return []
    if not rx or not ry:
        return [("C", p, q, q)]
    rx, ry, phi = abs(rx), abs(ry), math.radians(turn)
    c, s = math.cos(phi), math.sin(phi)
    dx, dy = (p[0] - q[0]) / 2, (p[1] - q[1]) / 2
    x, y = c * dx + s * dy, c * dy - s * dx
    grow = math.sqrt(max(1, x * x / rx ** 2 + y * y / ry ** 2))
    rx, ry = rx * grow, ry * grow
    k = max(0, (rx * ry) ** 2 - (rx * y) ** 2 - (ry * x) ** 2) / ((rx * y) ** 2 + (ry * x) ** 2)
    k = math.sqrt(k) * (-1 if large == sweep else 1)
    cx, cy = k * rx * y / ry, -k * ry * x / rx
    a = math.atan2((y - cy) / ry, (x - cx) / rx)
    delta = (math.atan2((-y - cy) / ry, (-x - cx) / rx) - a) % (2 * math.pi)
    if not sweep:
        delta -= 2 * math.pi
    n = max(1, math.ceil(abs(delta) / (math.pi / 2) - 1e-9))
    step = delta / n
    h = 4 / 3 * math.tan(step / 4)
    mx, my = (p[0] + q[0]) / 2, (p[1] + q[1]) / 2

    def at(u, v):
        u, v = u * rx + cx, v * ry + cy
        return c * u - s * v + mx, s * u + c * v + my
    out = []
    for i in range(n):
        b, e = a + i * step, a + (i + 1) * step
        out.append(("C", at(math.cos(b) - h * math.sin(b), math.sin(b) + h * math.cos(b)),
                    at(math.cos(e) + h * math.sin(e), math.sin(e) - h * math.cos(e)),
                    q if i == n - 1 else at(math.cos(e), math.sin(e))))
    return out


def segments(d):
    """Path data as absolute M, L, C and Z segments."""
    t, i, out, at, start, last, command = tokens(d), 0, [], (0, 0), (0, 0), None, ""

    def take(n):
        nonlocal i
        i += n
        return [float(v) for v in t[i - n:i]]
    while i < len(t):
        if t[i].isalpha():
            command = t[i]
            i += 1
        k, rel = command.upper(), command.islower()
        ox, oy = at if rel else (0, 0)
        if k == "Z":
            out.append(("Z",)); at, last = start, None
            continue
        if out and out[-1][0] == "Z" and k != "M":
            out.append(("M", at))
        if k == "M":
            x, y = take(2); at = start = (ox + x, oy + y)
            out.append(("M", at)); last = None
            command = "l" if rel else "L"
        elif k in "LHV":
            if k == "L":
                x, y = take(2); at = (ox + x, oy + y)
            elif k == "H":
                at = (ox + take(1)[0], at[1])
            else:
                at = (at[0], oy + take(1)[0])
            out.append(("L", at)); last = None
        elif k in "CS":
            first = tuple(2 * a - b for a, b in zip(at, last[1])) if last and last[0] == "C" else at
            if k == "C":
                x, y = take(2); first = (ox + x, oy + y)
            x2, y2, x, y = take(4)
            c2, at = (ox + x2, oy + y2), (ox + x, oy + y)
            out.append(("C", first, c2, at)); last = ("C", c2)
        elif k in "QT":
            c = tuple(2 * a - b for a, b in zip(at, last[1])) if last and last[0] == "Q" else at
            if k == "Q":
                x, y = take(2); c = (ox + x, oy + y)
            x, y = take(2); q = (ox + x, oy + y)
            out.append(("C", *(tuple(e + 2 / 3 * (m - e) for e, m in zip(p, c)) for p in (at, q)), q))
            at, last = q, ("Q", c)
        elif k == "A":
            rx, ry, turn, large, sweep, x, y = take(7)
            q = (ox + x, oy + y)
            out += arc(at, rx, ry, turn, large, sweep, q); at, last = q, None
        else:
            sys.exit(f"unknown path command {command}")
    return out


def moved(segs, transform):
    """Applies translate and scale, the only transforms the chosen files use."""
    for name, args in reversed(re.findall(r"(\w+)\(([^)]*)\)", transform)):
        v = [float(n) for n in re.split(r"[ ,]+", args.strip())]
        if name == "translate":
            f = lambda p, v=v: (p[0] + v[0], p[1] + (v[1] if len(v) > 1 else 0))
        elif name == "scale":
            f = lambda p, v=v: (p[0] * v[0], p[1] * v[-1])
        else:
            sys.exit(f"unsupported transform {name}")
        segs = mapped(segs, f)
    return segs


def mapped(segs, f):
    return [(s[0], *map(f, s[1:])) for s in segs]


def circle(n):
    x, y, r = (float(n.get(k)) for k in ("cx", "cy", "r"))
    return segments(f"M{x - r} {y}A{r} {r} 0 1 0 {x + r} {y}A{r} {r} 0 1 0 {x - r} {y}Z")


def shapes(node, kind):
    """Drawn elements of one kind, skipping masks, clips and definitions."""
    for child in node:
        tag = child.tag.split("}")[-1]
        if tag == kind:
            yield child
        elif tag in ("g", "svg"):
            yield from shapes(child, kind)


def clockwise(segs):
    points = [s[-1] for s in segs if s[0] != "Z"]
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(points, points[1:] + points[:1])) > 0


def reversed_(segs):
    """One closed part, drawn the other way round."""
    drawn = [s for s in segs if s[0] != "Z"]
    out = [("M", drawn[-1][-1])]
    for before, s in zip(drawn[-2::-1], drawn[:0:-1]):
        out.append((s[0], *s[-2:0:-1], before[-1]))
    return out + [("Z",)]


def load(folder, logo):
    """The chosen parts of a file, and whether they use the even-odd rule."""
    source, name, *pick = logo.split(":")
    text = (folder / source / f"{name}.svg").read_text()
    if re.search(r"<!DOCTYPE|<!ENTITY|<script|<image|<foreignObject", text, re.I):
        sys.exit(f"{logo}: unsafe or raster content")
    root = ET.fromstring(text)
    paths = [n for n in shapes(root, "path")]
    even = "evenodd" in text
    pick = pick[0] if pick else ""
    if pick == "invideo":  # the eyes are drawn on top, so they become holes
        paths, extra, even = paths[:1], [s for n in list(shapes(root, "circle"))[1:] for s in circle(n)], True
    elif "+" in pick:  # overlapping parts without holes, joined into one shape
        parts = [segments(paths[int(i)].get("d")) for i in pick.split("+")]
        return [s for p in parts for s in (p if clockwise(p) else reversed_(p))], False
    else:
        extra = []
        if re.fullmatch(r"[-\d,]+", pick):
            paths = [paths[int(i)] for i in pick.split(",")]
    segs = [s for n in paths for s in moved(segments(n.get("d")), n.get("transform", ""))] + extra
    if pick == "granola":  # the spiral, without the word beside it
        parts, current = [], []
        for s in segs:
            if s[0] == "M" and current:
                parts.append(current); current = []
            current.append(s)
        parts.append(current)
        segs = [s for p in parts if max(q[0] for g in p for q in g[1:]) < 1200 for s in p]
    return segs, even


# --- Fitting the box and writing -------------------------------------------------------------

def bounds(segs):
    xs, ys, at = [], [], (0, 0)
    for s in segs:
        if s[0] == "C":
            for i in range(1, 21):
                t = i / 20
                w = ((1 - t) ** 3, 3 * t * (1 - t) ** 2, 3 * t * t * (1 - t), t ** 3)
                x, y = (sum(a * p[k] for a, p in zip(w, (at, *s[1:]))) for k in (0, 1))
                xs.append(x); ys.append(y)
        elif s[0] != "Z":
            xs.append(s[1][0]); ys.append(s[1][1])
        if s[0] != "Z":
            at = s[-1]
    return min(xs), min(ys), max(xs), max(ys)


def fitted(segs):
    """Centred in the box. Square logos get 20 of 24, wide ones up to 23, so all look the same size."""
    x0, y0, x1, y1 = bounds(segs)
    w, h = x1 - x0, y1 - y0
    k = min(23 / max(w, h), 20 / math.sqrt(w * h))
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    return mapped(segs, lambda p: ((p[0] - cx) * k + BOX / 2, (p[1] - cy) * k + BOX / 2))


def num(v):
    s = f"{v / 100:.2f}".rstrip("0").rstrip(".")
    return re.sub(r"^(-?)0\.", r"\1.", s) if s not in ("-0", "") else "0"


def written(segs):
    """Relative path data in hundredths of a point. Rounded from absolute points, so errors never add up."""
    out, at, start = "", (0, 0), (0, 0)
    for s in segs:
        if s[0] == "Z":
            out += "z"; at = start
            continue
        pts = [tuple(round(v * 100) for v in p) for p in s[1:]]
        nums = [num(v) for p in pts for v in (p[0] - at[0], p[1] - at[1])]
        out += s[0].lower() + nums[0] + "".join(n if n[0] == "-" else " " + n for n in nums[1:])
        at = pts[-1]
        if s[0] == "M":
            start = at
    return out


def swift(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def main():
    folder = pathlib.Path(sys.argv[1])
    tools = [[f.strip() for f in line.split("|")] for line in TOOLS.strip().splitlines()]
    rows, logos, table = [], [], []
    target = ROOT / "Sources/LimitsKit/V2/LibraryData.swift"
    kept = dict(re.findall(r'^        "([\w-]+)": "([en]m[^"]*)",$', target.read_text(), re.M)) if target.exists() else {}
    for rank, (id, name, others, category, site, usage, limit, logo, evidence) in enumerate(tools, 1):
        names = "[" + ", ".join(swift(n.strip()) for n in others.split(",")) + "]"
        rows.append(f"        .init(id: {swift(id)}, name: {swift(name)}, otherNames: {names}, category: .{category}, "
                    f"website: {swift(site)}, usagePage: {swift(usage) if usage else 'nil'}, limit: .{limit}),")
        if logo and logo != "app":
            source, name_ = logo.split(":")[:2]
            if (folder / source / f"{name_}.svg").exists() or id not in kept:
                segs, even = load(folder, logo)
                kept[id] = ("e" if even else "n") + written(fitted(segs))
            logos.append(f"        {swift(id)}: {swift(kept[id])},")
        source = SOURCES[logo.split(":")[0]] if logo else ("None, letter tile", "")
        table.append(f"| {rank} | {name} | {category} | {evidence} | {limit} | {usage or 'not confirmed'} | {source[0]} | {source[1]} |")
    target.write_text(
        "// Made by scripts/make-library.py. Change that file, not this one.\n"
        "// Sources and licences are in docs/tool-library.md.\n\n"
        "enum LibraryData {\n    static let tools: [LibraryTool] = [\n" + "\n".join(rows) + "\n    ]\n\n"
        f"    /// Path data in a {BOX} by {BOX} box. The first letter is the fill rule: e for even-odd, n for nonzero.\n"
        "    static let logos: [String: String] = [\n" + "\n".join(logos) + "\n    ]\n}\n")
    doc = ROOT.parent / "docs/tool-library.md"
    head = doc.read_text().split("<!-- table -->")[0] if doc.exists() else ""
    doc.write_text(head + "<!-- table -->\n\n| Rank | Tool | Category | Evidence | Limit | Usage page | Logo from | Licence |\n"
                   "|---|---|---|---|---|---|---|---|\n" + "\n".join(table) + "\n")
    print(len(tools), "tools,", len(logos) + sum(t[7] == "app" for t in tools), "logos,", sum(bool(t[5]) for t in tools), "usage pages")


main()
