---
name: draft-to-marp
description: Render a presentation draft into a MARP slide deck, export every slide to PNG, then dispatch one verifier agent per slide to catch overflow, overlap, illegible text, or broken diagrams. Failed slides are auto-fixed for up to 3 rounds. Triggers on 'draft-to-marp', 'render presentation', 'verify slides', 'slides from draft'.
metadata:
  version: 1.0
  updated: 2026-06-23
---

# draft-to-marp

Take a free-form presentation draft (Markdown) and produce a **verified** MARP deck — every rendered slide image is reviewed by an independent agent, and visual defects are fixed automatically.

This skill is the **rendering + verification** end of the pipeline. It does NOT plan content. It expects a draft that already describes each slide's content, visualization, and (optionally) speaker notes. The draft format is open — the skill reads it as-is and decides the slide breakdown.

---

## Inputs

1. **Draft file** — a Markdown file path supplied by the user, or `presentation_draft.md` in the cwd if no path is given. Free-form structure; the skill is responsible for inferring slide boundaries from headings (`##`, `## Folie N`, `### Slide`, etc.).
2. **Optional flags** the user may include:
   - `--theme dark` / `--theme light` (default: `dark`)
   - `--lang de` / `--lang en` (inferred from the draft if absent)
   - `--out <path>` — output filename for the MARP source (default: `presentation.md`)
   - `--max-rounds N` — override the default of 3 auto-fix rounds (hard cap 5)

If the draft path is ambiguous, ask the user. Do not invent a draft.

---

## Pipeline overview

```
draft.md ──► [1] Parse draft ──► [2] Generate MARP source (presentation.md)
                                       │
                                       ▼
                              [3] Export to PNGs (one per slide)
                                       │
                                       ▼
                              [4] Fan-out verifier agents, one per slide
                                       │
                                       ▼
                              [5] Collect findings → auto-fix → re-export → re-verify
                                       │  (max 3 rounds; stop earlier if all PASS)
                                       ▼
                              [6] Final report
```

You orchestrate steps 1–3, 5 (the fix pass), and 6 yourself. Step 4 is delegated — spawn **one `general-purpose` agent per slide** in a single message so they run concurrently.

---

## Step 1 — Parse the draft

Read the draft file in full. Identify the slide boundaries. Heuristics, in order:

1. Top-level `## ` headings whose text starts with "Slide", "Folie", "S.", a number, or that are separated by `---` rules.
2. If the draft uses explicit `---` separators between slide blocks, prefer those.
3. Otherwise treat each `## ` section as one slide.

For each slide extract:
- **Title** — from the heading
- **Body content** — bullet points, paragraphs, tables, code blocks
- **Visualization hint** — any section labelled "Visualisierung", "Visualization", "Diagram", or similar describing what should be drawn
- **Speaker notes** — content under "Vortragspunkte", "Speaker notes", "Notes", etc. → emit as MARP HTML comments `<!-- ... -->` so they appear as presenter notes, not on the slide

If the draft has a title slide or a metadata header before the first slide, use that for the deck's title slide.

**Estimate slide count and warn the user if > 30** — verification fans out one agent per slide, and that gets expensive fast. Ask whether to proceed.

---

## Step 2 — Generate the MARP source

