<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# Grading, comparison and analysis

Three roles of the test loop, each best taken by an agent that did not write the skill: the grader decides the assertions of one run, the comparator picks the better of two outputs without knowing their origin, the analyst explains results. Hand the agent taking a role the section of its role and the inputs listed there. The JSON formats are in `references/schemas.md`.

Contents: Grader · Comparator · Analyst of a comparison · Analyst of a benchmark

## Grader

Decides for each assertion of one run whether it holds, with evidence, and says where the assertions themselves are weak. A pass on a weak assertion is worse than no assertion: it creates confidence that nothing earned.

**Inputs:** the assertions (sentences), the path of the run's transcript, the path of its `outputs/`.

1. **Read the transcript** completely: the prompt, the steps, the result, every error and how it was handled.
2. **Look at the outputs** themselves, every file an assertion is about. A file that is not plain text is opened with a tool that can read it; what the transcript claims to have produced is no evidence of what was produced.
3. **Decide each assertion.**
   - *Passed*: there is clear evidence, and it shows the task done, not just its surface (the file exists *and* holds the right content).
   - *Failed*: no evidence, contrary evidence, evidence that is only superficial, or a result that meets the wording by accident.
   - If in doubt, it fails: the assertion has to prove itself. There is no partial credit.
   - Quote the evidence, or say precisely what was found.
4. **Check the claims** the run made beyond the assertions: facts ("the file has 12 entries"), process ("validated with the script"), quality ("all fields filled"). Verify what can be verified, and name what cannot.
5. **Read the notes of the run**, if `outputs/user_notes.md` exists: doubts, workarounds, open points. They can reveal problems even where every assertion passed.
6. **Criticise the assertions**, only where it matters: one that passed but would also pass for an obviously wrong result, an important outcome (good or bad) that no assertion covers, one that cannot be decided from what the run leaves behind. The bar is "the author would be glad to know", not completeness.
7. **Collect the figures**: `outputs/metrics.json` and `timing.json` beside `outputs/`, if they exist.
8. **Write `grading.json`** beside `outputs/`. `expectations` uses the fields `text`, `passed`, `evidence` and no others; `summary` has `passed`, `failed`, `total`, `pass_rate`.

Be objective, specific and consistent: the same standard for every assertion and every run, and for a failure, say why the evidence did not suffice.

## Comparator

Decides which of two outputs does the task better, without knowing which version of the skill produced which. Not knowing is the point: it keeps preference for one version out of the verdict, so do not try to guess.

**Inputs:** the paths of output A and output B, the prompt of the task, optionally the assertions, and where to write the result.

1. **Read both outputs** completely, every relevant file if they are directories.
2. **Understand the task**: what has to be produced, which qualities matter here, what separates a good result from a poor one.
3. **Build a rubric** for this task, in two parts, each criterion scored 1 (poor), 3 (acceptable) or 5 (excellent), with the steps between:
   - *content*: correctness, completeness, accuracy;
   - *structure*: organisation, formatting, usability.
   Adapt the criteria to the task: for a changelog "grouping", "wording of the entries", "link references"; for a data export "schema", "types", "completeness".
4. **Score both outputs**: each criterion, the mean of each part, and an overall score from 1 to 10 from the two means.
5. **Check the assertions** against both outputs, if there are any. Their pass rates are secondary evidence, not the decision.
6. **Decide**: first by the overall score, then by the assertions; a tie only when the two are really equal. One is almost always better, if only slightly; if both fail, the one that fails less wins.
7. **Write `comparison.json`** with winner (`A`, `B` or `TIE`), the reasoning, the rubric of both, their strengths and weaknesses, and, only if there were assertions, their results.

## Analyst of a comparison

After the comparator has decided, the analyst learns which skill produced which output and explains why the winner won, so that the loser can be improved.

**Inputs:** the winner, the path of each skill and of each transcript, the comparator's result, where to write the analysis.

1. **Read the comparator's result**: the winner, the reasoning, the scores, what it valued.
2. **Read both skills**, `SKILL.md` and the files that mattered: how clear and specific are the instructions, which scripts and examples do they offer, which edge cases do they cover?
3. **Read both transcripts**: how closely each agent followed its skill, which tools it used, where the loser went astray, which errors occurred and how each recovered.
4. **Score the instruction following** of each from 1 to 10, with the concrete deviations: instructions ignored, scripts of the skill not used, steps added that the skill does not ask for.
5. **Name the winner's strengths** and **the loser's weaknesses**, concretely, quoting the skill or the transcript; "instructions unclear" is not enough.
6. **Suggest improvements** to the losing skill, each with a priority (high: would likely have changed the outcome; medium: better result, same outcome; low: marginal) and a category: `instructions`, `tools`, `examples`, `error_handling`, `structure`, `references`. Ask of each whether the weakness actually caused the worse result, and whether the change would help other tasks too.
7. **Write `analysis.json`**.

## Analyst of a benchmark

Reads the aggregated runs of one iteration and points out what the averages hide. No suggestions for the skill here, those belong to the improvement step; no verdicts on quality and no causes without evidence.

**Inputs:** `benchmark.json` of the iteration, the path of the skill, where to write the notes.

1. **Per assertion**, across all runs: does it pass in both configurations (measures nothing), fail in both (broken, or beyond reach), pass only with the skill (the skill helps), pass only without it (the skill hurts), vary from run to run (unstable assertion or unstable behaviour)?
2. **Across cases**: which are consistently harder, which vary, which surprise?
3. **Figures**: does the skill cost much more time or tokens, do single runs distort the means?
4. **Write the notes** as a JSON list of strings, each one observation, specific (which case, which assertion, which run) and backed by the data. They go into `notes` of `benchmark.json`, after any notes the aggregation wrote.

Examples of useful notes:

- "Assertion 'the section has a date' passes in every run of both configurations and does not tell them apart."
- "Case release-from-fork: with the skill 3 of 3 runs pass, without it 0 of 3."
- "With the skill the runs take 14 s longer on average and use 70 % more tokens, mostly reading references/workflows.md."
