#!/usr/bin/env bash
# The findings of the review angles of review-pr: check, merge and rank. Reads <pr-dir>/findings/<angle>.json, one file per angle.
#   findings.sh validate <pr-dir> [<worktree>]
#       prints {ok, problems, angles}: ok is true when every angle file has the shape of the contract (see references/findings-contract.json
#       and scripts/findings-validate.jq) and at least one angle file exists. With <worktree>, every file named in a finding must exist there.
#       The angle name is the file name without ".json"; each problem starts with it.
#   findings.sh merge <pr-dir>
#       reads the validated angle files, merges findings that are the same by the rule in scripts/findings-merge.jq, writes
#       <pr-dir>/merged.json and prints the same JSON on one line.
#   findings.sh rank <pr-dir>
#       reads <pr-dir>/merged.json, <pr-dir>/body.txt (file risk) and <pr-dir>/pr.json, rates the urgency by scripts/findings-rank.jq,
#       writes <pr-dir>/ranked.json and prints the list of the review (scripts/findings-list.jq): urgency, severity, file risk, reviewers,
#       place and title of every finding, sorted. The merge danger text of the PR is never printed, only that the PR has one.
# validate exits 0 whatever it finds about the files: a bad file is a result the skill stops on, not an error. A wrong argument is a usage
# error (exit 2); a missing folder or an unreadable contract is exit 1 (see contract.sh).
# Portable to bash 3.2 and BSD tools (macOS): no GNU-only options.
set -u -o pipefail

SCRIPT="findings.sh"
SUBCOMMANDS='validate <pr-dir> [<worktree>] | merge <pr-dir> | rank <pr-dir>'
# shellcheck source=contract.sh
source "$(dirname "${BASH_SOURCE[0]}")/contract.sh"

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONTRACT="$HERE/../references/findings-contract.json"

# contract_categories: prints the category names as a JSON array
contract_categories() {
  jq -c '.categories | keys' "$CONTRACT" 2> /dev/null || die "findings-contract.json" "Cannot read $CONTRACT."
  return 0
}

cmd_validate() {
  local dir=$1 wt=${2:-} cats file angle out missing found=0
  local problems="" angles=""
  [[ -d $dir/findings ]] || die "findings" "Folder $dir/findings does not exist."
  cats=$(contract_categories) || exit $?
  for file in "$dir"/findings/*.json; do
    [[ -e $file ]] || continue
    found=1
    angle=$(basename "$file" .json)
    angles="$angles$angle"$'\n'
    if ! out=$(jq -c --arg a "$angle" --argjson cats "$cats" -f "$HERE/findings-validate.jq" "$file" 2> /dev/null); then
      problems="$problems$angle: the file is not valid JSON"$'\n'
      continue
    fi
    out=$(printf '%s' "$out" | jq -r '.[]')
    [[ -z $out ]] || problems="$problems$out"$'\n'
    if [[ -n $wt ]]; then
      missing=$(jq -r '.findings[]? | .file? | select(type == "string") | select(length > 0 and (startswith("/") | not) and (split("/") | any(. == "..") | not))' "$file" 2> /dev/null |
        while IFS= read -r path; do [[ -f $wt/$path ]] || printf '%s: the file %s is not in the worktree\n' "$angle" "$path"; done)
      [[ -z $missing ]] || problems="$problems$missing"$'\n'
    fi
  done
  [[ $found -eq 1 ]] || problems="no angle wrote a findings file"$'\n'
  jq -nc --argjson problems "$(printf '%s' "$problems" | jq -R -s 'split("\n") | map(select(length > 0))')" \
    --argjson angles "$(printf '%s' "$angles" | jq -R -s 'split("\n") | map(select(length > 0))')" \
    '{ok: ($problems | length == 0), problems: $problems, angles: $angles}'
  return 0
}

cmd_merge() {
  local dir=$1 file angle input="" merged
  [[ -d $dir/findings ]] || die "findings" "Folder $dir/findings does not exist."
  for file in "$dir"/findings/*.json; do
    [[ -e $file ]] || continue
    angle=$(basename "$file" .json)
    input="$input$(jq -c --arg a "$angle" '{angle: $a, notChecked: .notChecked, findings: .findings}' "$file" 2> /dev/null)"$'\n' ||
      die "$angle.json" "Cannot read $file."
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
    validate) [[ $# -ge 1 && $# -le 2 ]] || usage; cmd_validate "$@" ;;
    merge) [[ $# -eq 1 ]] || usage; cmd_merge "$@" ;;
    rank) [[ $# -eq 1 ]] || usage; cmd_rank "$@" ;;
    *) usage ;;
  esac
  return $?
}

main "$@"