Follow [`marp-slides`](https://github.com/robonuggets/marp-slides) conventions for styling — read 2-3 of its `examples/` files first to set the visual bar (recommended starters: `marp_sample.md`, `marp_comparison.md`, one editorial/lifestyle example for typography). The `marp-slides` skill is expected to live in `~/.claude/skills/marp-slides/` on the user's machine; if it is missing, fall back to the inline style block below and warn the user.

**Frontmatter — required minimum:**

```yaml
---
marp: true
theme: default
paginate: true
size: 16:9
style: |
  /* dark or light theme CSS from marp-slides skill */
---
```

Use the dark template by default (Outfit 800 / Raleway 100-200, accent `#ff6b1a`). Switch to light if `--theme light` or if the draft explicitly requests it.

**Per-slide rules — derived from the marp-slides skill, MUST be obeyed:**

1. **One idea per slide.** If a draft slide is overloaded, split it (annotate in the final report so the user can re-merge if they want).
2. **Max 6 bullet rows per list slide.** If the draft has more, condense or use a 2-column layout.
3. **h1 = white, h2 = grey thin, h3 = muted uppercase label.** Never use h1 for body content.
4. **Body text `#999`, never darker than `#555`.**
5. **Charts over numbers.** When the draft's visualization hint describes data, prefer an inline SVG chart (line/area, donut, gauge, bar, sparkline, radar — see marp-slides skill) over a plain table. Mix chart types across slides.
6. **Relative paths only** for any local images.
7. **No overflow.** The slide is 1280×720. If content might overflow, scale it down before exporting — verification will catch it but every round costs tokens.
8. **Speaker notes** go in HTML comments at the bottom of each slide. They are invisible in PNG export and do not count toward overflow.

Write the generated MARP source to the path from `--out` (default `presentation.md`) using the `Write` tool.

---

## Step 3 — Render every slide to PNG

Use the bundled helper (preferred — it also tees marp-cli's stderr to `.slides_render/.marp-cli.log`):

```bash
bash "$(dirname "$0")/scripts/render-slides.sh" <out> .slides_render
```

…or invoke `marp-cli` directly if the helper isn't reachable:

```bash
mkdir -p .slides_render
npx --yes @marp-team/marp-cli "<out>" --images png --image-scale 1 --allow-local-files -o .slides_render/slide.png
```

`marp-cli` will produce `slide.001.png`, `slide.002.png`, … one PNG per slide at 1280×720 (the default `--image-scale 1` matches the slide's native size — do NOT scale up; the verifier needs to see real overflow, not zoomed text).

If the command emits warnings to stderr (missing fonts, broken local images, unresolved SVG), **capture and surface them** — they are real defects that may not be visible in the image alone.

If `marp-cli` fails outright (non-zero exit), fix the MARP source and retry once before asking the user.

---

## Step 4 — Per-slide verification (parallel fan-out)

Spawn **one `general-purpose` agent per slide image**, all in a single message so they run concurrently. Each agent receives:

- The slide image path (`.slides_render/slide.NNN.png`)
- The slide's expected content (the parsed draft section + the generated MARP source for that slide)
- The verifier checklist (below)

**Verifier prompt template** (use verbatim, fill in placeholders):

> You are verifying a single rendered presentation slide. The slide is `1280×720` pixels. **Read the image** at `<absolute path>` and check ONLY this slide.
>
> **Expected content (from draft):**
> ```
> <verbatim draft section for this slide>
> ```
>
> **Generated MARP source for this slide:**
> ```
> <verbatim MARP block between the surrounding --- separators>
> ```
>
> Check, in order:
>
> 1. **Overflow** — Does any text, chart, image, or box extend past the slide edge or get clipped? Pay attention to the bottom and right edges.
> 2. **Overlap** — Do elements overlap unintentionally (text on top of a chart, two cards colliding, header eating into body)?
> 3. **Legibility** — Is any text smaller than ~14px visual size, or grey-on-grey to the point of being unreadable? Body should be light grey on dark background (or vice versa), never `#555` or darker on dark.
> 4. **Diagram correctness** — If the slide contains an SVG chart (donut, gauge, bar, line, radar, sparkline): does it render at all? Are segments visible and labelled? Is the data plausibly aligned with the draft's intent (e.g. a "70% / 30%" donut should look ~70/30, not 50/50)? Are axis labels and legends present where called for?
> 5. **Content fidelity** — Does the rendered slide cover the draft's intent? Missing bullets, missing chart, wrong title — all count.
> 6. **Visual polish** — Misaligned columns, inconsistent spacing, broken image placeholders (the dreaded "alt text in a box"), missing fonts (system fallback visible as serif when sans-serif was specified).
>
> Return a JSON object with this exact shape (and nothing else):
>
> ```json
> {
>   "slide": <int>,
>   "pass": <bool>,
>   "issues": [
>     { "category": "overflow|overlap|legibility|diagram|fidelity|polish",
>       "severity": "blocker|major|minor",
>       "description": "<one sentence>",
>       "fix_hint": "<concrete change to the MARP source>" }
>   ]
> }
> ```
>
> `pass: true` means zero `blocker` and zero `major` issues. `minor` issues are reported but do not block.
>
> Be specific in `fix_hint` — name the CSS property, the element, the value to change. "Make it smaller" is not a fix hint. "Reduce `.metric-card` font-size from 1.4em to 1.1em" is.

Collect all results. Slides without a JSON response → treat as `pass: false` with one `polish` issue ("verifier did not return structured output").

---

## Step 5 — Auto-fix loop

If any slide has `pass: false`:

1. Group the failing slides' `fix_hint`s.
2. Apply the fixes to the MARP source — use `Edit` for surgical changes, never rewrite the whole file.
3. Re-export only the affected slides if possible (marp-cli has no per-slide flag — re-export everything; it's fast).
4. Re-spawn verifier agents **only for the slides that failed last round**.
5. Repeat up to `--max-rounds` (default 3) total rounds.

Stop earlier if all slides pass.

**Fix priorities** when multiple competing hints exist for one slide:
- `blocker` > `major` > `minor`
- `overflow` is almost always fixed by reducing font sizes or splitting the slide — try font reduction first (1 step: e.g. 1.4em → 1.1em), split only if reduction fails
- `diagram` fixes often require recomputing SVG geometry (stroke-dasharray, viewBox, polyline points) — verify the math by hand before editing

---

## Step 6 — Final report

After the loop terminates, output a brief report to the user:

```
✅ <N>/<total> slides passed verification after <rounds> round(s).

Remaining issues:
  Slide 7 (minor, polish): footer alignment off by ~4px
  Slide 12 (major, diagram): donut chart still shows 50/50 instead of 73/27 — manual review recommended

Files:
  • presentation.md          (MARP source)
  • .slides_render/*.png     (rendered slides)
```

Do not delete `.slides_render/` — the user may want to inspect the images.

---

## Failure modes & guardrails

- **No draft file** — ask the user. Do not guess.
- **`marp-cli` not installed** — `npx --yes @marp-team/marp-cli` handles install. If npx itself is missing, abort with a clear message.
- **More than 30 slides** — confirm with the user before fanning out (cost warning).
- **All verifiers fail round 1** — likely a global CSS bug. Stop the loop, surface the common root cause, ask the user before continuing.
- **A round produces no diff** — the auto-fix didn't change anything. Stop the loop and surface the remaining issues for manual handling.
- **Verifier disagrees with itself across rounds** — log it but trust the latest verdict.

---

## What this skill does NOT do

- It does not invent content, examples, or speaker notes. The draft is the source of truth.
- It does not run a `/draft-presentation`–style interactive Q&A.
- It does not export to PDF/PPTX automatically — if the user wants those, run `npx @marp-team/marp-cli presentation.md --pdf --allow-local-files` after verification passes.
- It does not modify the draft file.
