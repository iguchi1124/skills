#!/usr/bin/env bash
# Link the skills in this plugin into the local agent skill directories.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ./install.sh [--uninstall]

Symlinks every skills/<name>/ that contains a SKILL.md into each skill
directory, so edits in this repository take effect without reinstalling.
Links to skills that no longer exist here are removed.

  --uninstall   Remove every link that points into this repository.

Environment:
  SKILL_DIRS    Colon-separated skill directories to install into.
                Default: ~/.claude/skills:~/.agents/skills

Existing entries that this repository does not manage are never replaced.
EOF
}

mode=install
case "${1:-}" in
  "") ;;
  --uninstall) mode=uninstall ;;
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
src="$root/skills"

IFS=: read -r -a targets <<<"${SKILL_DIRS:-$HOME/.claude/skills:$HOME/.agents/skills}"

status=0
for target in "${targets[@]}"; do
  # Drop links into this repository: all of them on uninstall, stale ones otherwise.
  for link in "$target"/*; do
    [ -L "$link" ] || continue
    dest="$(readlink "$link")"
    case "$dest" in
      "$src"/*) ;;
      *) continue ;;
    esac
    if [ "$mode" = uninstall ] || [ ! -f "$dest/SKILL.md" ]; then
      rm "$link"
      echo "removed $link"
    fi
  done

  [ "$mode" = install ] || continue

  mkdir -p "$target"
  for skill in "$src"/*/; do
    skill="${skill%/}"
    [ -f "$skill/SKILL.md" ] || continue
    link="$target/${skill##*/}"
    if [ -L "$link" ] && [ "$(readlink "$link")" = "$skill" ]; then
      echo "ok      $link"
    elif [ -e "$link" ] || [ -L "$link" ]; then
      echo "skipped $link: already exists and is not managed by this repository" >&2
      status=1
    else
      ln -s "$skill" "$link"
      echo "linked  $link"
    fi
  done
done

exit "$status"
