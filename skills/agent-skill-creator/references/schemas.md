<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# File formats

The files of the test loop. The field names are an interface: the aggregation script and the review page of Anthropic's skill-creator, and `claude plugin eval` of Claude Code, read exactly these names, so keep them even where you write the files by hand.

Contents: Test cases · evals.json · eval_metadata.json · grading.json · metrics.json · timing.json · benchmark.json · feedback.json · comparison.json · analysis.json · history.json · Trigger requests

## Test cases

One folder per test under `evals/` of the skill:

```text
evals/
└── <case>/
    ├── prompt.md          settings, then the request as the user would type it
    ├── case.yaml          the name, and what a good result is
    ├── graders/           one assertion per file; a placeholder until there are real ones
    ├── files/             input files, only if the test needs any
    └── place-files.sh     only with files/, see below
```

**Case name**: the folder name; lowercase letters, digits and hyphens, beginning with a letter, saying what is tested (`release-from-fork`). Not `results`, `mocks` or `node_modules` (the CLI uses them), not `files` (older skills keep input files in `evals/files/`), not `true`, `false` or `null` (YAML would not read them as text).

**`prompt.md`**: this settings block unchanged, then the request.

```markdown
---
tags: [agent-skill-creator]
max_turns: 20
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash]
---

The request, exactly as a user would type it.
```

Only `claude plugin eval` uses the settings: `max_turns` and `timeout_seconds` limit a run, `allowed_tools` is what a run may use, `tags` filter. An unknown key makes the case fail to load. No prose in the settings block: it ends at the first `---`, wherever that stands.

**`case.yaml`**: the schema version in quotes (unquoted it is a number and the case does not load), the name, and the expected outcome as an indented block, so nothing in it needs escaping.

```yaml
schema_version: "1.1"
name: release-from-fork
expected_outcome: |
  What a good result looks like, in a few sentences.
```

**`graders/NN-few-words.md`**: one assertion per file, numbered to keep the order (`01-lists-fix-under-fixed.md`). The header is always the same; the CLI ignores a file without it.

```markdown
---
type: llm
focus: trace
weight: 1
---

The changelog section lists the retry fix under Fixed.
```

`focus: trace` lets the judge of the CLI see what was done, not only the final answer; equal weights make its score the pass rate of this loop. A case without a grader does not load, so every new case starts with the placeholder `graders/01-expected-output.md`: the same header, and the body `The result matches this description: <the expected outcome>` (or `The response completes the task the prompt asks for.` when there is no description). It stays until the case has real assertions and is never graded in this loop. Graders of another `type` (`regex`, `file_exists`, `tool_used`, `tool_order`, `baseline`) were written for the CLI; keep them, and grade what each describes as well as the outputs and the transcript allow.

**Input files**: in `files/`; the runs of the loop get their paths. For the CLI, the request ends with a line `Input files: orders.csv, notes.txt`, `place-files.sh` beside `prompt.md` copies them:

```bash
#!/usr/bin/env bash
set -eu
cp -R "$(dirname "$0")/files/." .
```

and `case.yaml` names it:

```yaml
context:
  scaffold_script: place-files.sh
```

**With the CLI** (Claude Code, a release that has `claude plugin eval`): from the skill directory, `claude plugin eval . --allow-tools Write,Edit,Bash`, with `--scaffold` when a case has input files. It runs each case folder with and without the skill (not `evals.json`) and writes its report below `evals/results/`. These are real, billed runs: offer it, do not just start it.

## evals.json

The older format, one file `evals/evals.json` for all tests. Read it, run its tests, do not write it.

```json
{
  "skill_name": "example-skill",
  "evals": [
    {
      "id": 1,
      "prompt": "The request",
      "expected_output": "What a good result is",
      "files": ["evals/files/sample.csv"],
      "expectations": ["The result includes X", "The skill's script Y was used"]
    }
  ]
}
```

| evals.json | case folder |
| --- | --- |
| `skill_name` and `id` | the case name, see below |
| `prompt` | body of `prompt.md` |
| `expected_output` | `expected_outcome` in `case.yaml` |
| `files` (relative to the skill) | copies in `files/` of the case |
| each entry of `expectations` (some files say `assertions`; read both) | one file in `graders/` |

**Case name of an entry**: `<skill>-<label>`.

1. Slug of a text: lowercase, its first 8 words, every run of characters other than `a-z` and `0-9` becomes one hyphen, cut to 48 characters, no hyphen at either end.
2. `<skill>`: slug of `skill_name`, else of `name` in `SKILL.md`, else `eval`.
3. `<label>`: slug of the entry's `eval_name`, else of its `name`, else of its `id`, else its position as three digits (`001`).
4. Equal case names: the later ones get `-2`, `-3`, ….

