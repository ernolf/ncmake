<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# The test loop

How to find out whether a skill helps, and by how much: test cases, runs with and without the skill, assertions, grading, the benchmark, the review with the user, and the next iteration. One run of this procedure is one iteration; do all of its steps before stopping.

Contents: Before the first run · Workspace · Step 1: start the runs · Step 2: assertions · Step 3: time and tokens · Step 4: grade, aggregate, review · Step 5: feedback · The next iteration · Blind comparison · Agents without parallel runs

## Before the first run

The test cases are folders under `evals/` of the skill, in the format of the "Test cases" section of `references/schemas.md`: `prompt.md` with the request, `case.yaml` with what a good result is, `graders/` with one assertion per file (a placeholder at first), and `files/` with input files if the test needs any. Two or three cases are enough to start; real requests with real detail, agreed with the user.

If the skill already has `evals/evals.json`, its tests run together with the case folders; the "evals.json" section of `references/schemas.md` says how they combine. That file belongs to the user: read it, do not change it.

Find out whether Anthropic's skill-creator is installed (look for `scripts/aggregate_benchmark.py` below the skill directories the agent reads). It decides how step 4 goes.

## Workspace

Results go to `<skill-name>-workspace/` beside the skill directory, never inside it. Create directories as they are needed:

```text
<skill-name>-workspace/
├── skill-snapshot/                 only when improving an existing skill
└── iteration-1/
    ├── <case>/                     one per test case, named like its folder in evals/
    │   ├── eval_metadata.json      the prompt and the assertions of this case
    │   ├── with_skill/             a configuration; with one run each, also the run directory
    │   │   ├── outputs/            what the run produced
    │   │   ├── grading.json
    │   │   └── timing.json
    │   └── without_skill/          the baseline (old_skill/ when improving), same contents
    ├── benchmark.json
    └── benchmark.md
```

Keep the names: the aggregation script and the review page read exactly this layout, and they match a case with its previous iteration by its path. A run directory holds `outputs/`, `grading.json` and `timing.json`. A configuration run several times gets one run directory per run (`with_skill/run-1/`, `with_skill/run-2/`); `eval_metadata.json` stays in the case directory.

## Step 1: start the runs

Start every run of the iteration at once, both configurations of every case, so they finish at about the same time. Do not start the runs with the skill first and the baselines later.

The baseline:

- **New skill**: the same prompt without any skill; results to `without_skill/`.
- **Improved skill**: the previous version. Before the first edit, copy the whole skill to `<workspace>/skill-snapshot/` and point the baseline run there; results to `old_skill/`.

Each run is a fresh agent (a subagent where the agent has them) that knows nothing of this conversation. The instruction to it:

```text
Do this task:
- Skill: <path to the skill directory>     (leave out for the baseline without skill)
- Task: <the prompt of the case>
- Input files: <full paths of the files in the case's files/, or "none">
- Save what you produce to: <workspace>/iteration-<N>/<case>/<configuration>/outputs/
- What to save: <what the user cares about, e.g. "the generated CHANGELOG section", "the final CSV">
```

For every case, write `eval_metadata.json` into the case directory of this iteration, beside the configurations. Write it anew in every iteration; it is where the review page takes the prompt from.

```json
{
  "eval_name": "<case>",
  "prompt": "<the prompt, without the settings block of prompt.md>",
  "assertions": []
}
```

## Step 2: assertions

Do not wait idle for the runs. Draft the assertions of every case now, or, where a case already has some (files in `graders/` other than the placeholder, or `expectations` in `evals.json`), read them and check what they really test. Explain them to the user.

A good assertion:

- can be decided from the result, by reading it or better by a script;
- has a wording that says what it checks, so that someone glancing at the benchmark understands it;
- is about the result itself ("the changelog section lists the fix under Fixed"), not about where this procedure stores it ("…in outputs/"), so that it also holds under `claude plugin eval`;
- fails when the task was done badly. One that also passes for a wrong result only creates false confidence.

Results of taste (tone, layout, design) are judged by the user, not by forced assertions; such a case keeps its placeholder.

Save each assertion as its own file in the case's `graders/` (template in `references/schemas.md`), remove the placeholder once there are real ones, and put the same sentences into `assertions` of the case's `eval_metadata.json`.

