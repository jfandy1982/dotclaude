# dotclaude-dev

Opinionated software-development skills for Claude Code. This file is the one home for how the plugin works, what it needs and where it stops.

## Installation

```
/plugin marketplace add jfandy1982/dotclaude
/plugin install dotclaude-dev@jfandy1982-dotclaude
```

Then run `/dotclaude-dev:doctor` inside the repository you want to use.

## Skills

| Skill | Status | What it does |
| --- | --- | --- |
| `doctor` | stable | Checks the prerequisites below (plugins, CLI tools, the GitHub login, environment variables) and offers to install or enable missing plugins. CLI tools, the login and environment variables are only reported, never fixed. |
| `create-pr` | in development | Creates a pull request for the current branch: one preflight call, then it asks for linked issues and CodeQL alerts, infers labels, title and a body with a per-file risk section, shows one preview and creates the PR with `gh`. |
| `review-pr` | in development | Prepares the review of an open PR whose body has a `## File risk` section: an isolated worktree, the PR context (file risk, merge danger, linked issues, CI status, prior feedback) and a listing of the changed files. The review itself (angles, findings, comments) is not implemented yet. |

A skill moves from "in development" to "stable" when a real end-to-end run has passed.

### Arguments

- `create-pr [--issue <numbers, URLs or N/A>] [--alert <numbers, URLs or N/A>]` — comma-separated numbers or URLs of this repository (`.../issues/<n>`, `.../security/code-scanning/<n>`). Given, they replace the two questions for issues and CodeQL alerts.
- `review-pr [--pr <PR number or URL>]` — a PR number or a URL like `https://<host>/<owner>/<repo>/pull/<number>` of this repository. A missing PR is asked for. The number of an issue is refused with a message that says so.
- `doctor` — no arguments.

## How the skills run

- **Manual only.** All three skills set `disable-model-invocation: true`: you start them yourself (`/dotclaude-dev:create-pr`, `/dotclaude-dev:review-pr`, `/dotclaude-dev:doctor`), the model never starts them on its own.
- **Scripts do the deterministic work.** Everything that needs no judgment (preflight checks, reading a PR, diffs, the checklist, the body check, creating the PR) runs as `bash "${CLAUDE_PLUGIN_ROOT}/scripts/<name>.sh"`. `${CLAUDE_PLUGIN_ROOT}` is replaced by Claude Code in the skill text of an installed plugin.
- **One error contract.** A failing script prints nothing on stdout and one JSON line on stderr (plain text when `jq` itself is missing): `{error, exit, retryable, what, message}`. The exit codes are 10 (not logged in), 11 (not found or no access), 12 (rate limit), 13 (network), 2 (wrong arguments) and 1 (anything else). The skill stops with the `message`.
- **Testing a checkout.** Start Claude Code with `claude --plugin-dir ./plugins/dotclaude-dev` to run the skills from a working copy instead of the installed version. A skill folder that is only symlinked into another project does not get `${CLAUDE_PLUGIN_ROOT}` resolved, so its script calls fail there. The script tests run with `npm run test:scripts` in the repository.

### Temporary files

Each run of `create-pr` or `review-pr` works in a new folder under `$TMPDIR/dotclaude-dev` (`/tmp/dotclaude-dev` when `TMPDIR` is not set), named `create-pr-<random>` or `review-pr-<random>`. It holds what the run collected (`preflight.json`, `pr.json`, `body.txt`, diffs, labels and so on). Every script call also leaves a small `stderr-<random>` file directly in `$TMPDIR/dotclaude-dev`, next to those folders. The scripts never delete anything; cleaning the temporary folder is left to the operating system.

## Prerequisites

Run `/dotclaude-dev:doctor` inside the repository you want to use: it checks everything below and offers to fix plugin gaps.

- **Plugins (mandatory):** `superpowers@claude-plugins-official` (alternative ID `superpowers@anthropic-plugin-directory` accepted as well), `feature-dev@claude-plugins-official`, `pr-review-toolkit@claude-plugins-official`.
- **Plugin (optional):** `ponytail@ponytail`.
- **CLI tools:** `git`, `gh` and `jq`.
- **GitHub login:** `gh` must be logged in on the host of your repository (`gh auth login --hostname <host>`).

### Tool versions

The scripts were tested with git 2.43.0, jq 1.7, gh 2.45.0 and bash 5.2. They are written to also run with jq 1.6 and bash 3.2 (macOS) and an older git, but that is not tested: the `prunable` field of `git worktree list --porcelain` and the field `isCrossRepository` of `gh pr list` (create-pr) and `gh pr view` (review-pr) are assumptions. The check that tells an issue number from a PR number relies on `gh issue view` also answering for a PR number (its URL has `/pull/`) and on `gh pr view` failing for an `/issues/` URL; both were observed with gh 2.45.0. The doctor checks that the tools exist, not their versions.

## Known limitations

- **create-pr:** it only creates a PR. When the branch already has an open PR, it stops. It always targets the default branch (no stacked branches or base option), and a PR from a fork would target the fork itself.
- **Host with a port:** a custom port in an https remote URL (GitHub Enterprise on `https://host:8443`) is not supported: the port is dropped from the host.
- **review-pr:** it needs a PR body with a `## File risk` section and it does not review PRs from forks, drafts, closed or merged PRs, deployment PRs (`type: deployment`) and PRs of another repository than `origin`.
- **Updates:** a change in the repository reaches an installed plugin only with a new version (the version in `plugin.json`). Until then, `claude --plugin-dir` is the way to try newer text.
