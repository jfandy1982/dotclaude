#!/usr/bin/env bash
# GitHub calls of create-pr behind one error contract (contract.sh).
# Host and repository URL come from <pr-dir>/preflight.json (written by preflight.sh, which also reads the repository).
#   pr-create.sh labels <pr-dir>
#       gh label list (limit 50: the target repos have about 25 labels, raise it if a repo exceeds 50);
#       writes <pr-dir>/labels.json (the labels that may be chosen: the printed ones), prints {mode, labels}:
#       "taxonomy" with the labels prefixed type: or aspect:, or "fallback" with all labels when there are none
#   pr-create.sh check-labels <pr-dir>
#       reads the label names (one per line) from <pr-dir>/labels.txt and prints {unknown, noType, conflicts}:
#       unknown: the names that <pr-dir>/labels.json does not have;
#       noType: true when labels.json is a taxonomy (has type: or aspect: labels) and no known selected label starts with "type:";
#       conflicts: the other known type: labels (each once) when "type: deployment" is selected too, else [].
#       noType and conflicts look at the known names only. A label name is never typed into a command: GitHub allows any character in it.
#   pr-create.sh create <pr-dir> <yes|no>
#       reads <pr-dir>/title.txt, <pr-dir>/body.txt and the labels from <pr-dir>/labels.txt (none when the file is
#       missing or empty; a name that labels.json does not have stops the run), runs gh pr create (yes = draft),
#       prints the PR URL
# Portable to bash 3.2 and BSD tools (macOS): no GNU-only options.
set -u -o pipefail

SCRIPT="pr-create.sh"
SUBCOMMANDS='labels|check-labels|create'
# shellcheck source=contract.sh
source "$(dirname "${BASH_SOURCE[0]}")/contract.sh"

cmd_labels() {
  local dir=$1 result chosen
  load_preflight "$dir"
  run_gh "labels of $REPO_URL" label list --repo "$REPO_URL" --json name,description --limit 50
  result=$(printf '%s' "$OUT" | jq -c '
    [.[] | select(.name | startswith("type:") or startswith("aspect:"))] as $taxonomy
    | if ($taxonomy | length) > 0 then {mode: "taxonomy", labels: $taxonomy} else {mode: "fallback", labels: .} end' 2> /dev/null) ||
    die "labels of $REPO_URL" "Cannot read the labels returned by gh."
  chosen=$(printf '%s' "$result" | jq -c '.labels' 2> /dev/null) || die "labels of $REPO_URL" "Cannot read the labels returned by gh."
  write_file "$dir" labels.json "$chosen"
  printf '%s\n' "$result"
  return 0
}

# unknown_labels <dir>: prints the names in <dir>/labels.txt that <dir>/labels.json lacks, as a JSON array
unknown_labels() {
  local dir=$1
  [[ -f $dir/labels.json ]] || die "labels.json" "Folder $dir has no labels.json. Run pr-create.sh labels first."
  jq -Rnc --slurpfile all "$dir/labels.json" \
    '[inputs | sub("\r$"; "") | select(length > 0)] | map(select(. as $name | ($all[0] | any(.name == $name)) | not))' "$dir/labels.txt" 2> /dev/null ||
    die "labels" "Cannot read the labels in $dir/labels.txt or $dir/labels.json."
  return 0
}

cmd_check_labels() {
  local dir=$1 unknown
  [[ -f $dir/labels.txt ]] || die "labels.txt" "Folder $dir has no labels.txt. Write the labels first."
  unknown=$(unknown_labels "$dir") || exit $?
  jq -Rnc --slurpfile all "$dir/labels.json" --argjson unknown "$unknown" '
    ([inputs | sub("\r$"; "") | select(length > 0)] - $unknown | map(select(startswith("type:")))) as $types
    | {unknown: $unknown,
       noType: (($all[0] | any(.name | startswith("type:") or startswith("aspect:"))) and ($types | length) == 0),
       conflicts: (if any($types[]; . == "type: deployment") then ([$types[] | select(. != "type: deployment")] | unique) else [] end)}' "$dir/labels.txt" 2> /dev/null ||
    die "labels" "Cannot read the labels in $dir/labels.txt or $dir/labels.json."
  return 0
}

cmd_create() {
  local dir=$1 draft=$2 title label unknown
  local -a args
  [[ $draft == yes || $draft == no ]] || usage
  load_preflight "$dir"
  VERB=create
  [[ -f $dir/title.txt ]] || die "title" "Folder $dir has no title.txt. Write the title first."
  [[ -f $dir/body.txt ]] || die "body" "Folder $dir has no body.txt. Write the body first."
  title=$(cat "$dir/title.txt")
  [[ -n $title ]] || die "title" "The title in $dir/title.txt is empty."
  args=(pr create --repo "$REPO_URL" --assignee @me --title "$title" --body-file "$dir/body.txt")
  [[ $draft == no ]] || args+=(--draft)
  if [[ -s $dir/labels.txt ]]; then
    unknown=$(unknown_labels "$dir") || exit $?
    [[ $unknown == '[]' ]] || die "labels" "These labels are not in $dir/labels.json: $unknown. Correct the labels first."
    while IFS= read -r label; do
      label=${label%$'\r'}
      [[ -z $label ]] || args+=(--label "$label")
    done < "$dir/labels.txt"
  fi
  run_gh "the PR" "${args[@]}"
  printf '%s\n' "$OUT"
  return 0
}

main() {
  local cmd=${1:-}
  [[ $# -gt 0 ]] && shift
  case $cmd in
    labels) [[ $# -eq 1 ]] || usage; cmd_labels "$@" ;;
    check-labels) [[ $# -eq 1 ]] || usage; cmd_check_labels "$@" ;;
    create) [[ $# -eq 2 ]] || usage; cmd_create "$@" ;;
    *) usage ;;
  esac
  return $?
}

main "$@"
