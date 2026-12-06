# Merge of the duplicate findings of all angles of review-pr, run by `findings.sh merge` with `jq -s`.
# Input: one object {angle, notChecked, findings, warnings} per angle (the output of findings-check.jq), in the order of the angle names.
# Output: {angles, notChecked: {<angle>: text}, warnings (all texts of the angles), findings: [merged]}; a merged finding has id, file, line, endLine, category, title, evidence,
# suggestion (the text of the finding with the highest score; on a tie the first angle by name), severityScore (that highest score),
# scores [{reviewer, score}] (highest first) and reviewers (the angle names in that order, each once).
# Two findings are one when they have the same file, the same category (not "other") and both a line, and their line ranges
# line..(endLine or line) overlap or touch; a chain of overlaps is one group. Everything else stays apart.
# jq 1.6 compatible: every `if` has an `else`.

def last_line: .endLine // .line;

# the groups of one file and category, ranges folded from the first line on
def fold_ranges:
  sort_by(.line)
  | reduce .[] as $f ([];
      if length > 0 and $f.line <= (.[-1] | map(last_line) | max)
      then .[-1] += [$f]
      else . + [[$f]]
      end);

def groups:
  . as $all
  | [ $all[] | select(.file == null or .line == null or .category == "other") | [.] ]
    + ([ $all[] | select(.file != null and .line != null and .category != "other") ]
       | group_by([.file, .category]) | map(fold_ranges) | add // []);

def merged:
  sort_by([-.severity_score, .reviewer]) as $by_score
  | $by_score[0] as $best
  | ($by_score | map(.line) | map(select(. != null)) | min) as $first
  | ($by_score | map(last_line) | map(select(. != null)) | max) as $last
  | {file: $best.file, line: $first, endLine: (if $last == $first then null else $last end), category: $best.category,
     title: $best.title, evidence: $best.evidence, suggestion: $best.suggestion, severityScore: $best.severity_score,
     scores: ($by_score | map({reviewer, score: .severity_score})),
     reviewers: ($by_score | map(.reviewer) | reduce .[] as $r ([]; if index([$r]) != null then . else . + [$r] end))};

sort_by(.angle) as $angles
| [ $angles[] | .angle as $a | .findings[] | . + {reviewer: $a} ] as $flat
| {
    angles: ($angles | map(.angle)),
    notChecked: ($angles | map({key: .angle, value: .notChecked}) | from_entries),
    warnings: ($angles | map(.warnings // []) | add // []),
    findings: ([ $flat | groups[] | merged ]
      | sort_by([(.file == null), .file, .line, .category])
      | to_entries | map(.value + {id: "F\(.key + 1)"}))
  }
