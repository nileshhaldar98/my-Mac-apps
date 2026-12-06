#!/bin/bash
# publish-release.sh <tag> <title> <CHANGELOG.md> <version> <file>...
# Creates a GitHub release for a NEW version only. Release notes = that version's
# "## <version>" section of the changelog. If the tag already exists, it does nothing
# (bump the version to publish again). Needs GH_TOKEN.
set -euo pipefail
TAG="$1"; TITLE="$2"; LOG="$3"; VERSION="$4"; shift 4
if gh release view "$TAG" >/dev/null 2>&1; then
  echo "Release $TAG already exists. Bump the version to publish a new one."
  exit 0
fi
NOTES="${RUNNER_TEMP:-/tmp}/notes-$TAG.md"
if [ -f "$LOG" ]; then
  awk -v v="$VERSION" '$0 ~ "^## \\[?"v"\\]?( |$)" {on=1; next} /^## / {on=0} on' "$LOG" > "$NOTES"
fi
[ -s "$NOTES" ] || echo "$TITLE" > "$NOTES"
gh release create "$TAG" "$@" --title "$TITLE" --notes-file "$NOTES" --target "${GITHUB_SHA:-main}"
echo "✓ Published $TITLE"
