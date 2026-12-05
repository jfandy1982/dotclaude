---
name: doctor
description: Use when setting up or troubleshooting the dotclaude-dev plugin. Checks that the prerequisite plugins, the CLI tools git, gh and jq, the GitHub login and the environment variables are in place, and offers to install missing plugins. Run it by hand; nothing changes without confirmation.
disable-model-invocation: true
---

# doctor

Checks the local Claude Code environment: required plugins, CLI tools, the GitHub login, environment variables. It reads first and changes nothing without your confirmation, so it is safe to repeat. Plugins are fixed only with confirmation; CLI tools, the login and env vars are report-only, never fixed.

Three passes, run in order, never interleaved: **Check** (Step 1) → **Fix** (Step 2) → **Report** (Step 3). Every check runs to completion regardless of earlier results.

Each invocation is independent: re-run every Step 1 check live, even if this skill already ran earlier in this conversation. Never reuse a status, outcome, or report from a previous invocation.

## Step 1 — Check pass

Run every check below and store each result before moving to Step 2. No fixing yet, no output yet.

**Plugins** — run `claude plugin list --json` once and reuse its output for every plugin below (never once per plugin). If the command fails or its output is not a JSON array, every plugin gets the status `unknown`: nothing is fixed in Step 2, and Step 3 reports "Could not read the plugin list" followed by the first line of its stderr. Otherwise it returns a JSON array of entries with an `id`, a `scope` and a boolean `enabled`. Look up each plugin by its `id` or any of its given alternative IDs: no entry → `missing`; one entry → `enabled` or `disabled` by its `enabled` field; several entries for the plugin (one per scope or ID) → the first entry in this order decides: managed, local, project, user.

| Plugin | Alternative IDs | Category |
| --- | --- | --- |
| `dotclaude-dev@jfandy1982-dotclaude` |  | self |
| `superpowers@claude-plugins-official` | `superpowers@anthropic-plugin-directory` | mandatory |
| `feature-dev@claude-plugins-official` |  | mandatory |
| `pr-review-toolkit@claude-plugins-official` |  | mandatory |
| `ponytail@ponytail` |  | optional |

`dotclaude-dev` can only ever resolve to `enabled` — if this skill is running, its own plugin is installed and enabled.

**CLI tools** — `command -v <tool>`, one invocation per tool. Each is `present` or `missing`, and mandatory.

| Tool |
| --- |
| `git` |
| `gh` |
| `jq` |

**GitHub login** — the check `preflight.sh` makes, in the current directory. It runs only inside a git repository that has a remote `origin`; elsewhere, or when `gh` is missing, the status is `not-checked`. Like the preflight of review-pr, it covers `origin` only. Take the host from the second printed line:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/remote-host.sh" origin
```

```bash
gh api user --hostname "<host>" --jq '.login'
```

Capture the exit code and stderr of each command. Outcomes:

- `gh api` succeeds → `logged-in` (keep the login).
- `gh api` fails with exit code 4 or `HTTP 401` in stderr → `not-logged-in`.
- `gh api` fails otherwise (network, rate limit, unknown host) → `not-checked`, reason: the first line of its stderr.
- The first command fails → `not-checked`, reason: the `message` of the JSON line on its stderr, or its first stderr line.
- Not in a repository, no `origin` remote, or `gh` missing → `not-checked`, reason: "run the doctor inside a repository that has an `origin` remote".

**Environment variables** — none currently required. Add rows here (checked with `[ -n "${VAR:-}" ]`, always optional) when a shipped skill hard-gates on one.

## Step 2 — Fix pass (ask-first)

Act on the statuses stored in Step 1 — never re-run a check here. Plugins with status `disabled` or `missing` need a fix; a plugin with status `unknown` is never fixed. CLI tools, the GitHub login and environment variables are never fixed, only reported. If nothing needs a fix, skip this step.

Ask in two rounds, mandatory plugins first, then optional — one `AskUserQuestion` call per round, one question per plugin. Skip a round whose category has nothing to fix. `AskUserQuestion` accepts at most 4 questions, so split a category with more than 4 into successive calls.

Per plugin, the question is "`<plugin>` is not installed. Install it?" (options "Install" / "Skip") when `missing`, or "`<plugin>` is disabled. Enable it?" (options "Enable" / "Skip") when `disabled`.

Then, for each confirmed plugin, run via the Bash tool — always with `--json`, never plain, never piped:

- `missing` → `claude plugin install <plugin> --scope user --yes --json` (the ID from the first column)
- `disabled` → `claude plugin enable <id> --json` (the `id` of the entry found in Step 1)

Ignore the exit code; it is unreliable for both commands. Parse the JSON's `outcome` field instead: `"ok"` records `fixed`, anything else records `fix-failed` and surfaces the JSON's `message` verbatim. When that message says the marketplace is unknown or not found, add one hint: the marketplace of the plugin must be added first (`/plugin marketplace add`). A plugin left unconfirmed records `skipped` and runs no command.

## Step 3 — Report pass

Render exactly once, after Steps 1 and 2 are both complete.

An item passes when: a mandatory plugin — Step 1 said `enabled`, or Step 2 recorded `fixed`; a CLI tool — `present`; the GitHub login — `logged-in` or `not-checked`. Optional plugins and env vars never affect the overall pass, but a non-clean state is always surfaced.

If every mandatory plugin, every CLI tool and the GitHub login pass, print:

> "All mandatory prerequisites for using the dotclaude-dev plugin are set up."

followed — only when an optional plugin or env var is not clean (`disabled`/`missing`/`skipped`/`fix-failed`) — by one line per non-clean optional item:

> Optional gaps:
>
> - `<plugin-or-var>` — `<state>`

Omit that block entirely when every optional item is clean. When the GitHub login was `not-checked`, add one line below: "GitHub login not checked: <reason>." with the reason from Step 1.

Otherwise, show the full itemized breakdown: one line per check, grouped by category, with ✔/✘ markers, including any `fix-failed` message from Step 2 and the "Could not read the plugin list" message when the plugin list was `unknown`. A `not-checked` login gets a `–` marker and its reason; a `not-logged-in` login gets ✘ and the line "Run `gh auth login --hostname <host>`."

When Step 2 recorded at least one plugin as `fixed`, end the report — in either form — with the line "Run `/reload-plugins` to activate the changes." The doctor cannot run that built-in command itself.

## Maintenance

The lists above are hardcoded here — no external config, no discovery from other skills. When a new skill needs a CLI tool or environment variable, edit the tables by hand and put anything belonging to an optional skill in the optional category.
