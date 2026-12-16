<!--
  - SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
  - SPDX-License-Identifier: MIT
-->

# Layout and migration

Where a skill has to lie so that every agent finds it, how a repository moves from agent files with linked documents to skills, and how personal skills differ from project skills.

## What each agent reads

| Agent | Project skills | Personal skills | Same name twice |
| --- | --- | --- | --- |
| Codex | `.agents/skills/` in the working directory, every directory above it, up to the repository root | `$HOME/.agents/skills/`, plus `/etc/codex/skills/` for the whole machine | not merged; both can appear |
| GitHub Copilot | `.github/skills/`, `.claude/skills/`, `.agents/skills/` | `~/.copilot/skills/`, `~/.agents/skills/` | not documented |
| Gemini CLI | `.gemini/skills/`, `.agents/skills/` (wins within the tier) | `~/.gemini/skills/`, `~/.agents/skills/` (wins within the tier) | the higher-ranked location wins; project above personal |
| Claude Code | `.claude/skills/` | `~/.claude/skills/` | — |

All four load the same way: at the start, the name and description of every skill go into the agent's context; the body of `SKILL.md` follows when the agent decides a skill fits the task, and the other files of the skill when the body sends it there. That is why the description carries all of the "when", and why a skill costs almost nothing until it is used.

The documentation of Gemini CLI states that it was replaced by Antigravity CLI on 18 June 2026; check the current documentation of the agent the user works with before promising anything for it. Copilot's surfaces differ: its cloud agent, for example, sees personal skills only through a dotfiles repository. When an agent is not in this table, look up its documentation rather than assume.

### Why the stub

Claude Code finds project skills only below `.claude/skills/` and personal ones only below `~/.claude/skills/`. A second full copy there would drift from the first. A stub does not: it carries the frontmatter of the skill, so Claude Code decides by the same description, and one sentence that sends it to the real skill. Copilot reads both `.claude/skills/` and `.agents/skills/` and so sees the stub and the skill under one name; its documentation does not say what it does with two skills of one name. If the user works with Copilot and sees the skill twice, that is the reason, and the stub, which only points at the skill, does no harm when chosen.

Stub of a project skill, `.claude/skills/<name>/SKILL.md`:

```markdown
---
<the frontmatter of .agents/skills/<name>/SKILL.md, character for character>
---

# <name>

Read `.agents/skills/<name>/SKILL.md` in the root of this repository and follow it; the files it names lie beside it.
```

A repository that keeps licence headers (REUSE) gives the stub the same header as the skill, below the frontmatter. `make lint-agents` fails a stub whose frontmatter differs from its skill in any field, and reports a skill in `.agents/skills/` without a stub.

A personal stub in `~/.claude/skills/<name>/` names the absolute path of the skill instead (`/home/alice/.agents/skills/<name>/SKILL.md`), because there is no repository root to start from and `~` is not expanded everywhere an agent reads a path. `make skill-install` writes its stubs that way.

## One repository skill, and task skills

A repository needs one skill whose description covers every task in it, for example (from the repository of gh-stats):

> Develop and maintain gh-stats, … Use this skill whenever you change, review, debug or explain code or behaviour of the gh-stats repository, for example … For questions on how to install the tools or query download numbers as a user, the gh-stats wiki is the better source.

Its description is always in context, so it is loaded for every task in the repository; that is what `AGENTS.md` was for, with the difference that the body can now send the agent to the right reference file for the task at hand. Its body holds what every change needs (conventions, commands that are always right, what never to do) and a table of the reference files: which one to read for which kind of task.

Task skills are worth their own directory when a task is self-contained and can come up outside the repository skill's reach: a release procedure used in several repositories, a translation workflow, a format converter with its scripts. Everything that only matters inside the repository is better a reference file of the repository skill, which keeps the number of descriptions competing for the agent's attention small.

## Moving agent files into skills

An example: `AGENTS.md` (80 lines) says to read `docs/architecture.md`, `docs/releasing.md` and `docs/style-guide.md` before any change, and calls them binding.

1. **Inventory.** List the agent files (`AGENTS.md`, `CLAUDE.md`, `GEMINI.md`, `.github/copilot-instructions.md`, `.github/instructions/`, files of Cursor, Windsurf, Cline or Kiro; `make help-lint-agents` names every path `lint-agents` reads), each linked document, and their sizes. Note which rules repeat across files.
2. **Sort.** Mark each section: rule for every change, knowledge for one kind of task, or documentation for people. In the example, the coding rules of `AGENTS.md` are for every change, `architecture.md` is needed for changes to the structure, `releasing.md` for releases, `style-guide.md` for user-facing text.
3. **Propose the split** to the user before moving anything: `.agents/skills/<repo>/SKILL.md` with the rules for every change and a table pointing to `references/architecture.md`, `references/releasing.md` and `references/style-guide.md`. If the documents are also read by people and should stay in `docs/`, the skill names them there instead of copying them: then they are no reference files of the skill, and the table in the body says when to read which.
4. **Write** the skill, its stub, and run `make lint-agents`.
5. **Decide about the old files** with the user. Without agents that lack skill support, `AGENTS.md` can go. Otherwise keep it to a few lines that say the instructions are in `.agents/skills/<repo>/`. `CLAUDE.md` and `GEMINI.md` that only repeated `AGENTS.md` can go; Claude Code reads `AGENTS.md` only when there is no `CLAUDE.md`.
6. **Test** that a task from each area loads the skill and reads the right reference: one prompt each for a structural change, a release, a user-facing text, as test cases of the loop.

Imports are no way around this. `@docs/architecture.md` in `CLAUDE.md` or `GEMINI.md` loads the file at the start of every session in that one agent, whether the task needs it or not; Codex and Copilot ignore the syntax, and Copilot's documentation advises against referring to other files from its instructions at all.

## Personal skills and the ones ncmake ships

`make skill-install` in an ncmake app puts every skill of the ncmake repository into `<skill_root>/.agents/skills/<name>/` and a stub into `<skill_root>/.claude/skills/<name>/SKILL.md`, for the same ref as the Makefile. `skill_root` is the home directory by default; `skill_root=.` installs into the app, for that repository alone, with the stub wording of a project skill. The installed directories belong to the target: it replaces what differs and removes what the ref no longer has, so a change made there is lost at the next run. A skill of one's own belongs in its own directory.
