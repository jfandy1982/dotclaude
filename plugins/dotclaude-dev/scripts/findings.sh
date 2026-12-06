#!/usr/bin/env bash
# The findings of the review angles of review-pr: check, merge and rank. Reads <pr-dir>/findings/<angle>.json, one file per angle.
#   findings.sh validate <pr-dir> [<worktree>]
#       prints {ok, problems, angles}: ok is true when every angle file has the shape of the contract (see references/findings-contract.json
#       and scripts/findings-validate.jq) and at least one angle file exists. With <worktree>, every file named in a finding must exist there.
#       The angle name is the file name without ".json"; each problem starts with it.
#   findings.sh merge <pr-dir> and findings.sh rank <pr-dir>: not built yet.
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

main() {
  local cmd=${1:-}
  [[ $# -gt 0 ]] && shift
  case $cmd in
    validate) [[ $# -ge 1 && $# -le 2 ]] || usage; cmd_validate "$@" ;;
    *) usage ;;
  esac
  return $?
}

main "$@"
