# Shape check of one angle file (<pr-dir>/findings/<angle>.json) of review-pr, run by `findings.sh validate`.
# Input: the parsed angle file. Variables: $a the angle name, $cats the array of allowed category names (from findings-contract.json).
# Output: an array of problem texts, each starting with the angle name; empty when the file is valid.
# jq 1.6 compatible: every `if` has an `else`.

def is_whole: type == "number" and . == floor;
def filled: type == "string" and test("\\S");

def finding_problems($i):
  . as $f
  | ("\($a): finding \($i + 1): ") as $p
  | if ($f | type) != "object" then [$p + "is not an object"]
    else
      (["file", "line", "category", "title", "evidence", "suggestion", "severity_score"] - ($f | keys)) as $missing
      | if ($missing | length) > 0 then [$p + "missing field " + ($missing | join(", "))]
        else
          [
            (if $f.file == null or ($f.file | type) == "string" then empty else $p + "file must be a string or null" end),
            (if ($f.file | type) == "string" and (($f.file | length) == 0 or ($f.file | startswith("/")) or any($f.file | split("/")[]; . == ".."))
              then $p + "file must be a relative path inside the repository" else empty end),
            (if $f.line == null or ($f.line | is_whole and . >= 1) then empty else $p + "line must be an integer >= 1 or null" end),
            (if $f.endLine == null or ($f.endLine | is_whole and . >= 1) then empty else $p + "endLine must be an integer >= 1 or null" end),
            (if $f.file == null and $f.line != null then $p + "a line needs a file" else empty end),
            (if $f.line == null and $f.endLine != null then $p + "an endLine needs a line" else empty end),
            (if ($f.line | is_whole) and ($f.endLine | is_whole) and $f.endLine < $f.line then $p + "endLine is before line" else empty end),
            (if $cats | any(.[]; . == $f.category) then empty else $p + "category is not in the contract" end),
            (if ($f.title | filled) and ($f.evidence | filled) and ($f.suggestion | filled) then empty else $p + "title, evidence and suggestion must be non-empty text" end),
            (if ($f.severity_score | is_whole) and $f.severity_score >= 0 and $f.severity_score <= 100 then empty else $p + "severity_score must be an integer from 0 to 100" end)
          ]
        end
    end;

if type != "object" or (.findings | type) != "array" then ["\($a): the file must be an object with a findings array"]
else
  (if (.notChecked | type) == "string" then [] else ["\($a): notChecked must be a string"] end)
  + ([.findings | to_entries[] | .key as $i | .value | finding_problems($i)] | add // [])
end
