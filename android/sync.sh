#!/usr/bin/env bash
# Trae los cambios nuevos de KristalTeam/Kristal y los fusiona con los nuestros.
# No toca .github, así nuestro workflow no se sobrescribe.
set -euo pipefail
UPSTREAM=${UPSTREAM:-https://github.com/KristalTeam/Kristal.git}
git fetch -q "$UPSTREAM" main
NEW=$(git rev-parse FETCH_HEAD)
OLD=$(cat android/upstream.txt)
[ "$NEW" = "$OLD" ] && { echo "Sin cambios en Kristal"; exit 0; }
if ! git diff --quiet "$OLD" "$NEW" -- . ':(exclude).github'; then
    if ! git diff --binary --full-index "$OLD" "$NEW" -- . ':(exclude).github' | git apply --3way --index; then
        echo "CONFLICTO al fusionar $NEW:"
        git diff --name-only --diff-filter=U
        exit 1
    fi
fi
echo "$NEW" > android/upstream.txt
git add android/upstream.txt
git commit -qm "Actualizar Kristal a ${NEW:0:7}"
echo "Actualizado a ${NEW:0:7}"
