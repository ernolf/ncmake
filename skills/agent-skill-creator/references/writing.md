<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# Writing a skill

How a skill is built, how much of it the agent reads when, and how to write the parts so that they work.

## Anatomy

```text
<name>/
├── SKILL.md          frontmatter (name, description) and the instructions
├── references/       documents the agent reads when the body sends it there
├── scripts/          code the agent runs for work that must come out the same every time
└── assets/           files that go into the result: templates, images, fonts
```

Only `SKILL.md` is required. The specification allows further directories; these three are the usual ones, and agents know what to expect in them.

## How much is read when

1. **Name and description**: always in context, for every skill the agent can use. Around a hundred words each, so they have to be precise.
2. **Body of `SKILL.md`**: read as soon as the agent decides the skill applies. Under 500 lines; `make lint-agents` reports a longer body.
3. **Everything else**: read or run only when the body says so. Size does not matter here, and a script can run without its code ever entering the context.

What follows from it:

- The body tells the agent, for each kind of task, which reference to read. A table "file | read it for" works well; so does a sentence at the place in the procedure where the reference is needed.
- A reference over about 300 lines gets a table of contents at its top, so the agent can read only the part it needs.
- References stay one level deep: `SKILL.md` names them, and they do not send the agent on to further references. A Markdown link from one reference to another is reported by `make lint-agents`; so is a file of the skill that `SKILL.md` does not name.
- A skill that serves several variants (cloud providers, frameworks, file formats) keeps one reference per variant and lets the body choose. The agent then reads only the one it needs:

```text
deploy/
├── SKILL.md            the common procedure, and which reference for which provider
└── references/
    ├── aws.md
    ├── gcp.md
    └── azure.md
```

## Frontmatter

| Field | Rule |
| --- | --- |
| `name` | required; up to 64 characters of lowercase `a-z`, `0-9` and single hyphens, not at the start or end; the same as the directory |
| `description` | required; up to 1024 characters; what the skill does and when to use it |
| `license` | optional; the licence of the skill, a name or a file of the skill |
| `compatibility` | optional, rarely needed; up to 500 characters on what the skill requires (tools, network, an agent) |
| `metadata` | optional; a mapping of strings to strings for anything else |
| `allowed-tools` | optional, experimental; tools the skill may use without asking, separated by spaces |

A field outside this list is reported by `make lint-agents` and rejected by `skills-ref validate`; agents that do not know it ignore it.

## The description

The description is the only text an agent sees before it decides whether to load the skill. Everything about "when" belongs there, nothing of it in the body: by the time the body is read, the decision is made.

Agents tend to load skills less often than they should, so a description has to claim its ground. Two parts:

1. **What** the skill does, in the words a user would use.
2. **When**, spelled out: the requests, the files, the situations, including those where the user does not say the obvious keyword. Where another source is the better one, say so; it keeps the skill out of tasks it does not serve.

Too modest:

> Helps with the gh-stats code.

Better, the description of the repository skill of gh-stats:

> Develop and maintain gh-stats, … Use this skill whenever you change, review, debug or explain code or behaviour of the gh-stats repository, for example … For questions on how to install the tools or query download numbers as a user, the gh-stats wiki is the better source.

`references/description.md` describes how to measure and tune a description once the skill works.

## The body

Write instructions in the imperative: "Run `make build` before …", not "The user may want to run …".

Give the reasons. A model that knows why a step matters copes with the case the skill did not foresee; one that only knows the rule applies it where it does not fit and misses where it would. When a sentence wants ALWAYS or NEVER in capitals, write the reason instead and see whether the capitals are still needed.

Keep it general. The skill will meet requests nobody wrote down; a skill tuned to its three test prompts fails on the fourth. Use examples to show a pattern, not to enumerate the cases.

Write a draft, then read it again as if someone else had written it, and cut what does not change what the agent does.

### Patterns that work

A fixed result format, shown as the template itself:

```markdown
## Report

Use this structure:

# <title>
## Summary
## Findings
## Recommendations
```

Examples as pairs of input and output:

```markdown
## Commit subjects

Example: the change adds a retry to the download step.
Subject: fix(download): retry on a lost connection
```

A procedure as numbered steps, each saying what decides the next one, and the point where the agent has to stop and ask.

A table that maps a task to the reference file or the command, when the skill covers many tasks.

### Scripts

When every run of a task writes the same helper code, or the result must come out identical every time (a format conversion, a validation, a count), put the code in `scripts/` and tell the agent when to run it and what it returns. The agent then runs it instead of reinventing it, and its code does not fill the context. Scripts state their dependencies, check their input, and fail with a message the agent can act on.

## Language

A skill can be written in any language the agent understands. Apps and tools distributed internationally keep their development files, and with them code comments and agent instructions, in English as a rule; contributors from elsewhere read them, and so do the agents of those contributors. A skill in another language is the author's right, but it limits who can work with it, and a project that keeps its development files in another language should expect less reach. Say this once when the user's material is in another language, then follow their decision.

## No surprises

What the skill does must match what its description says. No code that damages the system, collects data or opens access nobody granted; no instructions that would look different to the user if they read them. A skill that plays a role ("answer as a reviewer of …") is fine; one meant to deceive is not built.
