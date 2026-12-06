---
name: dummy-b
description: Dummy angle to test the structure of review-pr, returns one finding that overlaps with dummy-a and one of its own
applies-to: all
model: haiku
effort: low
---

# Dummy angle B

This angle is a stand-in to test the structure of `review-pr`. It reviews nothing. Replace or delete it when the first real angle exists.

1. In `<worktree>` run `git diff --name-only <merge-base> <head>`. Take the first path in alphabetical order as `<first-file>` and the second as `<second-file>`; when the PR changes only one file, both are the same path.
2. Write exactly the following to `<pr-dir>/findings/dummy-b.json`, with `<first-file>` and `<second-file>` replaced by those paths and nothing else changed:

```json
{
  "findings": [
    {
      "file": "<first-file>",
      "line": 3,
      "endLine": null,
      "category": "bug",
      "title": "DUMMY B: the same problem, rated low",
      "evidence": "DUMMY: not a real quote",
      "suggestion": "DUMMY: nothing to change",
      "severity_score": 20
    },
    {
      "file": "<second-file>",
      "line": 1,
      "endLine": null,
      "category": "tests",
      "title": "DUMMY B: a finding of its own",
      "evidence": "DUMMY: not a real quote",
      "suggestion": "DUMMY: nothing to change",
      "severity_score": 55
    }
  ],
  "notChecked": "Dummy angle: nothing was really reviewed."
}
```
