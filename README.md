# draft-to-marp — Claude Code Skill

> Render a presentation draft to a verified MARP slide deck. Every slide is exported as PNG, then reviewed by an independent agent per slide. Visual defects (overflow, overlap, illegible text, broken charts) are auto-fixed for up to 3 rounds.

A Claude Code skill that takes the **rendering + verification** end of presentation creation seriously. You bring the draft, the skill brings the visual quality bar.

## What it does

1. Reads your draft Markdown file (free-form structure; one section per slide).
2. Generates a MARP slide deck following the conventions of the [`marp-slides`](https://github.com/robonuggets/marp-slides) skill — dark/light theme, SVG charts, dashboard cards.
3. Exports every slide to a 1280×720 PNG via `marp-cli`.
4. **Spawns one verifier agent per slide, in parallel** — each one reads its image and checks for overflow, overlap, legibility, diagram correctness, content fidelity, and visual polish.
5. Applies surgical fixes to the MARP source for any failing slide, re-renders, and re-verifies. Up to 3 rounds.
6. Reports remaining issues so you know what still needs manual attention.

## What it does NOT do

- Plan content. Bring a draft (free-form Markdown describing each slide).
- Run an interactive Q&A. For that, use [`/draft-presentation`](https://github.com/robonuggets/draft-presentation-skill).
- Auto-export to PDF/PPTX (run `npx @marp-team/marp-cli presentation.md --pdf --allow-local-files` after).

## Trigger

Invoke with `/draft-to-marp` or any of: `render presentation`, `verify slides`, `slides from draft`.

The skill picks up `presentation_draft.md` from the cwd by default, or you can pass a path:

```
/draft-to-marp my-deck-draft.md
/draft-to-marp my-deck-draft.md --theme light --out final.md
```

## Flags

- `--theme dark|light` — default `dark` (Outfit/Raleway + orange accent)
- `--lang de|en` — inferred from the draft if absent
- `--out <path>` — output MARP filename, default `presentation.md`
- `--max-rounds N` — auto-fix rounds, default `3`, hard cap `5`

## Requirements

### Claude Code
- [Claude Code](https://claude.ai/code) — CLI, VS Code extension, or desktop app

### marp-slides skill (the styling reference)
This skill references `marp-slides` for visual conventions (theme CSS, SVG chart recipes, layout components). Install it alongside this one — copy `marp-slides/` from [its repository](https://github.com/robonuggets/marp-slides) into the same `.claude/skills/` directory.

### marp-cli (auto-installed via npx)
The skill calls `npx @marp-team/marp-cli` which handles install. You need:
- Node.js + npm/npx
- A working Chromium for image export. `marp-cli` will use the system browser if available; otherwise install Chromium or Chrome.

### Optional: VS Code Marp extension
Useful for previewing the generated `presentation.md` interactively:
- Extension: [Marp for VS Code](https://marketplace.visualstudio.com/items?itemName=marp-team.marp-vscode)
- Settings:
  ```json
  "markdown.marp.enableHtml": true,
  "markdown.marp.allowLocalFiles": true
  ```

## Installation

```bash
git clone https://github.com/<your-fork>/draft-to-marp-skill ~/some/path
cp -R ~/some/path/.claude/skills/draft-to-marp ~/.claude/skills/
```

Or symlink:

```bash
ln -s ~/some/path/.claude/skills/draft-to-marp ~/.claude/skills/draft-to-marp
```

Restart Claude Code. The skill should appear in `/help` and is invocable as `/draft-to-marp`.

## Cost warning

The verification step spawns **one agent per slide**, in parallel. A 16-slide deck = 16 agent runs per round. Multiply by up to 3 rounds. The skill warns and asks for confirmation if the draft exceeds 30 slides.

## How it differs from draft-presentation

| | `draft-presentation` | `draft-to-marp` |
|---|---|---|
| **Phase** | Planning (interactive Q&A, slide-by-slide drafting) | Rendering + verification |
| **Input** | A topic | A finished draft |
| **Output** | A draft `.md` describing each slide | A verified MARP `.md` + rendered PNGs |
| **Talks to user?** | A lot | Only at start and end |
| **Spawns agents?** | No | One per slide, in parallel |

The two are designed to be chained: `/draft-presentation` produces the draft, `/draft-to-marp` renders and verifies it. Either can be used standalone.

## Files

```
.claude/skills/draft-to-marp/
├── SKILL.md                          # The skill prompt — read by Claude on invocation
└── scripts/
    └── render-slides.sh              # Bash wrapper around marp-cli image export
```

## License

MIT — do what you want, no warranty.
