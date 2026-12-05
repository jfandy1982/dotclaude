#!/usr/bin/env bash
# Checks on the review worktree of review-pr, run in the worktree (the current directory).
#   review-worktree.sh resume-line <previous-head> <head>
#       prints the extra line of the confirmation of a resumed worktree, always exactly one:
#       "Nothing new since the last review." (same commit), "1 new commit since the last review." or
#       "<n> new commits since the last review." (previous-head is part of head), or the force-push line
#       (previous-head is not part of head). When git cannot compare the two (a commit that is not in the repository), it prints
#       "Could not compare with the last reviewed commit." so a failed comparison is not mistaken for "nothing new".
#   review-worktree.sh check-clean [<head>]
#       prints {ok, problems}: ok is true when there is no problem. Problems are the lines of `git status --porcelain`,
#       "state unknown" texts with the first error line of git when git fails (also outside a repository), and, when <head> is
#       given, a HEAD that is not <head>.
# Both exit 0 whatever they find about the worktree: an unknown state is a result the user is asked about, not an error.
# Other failures follow the contract in contract.sh: a wrong argument (a commit id that is not 40 to 64 hex digits, a wrong
# number of arguments) is a usage error, exit 2; a temporary folder that cannot be created, or jq missing, is exit 1.
# Portable to bash 3.2 and BSD tools (macOS): no GNU-only options.
set -u -o pipefail

SCRIPT="review-worktree.sh"
SUBCOMMANDS='resume-line <previous-head> <head> | check-clean [<head>]'
# shellcheck source=contract.sh
source "$(dirname "${BASH_SOURCE[0]}")/contract.sh"

# commit_id <text>: succeeds for a commit id as git prints it
commit_id() {
  local text=$1
  [[ $text =~ ^[0-9a-f]{40,64}$ ]]
  return $?
}

cmd_resume_line() {
  local previous=$1 head=$2 code count not_compared="Could not compare with the last reviewed commit."
  commit_id "$previous" && commit_id "$head" || usage
  if [[ $previous == "$head" ]]; then
    echo "Nothing new since the last review."
    return 0
  fi
  if git merge-base --is-ancestor "$previous" "$head" 2> /dev/null; then
    code=0
  else
    code=$?
  fi
  case $code in
    0)
      count=$(git rev-list --count "$previous..$head" 2> /dev/null) || count=""
      [[ $count =~ ^[0-9]+$ ]] || { echo "$not_compared"; return 0; }
      if [[ $count -eq 1 ]]; then
        echo "1 new commit since the last review."
      else
        echo "$count new commits since the last review."
      fi
      ;;
    1) echo "The PR was force-pushed: the previously reviewed commit is no longer part of it." ;;
    *) echo "$not_compared" ;;
  esac
  return 0
}

# git_reason: the first line of the error text git just wrote to ERR_FILE, or a fixed text
git_reason() {
  local first
  first=$(head -n 1 "$ERR_FILE")
  printf '%s' "${first:-no error message}"
  return 0
}

cmd_check_clean() {
  local head=${1:-} want_head=false problems="" status actual
  if [[ $# -eq 1 ]]; then
    commit_id "$head" || usage
    want_head=true
  fi
  if status=$(git status --porcelain 2> "$ERR_FILE"); then
    problems=$status
  else
    problems="git status failed: $(git_reason) (the state of the worktree is unknown)"
  fi
  if [[ $want_head == true ]]; then
    if actual=$(git rev-parse HEAD 2> "$ERR_FILE"); then
      if [[ $actual != "$head" ]]; then
        problems="${problems:+$problems$'\n'}HEAD is $actual, not $head"
      fi
    else
      problems="${problems:+$problems$'\n'}git rev-parse HEAD failed: $(git_reason) (the state of the worktree is unknown)"
    fi
  fi
  jq -nc --arg p "$problems" '($p | split("\n") | map(select(length > 0))) as $list | {ok: ($list | length == 0), problems: $list}'
  return 0
}

main() {
  local cmd=${1:-}
  [[ $# -gt 0 ]] && shift
  case $cmd in
    resume-line) [[ $# -eq 2 ]] || usage; cmd_resume_line "$@" ;;
    check-clean) [[ $# -le 1 ]] || usage; cmd_check_clean "$@" ;;
    *) usage ;;
  esac
  return $?
}

main "$@"
