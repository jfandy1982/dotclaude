# One-line summary of a PR body for review-pr, from what pr-body-parse.jq prints.
# Input: the parsed body (jq -Rs -f pr-body-parse.jq body.txt | jq -c -f pr-context-line.jq).
# Output: {line, warnings}
#   line      PR context: File risk <buckets> · Merge danger: <one-way or two-way> · Closes: <#numbers or none>
#   warnings  one text per problem, File risk first (a missing or empty File risk section, an empty Merge danger section, a Closes section without a number)
# jq 1.6 compatible: every `if` has an `else`.

([.fileRisk | to_entries[] | select(.key | IN("Critical", "Medium", "Low")) | select(.value | length > 0) | .key]
  | sort_by({Critical: 0, Medium: 1, Low: 2}[.])) as $buckets
| {
    line: ("PR context: File risk " + (if ($buckets | length) == 0 then "none" else ($buckets | join(", ")) end)
      + " · Merge danger: " + (if .mergeDanger == null then "two-way" else "one-way" end)
      + " · Closes: " + (if (.closes.numbers | length) == 0 then "none" else (.closes.numbers | map("#\(.)") | join(", ")) end)),
    warnings: (
      (if .fileRisk.state == "missing"
        then ["Warning: the PR body has no `## File risk` section, so the review has no per-file risk."]
        else [] end)
      + (if .fileRisk.state == "empty"
        then ["Warning: the `## File risk` section has no file entries in the expected format, so the review has no per-file risk. Its raw text is kept as context."]
        else [] end)
      + (if .mergeDanger == ""
        then ["Warning: the `## Merge danger` section is empty, so it counts as one-way."]
        else [] end)
      + (if .closes.state == "unparsed"
        then ["Warning: the `## Closes` section has no `Closes #<number>` line, so no linked issue is read."]
        else [] end))
  }
