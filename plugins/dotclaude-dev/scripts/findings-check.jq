# Shape check of one angle file (<pr-dir>/findings/<angle>.json) of review-pr, run by `findings.sh merge`.
# Input: the parsed angle file. Variables: $a the angle name, $cats the array of allowed category names (from findings-contract.json),
# $missing the array of file names of the findings that are not in the worktree (empty when merge got no worktree).
# Output: {angle, notChecked, findings, warnings}: the findings that are valid, and one text "Skipped <angle> finding <n>: <reasons>" per
# finding that was left out. Nothing here is an error: what is not valid is left out and named, the run goes on.
# jq 1.6 compatible: every `if` has an `else`.

def is_whole: type == "number" and . == floor;
def filled: type == "string" and test("\\S");

def finding_problems:
  . as $f
  | if ($f | type) != "object" then ["is not an object"]
    else
      (["file", "line", "category", "title", "evidence", "suggestion", "severity_score"] - ($f | keys)) as $missing_fields
      | if ($missing_fields | length) > 0 then ["missing field " + ($missing_fields | join(", "))]
        else
          [
            (if $f.file == null or ($f.file | type) == "string" then empty else "file must be a string or null" end),
            (if ($f.file | type) == "string" and (($f.file | length) == 0 or ($f.file | startswith("/")) or any($f.file | split("/")[]; . == ".."))
              then "file must be a relative path inside the repository" else empty end),
            (if ($f.file | type) == "string" and ($missing | any(.[]; . == $f.file)) then "the file is not in the worktree" else empty end),
            (if $f.line == null or ($f.line | is_whole and . >= 1) then empty else "line must be an integer >= 1 or null" end),
            (if $f.endLine == null or ($f.endLine | is_whole and . >= 1) then empty else "endLine must be an integer >= 1 or null" end),
            (if $f.file == null and $f.line != null then "a line needs a file" else empty end),
            (if $f.line == null and $f.endLine != null then "an endLine needs a line" else empty end),
            (if ($f.line | is_whole) and ($f.endLine | is_whole) and $f.endLine < $f.line then "endLine is before line" else empty end),
            (if $cats | any(.[]; . == $f.category) then empty else "category is not in the contract" end),
            (if ($f.title | filled) and ($f.evidence | filled) and ($f.suggestion | filled) then empty else "title, evidence and suggestion must be non-empty text" end),
            (if ($f.severity_score | is_whole) and $f.severity_score >= 0 and $f.severity_score <= 100 then empty else "severity_score must be an integer from 0 to 100" end)
          ]
        end
    end;

if type != "object" or (.findings | type) != "array" then
  {angle: $a, notChecked: "", findings: [], warnings: ["Skipped \($a): the file has no findings list"]}
else
  (.findings | to_entries | map({finding: .value, problems: (.value | finding_problems), n: (.key + 1)})) as $items
  | {
      angle: $a,
      notChecked: (if (.notChecked | type) == "string" then .notChecked else "" end),
      findings: [$items[] | select(.problems | length == 0) | .finding],
      warnings: ((if (.notChecked | type) == "string" then [] else ["Skipped \($a) notChecked: it is not text"] end)
        + [$items[] | select(.problems | length > 0) | "Skipped \($a) finding \(.n): \(.problems | join("; "))"])
    }
end
