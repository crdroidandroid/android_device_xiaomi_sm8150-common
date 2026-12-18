#!/bin/bash
#
# Report upstream files that changed since they were copied into charger/.
#   check-upstream.sh [tree top]   (default: the tree this file is in)
# Exit status 0 always: this only reports.

here="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
top="${1:-$(cd "$here/../../../.." && pwd)}"
list="$here/upstream-copies.txt"
changed=0

while read -r copy project file blob; do
    case "$copy" in ''|'#'*) continue ;; esac
    if [ ! -f "$top/$project/$file" ]; then
        echo "   charger/$copy: upstream $project/$file is gone"
        changed=$((changed + 1))
        continue
    fi
    now=$(git -C "$top/$project" hash-object "$file")
    [ "$now" = "$blob" ] && continue
    echo "   charger/$copy: $project/$file changed upstream"
    echo "      git -C $project diff $blob $now"
    changed=$((changed + 1))
done < "$list"

if [ "$changed" -eq 0 ]; then
    echo ">> charger/ copies: upstream unchanged"
else
    echo ">> charger/ copies: $changed upstream file(s) changed; port them and update charger/upstream-copies.txt"
fi
exit 0
