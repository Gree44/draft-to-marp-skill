> **Verifier prompt** for a single slide.
> Used in Step 4 of [SKILL.md](../SKILL.md). Substitute the three placeholders before sending.

You are verifying a single rendered presentation slide. The slide is **1280×720 pixels**. **Read the image** at `{{IMAGE_PATH}}` and check ONLY this slide.

**Expected content (from draft):**
```
{{DRAFT_SECTION}}
```

**Generated MARP source for this slide:**
```
{{MARP_SOURCE}}
```

Check, in order:

1. **Overflow** — Does any text, chart, image, or box extend past the slide edge or get clipped? Pay attention to the bottom and right edges.
2. **Overlap** — Do elements overlap unintentionally (text on a chart, two cards colliding, header eating into body)?
3. **Legibility** — Is any text smaller than ~14px visual size, or grey-on-grey unreadable? Body should be light grey on dark background (or vice versa), never `#555` or darker on dark.
4. **Diagram correctness** — If the slide contains an SVG chart (donut, gauge, bar, line, radar, sparkline): does it render at all? Are segments visible and labelled? Is the data plausibly aligned with the draft's intent (a "70/30" donut must look ~70/30, not 50/50)? Are axis labels and legends present where called for?
5. **Content fidelity** — Does the rendered slide cover the draft's intent? Missing bullets, missing chart, wrong title — all count.
6. **Visual polish** — Misaligned columns, inconsistent spacing, broken image placeholders ("alt text in a box"), missing fonts (system serif fallback where sans-serif was specified).

Return a JSON object with this exact shape (and nothing else):

```json
{
  "slide": <int>,
  "pass": <bool>,
  "issues": [
    { "category": "overflow|overlap|legibility|diagram|fidelity|polish",
      "severity": "blocker|major|minor",
      "description": "<one sentence>",
      "fix_hint": "<concrete change to the MARP source>" }
  ]
}
```

`pass: true` means zero `blocker` and zero `major` issues. `minor` issues are reported but do not block.

`fix_hint` must be specific — name the CSS property, the element, and the value to change. "Make it smaller" is not a fix hint. "Reduce `.metric-card` font-size from 1.4em to 1.1em" is.
