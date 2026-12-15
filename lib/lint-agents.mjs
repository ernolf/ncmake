#!/usr/bin/env node
// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// lint-agents - can a coding agent use the files written for it in this
// repository.
//
// The files are those agentFiles of lint-common.mjs names: AGENTS.md, CLAUDE.md,
// GEMINI.md, the instructions, prompts, rules and steering files of GitHub
// Copilot, Cursor, Windsurf, Cline and Kiro, everything below .agents/ and
// .claude/, and every skill. lint-markdown leaves them out. Four kinds of
// finding:
//
//   spec   a skill against the Agent Skills specification
//          (https://agentskills.io/specification) and against what its
//          reference validator, skills-ref validate, rejects: the frontmatter,
//          name, description and compatibility fail the check as they fail the
//          validator; a field outside the specification, a body over the 500
//          lines the specification recommends, references nested deeper than
//          one level and a file of the skill that SKILL.md never names are [i].
//   link   a relative link in an agent file that leads nowhere fails the check:
//          the agent is sent to a file that does not exist. A link that leaves
//          the repository, as ../../wiki does on GitHub, is not checked.
//   stub   a skill kept in .agents/skills/<name>/ and found by Claude Code
//          through a stub in .claude/skills/<name>/SKILL.md: a stub whose
//          frontmatter differs from the skill's fails the check, since Claude
//          Code decides by the stub when to load the skill; a skill without a
//          stub is [i].
//   style  markdownlint-cli2 with the rules that change what a reader takes from
//          the text (DEFAULT below), every finding [i]. The configuration of the
//          repository does not apply: its rules are made for Markdown people
//          read on GitHub.
//
// The frontmatter is read with the js-yaml that markdownlint-cli2 depends on, so
// make hands in one npm package for both.

import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';

import { AGENT_PATHSPECS, SKILL_FILE, agentFiles, configDir, finding, inDependencies, linter, packageVersion, runTool, tracked } from './lint-common.mjs';
import { plural } from './report-text.mjs';

const modules = process.env.LINT_MODULES || null;

const SPEC = 'https://agentskills.io/specification';
const MD_URL = (rule) => `https://github.com/DavidAnson/markdownlint/blob/main/doc/${rule.toLowerCase()}.md`;

// The fields of the specification, as skills-ref validate allows them.
const FIELDS = new Set(['name', 'description', 'license', 'allowed-tools', 'metadata', 'compatibility']);
const NAME_MAX = 64;
const DESCRIPTION_MAX = 1024;
const COMPATIBILITY_MAX = 500;
const BODY_LINES = 500;

// Every rule here is a warning, [i], and nothing else runs. Line length, blank
// lines around headings, lists, fences and tables, list markers and indentation
// widths, table padding, trailing spaces, inline HTML and the first line are
// left out: they decide how the text looks, rarely what it says, and an agent
// reads what it says. What stays changes the structure or the meaning:
//   MD001 a heading level skipped, MD018-MD021 a heading that is
//   not one for want of a space, MD023 an indented heading, MD024 a heading
//   repeated among its siblings, which a reference to it cannot tell apart,
//   MD036 emphasis in place of a heading, MD005 a list item out of line with
//   its siblings, MD011 a reversed link, MD042 an empty link, MD052 a reference
//   to an undefined label, MD056 a table row with too many or too few cells,
//   MD037-MD039 spaces that keep emphasis, code or a link from being one,
//   MD040 a fence that does not say its language, MD014 a $ before a command
//   that shows no output, which an agent copies with the command.
const STYLE_RULES = ['MD001', 'MD005', 'MD011', 'MD014', 'MD018', 'MD019', 'MD020', 'MD021', 'MD023', 'MD036',
	'MD037', 'MD038', 'MD039', 'MD040', 'MD042', 'MD052', 'MD056'];
const DEFAULT = `${JSON.stringify({
	config: {
		default: false,
		...Object.fromEntries(STYLE_RULES.map((r) => [r, 'warning'])),
		MD024: { severity: 'warning', siblings_only: true },
	},
}, null, 2)}\n`;

