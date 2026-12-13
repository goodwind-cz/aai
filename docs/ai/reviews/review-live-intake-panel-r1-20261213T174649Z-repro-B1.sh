#!/usr/bin/env bash
# Repro for code review B1 (live-intake-panel r1): the new intake items are rendered into
# <div id="intake-queue-body"> INSIDE <section id="waiting">, but the page's own stylesheet
# (.aai/scripts/lib/live-control.css, linked by the classic page as /project-panel.css) hides the
# whole section with
#   #waiting:has(#intake-body:empty + #waiting-body[data-empty]) { display: none; }
# whenever no project decision (#intake-body empty) and no parked question (render() sets
# data-empty on #waiting-body when d.waiting is null) is shown. In that state -- the ordinary one
# for an intake PR waiting to merge -- every intake item and every gh note is invisible.
# The markup is taken verbatim from aai-live-serve.mjs and the rule from the real stylesheet; a
# headless Chrome computes the styles. Nothing is served, no port is opened, no network is used.
# Usage: bash <this file> [<repo root holding .aai/>] [<chrome binary>]  -- exits 1 when the defect is present.
set -euo pipefail
SRC="${1:-$(git -C "$(dirname "$0")" rev-parse --show-toplevel)}"
CHROME="${2:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
[[ -n "$SRC" && "$SRC" == /* && -f "$SRC/.aai/scripts/aai-live-serve.mjs" ]] || { echo "bad source root: $SRC" >&2; exit 2; }
[[ -x "$CHROME" ]] || { echo "no chrome at $CHROME" >&2; exit 2; }
FX="$(mktemp -d "${TMPDIR:-/tmp}/rev-live-b1.XXXXXX")"
[[ -n "$FX" && "$FX" == /* ]] || exit 2
trap 'rm -rf "${FX:?}"' EXIT
cp "$SRC/.aai/scripts/lib/live-control.css" "$FX/project-panel.css"
section="$(grep -m1 -o '<section id="waiting">.*</section>' "$SRC/.aai/scripts/aai-live-serve.mjs")"
inline="$(grep -m1 -F '#intake-body:not(:empty) + #waiting-body[data-empty]' "$SRC/.aai/scripts/aai-live-serve.mjs")"
cat > "$FX/page.html" <<HTML
<!doctype html><html><head><style>$inline</style><link rel="stylesheet" href="project-panel.css"></head><body>
$section
<pre id="out">pending</pre>
<script>
// The state render() leaves when nothing is parked and no project decision is open, while one
// intake PR waits to merge (the line render() runs: w.setAttribute('data-empty','') when !d.waiting).
const w = document.getElementById('waiting-body'); w.setAttribute('data-empty', ''); w.textContent = 'Nothing waits on you.';
document.getElementById('intake-queue-body').innerHTML = '<div class="card wait"><b>Intake pull requests waiting to merge</b><ul><li><a id="pr" href="https://example.invalid/pull/41">#41 waiting-one</a></li></ul></div>';
const sec = getComputedStyle(document.getElementById('waiting')).display;
const link = document.getElementById('pr').getClientRects().length;
document.getElementById('out').textContent = 'waiting.display=' + sec + ' pr_link_rects=' + link;
</script></body></html>
HTML
out="$("$CHROME" --headless=new --disable-gpu --no-first-run --no-default-browser-check --user-data-dir="$FX/profile" --dump-dom "file://$FX/page.html" 2>/dev/null | grep -o 'waiting.display=[a-z]* pr_link_rects=[0-9]*' || true)"
echo "computed: ${out:-<no result>}"
[[ -n "$out" ]] || { echo "could not compute styles" >&2; exit 2; }
if [[ "$out" == *"waiting.display=none"* || "$out" == *"pr_link_rects=0"* ]]; then
  echo "DEFECT B1 present: the intake items are rendered but the whole 'Waits on you' section is display:none"
  exit 1
fi
echo "B1 not reproduced"
