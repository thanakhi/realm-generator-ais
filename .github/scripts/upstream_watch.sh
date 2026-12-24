#!/usr/bin/env bash
# Compares upstream with .github/upstream-baseline.json and prints one line
# per difference. A lookup that fails exits non-zero, so the run turns red
# instead of reporting "no change".
#
# Usage: upstream_watch.sh [--open-issues]
#   --open-issues  also open one issue per difference (needs the environment
#                  of a workflow run; see open_issue.sh).
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
baseline="$root/.github/upstream-baseline.json"
open_issues=false
[ "${1:-}" = "--open-issues" ] && open_issues=true

findings=()

# pub.dev: a new release of a tracked package.
while IFS=$'\t' read -r pkg want; do
  got="$(curl -fsS "https://pub.dev/api/packages/$pkg" | jq -r '.latest.version')"
  if [ "$got" != "$want" ]; then
    findings+=("pub.dev: $pkg $got is published (baseline $want)")
  fi
done < <(jq -r '.pub_dev | to_entries[] | [.key, .value] | @tsv' "$baseline")

# analyzer: a major version outside the range this fork allows.
upper="$(sed -nE 's/^[[:space:]]*analyzer:.*<([0-9]+)\.0\.0.*/\1/p' "$root/pubspec.yaml")"
if [ -z "$upper" ]; then
  echo "cannot read the analyzer upper bound from pubspec.yaml" >&2
  exit 1
fi
latest="$(curl -fsS https://pub.dev/api/packages/analyzer | jq -r '.latest.version')"
if [ "${latest%%.*}" -ge "$upper" ]; then
  findings+=("analyzer ${latest%%.*} is released; this fork allows <$upper.0.0")
fi

# The community fork: a tag, a release, or a version change on its branch.
repo="$(jq -r '.community_fork.repo' "$baseline")"
branch="$(jq -r '.community_fork.branch' "$baseline")"
for kind in tags releases; do
  want="$(jq -r --arg k "$kind" '.community_fork[$k]' "$baseline")"
  got="$(gh api "repos/$repo/$kind?per_page=100" --jq length)"
  if [ "$got" != "$want" ]; then
    findings+=("$repo: $got $kind (baseline $want)")
  fi
done
while IFS=$'\t' read -r pkg want; do
  got="$(
    gh api "repos/$repo/contents/packages/$pkg/pubspec.yaml?ref=$branch" --jq .content \
      | base64 -d \
      | sed -nE 's/^version:[[:space:]]*//p'
  )"
  if [ "$got" != "$want" ]; then
    findings+=("$repo@$branch: $pkg version is ${got:-unreadable} (baseline $want)")
  fi
done < <(jq -r '.community_fork.versions | to_entries[] | [.key, .value] | @tsv' "$baseline")

if [ "${#findings[@]}" -eq 0 ]; then
  echo "No change from the baseline."
  exit 0
fi

printf '%s\n' "${findings[@]}"

if $open_issues; then
  for finding in "${findings[@]}"; do
    "$root/.github/scripts/open_issue.sh" "Upstream watch: $finding" \
      "The weekly check found a difference from \`.github/upstream-baseline.json\`:

> $finding

See \"Weekly check\" in README.md for what each finding means. After acting on it, update the baseline file and close this issue.

Run: ${RUN_URL:-n/a}"
  done
fi
