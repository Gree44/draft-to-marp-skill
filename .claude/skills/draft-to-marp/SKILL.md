---
name: draft-to-marp
description: Render a presentation draft into a MARP slide deck, export every slide to PNG, then dispatch one verifier agent per slide to catch overflow, overlap, illegible text, or broken diagrams. Failed slides are auto-fixed for up to 3 rounds, if not fixed the user approves additional rounds using 'AskUserQuestion'. Triggers on 'draft-to-marp', 'render presentation', 'verify slides', 'slides from draft'.
metadata:
  version: 1.1
---

# draft-to-marp

Render a free-form Markdown draft into a **verified** MARP deck. Every slide image is reviewed by an independent agent; visual defects are fixed automatically.

This is the **rendering + verification** end of the pipeline — not content planning. The draft is treated as the source of truth and is never modified.

## Inputs

- **Draft file** — path from the user, or `presentation_draft.md` in the cwd. If ambiguous, ask; never invent one.
- **Flags** (optional): `--theme dark|light` (default `dark`) · `--lang de|en` (auto-detected) · `--out <path>` (default `presentation.md`) · `--max-rounds N` (default `3`, hard cap `5`).

## Step 1 — Parse the draft

Read the draft in full. Infer slide boundaries in this order:

1. Explicit `---` separators between sections.
2. `## ` headings whose text starts with "Slide", "Folie", "S.", or a number.
3. Else: each `## ` section = one slide.

For each slide, extract title (heading), body (bullets/paragraphs/tables/code), visualization hint (sections labelled "Visualisierung", "Visualization", "Diagram"), and speaker notes (sections labelled "Vortragspunkte", "Speaker notes", "Notes"). Speaker notes become HTML comments in MARP — invisible in PNG, not counted toward overflow.

## Step 2 — Generate the MARP source

Follow `marp-slides` conventions (expected at `~/.claude/skills/marp-slides/`). **Read 2-3 of its `examples/` first** to set the visual bar — `marp_sample.md`, `marp_comparison.md`, plus one editorial example for typography. If the desired style is not in the examples read, continue reading until style is clear. If no example follows the style, ask the user to clarify or give an example.
If `marp-slides` is missing warn the user.

Skill-specific rules (in addition to `marp-slides` defaults):

- **Slide canvas is 1280×720.** If a draft slide is overloaded, split it and note this in the final report.
- **Charts or diagrams over numbers** when the visualization hint describes data — inline SVG (donut/gauge/bar/line/radar/sparkline), not plain tables. If suitable for the information being explained, use a diagram, e. g. a flowchart.
- **Speaker notes** → HTML bulletpoints at the slide's bottom.
- **HTML-block hygiene** (non-obvious — causes silent plaintext rendering):
  - Block-level tags (`<div>`, `<table>`, `<svg>`, `<details>`, etc.) **must start at column 0** of their line. Indented block tags get reparsed as an indented code block → rendered as plaintext on a grey background.
  - **No blank lines inside an HTML block.** A blank line ends the HTML block per CommonMark, and any subsequent block-level tag — even if it visually looks nested — restarts at the *markdown* level. The two-blank-line `<div class="row"> ... </div>` wrappers from the `marp-slides` examples assume no internal blanks; respect that.
  - Inline use of `<svg>`, `<span>`, `<code>`, `<abbr>` inside a paragraph is fine regardless of indentation; the rules above only apply to block-level tags.
  - When in doubt, write the slide flat (no wrapper indent) and lay it out via CSS Grid/Flexbox in the `style:` block.

Write the deck to `--out` via `Write`.

## Step 3 — Render every slide to PNG

```bash
bash .claude/skills/draft-to-marp/scripts/render-slides.sh <out> .slides_render
```

Produces `.slides_render/slide.001.png …` at native 1280×720. Do **not** scale up — the verifier needs to see real overflow, not zoomed text. The helper passes `--html=true` to `marp-cli`; **this is required** — without it, every `<svg>`, `<table>`, `<div>`, and dashboard card renders as plaintext (VS Code's Marp extension reads `markdown.marp.enableHtml` from settings, but `marp-cli` does not). `marp-cli` warnings (missing fonts, broken images, unresolved SVG) land in `.slides_render/.marp-cli.log` — read it; those are real defects the image alone may not reveal. On non-zero exit, fix the MARP source and retry once before asking the user.

## Step 4 — Per-slide verification (parallel fan-out)

For each slide, spawn one `general-purpose` agent. **All in a single message** so they run concurrently. Each agent gets the verifier prompt from [`prompts/verifier.md`](prompts/verifier.md) with three placeholders filled in: `{{IMAGE_PATH}}` (absolute), `{{DRAFT_SECTION}}` (verbatim from draft), `{{MARP_SOURCE}}` (verbatim MARP block between the surrounding `---`).

Collect JSON results. Missing or malformed JSON → treat as `pass: false` with one `polish` issue ("verifier did not return structured output").

## Step 5 — Auto-fix loop

If any slide failed:

1. Group failing slides' `fix_hint`s by slide.
2. Apply fixes with `Edit` — surgical, never rewrite the whole file.
3. Re-render everything (marp-cli has no per-slide flag; it's fast).
4. Re-verify **only the slides that failed last round** — fan-out as in Step 4.
5. Repeat up to `--max-rounds`. If not fixed, explain what's left, then ask the user for additional rounds using `AskUserQuestion`.

Stop earlier if all slides pass. Stop early and surface the cause if: **all slides fail round 1** (likely a global CSS bug — don't burn rounds on it) or **a round produces no diff** (auto-fix changed nothing — surface what's left).

Fix priorities when hints compete on one slide:

- `blocker > major > minor`.
- `overflow` → reduce font size by one step first (e.g. `1.4em → 1.1em`); split the slide only if that fails.
- `diagram` → recompute SVG geometry (`stroke-dasharray`, `viewBox`, polyline points) by hand before editing — getting it wrong costs another round.

## Step 6 — Final report

```
✅ <passed>/<total> slides passed after <rounds> round(s).

Remaining issues:
  Slide 7 (minor, polish): footer alignment off by ~4px
  Slide 12 (major, diagram): donut still shows 50/50 instead of 73/27 — manual review

Files: presentation.md · .slides_render/*.png
```

Keep `.slides_render/` — the user may want to inspect images. Don't auto-export to PDF/PPTX; suggest `npx @marp-team/marp-cli <out> --pdf --allow-local-files` if asked.
