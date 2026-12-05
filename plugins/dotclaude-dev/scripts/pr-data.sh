#!/usr/bin/env bash
# GitHub reads of review-pr behind one error contract.
# Host, repository URL and repository path come from <pr-dir>/preflight.json (written by preflight.sh).
#   pr-data.sh pr <pr-dir>
#       the PR number or URL as the user typed it is in <pr-dir>/pr-arg.txt (written by the skill, never put into a command: it can
#       hold quotes and backticks); a number or a URL (http:// or https://, the scheme in any case, no spaces), anything else is a usage error;
#       a URL must have the shape https://<host>/<owner>/<repo>/pull/<number> (or /issues/<number>, anything after the number is ignored),
#       otherwise the script stops with a message that names the shape;
#       one gh pr view with all PR fields (including CI rollup, comments, reviews). When it says not found, the issues endpoint tells
#       what the number is: an issue stops with "#N is an issue, not a PR", a PR (for example given as an /issues/ URL) is fetched with its
#       pull URL; anything else keeps the not found error. A second call (gh api, only when the PR is on
#       the host of origin) reads the base commit. Writes <pr-dir>/pr.json (the gh fields plus sameRepo, isDeployment and baseRefOid,
#       which is null for a PR on another host) and <pr-dir>/body.txt, prints pr.json without the bulky fields
#   pr-data.sh issue <issue-number> <pr-dir>
#       writes <pr-dir>/issue-<issue-number>.json, prints "#<number> <title> (<STATE>)"
#   pr-data.sh alert <alert-number> <pr-dir>
#       one code scanning alert, reduced to {number, state, url, ruleId, ruleDescription, severity, message, path}
#       (missing parts null), written to <pr-dir>/alert-<alert-number>.json, prints "#<number> <ruleId> (<state>)"
#   pr-data.sh links <issue|alert> <pr-dir>
#       the answer of the author to "which issues / alerts", as typed, is in <pr-dir>/issue-answer.txt or alert-answer.txt
#       (written by the skill, never put into a command). N/A in any case means none; otherwise numbers or URLs of this repository
#       (issue: .../issues/<n> or .../pull/<n>; alert: .../security/code-scanning/<n>) separated by commas, spaces around them
#       allowed. Cleans the list (no leading zeros, ascending, no duplicates), runs issue or alert for each
#       number one after the other, and prints {status, items, notFound, notIssue}:
#       status "none" (N/A), "invalid" (anything else, a URL of another repository or of the wrong shape, or only zeros) or "ok";
#       items [{number, state, title, open}] (title: the issue title, for an alert its rule id; open: issue OPEN, alert open);
#       notFound [number]: numbers GitHub does not have (not_found of that call);
#       notIssue [number]: issue numbers that are PRs (gh issue view answers for a PR too; its URL has /pull/), not in items.
#       Any other failure ends the script as usual.
#   pr-data.sh gate <pr-dir>
#       reads <pr-dir>/pr.json (after pr) and the repository URL and login of <pr-dir>/preflight.json and prints one line
#       {verdict, message, warning}, exit 0 for every verdict: a verdict is not a failure, so contract.sh gets no new error class.
#       verdict "stop" (not in this repository, not OPEN, a draft, from a fork; checked in this order, a stop carries no warning),
#       "skip" (a deployment PR) or "ok"; message the text to print for stop and skip, else null;
#       warning the line for a PR authored by the user running the skill (login equal ignoring case), else null.
#       A preflight.json without username, or a pr.json without number or state, is an ordinary error.
#   pr-data.sh ci <pr-dir>
#       reads <pr-dir>/pr.json, prints {passed: <count>, failed: [check names], pending: [check names]}
#   pr-data.sh feedback <pr-number> <pr-dir>
#       reads comments and reviews from <pr-dir>/pr.json, fetches the inline comments,
#       writes <pr-dir>/feedback.json, prints the counts
# Errors follow the contract in contract.sh (one JSON line on stderr, fixed exit codes).
# Portable to bash 3.2 and BSD tools (macOS): no GNU-only options.
set -u -o pipefail

