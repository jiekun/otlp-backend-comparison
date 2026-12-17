#!/usr/bin/env bash
# Clone every project in repos.txt. Existing folders are left untouched.
#   scripts/clone-repos.sh            check out the pinned commits
#   scripts/clone-repos.sh --latest   stay on each default branch
set -euo pipefail
cd "$(dirname "$0")/.."

latest=false
case "${1:-}" in
  "") ;;
  --latest) latest=true ;;
  *) echo "usage: $0 [--latest]" >&2; exit 2 ;;
esac

while read -r path url commit; do
  case "$path" in ""|\#*) continue ;; esac
  if [ -e "$path" ]; then
    echo "skip   $path (already exists)"
    continue
  fi
  echo "clone  $path"
  git clone --quiet "$url" "$path" </dev/null
  if [ "$latest" = false ]; then
    git -C "$path" checkout --quiet --detach "$commit"
  fi
done < repos.txt
