#!/bin/zsh

set -euo pipefail

usage() {
    echo "Usage: $0 input.musicxml output.musicxml" >&2
    exit 1
}

[[ $# -eq 2 ]] || usage

input="$1"
output="$2"

[[ -f "$input" ]] || { echo "Error: input file '$input' not found" >&2; exit 1; }

command -v xmlstarlet >/dev/null 2>&1 || {
    echo "Error: xmlstarlet is required (brew install xmlstarlet)" >&2
    exit 1
}

# from => to
declare -A FRET_MAP=(
    [0]=0   [1]=1   [2]=3   [3]=4   [4]=6   [5]=7   [6]=8   [7]=10
    [8]=11  [9]=13  [10]=14 [11]=15 [12]=17 [13]=18 [14]=20 [15]=21
    [16]=22 [17]=23
)

BEND_ALTER_TRIGGER="0.5"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

cp "$input" "$tmp"

if command -v xmllint >/dev/null 2>&1; then
    xmllint --noout --nonet "$tmp" || { echo "Error: input is not well-formed XML" >&2; exit 1; }
fi

# change sheet title
title="$(xmlstarlet sel -t -v "//work-title" "$tmp" 2>/dev/null)"
title="$(echo -n "$title" | tr -d '[:space:]')"
xmlstarlet ed -L \
   -u "//work-title" -v "$title (23 frets)" \
   "$tmp" 2>/dev/null
xmlstarlet ed -L \
	-u "(//credit-words)[1]" -v "$title (23 frets)" \
   "$tmp" 2>/dev/null

count=$(xmlstarlet sel -t -v "count(//technical[fret])" "$tmp" 2>/dev/null)

remapped=0
bent=0
unmapped=0

for ((i = 1; i <= count; i++)); do
    base="(//technical[fret])[${i}]"

    fret_val="$(xmlstarlet sel -t -v "${base}/fret" "$tmp" 2>/dev/null)"
    fret_val="$(echo -n "$fret_val" | tr -d '[:space:]')"

    [[ -z "$fret_val" ]] && continue

    if [[ -v FRET_MAP["$fret_val"] ]]; then
        new_val="${FRET_MAP[$fret_val]}"
    else
        echo "  Warning: fret value ${fret_val} not in mapping table, left as-is" >&2
        new_val="$fret_val"
        unmapped=$((unmapped + 1))
    fi

    bend_alter="$(xmlstarlet sel -t -v "${base}/bend/bend-alter" "$tmp" 2>/dev/null)" || true
    bend_alter="$(echo -n "$bend_alter" | tr -d '[:space:]')"

    has_trigger_bend=false
    if [[ "$bend_alter" == "$BEND_ALTER_TRIGGER" ]]; then
        new_val=$((new_val + 1))
        has_trigger_bend=true
        bent=$((bent + 1))
    fi

    if $has_trigger_bend; then
        xmlstarlet ed -L \
            -u "${base}/fret" -v "$new_val" \
            -d "${base}/bend" \
            "$tmp" 2>/dev/null
    else
        xmlstarlet ed -L \
            -u "${base}/fret" -v "$new_val" \
            "$tmp" 2>/dev/null
    fi

    remapped=$((remapped + 1))
done

mv "$tmp" "$output"
trap - EXIT

echo "Processed ${remapped} <fret> element(s)."
echo "  ${bent} had a <bend><bend-alter>${BEND_ALTER_TRIGGER}</bend-alter> (bend removed, +1 applied)."
[[ "$unmapped" -gt 0 ]] && echo "  ${unmapped} had a fret value outside the mapping table (left unchanged)."
echo "Wrote: $output"