Tell the user what they will see in the review: per case the prompt, the output, the grades; and the benchmark with pass rates, time and tokens of both configurations.

## Step 3: time and tokens

When a run ends, write its `timing.json` into its run directory at once:

```json
{
  "total_tokens": 84852,
  "duration_ms": 23332,
  "total_duration_seconds": 23.3
}
```

In Claude Code the notification of a finished subagent carries `total_tokens` and `duration_ms`, and nowhere else keeps them: a number not written down at that moment is lost. Process each notification as it arrives. An agent that reports no token count gets `null` there; the duration is then the wall-clock time of the run.

## Step 4: grade, aggregate, review

1. **Grade** every run: an independent grader (a subagent, or the agent itself if it has none) follows the grader's part of `references/grading.md` and writes `grading.json` into the run directory. Its `expectations` use exactly the fields `text`, `passed` and `evidence`; the review page reads these names. Whatever a script can check, a script checks: it is faster, it does not misjudge, and it can be reused in the next iteration.
2. **Aggregate** the benchmark:
   - with Anthropic's skill-creator, from its directory: `python -m scripts.aggregate_benchmark <workspace>/iteration-<N> --skill-name <name>`. It writes `benchmark.json` and `benchmark.md` with pass rate, time and tokens per configuration, mean and standard deviation, and the difference;
   - without it, write both files by hand in the format of `references/schemas.md`; `benchmark.md` is a table of the same figures. List each configuration with the skill before its baseline.
3. **Analyse** the benchmark, as the analyst's part of `references/grading.md` describes: assertions that pass in both configurations and so measure nothing, cases with a wide spread, the price in time and tokens. Append the notes to `notes` in `benchmark.json`, after any notes the script wrote.
4. **Show it to the user.**
   - With Anthropic's skill-creator: start its review page in the background, `python <skill-creator>/eval-viewer/generate_review.py <workspace>/iteration-<N> --skill-name <name> --benchmark <workspace>/iteration-<N>/benchmark.json`, from the second iteration on with `--previous-workspace <workspace>/iteration-<N-1>`. Without a display, `--static <file.html>` writes a page to open by hand; its feedback then arrives as a downloaded `feedback.json`, which goes into the workspace. Use this page rather than a self-made one, and put it in front of the user before grading further on your own.
   - Without it: show per case the prompt, the output (or where the file lies, if it is a document) and the grades in the conversation, then the table of `benchmark.md`, and ask for comments per case.
5. Tell the user what to do: "The results are open: one tab per case with a comment box, one with the benchmark. Tell me when you are through."

## Step 5: feedback

When the user is done, read `feedback.json` (format in `references/schemas.md`), or the comments from the conversation. An empty comment means the result was fine. Spend the improvement on the cases with concrete complaints. Stop the review page if one is running.

## The next iteration

Improve the skill as `SKILL.md` describes under "Improve the skill", then:

1. Run every case again into `iteration-<N+1>/`, baselines included. For a new skill the baseline stays `without_skill`. For an improved one, choose with the user: the version they came with, or the previous iteration.
2. Show the review with the previous iteration beside it.
3. Wait for the user's verdict, read it, improve, repeat.

Stop when the user is satisfied, when all comments are empty, or when an iteration no longer changes anything worth having. Then widen the test set with new cases, especially those that came up in the comments, and run once more before handing over.

## Blind comparison

For the question "is the new version really better?": give an independent judge the two outputs of one case as A and B, without saying which version made which, and let it decide by the comparator's part of `references/grading.md`. Then an analyst, who now gets to know which is which, reads both skills and both transcripts and explains why the winner won, with concrete changes for the loser. It costs two more agents per case and is rarely needed; the review by the user usually answers the question.

## Agents without parallel runs

Where no subagents are available, the loop still works, with less rigour:

- Run the cases one after another. For the run with the skill, read the skill and do the task as instructed. A baseline run in the same conversation is not independent (the agent has read the skill), so skip the baselines, or let the user run them in a fresh session without the skill.
- Skip the benchmark if there are no baselines; the review by the user carries the iteration.
- Grade inline, one assertion after another, by the same rules.
- Blind comparison needs an independent judge; skip it.
