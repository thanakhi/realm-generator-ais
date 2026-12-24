#!/usr/bin/env bash
# Opens an issue assigned to the repository owner, unless an open issue with
# the same title already exists.
#
# Usage: open_issue.sh <title> <body>
# Needs GH_TOKEN, GITHUB_REPOSITORY and GITHUB_REPOSITORY_OWNER, as in a
# workflow run.
set -euo pipefail

title="$1"
body="$2"

existing="$(
  gh issue list --repo "$GITHUB_REPOSITORY" --state open --limit 200 \
    --json number,title \
    | jq -r --arg t "$title" '.[] | select(.title == $t) | .number' \
    | head -n 1
)"
if [ -n "$existing" ]; then
  echo "Already open as #$existing: $title"
  exit 0
fi

gh issue create --repo "$GITHUB_REPOSITORY" --title "$title" --body "$body" \
  --assignee "$GITHUB_REPOSITORY_OWNER"
