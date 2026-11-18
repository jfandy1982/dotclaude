# Label inference rubric

How `create-pr` infers the suggested labels in Step 4. `create-pr` reads this file once, at the start of that step. The table that maps a commit type to a label stays in the skill, because Step 6 uses it too (heading "Commit type and label").

## The `type:` label

From the branch context gathered in Step 1 (commit messages, branch name, changed files, diff), `<issue-context>` from Step 2, and `<codeql-context>` from Step 3, infer a suggested `type:` label. Conventional commit prefixes are the primary signal (mapped with the table in the skill); changed files, diff content, and any linked issue reinforce or override when the prefix signal is weak or absent. If no clear signal, no `type:` label is inferred.

## The `aspect:` label

From the branch context gathered in Step 1 (changed files, diff content), `<issue-context>` from Step 2, and `<codeql-context>` from Step 3, infer a suggested `aspect:` label. Signal: changed files and diff content, weighed against the fetched label descriptions (Step 4) for topic/area match — e.g. changes concentrated in UI components/templates suggest `aspect: ui`, changes to CLI/API surface suggest `aspect: api`, changes to repo tooling/config suggest `aspect: repo`; a linked CodeQL alert's flagged file path reinforces this same matching (e.g. an alert flagging an auth file alongside a `security` aspect label). No inference is attempted from branch name — too context-dependent to guess reliably. If no clear signal, no `aspect:` label is inferred.

## A label of a linked issue

A `type:` or `aspect:` label that a linked issue carries (from `<issue-context>`) and that exists in the label list is a strong signal: prefer it over a weak or absent signal from the commit prefix or the diff, and keep the note "Linked issue has `<label>`, the diff suggests `<derived guess>`." for the Step 7 preview when the two disagree, so the author can pick.

## Limits

Infer at most one label per prefix (one `type:`, one `aspect:`); the author can change or add labels in the loop.

If no `type:` label could be inferred, leave the slot empty rather than blocking.