SCRIPT="pr-data.sh"
# character classes for tr (hosts and the answer N/A are compared without case)
UPPER='[:upper:]'
LOWER='[:lower:]'
SUBCOMMANDS='pr|issue|alert|links|gate|ci|feedback'
# shellcheck source=contract.sh
source "$(dirname "${BASH_SOURCE[0]}")/contract.sh"

# require_pr_json <dir> <what>: the offline subcommands read what pr wrote
require_pr_json() {
  local dir=$1 what=$2
  [[ -f $dir/pr.json ]] || die "$what" "Folder $dir has no pr.json. Fetch the PR first."
  return 0
}

# issue_or_pr <pr-arg>: after "not found" from gh pr view, asks the issues endpoint (it answers for issues and PRs alike) what the number is.
# Prints "issue <number>" or "pr <html-url>", nothing when it cannot tell (a URL of another host, no answer, 404).
issue_or_pr() {
  local arg=$1 path number info url_host answer
  if [[ $arg =~ ^[0-9]+$ ]]; then
    path=$REPO_PATH
    number=$arg
  else
    info=$(printf '%s' "$arg" | jq -Rr 'capture("^https?://(?<host>[^/]+)/(?<path>[^/]+/[^/]+)/(?:pull|issues)/(?<n>[0-9]+)") | [.host, .path, .n] | @tsv' 2> /dev/null) || return 0
    IFS=$'\t' read -r url_host path number <<< "$info"
    [[ -n $number && $(printf '%s' "$url_host" | tr "$UPPER" "$LOWER") == "$(printf '%s' "$HOST" | tr "$UPPER" "$LOWER")" ]] || return 0
  fi
  # stderr is dropped on purpose: the caller still needs the error of gh pr view in ERR_FILE
  answer=$(gh api --hostname "$HOST" "repos/$path/issues/$number" 2> /dev/null) || return 0
  printf '%s' "$answer" | jq -r 'if .pull_request != null then "pr \(.html_url)" else "issue \(.number)" end' 2> /dev/null
  return 0
}

