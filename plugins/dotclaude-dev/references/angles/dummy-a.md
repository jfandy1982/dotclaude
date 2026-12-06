---
name: dummy-a
description: Dummy angle to test the structure of review-pr, returns one fixed finding with an inflated score
applies-to: all
model: haiku
effort: low
---

# Dummy angle A

This angle is a stand-in to test the structure of `review-pr`. It reviews nothing. Replace or delete it when the first real angle exists.

1. In `<worktree>` run `git diff --name-only <merge-base> <head>` and take the first path in alphabetical order. Call it `<first-file>`.
2. Write exactly the following to `<pr-dir>/findings/dummy-a.json`, with `<first-file>` replaced by that path and nothing else changed:

```json
{
  "findings": [
    {
      "file": "<first-file>",
      "line": 1,
      "endLine": 5,
      "category": "bug",
      "title": "DUMMY A: inflated score",
      "evidence": "DUMMY: not a real quote",
      "suggestion": "DUMMY: nothing to change",
      "severity_score": 92
    }
  ],
  "notChecked": "Dummy angle: nothing was really reviewed."
}
```