// The default output of markdownlint-cli2, as lint-markdown reads it.
const LINE = /^(.+?):(\d+)(?::(\d+))? (error|warning) (MD\d+)\/(\S+) (.*)$/;

const collect = ({ root, die }) => agentFiles(tracked(root, AGENT_PATHSPECS, die).filter((f) => !inDependencies(f)));

const length = (s) => [...s].length;

// The frontmatter of a SKILL.md: the YAML between a first line --- and the next
// line ---. A comment after it, such as the licence of the file, belongs to the
// body.
function frontmatter(text, yaml) {
	const lines = text.replace(/^\uFEFF/, '').split('\n').map((l) => l.replace(/\r$/, ''));
	if (lines[0] !== '---') return { error: 'SKILL.md must start with YAML frontmatter (---)' };
	const end = lines.indexOf('---', 1);
	if (end < 0) return { error: 'SKILL.md frontmatter not properly closed with ---' };
	let data;
	try {
		data = yaml.load(lines.slice(1, end).join('\n'));
	} catch (e) {
		return { error: `Invalid YAML in frontmatter: ${String(e.message).split('\n')[0]}`, line: 2 };
	}
	if (data === null || typeof data !== 'object' || Array.isArray(data)) return { error: 'SKILL.md frontmatter must be a YAML mapping' };
	return { data, body: lines.length - end - 1, lines };
}

// The line of a field in the frontmatter, for the finding.
const fieldLine = (lines, key) => {
	const i = lines.findIndex((l) => l.startsWith(`${key}:`));
	return i < 0 ? 1 : i + 1;
};

// What the specification asks of name, description and compatibility, in the
// words of skills-ref validate.
function checkSkill(file, fm, dirName, push) {
	const at = (key) => fieldLine(fm.lines, key);
	const { data } = fm;
	const name = data.name;
	if (name === undefined) push('skill-name', 'warn', 1, 'Missing required field in frontmatter: name');
	else if (typeof name !== 'string' || !name.trim()) push('skill-name', 'warn', at('name'), "Field 'name' must be a non-empty string");
	else {
		const n = name.trim().normalize('NFKC');
		if (length(n) > NAME_MAX) push('skill-name', 'warn', at('name'), `Skill name '${n}' exceeds ${NAME_MAX} character limit (${length(n)} chars)`);
		if (n !== n.toLowerCase()) push('skill-name', 'warn', at('name'), `Skill name '${n}' must be lowercase`);
		if (n.startsWith('-') || n.endsWith('-')) push('skill-name', 'warn', at('name'), 'Skill name cannot start or end with a hyphen');
		if (n.includes('--')) push('skill-name', 'warn', at('name'), 'Skill name cannot contain consecutive hyphens');
		if (!/^[a-zA-Z0-9-]*$/.test(n)) push('skill-name', 'warn', at('name'), `Skill name '${n}' contains invalid characters. Only a-z, 0-9 and hyphens are allowed.`);
		if (dirName !== null && dirName.normalize('NFKC') !== n) push('skill-name', 'warn', at('name'), `Directory name '${dirName}' must match skill name '${n}'`);
	}
	const description = data.description;
	if (description === undefined) push('skill-description', 'warn', 1, 'Missing required field in frontmatter: description');
	else if (typeof description !== 'string' || !description.trim()) push('skill-description', 'warn', at('description'), "Field 'description' must be a non-empty string");
	else if (length(description) > DESCRIPTION_MAX) {
		push('skill-description', 'warn', at('description'), `Description exceeds ${DESCRIPTION_MAX} character limit (${length(description)} chars)`);
	}
	if ('compatibility' in data) {
		const c = data.compatibility;
		if (typeof c !== 'string' || !c.length) push('skill-compatibility', 'warn', at('compatibility'), "Field 'compatibility' must be a non-empty string");
		else if (length(c) > COMPATIBILITY_MAX) push('skill-compatibility', 'warn', at('compatibility'), `Compatibility exceeds ${COMPATIBILITY_MAX} character limit (${length(c)} chars)`);
	}
	if ('metadata' in data) {
		const m = data.metadata;
		if (m === null || typeof m !== 'object' || Array.isArray(m)) push('skill-metadata', 'warn', at('metadata'), "Field 'metadata' must be a mapping of strings to strings");
		else if (Object.values(m).some((v) => typeof v !== 'string')) {
			push('skill-metadata', 'info', at('metadata'), "Field 'metadata' holds a value that is no string; the specification maps strings to strings");
		}
	}
	if ('allowed-tools' in data && typeof data['allowed-tools'] !== 'string') {
		push('skill-allowed-tools', 'info', at('allowed-tools'), "Field 'allowed-tools' is no string; the specification asks for tools separated by spaces");
	}
	const extra = Object.keys(data).filter((k) => !FIELDS.has(k));
	if (extra.length) {
		push('skill-field', 'info', at(extra[0]), `Fields outside the specification: ${extra.join(', ')}. skills-ref validate rejects them; an agent that does not know them ignores them.`);
	}
	if (fm.body > BODY_LINES) push('skill-length', 'info', 1, `The body has ${fm.body} lines; the specification recommends under ${BODY_LINES} and moving detail into references/.`);
	if (path.posix.basename(file) !== 'SKILL.md') push('skill-file-name', 'info', 1, 'The specification names the file SKILL.md; skills-ref validate also reads skill.md, an agent may not.');
}

