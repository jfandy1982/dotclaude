# File risk rubric

How `create-pr` classifies, groups and ranks the changed files for the `## File risk` section of the PR body. `create-pr` reads this file once, in Step 5. The format of the section is defined in `pr-body.md`.

## Classify

Classify each file of `<file-table>`. Use `<issue-context>` (Step 2), `<codeql-context>` (Step 3) and the label descriptions fetched in Step 4 as additional signal.

| Risk | File characteristics |
| --- | --- |
| **Critical** | Auth/security logic, core business rules, data models, DB migrations, and the deletion of a file of one of these kinds |
| **Medium** | Service methods, DTOs, state management, API contracts, CI/CD workflows (`.github/workflows/*`); default for unrecognized files |
| **Low** | Tests, renaming, styling/templates, README, config files |

Classify by what actually changed in the diff, not just the file name — e.g. a one-line version bump in `package-lock.json` stays Low, while hundreds of changed lines from a major upgrade may warrant a higher classification. For a generated file the numbers in `<file-table>` are the evidence (Step 1 says when to read more).

Also weigh each file against the PR's overall intent, not just its own diff in isolation — the same file pair can rank differently depending on what the PR is actually about. In a dependency-update PR, `package.json` is the intentional change and outranks `package-lock.json`, which is just the mechanical follow-on. In a feature PR that happens to add a dependency, the reverse holds — `package-lock.json` (and often `package.json` itself) is a low-risk side effect, and the real risk sits in the feature code elsewhere in the diff. Derive the PR's overall intent from the branch context gathered in Step 1 (commit messages, branch name, dominant change) rather than reasoning about each file in a vacuum.

Use the fetched label descriptions (Step 4) as an additional signal for which areas/topics matter in this repo — e.g. a label described as covering authentication or data access raises attention on `src/users/user.service.ts`; a label described as CI or infrastructure raises attention on `.github/workflows/ci.yml`. Only apply this when a label's description clearly maps to the changed files — don't force a connection that isn't there.

A file flagged by a linked CodeQL alert (`<codeql-context>` from Step 3, matched by the alert's `path`) is raised at least to the risk level for the alert's `severity`: `critical` or `high` → Critical, `medium` → Medium, `low` → Low. This only raises a file, it never lowers one, and `null` means no severity: no raise. Only an alert with state `open` raises a file; a `fixed` or `dismissed` alert the author chose to include is context only. Don't let the file's own name-based default (e.g. `src/users/user.service.ts`, normally Medium) undersell a file with an open security finding on it.

When in doubt, classify up rather than down.

## Grouping

Group files that change together, so real risk is not buried in a long list. `pr-body.md` defines what a group is and which files can never be in one; this section is only the judgment. Decide per PR from everything gathered above (diff, intent, issue, CodeQL alert, labels). Examples, not a complete list:

- the `.ts`, `.spec.ts`, `.scss` and `.html` of one new component → one group, named as the component
- a script, its tests and its fixtures → one group per kind
- a folder of test fixtures → the directory as one entry

## Ranking

Within a subsection, two files can share the same bucket but not the same severity — e.g. `db/migrations/0042_drop_users_legacy_id.sql` and `src/users/user.service.ts` can both be Critical, but the migration mutates persisted data and is hard to roll back, while the service change is contained and easy to revert with a follow-up PR. Order entries within each subsection by that severity (irreversibility and blast radius first), falling back to alphabetical by path only when two files are genuinely comparable in severity.