**Both together**: the tests of a run are all case folders, plus every entry of `evals.json` whose case name is not a folder. The folder is the newer version and wins. A changed test is written as a folder with the test's case name, and the file stays as it is. If the user wants everything moved, write one folder per entry, then ask before removing the file.

## eval_metadata.json

In each case directory of an iteration. The review page takes the prompt from here.

```json
{
  "eval_name": "release-from-fork",
  "prompt": "The request, without the settings block",
  "assertions": ["The changelog section lists the retry fix under Fixed."]
}
```

`assertions` holds the real assertions, never the placeholder.

## grading.json

In each run directory, written by the grader.

```json
{
  "expectations": [
    {"text": "The changelog section lists the retry fix under Fixed.", "passed": true, "evidence": "outputs/CHANGELOG.md line 12: '- retry on a lost connection'"},
    {"text": "The section has a link reference.", "passed": false, "evidence": "No [1.4.0]: line in outputs/CHANGELOG.md."}
  ],
  "summary": {"passed": 1, "failed": 1, "total": 2, "pass_rate": 0.5},
  "execution_metrics": {"tool_calls": {"Read": 5, "Bash": 8}, "total_tool_calls": 13, "total_steps": 6, "errors_encountered": 0, "output_chars": 12450, "transcript_chars": 3200},
  "timing": {"executor_duration_seconds": 165.0, "grader_duration_seconds": 26.0, "total_duration_seconds": 191.0},
  "claims": [
    {"claim": "All entries since v1.3.0 are included", "type": "factual", "verified": true, "evidence": "git log v1.3.0.. has 7 conventional commits, 7 entries listed"}
  ],
  "user_notes_summary": {"uncertainties": [], "needs_review": [], "workarounds": []},
  "eval_feedback": {
    "suggestions": [{"assertion": "The section has a link reference.", "reason": "Passes for any link; check that it points to the compare URL of the new tag."}],
    "overall": "One assertion checks presence only."
  }
}
```

`expectations` with exactly `text`, `passed`, `evidence`; `summary` with the counts; `execution_metrics` copied from `metrics.json`, `timing` from `timing.json`, if they exist; `claims` with `type` `factual`, `process` or `quality`; `user_notes_summary` from the run's notes; `eval_feedback` only when there is something worth saying.

## metrics.json

Optional, in `outputs/`, written by the run itself if it counts.

```json
{
  "tool_calls": {"Read": 5, "Write": 2, "Bash": 8},
  "total_tool_calls": 15,
  "total_steps": 6,
  "files_created": ["CHANGELOG.md"],
  "errors_encountered": 0,
  "output_chars": 12450,
  "transcript_chars": 3200
}
```

## timing.json

In each run directory, written the moment the run ends.

```json
{
  "total_tokens": 84852,
  "duration_ms": 23332,
  "total_duration_seconds": 23.3,
  "executor_start": "2026-01-15T10:30:00Z",
  "executor_end": "2026-01-15T10:32:45Z",
  "executor_duration_seconds": 165.0,
  "grader_start": "2026-01-15T10:32:46Z",
  "grader_end": "2026-01-15T10:33:12Z",
  "grader_duration_seconds": 26.0
}
```

Only the first three are needed; `total_tokens` is `null` where the agent reports no count.

## benchmark.json

In the iteration directory; from the aggregation script or by hand.

```json
{
  "metadata": {
    "skill_name": "release-helper",
    "skill_path": "/path/to/release-helper",
    "executor_model": "<model id>",
    "analyzer_model": "<model id>",
    "timestamp": "2026-01-15T10:30:00Z",
    "evals_run": ["release-from-fork", "first-release"],
    "runs_per_configuration": 3
  },
  "runs": [
    {
      "eval_id": "release-from-fork",
      "eval_name": "release-from-fork",
      "configuration": "with_skill",
      "run_number": 1,
      "result": {"pass_rate": 0.85, "passed": 6, "failed": 1, "total": 7, "time_seconds": 42.5, "tokens": 3800, "tool_calls": 18, "errors": 0},
      "expectations": [{"text": "…", "passed": true, "evidence": "…"}],
      "notes": []
    }
  ],
  "run_summary": {
    "with_skill": {
      "pass_rate": {"mean": 0.85, "stddev": 0.05, "min": 0.8, "max": 0.9},
      "time_seconds": {"mean": 45.0, "stddev": 12.0, "min": 32.0, "max": 58.0},
      "tokens": {"mean": 3800, "stddev": 400, "min": 3200, "max": 4100}
    },
    "without_skill": {
      "pass_rate": {"mean": 0.35, "stddev": 0.08, "min": 0.28, "max": 0.45},
      "time_seconds": {"mean": 32.0, "stddev": 8.0, "min": 24.0, "max": 42.0},
      "tokens": {"mean": 2100, "stddev": 300, "min": 1800, "max": 2500}
    },
    "delta": {"pass_rate": "+0.50", "time_seconds": "+13.0", "tokens": "+1700"}
  },
  "notes": ["Assertion 'the section has a date' passes in every run of both configurations."]
}
```

