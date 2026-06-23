#!/usr/bin/env bash
# render-slides.sh — export every slide of a MARP deck to PNG.
# Usage: render-slides.sh <input.md> [output_dir]
#
# Produces <output_dir>/slide.001.png, slide.002.png, ... at native 1280x720.
# Surfaces marp-cli warnings (missing fonts, broken images, etc.) to stderr so
# the orchestrating skill sees them.

set -euo pipefail

INPUT="${1:-presentation.md}"
OUTDIR="${2:-.slides_render}"

if [[ ! -f "$INPUT" ]]; then
  echo "render-slides: input file not found: $INPUT" >&2
  exit 2
fi

mkdir -p "$OUTDIR"

# --image-scale 1 keeps slides at their native 1280x720 — verification needs
# real overflow, not zoomed-in text.
#
# --allow-local-files is required for ./logo.png and similar relative paths.
#
# The trailing -o sets the *base* name; marp-cli appends `.NNN.png` per slide.
npx --yes @marp-team/marp-cli \
  "$INPUT" \
  --images png \
  --image-scale 1 \
  --allow-local-files \
  -o "$OUTDIR/slide.png" \
  2>&1 | tee "$OUTDIR/.marp-cli.log"

# Report what we got
COUNT=$(find "$OUTDIR" -maxdepth 1 -name 'slide.*.png' -type f | wc -l | tr -d ' ')
echo "render-slides: exported $COUNT PNG(s) to $OUTDIR/" >&2
