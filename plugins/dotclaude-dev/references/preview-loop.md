# Preview loop: the follow-up dialogs

The three "Change ..." options of the Step 7 dialog of `create-pr` open a follow-up dialog. `create-pr` reads this file once, before the first dialog of the loop. The main dialog and the loop rule stay in the skill.

## The dialogs

The three follow-up dialogs are single-select too, so each option can carry a `preview` with the current text of what it changes. The author picks one entry, you ask for the correction as a plain text prompt (except "Draft or ready", which toggles without asking), apply it, re-render the combined preview and ask the question of the main dialog again. To change several things, the author goes round the loop again.

| Dialog | Options | Preview of each option | The correction |
| --- | --- | --- | --- |
| Change body | What, Why, File risk, Merge danger | the current text of that section (Merge danger: "(none, two-way)" when empty) | updates `<body>`; File risk keeps the format of `pr-body.md`; Merge danger sets `<merge-danger>` (empty means two-way) and rebuilds its section, so Step 8 finds both in agreement |
| Change title or labels | Title, Labels | the current `<title>` (or "(missing, needs your input)"), the current `<selected-labels>` | a corrected label goes through the Step 4 verification, a failing one is not set and the preview says so |
| Change links or draft state | Issue links, CodeQL alert links, Draft or ready | the current `Closes` lines (or "none"), the current alerts (or "none"), the current `<draft-state>` | see below |

## A corrected link

A corrected issue or alert list goes through the checks of Step 2 or 3 (not found, already closed, fixed or dismissed). Then rebuild only what is derived from the links mechanically: `<closes>`, `<issue-context>` or `<codeql-context>`, and the `## Closes` section. If a new open alert flags a file, raise that file as `file-risk.md` says, take it out of a group, and update `<file-risk>` and the body. The Why, the labels and the title are not re-derived: the author already approved them. Add the note "Why, labels and title were not re-derived from the new links." to the next preview. "Draft or ready" toggles `<draft-state>` between "Draft" and "Ready for review".
