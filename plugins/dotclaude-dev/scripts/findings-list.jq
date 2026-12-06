# The printed list of review-pr, run by `findings.sh rank` with `jq -r` on <pr-dir>/ranked.json. The columns and their order live in `cells`.
# jq 1.6 compatible: every `if` has an `else`.

def where: if .file == null then "(PR-wide)" elif .line == null then .file elif .endLine == null then "\(.file):\(.line)" else "\(.file):\(.line)-\(.endLine)" end;

def severity: .scores | map("\(.label) \(.score) (\(.reviewer))") | join(" / ");

# the cells of one finding, the title last
def cells: [.id, "\(.urgency) \(.urgencyScore)", severity, .fileRisk, "\(.reviewers | length): \(.reviewers | join(", "))", where, .title];

def pad($n): . + ([range(0; $n - length)] | map(" ") | join(""));

def table:
  ([["#", "Urgency", "Severity", "File risk", "Reviewers", "Where", "Title"]] + map(cells)) as $rows
  | ($rows | map(.[0:6]) | transpose | map(map(length) | max)) as $widths
  | $rows | map(. as $r | ([range(0; 6)] | map(. as $i | $r[$i] | pad($widths[$i])) | join("  ")) + "  " + $r[6]);

(["Review of PR #\(.pr) at \(.head[0:7]) · angles: \(if (.angles | length) == 0 then "none" else .angles | join(", ") end)"]
  + (if .mergeDanger then ["PR has merge danger: one-way (not part of the rating)"] else [] end)
  + [""]
  + (if (.findings | length) == 0 then ["No findings."] else (.findings | table) end)
  + (.notChecked | to_entries | map(select(.value != "")) | if length == 0 then [] else [""] + map("Not checked by \(.key): \(.value)") end)
  + (.warnings | if length == 0 then [] else [""] + . end)
) | join("\n")
