#!/usr/bin/env bash
set -euo pipefail
git fetch -q https://github.com/KristalTeam/Kristal.git main
NEW=$(git rev-parse FETCH_HEAD)
git merge-base --is-ancestor "$NEW" HEAD && { echo "Sin cambios en Kristal"; exit 0; }
git merge -q --no-commit --no-ff "$NEW" || true
git rm -rqf --ignore-unmatch .github/workflows
git checkout HEAD -- .github/workflows
if [ -n "$(git diff --name-only --diff-filter=U)" ]; then
    echo "CONFLICTO:"; git diff --name-only --diff-filter=U; exit 1
fi
git commit -qm "Actualizar Kristal a ${NEW:0:7}"
echo "Actualizado a ${NEW:0:7}"
