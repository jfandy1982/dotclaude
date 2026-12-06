#!/usr/bin/env bash
# The findings of the review angles of review-pr: merge and rank. Reads <pr-dir>/findings/<angle>.json, one file per angle.
#   findings.sh merge <pr-dir> [<worktree>]
#       checks every angle file against the shape of references/findings-contract.json (scripts/findings-check.jq), leaves out what is not
#       valid (a file that is not JSON, or one finding with a bad field; with <worktree> also a finding whose file is not there) and
#       merges the findings that are the same by the rule in scripts/findings-merge.jq. Writes <pr-dir>/merged.json and prints the same
#       JSON on one line: {angles, notChecked, warnings, findings}. Each warning names what was left out and why.
#   findings.sh rank <pr-dir>
#       reads <pr-dir>/merged.json, <pr-dir>/body.txt (file risk) and <pr-dir>/pr.json, rates the urgency by scripts/findings-rank.jq,
#       writes <pr-dir>/ranked.json and prints the list of the review (scripts/findings-list.jq): urgency, severity, file risk, reviewers,
#       place and title of every finding, sorted, then what was not checked and what was left out. The merge danger text of the PR is
#       never printed, only that the PR has one.
# Only hard errors follow the contract in contract.sh: a wrong argument is a usage error (exit 2); a missing folder, an unreadable
# contract or merged.json, a failed write is exit 1. A bad angle file or finding is no error: it is left out and named in the warnings.
# Portable to bash 3.2 and BSD tools (macOS): no GNU-only options.
set -u -o pipefail

SCRIPT="findings.sh"
SUBCOMMANDS='merge <pr-dir> [<worktree>] | rank <pr-dir>'
# shellcheck source=contract.sh
source "$(dirname "${BASH_SOURCE[0]}")/contract.sh"

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONTRACT="$HERE/../references/findings-contract.json"

# contract_categories: prints the category names as a JSON array
contract_categories() {
  jq -c '.categories | keys' "$CONTRACT" 2> /dev/null || die "findings-contract.json" "Cannot read $CONTRACT."
  return 0
}

# missing_files <worktree> <parsed-angle-file>: prints the file names of the findings that are not in the worktree, as a JSON array
missing_files() {
  local wt=$1 parsed=$2
  printf '%s' "$parsed" | jq -r '.findings? | arrays | .[] | .file? | strings' 2> /dev/null |
    while IFS= read -r path; do
      [[ -f $wt/$path ]] || printf '%s\n' "$path"
    done | jq -R -s -c 'split("\n") | map(select(length > 0))'
  return 0
}

cmd_merge() {
  local dir=$1 wt=${2:-} cats file angle parsed missing obj input="" merged
  [[ -d $dir/findings ]] || die "findings" "Folder $dir/findings does not exist."
  [[ -z $wt || -d $wt ]] || die "worktree" "Folder $wt does not exist."
  cats=$(contract_categories) || exit $?
  for file in "$dir"/findings/*.json; do
    [[ -e $file ]] || continue
    angle=$(basename "$file" .json)
    if parsed=$(jq -c . "$file" 2> /dev/null); then
      missing="[]"
      [[ -z $wt ]] || missing=$(missing_files "$wt" "$parsed")
      obj=$(printf '%s' "$parsed" | jq -c --arg a "$angle" --argjson cats "$cats" --argjson missing "$missing" -f "$HERE/findings-check.jq") ||
        die "$angle.json" "Cannot check $file."
    else
      obj=$(jq -nc --arg a "$angle" '{angle: $a, notChecked: "", findings: [], warnings: ["Skipped \($a): the file is not valid JSON"]}')
    fi
    input="$input$obj"$'\n'
  done
  merged=$(printf '%s' "$input" | jq -c -s -f "$HERE/findings-merge.jq" 2> /dev/null) || die "merged.json" "Cannot merge the findings in $dir/findings."
  write_file "$dir" merged.json "$merged"
  printf '%s\n' "$merged"
  return 0
}

cmd_rank() {
  local dir=$1 body ranked
  [[ -f $dir/merged.json ]] || die "merged.json" "Folder $dir has no merged.json. Run merge first."
  [[ -f $dir/body.txt && -f $dir/pr.json ]] || die "pr.json" "Folder $dir lacks pr.json or body.txt."
  body=$(jq -Rs -f "$HERE/pr-body-parse.jq" "$dir/body.txt" 2> /dev/null) || die "body.txt" "The body of the PR could not be read."
  ranked=$(jq -c --argjson body "$body" --slurpfile contract "$CONTRACT" --slurpfile pr "$dir/pr.json" \
    -f "$HERE/findings-rank.jq" "$dir/merged.json" 2> /dev/null) || die "ranked.json" "Cannot rank the findings in $dir/merged.json."
  write_file "$dir" ranked.json "$ranked"
  printf '%s\n' "$ranked" | jq -r -f "$HERE/findings-list.jq" || die "list" "Cannot print the list."
  return 0
}

main() {
  local cmd=${1:-}
  [[ $# -gt 0 ]] && shift
  case $cmd in
    merge) [[ $# -ge 1 && $# -le 2 ]] || usage; cmd_merge "$@" ;;
    rank) [[ $# -eq 1 ]] || usage; cmd_rank "$@" ;;
    *) usage ;;
  esac
  return $?
}

main "$@"
