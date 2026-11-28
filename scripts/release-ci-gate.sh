#!/usr/bin/env bash
# Release gate: every named workflow must have completed successfully for the
# commit being released. Run by the Release workflow before it bumps anything.
# Usage:
#   scripts/release-ci-gate.sh SHA WORKFLOW_FILE...
#   scripts/release-ci-gate.sh "$(git rev-parse HEAD)" ci.yml install.yml
#
# Needs gh (GH_TOKEN with actions: read), GITHUB_REPOSITORY (owner/name) and the
# git history (fetch-depth: 0).
#
# A run counts when it is a push or workflow_dispatch run on master for that
# exact commit; pull_request runs test a merge ref, not the commit, and do not
# count. Any successful run of the commit is enough (a later failed re-run of
# the same code does not undo it).
#
# paths-ignore: a workflow does not run on a push that only touches its ignored
# paths (website/**, ...). When SHA has no run, the gate walks back along the
# first-parent history to the nearest commit that has one, and accepts that run
# only if it succeeded and every file changed between that commit and SHA is
# ignored by this workflow's push trigger (read from .github/workflows/FILE).
# Release commits in between are skipped (see changed_since). A change to
# anything else without a run of its own (a [skip ci] commit, a cancelled push)
# fails the gate. Patterns ending in /** match by prefix, the others as bash
# globs.
set -euo pipefail

SHA="${1:-}"
shift || true
if [[ ! "$SHA" =~ ^[0-9a-f]{40}$ ]] || [[ $# -eq 0 ]]; then
  echo "Usage: $0 SHA WORKFLOW_FILE..." >&2
  exit 2
fi
REPO="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY (owner/name) is required}"
BRANCH="${GATE_BRANCH:-master}"
MAX_WALK="${GATE_MAX_WALK:-50}"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

err() { echo "::error::$*" >&2; }

# paths-ignore of the workflow's push trigger, one pattern per line. Reads the
# "on: push: paths-ignore:" list of our own workflow files (block style, as they
# are written). Nothing found = nothing ignored, so the gate stays strict.
push_paths_ignore() {
  awk '
    /^on:/                           { in_on = 1; next }
    in_on && /^[^[:space:]#]/        { in_on = 0; in_push = 0; in_list = 0 }
    in_on && /^  push:/              { in_push = 1; next }
    in_push && /^  [^[:space:]]/     { in_push = 0; in_list = 0 }
    in_push && /^    paths-ignore:/  { in_list = 1; next }
    in_list && /^    [^[:space:]-]/  { in_list = 0 }
    in_push && in_list && /^      - / {
      p = $0
      sub(/^      - */, "", p); sub(/[[:space:]]+#.*$/, "", p)
      gsub(/^["\047]|["\047]$/, "", p)
      print p
    }
  ' ".github/workflows/$1"
}

ignored() {
  local file=$1 pat
  shift
  for pat in "$@"; do
    if [[ "$pat" == */\*\* ]]; then
      [[ "$file" == "${pat%\*\*}"* ]] && return 0
    else
      # shellcheck disable=SC2053  # pattern match on purpose
      [[ "$file" == $pat ]] && return 0
    fi
  done
  return 1
}

# Runs of WORKFLOW for COMMIT on BRANCH (push / workflow_dispatch), newest
# first: "status<TAB>conclusion<TAB>url" per line.
runs_for() {
  gh api "repos/${REPO}/actions/workflows/$1/runs?head_sha=$2&branch=${BRANCH}&per_page=50" \
    --jq '.workflow_runs
          | map(select(.event == "push" or .event == "workflow_dispatch"))
          | sort_by(.created_at) | reverse | .[]
          | [.status, (.conclusion // "none"), .html_url] | @tsv'
}

# Files changed by the first-parent commits after BASE up to SHA (a merge counts
# with its whole diff against the first parent). Release commits
# ("chore(release): vX.Y.Z", pushed with [skip ci]) are left out: they only hold
# the version copies and the CHANGELOG section the Release workflow wrote.
changed_since() {
  git log --first-parent -m --name-only --format= \
    --invert-grep -E --grep='^chore\(release\): v[0-9]+\.[0-9]+\.[0-9]+$' \
    "$1..$SHA" | sort -u
}

failed=0

# check_workflow FILE: 0 when it passed for SHA (directly or through ignored paths)
check_workflow() {
  local wf=$1 commit runs ok state conclusion url changed f outside=() n=0
  local -a ignore=()
  mapfile -t ignore < <(push_paths_ignore "$wf")

  while read -r commit; do
    n=$((n + 1))
    runs=$(runs_for "$wf" "$commit") || { err "$wf: GitHub API request failed"; return 1; }
    [[ -n "$runs" ]] || continue

    ok=0
    while IFS=$'\t' read -r state conclusion url; do
      if [[ "$state" == completed && "$conclusion" == success ]]; then ok=1; break; fi
    done <<<"$runs"
    IFS=$'\t' read -r state conclusion url <<<"$(head -n1 <<<"$runs")"

    if [[ "$commit" != "$SHA" ]]; then
      changed=$(changed_since "$commit")
      while IFS= read -r f; do
        [[ -z "$f" ]] && continue
        ignored "$f" ${ignore[@]+"${ignore[@]}"} || outside+=("$f")
      done <<<"$changed"
      if [[ ${#outside[@]} -gt 0 ]]; then
        err "$wf has no run for ${SHA:0:12}; the nearest run is for ${commit:0:12}, and files changed since then are not in its paths-ignore: ${outside[*]:0:10}. Run $wf on master (Actions → Run workflow) and wait for it."
        return 1
      fi
    fi

    if [[ "$ok" -eq 1 ]]; then
      if [[ "$commit" == "$SHA" ]]; then
        echo "OK: $wf succeeded for ${SHA:0:12}"
      else
        echo "OK: $wf succeeded for ${commit:0:12}; the commits up to ${SHA:0:12} only change paths it ignores (${ignore[*]}) or are release commits"
      fi
      return 0
    fi
    if [[ "$state" != completed ]]; then
      err "$wf is still running (${state}) for ${commit:0:12}: $url. Wait for it to finish, then run Release again."
    else
      err "$wf did not succeed (${conclusion}) for ${commit:0:12}: $url. Fix it or re-run it, then run Release again."
    fi
    return 1
  done < <(git rev-list --first-parent --max-count="$MAX_WALK" "$SHA")

  err "$wf has no run for ${SHA:0:12} or its last $((n - 1)) first-parent ancestors on ${BRANCH}. Run $wf on master (Actions → Run workflow) and wait for it."
  return 1
}

for wf in "$@"; do
  if [[ ! -f ".github/workflows/$wf" ]]; then
    err "no such workflow file: .github/workflows/$wf"
    failed=1
    continue
  fi
  check_workflow "$wf" || failed=1
done

if [[ "$failed" -ne 0 ]]; then
  echo "Release blocked: the workflows above must pass for ${SHA} first (or run Release with skip_ci_check for an emergency)." >&2
  exit 1
fi
echo "All required workflows passed for ${SHA:0:12}."