- `configuration` is the name of the configuration directory (`with_skill`, `without_skill`, `old_skill`); the review page groups by it. Not `config`.
- `pass_rate` and the other figures of a run sit in `result`, not at the top of the run.
- `time_seconds` and `tokens` are `null` where a run recorded none; the summary then covers only the runs that did, and is `null` when none did.
- `delta` is the first configuration minus the second, as strings with a sign; `null` with a single configuration, or where a figure is missing.
- `notes`: the script's notes first, then the analyst's.

## feedback.json

Written by the review page when the user submits.

```json
{
  "reviews": [
    {"run_id": "release-from-fork-with_skill", "feedback": "the date is in the wrong format", "timestamp": "…"},
    {"run_id": "first-release-with_skill", "feedback": "", "timestamp": "…"}
  ],
  "status": "complete"
}
```

An empty `feedback` means the result was fine.

## comparison.json

Written by the comparator.

```json
{
  "winner": "A",
  "reasoning": "A lists every entry and links the tag; B misses two fixes.",
  "rubric": {
    "A": {"content": {"correctness": 5, "completeness": 5, "accuracy": 4}, "structure": {"organization": 4, "formatting": 5, "usability": 4}, "content_score": 4.7, "structure_score": 4.3, "overall_score": 9.0},
    "B": {"content": {"correctness": 3, "completeness": 2, "accuracy": 3}, "structure": {"organization": 3, "formatting": 2, "usability": 3}, "content_score": 2.7, "structure_score": 2.7, "overall_score": 5.4}
  },
  "output_quality": {
    "A": {"score": 9, "strengths": ["complete"], "weaknesses": ["one long line"]},
    "B": {"score": 5, "strengths": ["readable"], "weaknesses": ["two fixes missing"]}
  },
  "expectation_results": {
    "A": {"passed": 4, "total": 5, "pass_rate": 0.8, "details": [{"text": "…", "passed": true}]},
    "B": {"passed": 3, "total": 5, "pass_rate": 0.6, "details": [{"text": "…", "passed": true}]}
  }
}
```

`winner` is `A`, `B` or `TIE`; `expectation_results` only when there were assertions.

## analysis.json

Written by the analyst of a comparison.

```json
{
  "comparison_summary": {"winner": "A", "winner_skill": "path/to/A", "loser_skill": "path/to/B", "comparator_reasoning": "…"},
  "winner_strengths": ["Step 3 names the script that collects the commits"],
  "loser_weaknesses": ["'Summarise the changes' left the grouping to the agent"],
  "instruction_following": {
    "winner": {"score": 9, "issues": ["skipped the optional dry run"]},
    "loser": {"score": 6, "issues": ["did not use the template of assets/"]}
  },
  "improvement_suggestions": [
    {"priority": "high", "category": "instructions", "suggestion": "Name the groups and their order", "expected_impact": "Consistent sections"}
  ],
  "transcript_insights": {"winner_execution_pattern": "read skill → script → template → check", "loser_execution_pattern": "read skill → three attempts → no check"}
}
```

## history.json

Optional, at the top of the workspace, when several versions compete.

```json
{
  "started_at": "2026-01-15T10:30:00Z",
  "skill_name": "release-helper",
  "current_best": "v2",
  "iterations": [
    {"version": "v0", "parent": null, "expectation_pass_rate": 0.65, "grading_result": "baseline", "is_current_best": false},
    {"version": "v1", "parent": "v0", "expectation_pass_rate": 0.75, "grading_result": "won", "is_current_best": false},
    {"version": "v2", "parent": "v1", "expectation_pass_rate": 0.85, "grading_result": "won", "is_current_best": true}
  ]
}
```

`grading_result` is `baseline`, `won`, `lost` or `tie`.

## Trigger requests

The input of the description tuning, a JSON list:

```json
[
  {"query": "a realistic request", "should_trigger": true},
  {"query": "a close call that needs something else", "should_trigger": false}
]
```
