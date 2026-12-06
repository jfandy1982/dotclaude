# Urgency and order of the merged findings of review-pr, run by `findings.sh rank` on <pr-dir>/merged.json.
# Variables: $body (the output of pr-body-parse.jq for the PR body), $contract (findings-contract.json, as the one element of a --slurpfile
# array), $pr (pr.json, same). Output: {pr, head, angles, notChecked, warnings, mergeDanger (true or false), findings}, each finding as merged plus
# severityLabel, fileRisk (Critical, Medium or Low), urgencyScore, urgency and a label per score, sorted by urgencyScore, severityScore,
# file risk (Critical first) and id.
# urgencyScore = min(100, highest score + the risk term of the contract for the file risk). Bands and risk terms come from the contract.
# shortcut: one {a,b} group per file pattern is expanded, upgrade when a real PR body names more than one group in one bullet.
# jq 1.6 compatible: every `if` has an `else`.

$contract[0] as $c
| $pr[0] as $p

| def band($score): $c.bands | map(select(.min <= $score)) | .[0];

  # a pattern with one {a,b} group becomes the list of its spellings
  def expand:
    if test("\\{[^}]*\\}") then
      capture("^(?<pre>[^{]*)\\{(?<alts>[^}]*)\\}(?<post>.*)$") as $m | $m.alts | split(",") | map($m.pre + . + $m.post)
    else [.] end;

  # a pattern that ends with "/" is a folder, anything else is one path
  def names($file): . as $pat | if endswith("/") then $file | startswith($pat) else $file == $pat end;

  def patterns($bucket): [$body.fileRisk[$bucket][] | capture("^`(?<p>[^`]+)`")? | .p];
  def hit($file; $bucket): any(patterns($bucket)[] | expand[]; names($file));

  # the file risk of a file: the highest bucket that names it, Medium when none does (the rubric default for an unrecognized file)
  def bucket($file):
    if $file == null or $body.fileRisk.state != "ok" then "Medium"
    elif hit($file; "Critical") then "Critical"
    elif hit($file; "Medium") then "Medium"
    elif hit($file; "Low") then "Low"
    else "Medium" end;

  def risk_order: {Critical: 0, Medium: 1, Low: 2};

  {
    pr: $p.number,
    head: $p.headRefOid,
    angles: .angles,
    notChecked: .notChecked,
    warnings: (.warnings // []),
    mergeDanger: ($body.mergeDanger != null),
    findings: (.findings
      | map(. as $f
        | bucket($f.file) as $b
        | (($f.severityScore + $c.risk[$b]) | if . > 100 then 100 else . end) as $u
        | $f + {
            severityLabel: band($f.severityScore).label,
            fileRisk: $b,
            urgencyScore: $u,
            urgency: band($u).urgency,
            scores: ($f.scores | map(. + {label: band(.score).label}))
          })
      | sort_by([-.urgencyScore, -.severityScore, risk_order[.fileRisk], (.id | ltrimstr("F") | tonumber)]))
  }
