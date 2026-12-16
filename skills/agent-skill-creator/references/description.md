<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# Tuning the description

The description decides whether an agent loads the skill at all. Tune it once the skill itself works and the user agrees it is in good shape: a description tuned to a skill that still changes has to be tuned again.

## When a skill is loaded

The agent sees name and description of every skill it can use and loads one when it judges that the task needs it. It does that mainly for tasks it cannot easily do on its own: a simple one-step request ("read this file", "what does this function return") often does not load any skill, however well the description fits. Multi-step, specialised requests do, when the description matches.

So test requests have to be substantial enough that a skill would help. A request that would not load any skill tests nothing about this one.

## Step 1: the trigger requests

Write about 20 requests in the format of "Trigger requests" in `references/schemas.md`: 8 to 10 that should load the skill, 8 to 10 that should not.

Make them real: what a user would type, with paths, names, context, a typo, casual or formal, of different length. Not "Write a changelog" but:

> my release branch for 2.3.0 is ready and the CHANGELOG still only has the unreleased stuff, can you sort out the section? we skipped 2.2.1 btw

**Should load**: the same intent in different words; requests that do not name the skill or its keyword but plainly need it; unusual uses; cases where this skill competes with another and should win.

**Should not load**: near misses. Requests that share words or ideas with the skill but need something else: a neighbouring task, an ambiguous wording that a keyword match would take, something the skill touches in a context where another tool fits better. A request that is obviously unrelated ("write a sorting function" against a changelog skill) tests nothing.

## Step 2: review with the user

Bad requests make a bad description, so the user checks the set before anything runs.

- With Anthropic's skill-creator: its `assets/eval_review.html` is a page for this. Copy it into the workspace and replace `__EVAL_DATA_PLACEHOLDER__` with the JSON list (as it is, without quotes: it is assigned to a variable), `__SKILL_NAME_PLACEHOLDER__` with the name and `__SKILL_DESCRIPTION_PLACEHOLDER__` with the current description, then open it. The user edits requests, flips "should trigger", adds and removes entries and exports the set; it arrives as `eval_set.json` in their download folder (take the newest, there may be `eval_set (1).json` and so on).
- Without it: show the list in the conversation, as a numbered table with request and yes/no, and take the corrections there.

Save the reviewed set into the workspace.

## Step 3: measure and improve

**With Anthropic's skill-creator, in Claude Code.** Its loop measures by running `claude -p` with each request and watching whether the skill is loaded, so it needs the `claude` command and measures Claude Code only. From the skill-creator directory, in the background:

```bash
python -m scripts.run_loop --eval-set <workspace>/eval_set.json --skill-path <skill> --model <model id of this session> --max-iterations 5 --verbose
```

Use the model the user works with, so the measurement matches what they will see. The loop holds back 40 % of the requests for testing, runs every request 3 times, lets a model propose a better description from what failed, measures again, up to 5 rounds, and returns JSON with `best_description`, chosen by its score on the held-back requests, not on the ones it learned from. Report the round and the scores to the user while it runs. It takes a while, and every request is a real, billed run: say so before starting it.

**Otherwise, by hand:**

1. For each request, open a fresh session of the agent in a directory where the skill is installed, give it the request, and note whether it loaded the skill (most agents show the skill they activate; Gemini CLI asks for consent on `activate_skill`). Each run is a real run: agree with the user beforehand how many, and let them do it if the agent runs on their side.
2. Look at the misses: should-load requests that did not load it, should-not requests that did. Rewrite the description so that it names the situations it missed and draws the line the near misses crossed. Keep it general: it has to work for requests nobody wrote down, so describe the kind of task, not the test request.
3. Measure the rewritten description on the same requests, keep the better one, at most a few rounds.

Keep the description within the 1024 characters of the specification; `make lint-agents` checks it.

## Step 4: apply it

Put the best description into the frontmatter of `SKILL.md`, and the same into the stub in `.claude/skills/<name>/SKILL.md` (`make lint-agents` reports a stub whose frontmatter differs). Show the user the old and the new description side by side, with the scores of both.
