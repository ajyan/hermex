#!/bin/bash
# Renders the book's pictures and light positions into HermesMobile/Resources/BookArt.
# Usage: scripts/book-art/export.sh [folder for the lossless PNGs]
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
art="$here/../../HermesMobile/Resources/BookArt"
chrome="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
quality="${QUALITY:-88}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
png="${1:-$work/png}"
mkdir -p "$png" "$art"

render() { # job; each has its own Chrome profile, so that several can run at once
    "$chrome" --headless=new --disable-gpu --no-first-run --user-data-dir="$work/profile-$1" \
        --dump-dom "file://$here/export.html?$1" 2>/dev/null |
        sed -n 's/.*<pre id="out">\([^<]*\)<\/pre>.*/\1/p'
    rm -rf "$work/profile-$1"
}

picture() { # name
    render "$1" | sed 's/^data:image\/png;base64,//' | base64 -D > "$png/$1.png"
    sips -s format heic -s formatOptions "$quality" "$png/$1.png" --out "$art/$1.heic" >/dev/null
    echo "$1"
}

# Set ONLY to a few names, such as "room-day room-night", to make just those.
names=(room-day room-night)
for keepsake in star book flower globe heart moon; do
    names+=("keepsake-$keepsake-day" "keepsake-$keepsake-night" "keepsake-${keepsake}2-day" "keepsake-${keepsake}2-night")
done
names+=(dusting-wide dusting-tree dusting-yard dusting-far)
for scene in wide far tree door yard; do
    for land in winterBare winterSnow spring summer autumn; do
        names+=("$scene-$land-day" "$scene-$land-night")
    done
done

[ -z "${ONLY:-}" ] || read -ra names <<< "$ONLY"
export -f render picture
export here art chrome quality work png
printf '%s\n' "${names[@]}" | xargs -P "${JOBS:-4}" -I{} bash -euo pipefail -c 'picture "$1"' _ {}
render spots > "$work/lanterns.json"
if ! grep -q '"lanterns":\[\[' "$work/lanterns.json"; then
    echo "Chrome returned no light positions; lanterns.json was left as it was." >&2
    exit 1
fi
mv "$work/lanterns.json" "$art/lanterns.json"
du -sh "$art"
