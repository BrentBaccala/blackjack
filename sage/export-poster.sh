#!/bin/sh
# Export an SVG from ace_diagram.sage for print:
#   <name>.pdf        vector PDF, one page the size of the SVG (headless Chromium)
#   <name>-<dpi>dpi.png  raster from that PDF (Ghostscript), default 600 dpi
#
# usage: export-poster.sh ace_strategy_S17.svg [dpi]
#
# Chromium, not ImageMagick: convert's internal SVG renderer rasterizes, and
# it is the one that got clipPath and rotated text wrong.  The PDF keeps the
# shapes and text as vectors, so it prints sharp at any poster size.
set -e
svg=$(readlink -f "$1")
dpi=${2:-600}
base=${svg%.svg}
chrome=$(ls -d "$HOME"/.cache/ms-playwright/chromium-*/chrome-linux*/chrome 2>/dev/null | sort | tail -1)
[ -x "$chrome" ] || { echo "no Playwright Chromium under ~/.cache/ms-playwright" >&2; exit 1; }
# page size = the SVG's width and height in px
w=$(sed -n 's/.*<svg[^>]* width="\([0-9.]*\)".*/\1/p' "$svg" | head -1)
h=$(sed -n 's/.*<svg[^>]* height="\([0-9.]*\)".*/\1/p' "$svg" | head -1)
tmp=$(mktemp -d "$HOME/tmp/export-poster.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp "$svg" "$tmp/image.svg"
cat > "$tmp/page.html" <<EOF
<!DOCTYPE html><html><head><style>
@page { size: ${w}px ${h}px; margin: 0 }
html, body { margin: 0; padding: 0 }
img { display: block; width: ${w}px; height: ${h}px }
</style></head><body><img src="image.svg"></body></html>
EOF
"$chrome" --headless --no-sandbox --disable-gpu --no-pdf-header-footer \
    --print-to-pdf="$base.pdf" "file://$tmp/page.html" 2>/dev/null
gs -q -dNOPAUSE -dBATCH -sDEVICE=png16m -r"$dpi" -dTextAlphaBits=4 -dGraphicsAlphaBits=4 \
   -sOutputFile="$base-${dpi}dpi.png" "$base.pdf"
echo "$base.pdf"
echo "$base-${dpi}dpi.png"