// The inline links and link reference definitions of a Markdown text, outside
// fenced code and code spans, with their lines.
function links(text) {
	const out = [];
	let fence = null;
	for (const [i, raw] of text.split('\n').entries()) {
		const l = raw.replace(/\r$/, '');
		const f = /^ {0,3}(`{3,}|~{3,})/.exec(l);
		if (fence) {
			if (f && f[1][0] === fence[0] && f[1].length >= fence.length && !l.slice(l.indexOf(f[1]) + f[1].length).trim()) fence = null;
			continue;
		}
		if (f) { fence = f[1]; continue; }
		const plain = l.replace(/(`+)[^`]*?\1/g, (m) => ' '.repeat(m.length));
		const def = /^ {0,3}\[[^\]]+\]:\s*<?([^\s>]+)>?/.exec(plain);
		if (def) out.push({ target: def[1], line: i + 1 });
		for (const m of plain.matchAll(/\]\(\s*<?([^\s)>]+)>?(?:\s+["'(][^)]*)?\)/g)) out.push({ target: m[1], line: i + 1 });
	}
	return out;
}

// The file a relative link leads to, as a path of the checkout, or null for a
// link this check leaves alone: a URL, a fragment of the same file, or a path
// that leaves the repository.
function linkPath(file, target) {
	if (/^[a-z][a-z0-9+.-]*:/i.test(target) || target.startsWith('#') || target.startsWith('//')) return null;
	let p = target.replace(/[?#].*$/, '');
	if (!p) return null;
	try { p = decodeURIComponent(p); } catch { /* left as written */ }
	const joined = p.startsWith('/') ? path.posix.normalize(p.slice(1)) : path.posix.normalize(path.posix.join(path.posix.dirname(file), p));
	if (joined === '..' || joined.startsWith('../')) return null;
	return joined.replace(/\/$/, '') || '.';
}

linter({
	name: 'lint-agents',
	title: 'can a coding agent use the files written for it in this repository',
	what: 'files for coding agents',
	defaults: true,
	legend: [
		'A skill the Agent Skills specification and skills-ref validate reject, a link',
		'that leads to no file and a Claude Code stub that differs from its skill are',
		'[!] and fail the check, as they fail the lint-agents workflow. A',
		'recommendation of the specification and every markdownlint rule are [i].',
	],
	collect,
	check({ root, die }) {
		const files = collect({ root, die });
		const res = { tool: 'lint-agents', files, findings: [] };
		if (!files.length) return res;
		if (!modules) die('LINT_MODULES does not name the node_modules of markdownlint-cli2');
		res.version = packageVersion(modules, 'markdownlint-cli2', die);
		res.summary = `The Agent Skills specification, links, stubs and markdownlint-cli2${res.version ? ` ${res.version}` : ''} over ${plural(files.length, 'file', 'files')}.`;
		const yaml = createRequire(path.join(modules, 'markdownlint-cli2', 'package.json'))('js-yaml');
		const push = (file, kind) => (id, level, line, message, url = SPEC) => res.findings.push(finding({ level, id, file, line, message, url, extra: { kind } }));
		const exists = (p) => fs.existsSync(path.join(root, p));
		const text = Object.fromEntries(files.map((f) => [f, fs.readFileSync(path.join(root, f), 'utf8')]));

		// The skills, with their files and parsed frontmatter.
		const skills = files.filter((f) => SKILL_FILE.test(f)).map((f) => {
			const dir = path.posix.dirname(f);
			const fm = frontmatter(text[f], yaml);
			const own = dir === '.' ? [] : files.filter((g) => g !== f && g.startsWith(`${dir}/`));
			return { file: f, dir, fm, own };
		});
		for (const s of skills) {
			const p = push(s.file, 'spec');
			if (s.fm.error) { p('skill-frontmatter', 'warn', s.fm.line ?? 1, s.fm.error); continue; }
			checkSkill(s.file, s.fm, s.dir === '.' ? null : path.posix.basename(s.dir), p);
			for (const g of s.own) {
				const rel = g.slice(s.dir.length + 1);
				if (!text[s.file].includes(rel)) push(g, 'spec')('skill-unreferenced', 'info', null, `SKILL.md never names ${rel}, so an agent that reads the skill does not learn of it.`);
			}
		}

		// Relative links, and references nested deeper than one level.
		for (const f of files) {
			const skill = skills.find((s) => s.own.includes(f));
			for (const { target, line } of links(text[f])) {
				const p = linkPath(f, target);
				if (p === null) continue;
				if (!exists(p)) { push(f, 'link')('link-target', 'warn', line, `The link to ${target} leads to no file of the checkout.`, null); continue; }
				if (skill && p.endsWith('.md') && p !== skill.file && skill.own.includes(p)) {
					push(f, 'spec')('reference-depth', 'info', line, `A reference of the skill leads on to ${p.slice(skill.dir.length + 1)}; the specification keeps references one level deep from SKILL.md.`);
				}
			}
		}

		// The Claude Code stubs of skills kept in .agents/skills/.
		const byFile = Object.fromEntries(skills.map((s) => [s.file, s]));
		for (const s of skills) {
			const m = /^\.agents\/skills\/([^/]+)\/SKILL\.md$/.exec(s.file);
			if (!m) continue;
			const stub = byFile[`.claude/skills/${m[1]}/SKILL.md`];
			if (!stub) {
				push(s.file, 'stub')('stub-missing', 'info', 1, `Claude Code finds project skills only below .claude/skills/; .claude/skills/${m[1]}/SKILL.md with the same frontmatter makes it find this one.`, null);
				continue;
			}
			if (s.fm.error || stub.fm.error) continue;
			const differ = [...new Set([...Object.keys(s.fm.data), ...Object.keys(stub.fm.data)])]
				.filter((k) => JSON.stringify(s.fm.data[k]) !== JSON.stringify(stub.fm.data[k]));
			if (differ.length) {
				push(stub.file, 'stub')('stub-drift', 'warn', 1, `The frontmatter differs from ${s.file} in ${differ.join(', ')}; Claude Code decides by the stub when to load the skill.`, null);
			}
		}

		// The style rules that matter to an agent.
		const cfg = path.join(configDir({ '.markdownlint-cli2.jsonc': DEFAULT }), '.markdownlint-cli2.jsonc');
		// Everything after -- is a literal path, not a glob.
		const r = runTool(path.join(modules, '.bin', 'markdownlint-cli2'), ['--config', cfg, '--', ...files], { cwd: root, die });
		let style = 0;
		for (const l of r.stderr.split('\n')) {
			const m = LINE.exec(l);
			if (!m) continue;
			const [, file, line, column, level, rule, name, message] = m;
			style++;
			res.findings.push(finding({
				level: 'info',
				id: `${rule}/${name}`,
				file,
				line: Number(line),
				column: column ? Number(column) : null,
				message,
				url: MD_URL(rule),
				extra: { kind: 'style', severity: level },
			}));
		}
		if (r.status !== 0 && !style) die(`markdownlint-cli2 failed without a finding this analyser can read:\n${r.stderr.trim()}`);
		return res;
	},
});