cmd_pr() {
  local dir=$1 pr_arg scheme url_re json body repo_path number base pr_host fields code kind
  load_preflight "$dir"
  [[ -f $dir/pr-arg.txt ]] || die "pr-arg.txt" "Folder $dir has no pr-arg.txt. Write the PR number or URL first."
  pr_arg=$(sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$dir/pr-arg.txt" 2> /dev/null) || die "pr-arg.txt" "Cannot read $dir/pr-arg.txt."
  # the scheme of a URL is case-insensitive (HTTPS://...): gh gets it in lower case
  scheme=${pr_arg%%://*}
  if [[ $pr_arg == *://* && $scheme =~ ^[Hh][Tt][Tt][Pp][Ss]?$ ]]; then
    pr_arg=$(printf '%s' "$scheme" | tr "$UPPER" "$LOWER")://${pr_arg#*://}
  fi
  # only a number or a URL: anything else (--web, a branch name, #42) would reach gh as a flag or a different lookup
  if [[ ! $pr_arg =~ ^[0-9]+$ ]]; then
    [[ $pr_arg =~ ^https?://[^[:space:]]+$ ]] || usage
    # a URL of a PR (or of an issue, see issue_or_pr): https://<host>/<owner>/<repo>/pull/<number>; the owner is a user or an organization
    url_re='^https?://[^/[:space:]]+/[^/[:space:]]+/[^/[:space:]]+/(pull|issues)/[0-9]+([/?#].*)?$'
    [[ $pr_arg =~ $url_re ]] ||
      die "PR $pr_arg" "$pr_arg is not the URL of a PR. Expected https://<host>/<owner>/<repo>/pull/<number>, or just the PR number, then $(rerun)."
  fi
  fields=number,url,title,body,labels,files,author,state,isDraft,isCrossRepository,baseRefName,headRefName,headRefOid,additions,deletions,changedFiles,statusCheckRollup,comments,reviews
  code=0
  OUT=$(gh pr view "$pr_arg" --repo "$REPO_URL" --json "$fields" 2> "$ERR_FILE") || code=$?
  if [[ $code -ne 0 ]]; then
    # not found: the number may be an issue, or a PR given as an /issues/ URL
    kind=""
    ! not_found_text || kind=$(issue_or_pr "$pr_arg")
    case $kind in
      "issue "*) die "PR $pr_arg" "#${kind#issue } is an issue, not a PR. Give the number or URL of a pull request, then $(rerun)." ;;
      "pr "*)
        pr_arg=${kind#pr }
        run_gh "PR $pr_arg" pr view "$pr_arg" --repo "$REPO_URL" --json "$fields"
        ;;
      *) fail "PR $pr_arg" "$code" ;;
    esac
  fi
  json=$OUT
  # the repository is taken from the PR's own URL: a PR URL makes gh read another repository than --repo
  repo_path=$(printf '%s' "$json" | jq -r '.url | capture("^https://[^/]+/(?<path>.+)/pull/[0-9]+$").path' 2> /dev/null) ||
    die "PR $pr_arg" "Cannot read the PR URL returned by gh."
  [[ -n $repo_path ]] || die "PR $pr_arg" "Cannot read the PR URL returned by gh."
  number=$(printf '%s' "$json" | jq -r '.number' 2> /dev/null) || die "PR $pr_arg" "Cannot read the PR number returned by gh."
  # a PR on another host than origin is out of scope (sameRepo is false): asking this host for it would only give a misleading not found
  pr_host=$(printf '%s' "$json" | jq -r '.url | capture("^https://(?<host>[^/]+)/").host' 2> /dev/null) || die "PR $pr_arg" "Cannot read the PR URL returned by gh."
  base=""
  if [[ $(printf '%s' "$pr_host" | tr "$UPPER" "$LOWER") == "$(printf '%s' "$HOST" | tr "$UPPER" "$LOWER")" ]]; then
    run_gh "base commit of PR #$number" api --hostname "$HOST" "repos/$repo_path/pulls/$number"
    base=$(printf '%s' "$OUT" | jq -r '.base.sha // empty' 2> /dev/null) || die "PR $pr_arg" "Cannot read the base commit returned by gh."
    [[ -n $base ]] || die "PR $pr_arg" "Cannot read the base commit returned by gh."
  fi
  json=$(printf '%s' "$json" | jq --arg repo "$REPO_URL" --arg base "$base" '. + {
    sameRepo:     ((.url | ascii_downcase) | startswith(($repo + "/pull/") | ascii_downcase)),
    isDeployment: any(.labels[]; .name == "type: deployment"),
    baseRefOid:   (if $base == "" then null else $base end)
  }' 2> /dev/null) || die "PR $pr_arg" "Cannot read the PR data returned by gh."
  body=$(printf '%s' "$json" | jq -r '.body // ""' 2> /dev/null) || die "PR $pr_arg" "Cannot read the PR body returned by gh."
  write_file "$dir" pr.json "$json"
  write_file "$dir" body.txt "$body"
  printf '%s' "$json" | jq 'del(.body, .files, .comments, .reviews, .statusCheckRollup)' 2> /dev/null ||
    die "PR $pr_arg" "Cannot read the PR data returned by gh."
  return 0
}

cmd_issue() {
  local number=$1 dir=$2 line
  [[ $number =~ ^[0-9]+$ ]] || usage
  load_preflight "$dir"
  run_gh "issue #$number" issue view "$number" --repo "$REPO_URL" --json number,title,state,body,labels,url
  line=$(printf '%s' "$OUT" | jq -r '"#\(.number) \(.title) (\(.state))"' 2> /dev/null) ||
    die "issue #$number" "Cannot read the issue returned by gh."
  write_file "$dir" "issue-$number.json" "$OUT"
  printf '%s\n' "$line"
  return 0
}

cmd_alert() {
  local number=$1 dir=$2 result
  [[ $number =~ ^[0-9]+$ ]] || usage
  load_preflight "$dir"
  run_gh "alert #$number" api --hostname "$HOST" "repos/$REPO_PATH/code-scanning/alerts/$number"
  # -e with select: anything that is not an alert object with a numeric number gives no output, so the die below fires
  result=$(printf '%s' "$OUT" | jq -e 'select(type == "object" and (.number | type) == "number") | {
    number, state, url: .html_url,
    ruleId: .rule.id, ruleDescription: .rule.description, severity: .rule.security_severity_level,
    message: .most_recent_instance.message.text, path: .most_recent_instance.location.path}' 2> /dev/null) ||
    die "alert #$number" "Cannot read the alert returned by gh."
  write_file "$dir" "alert-$number.json" "$result"
  printf '%s' "$result" | jq -r '"#\(.number) \(.ruleId) (\(.state))"' 2> /dev/null ||
    die "alert #$number" "Cannot read the alert returned by gh."
  return 0
}

# links_output <status> <items-lines> <not-found-lines>: the one JSON line of links; the lines are one JSON value each
links_output() {
  local status=$1 items=$2 missing=$3 pulls=${4:-}
  jq -nc --arg status "$status" --argjson items "$(printf '%s' "$items" | jq -sc . 2> /dev/null)" \
    --argjson notFound "$(printf '%s' "$missing" | jq -sc . 2> /dev/null)" --argjson notIssue "$(printf '%s' "$pulls" | jq -sc . 2> /dev/null)" \
    '{status: $status, items: $items, notFound: $notFound, notIssue: $notIssue}' 2> /dev/null ||
    die "links" "Cannot build the answer."
  return 0
}

# answer_numbers <issue|alert> <answer>: the numbers of an answer, one per line, cleaned (no leading zeros, ascending, no duplicates).
# The answer is a comma-separated list of numbers and URLs of this repository: https://<host>/<owner>/<repo>/issues/<n> (or /pull/<n>,
# which gh issue view then reports as a PR) for issues, https://<host>/<owner>/<repo>/security/code-scanning/<n> for alerts, with
# ?query, #fragment or more path allowed after the number. Fails (nothing printed) for an empty item, a newline, a URL of another
# repository or host, a URL of the wrong shape, or when only zeros are left.
answer_numbers() {
  local kind=$1 answer=$2 item number found="" path_re repo_re
  local -a parts
  # an empty answer has no parts, and an empty array breaks "${parts[@]}" under set -u on bash 3.2
  [[ -n $answer && $answer != *$'\n'* && $answer != ,* && $answer != *, ]] || return 1
  if [[ $kind == issue ]]; then path_re='(issues|pull)'; else path_re='security/code-scanning'; fi
  repo_re='^[Hh][Tt][Tt][Pp][Ss]?://([^/[:space:]]+)/([^/[:space:]]+/[^/[:space:]]+)/'"$path_re"'/([0-9]+)([/?#].*)?$'
  IFS=',' read -r -a parts <<< "$answer"
  for item in "${parts[@]}"; do
    item=$(printf '%s' "$item" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')
    if [[ $item =~ ^[0-9]+$ ]]; then
      number=$item
    elif [[ $item =~ $repo_re ]]; then
      # the first two groups are host and owner/repo; the number is the last group of the path
      [[ $(printf '%s' "${BASH_REMATCH[1]}" | tr "$UPPER" "$LOWER") == "$(printf '%s' "$HOST" | tr "$UPPER" "$LOWER")" ]] || return 1
      [[ $(printf '%s' "${BASH_REMATCH[2]}" | tr "$UPPER" "$LOWER") == "$(printf '%s' "$REPO_PATH" | tr "$UPPER" "$LOWER")" ]] || return 1
      if [[ $kind == issue ]]; then number=${BASH_REMATCH[4]}; else number=${BASH_REMATCH[3]}; fi
    else
      return 1
    fi
    number=$(printf '%s' "$number" | sed -e 's/^0*//')
    [[ -z $number ]] || found="$found$number"$'\n'
  done
  [[ -n $found ]] || return 1
  printf '%s' "$found" | sort -nu
  return 0
}

cmd_links() {
  local kind=$1 dir=$2 file answer numbers number code item stderr_file items="" missing="" pulls=""
  [[ $kind == issue || $kind == alert ]] || usage
  file="$dir/$kind-answer.txt"
  [[ -f $file ]] || die "$kind-answer.txt" "Folder $dir has no $kind-answer.txt. Write the answer of the author first."
  answer=$(sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' "$file" 2> /dev/null) || die "$kind-answer.txt" "Cannot read $file."
  if [[ $(printf '%s' "$answer" | tr "$UPPER" "$LOWER") == "n/a" ]]; then
    links_output none "" ""
    return 0
  fi
  load_preflight "$dir"
  numbers=$(answer_numbers "$kind" "$answer") || numbers=""
  if [[ -z $numbers ]]; then
    links_output invalid "" ""
    return 0
  fi
  stderr_file=$(mktemp "$TEMP_BASE/stderr-XXXXXX" 2> /dev/null) || die "$kind-answer.txt" "Cannot create a file in $TEMP_BASE."
  # shortcut: one call after the other, a typical answer has one to three numbers; run them in parallel if answers get long
  for number in $numbers; do
    code=0
    # a subshell: the cmd_ functions end with exit on failure, and not found (11) is handled below
    ("cmd_$kind" "$number" "$dir") > /dev/null 2> "$stderr_file" || code=$?
    if [[ $code -eq 0 ]]; then
      # gh issue view also answers for a PR number: its URL says which one it is
      if [[ $kind == issue ]] && [[ $(jq -r '(.url // "") | test("/pull/[0-9]+$")' "$dir/issue-$number.json" 2> /dev/null) == true ]]; then
        pulls="$pulls$number"$'\n'
        continue
      fi
      if [[ $kind == issue ]]; then
        item=$(jq -c '{number, state, title, open: (.state == "OPEN")}' "$dir/issue-$number.json" 2> /dev/null)
      else
        item=$(jq -c '{number, state, title: .ruleId, open: (.state == "open")}' "$dir/alert-$number.json" 2> /dev/null)
      fi
      [[ -n $item ]] || die "$kind #$number" "Cannot read the $kind returned by gh."
      items="$items$item"$'\n'
    elif [[ $code -eq 11 ]]; then
      missing="$missing$number"$'\n'
    else
      cat "$stderr_file" >&2
      exit "$code"
    fi
  done
  links_output ok "$items" "$missing" "$pulls"
  return 0
}

cmd_gate() {
  local dir=$1 username
  load_preflight "$dir"
  require_pr_json "$dir" "gate"
  username=$(jq -r '.username // ""' "$dir/preflight.json" 2> /dev/null) || die "gate" "Cannot read $dir/preflight.json."
  # the four-eyes warning must not vanish because the login is missing, and a PR without number or state has no verdict
  [[ -n $username ]] || die "gate" "$dir/preflight.json has no username. Run preflight first."
  jq -e '(.number | type) == "number" and (.state | type) == "string"' "$dir/pr.json" > /dev/null 2>&1 ||
    die "gate" "Cannot read the PR data in $dir/pr.json: a PR with a number and a state is needed. Fetch the PR first."
  # \u0027 is the apostrophe of "repo's": the program is in single quotes
  jq -c --arg repo "$REPO_URL" --arg username "$username" '
    def stop($m): {verdict: "stop", message: $m, warning: null};
    (.number | @text) as $n
    | if .sameRepo != true then
        stop("PR `\(.url)` is not in this repo\u0027s `origin` `\($repo)`. Run `/review-pr` from a clone of the target repo instead.")
      elif .state != "OPEN" then
        stop("PR `\($n)` is `\(.state)` — review-pr only reviews open PRs.")
      elif .isDraft == true then
        stop("PR `\($n)` is still a draft — mark it ready for review, then re-run `/review-pr`.")
      elif .isCrossRepository == true then
        stop("PR `\($n)` comes from a fork — review-pr does not support PRs from forks yet.")
      else
        ((.author.login // "") as $login
          | if $username != "" and $login != "" and ($login | ascii_downcase) == ($username | ascii_downcase)
            then "Warning: you authored PR `\($n)`. review-pr is meant as an independent second look (four-eyes principle)."
            else null end) as $warning
        | if .isDeployment == true
          then {verdict: "skip", message: "PR `\($n)` is a deployment PR (`type: deployment`) — review-pr does not apply.", warning: $warning}
          else {verdict: "ok", message: null, warning: $warning} end
      end' "$dir/pr.json" 2> /dev/null || die "gate" "Cannot read the PR data in $dir/pr.json."
  return 0
}

cmd_ci() {
  local dir=$1
  require_pr_json "$dir" "CI status"
  jq '
    [(.statusCheckRollup // [])[] | {name: (.name // .context),
       state: (if (.status // "COMPLETED") != "COMPLETED" or ((.conclusion // .state) | IN("PENDING", "EXPECTED")) then "pending"
               elif ((.conclusion // .state) | IN("SUCCESS", "SKIPPED", "NEUTRAL")) then "passed"
               else "failed" end)}]
    | {passed: (map(select(.state == "passed")) | length),
       failed: [.[] | select(.state == "failed") | .name],
       pending: [.[] | select(.state == "pending") | .name]}' "$dir/pr.json" 2> /dev/null ||
    die "CI status" "Cannot read the CI status in $dir/pr.json."
  return 0
}

cmd_feedback() {
  local number=$1 dir=$2 inline result
  [[ $number =~ ^[0-9]+$ ]] || usage
  load_preflight "$dir"
  require_pr_json "$dir" "prior feedback"
  # one JSON array per page; slurping joins them
  run_gh "inline comments of PR #$number" api --paginate --hostname "$HOST" "repos/$REPO_PATH/pulls/$number/comments"
  inline=$(printf '%s' "$OUT" | jq -s 'add // []' 2> /dev/null) || die "inline comments of PR #$number" "Cannot read the inline comments returned by gh."
  # --slurpfile, not --argjson: a few hundred comments exceed the size of one argument
  result=$(jq --slurpfile inline <(printf '%s' "$inline") '{
    discussion: {
      comments: [.comments[] | {author: .author.login, body}],
      reviews: [.reviews[] | select(.body != "") | {author: .author.login, state, body}]},
    inline: [$inline[0][] | {author: .user.login, path, line, body}]}' "$dir/pr.json" 2> /dev/null) ||
    die "prior feedback" "Cannot read the comments in $dir/pr.json."
  write_file "$dir" feedback.json "$result"
  printf '%s' "$result" | jq -r '"\(.discussion.comments | length) comments, \(.discussion.reviews | length) reviews, \(.inline | length) inline comments"' 2> /dev/null ||
    die "prior feedback" "Cannot read the comments in $dir/pr.json."
  return 0
}

main() {
  local cmd=${1:-}
  [[ $# -gt 0 ]] && shift
  case $cmd in
    pr) [[ $# -eq 1 ]] || usage; cmd_pr "$@" ;;
    issue) [[ $# -eq 2 ]] || usage; cmd_issue "$@" ;;
    alert) [[ $# -eq 2 ]] || usage; cmd_alert "$@" ;;
    links) [[ $# -eq 2 ]] || usage; cmd_links "$@" ;;
    gate) [[ $# -eq 1 ]] || usage; cmd_gate "$@" ;;
    ci) [[ $# -eq 1 ]] || usage; cmd_ci "$@" ;;
    feedback) [[ $# -eq 2 ]] || usage; cmd_feedback "$@" ;;
    *) usage ;;
  esac
  return $?
}

main "$@"
