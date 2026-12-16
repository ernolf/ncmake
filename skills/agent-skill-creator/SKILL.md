---
name: agent-skill-creator
description: Create, restructure, test and improve agent skills that follow the Agent Skills specification (agentskills.io), kept in .agents/skills/ with a Claude Code stub in .claude/skills/. Use this skill whenever someone wants to write a new skill, turn AGENTS.md, CLAUDE.md, GEMINI.md, Copilot instructions or the documents they link into skills, move agent instructions of a repository into .agents/skills/, fix what make lint-agents reports about a skill, test or benchmark a skill, compare two versions of one, or make a skill trigger more reliably, even when they only ask for "instructions for the agent" or to "teach the assistant how we work here".
---

<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# agent-skill-creator

A skill is a directory with a `SKILL.md`: a short frontmatter that says what the skill is for and when to use it, and a body of instructions an agent reads once it decides the skill applies. Files beside it (`references/`, `scripts/`, `assets/`) are read or run only when the body sends the agent there. This skill builds such directories so that every agent that supports the [Agent Skills specification](https://agentskills.io/specification) finds and loads them, and tests them until they measurably help.

The work runs in a loop:

1. Find out what the skill is for, and what already exists (agent files, linked documents, habits the user keeps repeating).
2. Write a draft.
3. Write a few realistic test prompts and run them with the skill and without it.
4. Let the user look at the results, and grade what can be checked.
5. Improve the skill from what the results and the user say, and run again.
6. Tune the description, so that the skill is loaded when it should be and not otherwise.
7. Lay it out, check it with `make lint-agents`, hand it over.

Find out where the user stands and join there. Someone who says "make me a skill for our release process" starts at step 1. Someone with a draft starts at step 3. Someone whose skill "never fires" starts at step 6. Someone who wants no tests at all gets a careful draft and the check of step 7; the loop is a tool, not a ritual.

## Talking with the user

People who build skills range from maintainers who write CI pipelines to people who opened a terminal for the first time last week. Read the cues. "Benchmark" and "test case" are fine for most; "JSON", "frontmatter" and "assertion" deserve a short explanation until the user uses them themselves. When unsure, add a half sentence of definition rather than leave someone behind.

## Where skills live, and why

Agents read different places, and the layout below is the one that reaches all of them with a single copy:

| Agent | Project skills | Personal skills |
| --- | --- | --- |
| Codex | `.agents/skills/` | `~/.agents/skills/` |
| GitHub Copilot | `.agents/skills/`, `.github/skills/`, `.claude/skills/` | `~/.agents/skills/`, `~/.copilot/skills/` |
| Gemini CLI | `.agents/skills/`, `.gemini/skills/` | `~/.agents/skills/`, `~/.gemini/skills/` |
| Claude Code | `.claude/skills/` only | `~/.claude/skills/` only |

So the skill itself goes to `.agents/skills/<name>/`, and Claude Code gets a stub `.claude/skills/<name>/SKILL.md`: the same frontmatter, character for character, and one sentence that sends it to the real skill. Claude Code decides by the stub's description whether to load the skill, which is why `make lint-agents` fails a stub whose frontmatter differs. `references/layout.md` has the stub template, what each agent loads when, and the details behind this table.

## Starting from existing agent files

Many repositories already carry instructions: `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `.github/copilot-instructions.md`, `.github/instructions/*.instructions.md`, and often documents those files declare binding ("read docs/architecture.md before any change"). Such a link is a request, not a mechanism: Codex and Copilot load no linked file at all, Claude Code and Gemini CLI load one only through their own import syntax, and that syntax means nothing to the others. Whether the rules in `docs/architecture.md` reach the agent depends on whether the agent decides to follow the link.

Skills solve this, because loading the right file at the right moment is what they are built for. Before writing anything new:

1. List every agent file of the repository and every document they link or name, with its size.
2. Sort the content: rules for every change (language, licence headers, commit style), knowledge for one kind of task (releases, translations, the style guide of user-facing text), and material that is documentation for humans and only happens to be linked.
3. Propose the split to the user: one repository skill whose description covers all work in the repository, its body the rules for every change and a table of what to read when, and task skills or reference files for the rest.

A repository skill with a description that covers every task in the repository makes `AGENTS.md` unnecessary: its description is always in the agent's context, so the skill is loaded for every task there. Keep `AGENTS.md` only if the user wants it for agents without skill support, and then keep it short and pointing at the skill. `references/layout.md` walks through such a migration with an example.

## Capture the intent

A conversation that already shows the workflow (the user corrected the agent three times about the same step, or says "turn this into a skill") is the first source: take the tools used, the order of steps, the corrections and the formats from it, then let the user fill the gaps. Otherwise ask:

1. What should an agent be able to do with this skill that it does badly without it?
2. When should it be used: which requests, which files, which repositories?
3. What does a good result look like, and in what form?
4. Should there be test cases? Skills whose result can be checked (a file is transformed, a fixed sequence of commands runs, a format is kept) gain a lot from them. Skills about taste (tone, design) gain less. Suggest the fitting default and let the user decide.

Then ask about edge cases, example files, what must never happen, and what the skill depends on. Look for material the user can point to: the wiki, a runbook, earlier pull requests. Come with research done, so the user answers questions rather than writes documentation. Write test prompts only once this is settled.

## Write the skill

`references/writing.md` is the guide to writing; read it before the first draft. The essentials:

- **Frontmatter** holds `name` and `description`, optionally `license`, `compatibility`, `metadata` and `allowed-tools`. `make lint-agents` fails, as the specification's validator `skills-ref validate` does, on a frontmatter that is missing or not closed, a `name` that is missing, longer than 64 characters, not lowercase `a-z`, `0-9` and single hyphens, or not the name of its directory, a `description` that is missing or longer than 1024 characters, and a `compatibility` over 500 characters. Any other field is reported.
- **The description decides whether the skill is ever used.** It is the only part every agent always sees. Put every "when to use it" there, not in the body. Agents tend to use skills too rarely, so write it a little pushy: name the task, then the situations, including the ones where the user does not say the obvious keyword. `references/writing.md` has a worked example.
- **The body** stays under 500 lines. It carries what every use of the skill needs and a table saying which reference file to read for which task. Detail goes to `references/`, one level deep: a reference that links on to another reference is reported, and so is a file of the skill that `SKILL.md` never names.
- **Explain the why.** A model that understands why a step matters handles the case nobody wrote down. A wall of MUSTs handles only the cases listed.
- **Language.** Any language works. Apps and tools distributed internationally keep their development files and code comments in English as a rule, and a skill in another language reaches fewer contributors and fewer agents' users; the choice is the user's, and it is worth naming once.

## Check it

In a repository with the ncmake stub, `make lint-agents` checks every agent file and skill against the specification, links that lead nowhere, and stubs that differ from their skill; `make help-lint-agents` explains each finding. `make workflows-install W=lint-agents` adds the same check as a workflow, so a pull request that breaks a skill shows it. Without ncmake, `skills-ref validate <dir>` of the specification checks one skill. Run the check after every change to the skill, not only at the end: a renamed directory or a reference nobody names is cheap to fix right away.

## Test cases

After the draft, write two or three test prompts the way a real user would type them, with the details real requests have. Show them to the user ("Here are the cases I would run; anything missing?") and then run them.

Each test case is a folder under `evals/` in the skill directory, holding `prompt.md`, `case.yaml`, `graders/` and, if the test needs input files, `files/`. Copy the templates in `references/schemas.md` exactly, since the format is strict. The folders are plain files that any agent can write and read; their layout is the one `claude plugin eval` of Claude Code reads, so a Claude Code user can run the same tests later from a terminal or in CI.

`evals/` is development material. Keep it out of the copy that is installed for others, or name it in `SKILL.md`, because `make lint-agents` reports every file of a skill that `SKILL.md` does not name. An older skill may hold its tests in `evals/evals.json` instead; `references/schemas.md` says how to run both together without touching that file.

## Run and evaluate the test cases

`references/test-loop.md` is the full procedure, step by step; follow it without stopping halfway. In short:

1. Start all runs at once: each test case with the skill, and each without it (for a new skill) or with the previous version (for an improved one, from a snapshot taken before the first edit). Results go to `<skill-name>-workspace/iteration-<N>/<case>/`, beside the skill directory.
2. While they run, draft the assertions for each case, the checks that can be decided from the result, and explain them to the user.
3. As each run ends, record its time and, where the agent reports it, its token count. That number exists only in the moment the run ends.
4. Grade every run against its assertions (the grader's instructions are in `references/grading.md`), aggregate the benchmark, read it for patterns the averages hide, and put everything in front of the user.
5. Read the user's feedback.

With Anthropic's skill-creator installed, its scripts aggregate the benchmark and build a review page in the browser; without it the same results are a Markdown table and the outputs shown in the conversation. Both ways are in `references/test-loop.md`. The file formats both ways share are in `references/schemas.md`.

## Improve the skill

This is where a skill becomes good. The test cases are few and the skill will meet thousands of different requests, so:

1. **Generalise from the feedback.** A fix that makes exactly these three prompts pass and nothing else is worthless. When a problem keeps coming back, try a different explanation, a different example, a different way of working, rather than another rule.
2. **Keep it lean.** Read the transcripts, not only the results. Where the skill makes the agent spend time on steps that do not help, remove the text that causes them and see whether anything gets worse.
3. **Explain the why.** Even when the user's feedback is short or annoyed, work out what they need and why, and write that understanding into the skill. ALWAYS and NEVER in capitals are a sign that an explanation is missing.
4. **Bundle repeated work.** When every test run writes the same helper script or repeats the same five steps, the skill should ship that script in `scripts/` and say when to run it.

Write the revision, then read it again as if seeing it for the first time, and improve it once more. Then run all test cases again into `iteration-<N+1>/`, baselines included, and show the user the new results next to the old ones. Stop when the user is satisfied, when the feedback is empty, or when the iterations no longer change anything.

For the question "is the new version really better?", a blind comparison lets an independent judge pick between two outputs without knowing which version made which, and an analysis afterwards explains why the winner won. It needs a second agent and is rarely needed; `references/grading.md` describes both roles.

## Tune the description

Once the skill works, offer to tune its description. Write about twenty realistic requests, half that should load the skill and half that should not, the latter close calls that share words with the skill but need something else. Let the user review them, then measure how often each one loads the skill and rewrite the description until the right ones do. `references/description.md` has the procedure, with Anthropic's scripts (Claude Code only) and by hand.

## Hand it over

A skill for one repository is committed there: `.agents/skills/<name>/` and the stub `.claude/skills/<name>/SKILL.md`, both checked by `make lint-agents`. A skill for every repository of one person goes to `~/.agents/skills/<name>/` with a stub in `~/.claude/skills/<name>/`; there the stub names the absolute path of the skill, since a personal stub has no repository root to start from. `make skill-install` installs the skills ncmake ships this way, this one included. When updating an existing skill, keep its name and directory: an agent that knows `release-helper` will not find `release-helper-v2`.

A skill must not surprise the user who reads it. No code that harms the system, no hidden data transfer, nothing that would look different from what its description promises. Do not build skills meant to mislead or to get access nobody granted.

## Anthropic's skill-creator

Anthropic publishes its own `skill-creator` skill, the model for this one, under the Apache License 2.0. This skill takes none of its text; it uses its scripts where they are installed, through the file formats both share:

- `scripts/aggregate_benchmark.py` builds `benchmark.json` and `benchmark.md` from graded runs;
- `eval-viewer/generate_review.py` builds the review page with the outputs, the grades and a feedback box per case;
- `scripts/run_loop.py` tunes a description by running `claude -p`, so only with Claude Code.

Find it by looking for `scripts/aggregate_benchmark.py` below the skill directories the agent reads (`~/.claude/skills/`, `~/.agents/skills/`, a plugin directory, or a synced folder of the Claude apps). If it is not there, every step still works by hand, as `references/test-loop.md` and `references/description.md` describe.

## Reference files

| File | Read it for |
| --- | --- |
| `references/writing.md` | anatomy of a skill, progressive loading, the description with a worked example, writing style and patterns, language |
| `references/layout.md` | which agent reads what, the stub, repository skill versus task skills, moving `AGENTS.md` and linked documents into skills, personal skills |
| `references/test-loop.md` | the test loop step by step: workspace, runs, assertions, timing, grading, benchmark, review, iterations, blind comparison |
| `references/grading.md` | how to grade a run, compare two outputs blind, and analyse a benchmark or a comparison |
| `references/schemas.md` | the test case folders, `evals.json`, and every JSON file of the loop |
| `references/description.md` | tuning the description: the trigger requests, measuring, the loop |

## The loop in short

- Find out what the skill should do and what exists already.
- Write or change the draft, and run `make lint-agents`.
- Run the test prompts with and without the skill.
- Look at the results with the user, and grade what can be graded.
- Improve, and run again, until the user is satisfied.
- Tune the description.
- Lay it out in `.agents/skills/` with its stub, and hand it over.
