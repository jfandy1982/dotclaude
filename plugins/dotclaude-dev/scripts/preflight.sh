#!/usr/bin/env bash
# The setup both PR skills need before they collect anything, in one call.
#   preflight.sh create-pr
#   preflight.sh review-pr <remote>
#       The skill is the temporary folder prefix and the skill named in error messages. review-pr names the git remote whose
#       repository is meant. create-pr finds its remote itself: branch-state.sh checks the branch against its upstream first
#       (no upstream, behind, ahead), and the remote of the upstream is the one meant.
#       In this order: inside a git repository, (create-pr only) the branch checks, host of the remote, login on that host,
#       the repository behind the remote URL, (create-pr only) the branch is not the default branch and has no open PR, then
#       the temporary folder (last, so a failed run leaves none). An open PR is one whose head is the branch name on the remote;
#       a PR from a fork that happens to use the same head name does not count.
#       Writes <pr-dir>/preflight.json and prints the same JSON on one line:
#       {skill, remote, remoteUrl, host, username, repoUrl, repoPath, defaultBranch, prDir}
#       plus {branch, remoteBranch} for create-pr (the current branch and its name on the remote)
# Other scripts read host, repoUrl and repoPath from <pr-dir>/preflight.json through load_preflight in contract.sh.
# Errors follow the contract in contract.sh.
# Portable to bash 3.2 and BSD tools (macOS): no GNU-only options.
set -u -o pipefail

SCRIPT="preflight.sh"
SUBCOMMANDS='create-pr | review-pr <remote>'
# shellcheck source=contract.sh
source "$(dirname "${BASH_SOURCE[0]}")/contract.sh"

main() {
  local skill=${1:-} second=${2:-} remote="" branch="" remote_branch="" name dir state info remote_url host username repo default_branch json repo_url open_pr
  case $skill in
    create-pr) [[ $# -eq 1 ]] || usage ;;
    review-pr) [[ $# -eq 2 ]] || usage; remote=$second ;;
    *) usage ;;
  esac
  SKILL=$skill
  require_repo
  if [[ $skill == create-pr ]]; then
    state=$(bash "$(dirname "${BASH_SOURCE[0]}")/branch-state.sh" create-pr) || exit $?
    { IFS= read -r branch; IFS= read -r remote; IFS= read -r remote_branch; } < <(printf '%s' "$state" | jq -r '.branch, .remote, .remoteBranch')
  fi
  info=$(bash "$(dirname "${BASH_SOURCE[0]}")/remote-host.sh" "$remote") || exit $?
  remote_url=${info%%$'\n'*}
  host=${info#*$'\n'}
  HOST=$host
  run_gh "the login on $host" api user --hostname "$host" --jq '.login'
  username=$OUT
  # the gate of review-pr compares the author with this login: an empty answer would drop that check silently
  [[ -n $username ]] || die "the login on $host" "GitHub returned no login for $host. Run \`gh auth login --hostname $host\`, then $(rerun)."
  run_gh "repository $remote_url" repo view "$remote_url" --json url,nameWithOwner,defaultBranchRef
  repo=$OUT
  default_branch=$(printf '%s' "$repo" | jq -r '.defaultBranchRef.name // empty' 2> /dev/null) ||
    die "repository $remote_url" "Cannot read the repository returned by gh."
  [[ -n $default_branch ]] || die "repository $remote_url" "The repository has no default branch."
  # the skill and the messages put these names into commands (in double quotes): only characters the shell treats as plain text may pass
  if [[ $skill == create-pr ]]; then
    for name in "$branch" "$remote" "$remote_branch" "$default_branch"; do
      [[ $name =~ ^[A-Za-z0-9._/+@-]+$ ]] || die "branch" "The name \"$name\" has characters this plugin does not support (letters, digits and . _ / + @ - only). Rename it, then $(rerun)."
    done
  fi
  [[ $skill != create-pr || $branch != "$default_branch" ]] ||
    die "branch" "Branch $branch is the default branch — create a feature branch first, then $(rerun)."
  [[ $skill != create-pr || $remote_branch != "$default_branch" ]] ||
    die "branch" "Branch $branch tracks the default branch $default_branch on $remote. Push it under its own name (\`git push -u $remote $branch\`), then $(rerun)."
  if [[ $skill == create-pr ]]; then
    repo_url=$(printf '%s' "$repo" | jq -r '.url' 2> /dev/null) || die "repository $remote_url" "Cannot read the repository returned by gh."
    # shortcut: gh pr list --json isCrossRepository (as in gh pr view) is assumed, not run against a real gh; drop the filter if gh refuses the field
    run_gh "open PRs of branch $remote_branch" pr list --repo "$repo_url" --head "$remote_branch" --state open --json number,title,url,isCrossRepository
    # number and url only: the title is text from GitHub and stays out of the message
    open_pr=$(printf '%s' "$OUT" | jq -r '[.[] | select(.isCrossRepository | not)][0] | if . == null then empty else "#\(.number) (\(.url))" end' 2> /dev/null) ||
      die "open PRs of branch $remote_branch" "Cannot read the PR list returned by gh."
    [[ -z $open_pr ]] ||
      die "open PR" "PR $open_pr is already open for branch $remote_branch. create-pr only creates a PR: change the open one on GitHub, or close it, then $(rerun)."
  fi
  dir=$(mktemp -d "$TEMP_BASE/$skill-XXXXXX" 2> "$ERR_FILE") ||
    die "temporary folder" "Cannot create a temporary folder in $TEMP_BASE: $(head -n 1 "$ERR_FILE"). Make it writable for your user or set TMPDIR to another folder, then $(rerun)."
  json=$(printf '%s' "$repo" | jq -c --arg skill "$skill" --arg remote "$remote" --arg remoteUrl "$remote_url" --arg host "$host" \
    --arg username "$username" --arg prDir "$dir" --arg defaultBranch "$default_branch" --arg branch "$branch" --arg remoteBranch "$remote_branch" \
    '{skill: $skill, remote: $remote, remoteUrl: $remoteUrl, host: $host, username: $username, repoUrl: .url, repoPath: .nameWithOwner, defaultBranch: $defaultBranch, prDir: $prDir}
      + (if $skill == "create-pr" then {branch: $branch, remoteBranch: $remoteBranch} else {} end)' 2> /dev/null) ||
    die "repository $remote_url" "Cannot read the repository returned by gh."
  write_file "$dir" preflight.json "$json"
  printf '%s\n' "$json"
  return 0
}

main "$@"
