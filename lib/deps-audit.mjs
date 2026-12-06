#!/usr/bin/env node
// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// deps-audit - does a dependency that ships have a published vulnerability, or a
// licence the app cannot ship it under.
//
// A release ships the runtime packages of composer.lock in vendor/ and the
// production packages of the npm lock file bundled into js/. This asks the
// package managers' own audits about exactly those, and reports each vulnerable
// package with the release that fixes it and whether the declared constraints let
// an update reach that release. A second audit of each lock file takes the dev
// dependencies in as well; a vulnerable package it finds beyond the first builds
// or tests the app and does not ship, and is reported as worth knowing, with the
// same fix.
//
// Not every production package of the npm lock file reaches the bundle: the
// server-side half of a framework, the Node half of an HTTP client or a build
// tool listed as a dependency never does. Where the build output carries source
// maps or .license files, a vulnerable package that neither names, and that no
// package they name requires in the lock file, is reported as worth knowing
// instead of worth changing. Both can miss a package, so it keeps its
// advisories and stays a security finding. The JSON names the packages they
// name, and --bundle reads them from the JSON of an earlier run in place of the
// build output, so a later audit of the same release needs no build.
//
// The same packages are held against the licence the app declares in
// appinfo/info.xml: a bundle is a combined work, so a copyleft package in it puts
// its conditions on the whole app, and a package without a licence cannot be
// distributed at all. composer.lock records the licence of every package, and the
// npm lock file from lockfile version 2 on; for pnpm-lock.yaml, yarn.lock and an
// npm lock without it, the licence comes from the package's manifest in the
// registry. Which licences go together is data, licences.json next to this file,
// and its examples are tested before an app is judged. --self-test runs only that,
// and holds every id of the table against the SPDX licence list,
// data/spdx-licenses.json.
//
// --no-advisories, or NO_ADVISORIES=1 through make, leaves the vulnerabilities
// out: no npm audit runs, the composer half keeps only the abandoned packages, and
// neither the report nor the JSON says whether a package has an advisory. That is
// for a run whose output is public, where a finding about a vulnerability would
// name it before a fix is out.
//
// The composer half has run before this, in the build image of the PHP floor:
// make deps-audit leaves the output of lib/deps-audit.php in
// build/deps-audit/composer.json. The npm half runs here, with the package
// manager whose lock file the app ships, on the Node the app declares
// (NCMAKE_APP_NODE where make sets it): npm audit, pnpm audit, yarn npm audit
// or, for Yarn 1, yarn audit. pnpm and yarn come through corepack, as in make
// build. Nothing is written into the checkout but build/deps-audit and the
// report in build/reports/deps-audit.{txt,json}; with DEPS_AUDIT_FIX=1 (make
// deps-audit FIX=1) the overrides of package.json as well.
//
// Where a package that depends on a vulnerable one excludes its fix, a newer
// release of that holder may let the fix in: composer update --dry-run over the
// holders composer why-not names tells for composer.lock; for package-lock.json
// the manifests of the newer releases in the registry tell, and the holders of
// a holder are lifted with it where a release of theirs allows the new one, as a
// family that pins its members to one version needs. A lift stays within the
// constraints of every package that requires the lifted one and never changes
// package.json. Where no lift helps and the fix lies within the major of the
// locked version, an npm override for the package below that holder, for the
// holder's locked version alone, lets it in; such an override does nothing once
// the lock file holds no node of that version, and goes again.
//
// build/deps-audit/fix.txt lists the vulnerable packages an update reaches a fix
// or a part of it for, one per line: manager, package, locked version and the
// version the update reaches. holders.txt lists the holders updated with them:
// manager, holder, locked version, its new version and the package it lets the
// fix in for. overrides.txt lists the overrides written, set <holder>@<version>
// <package> <range>, and the ones removed, drop <holder>@<version>. make
// deps-audit FIX=1 runs the update of each manager over its packages and
// holders; the package manager stays in make, where the build runs it.
//
// The exit code stays 0 with findings: the gate is a workflow of its own, with a
// threshold of its own. Node 18 or newer, no npm dependency.

import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

import { builtDirOf, deliveredPackages, listFiles } from './built-assets.mjs';
import { readData } from './data.mjs';
import {
	cmpVersions,
	frontendDir,
	nodeManager,
	nodeName,
	pnpmIdentity,
	pnpmLock,
	resolveNode,
	satisfies,
	yarnEntries,
} from './lockfile.mjs';
import {
	LEGEND,
	howToRun,
	num,
	plural,
	renderFindings,
	sample,
	SAMPLE,
	shortPath,
	sortFindings,
	toJson,
	writeJsonFile,
} from './report-text.mjs';
import { npmEngines, npmEnginesNote } from './scratch-build.mjs';

// == Config ==
const defaults = {
	dir: '.',        // the app checkout
	details: false,  // every advisory and package of a finding instead of the first few
	json: false,
	jsonFile: null,
	licences: fileURLToPath(new URL('./licences.json', import.meta.url)),
	selfTest: false,
	// make hands NO_ADVISORIES=1 in as DEPS_AUDIT_NO_ADVISORIES.
	advisories: process.env.DEPS_AUDIT_NO_ADVISORIES !== '1',
	// make deps-audit FIX=1 sets it: the overrides are written into package.json.
	fix: process.env.DEPS_AUDIT_FIX === '1',
};
const LIFT_DEPTH = 3;     // holders of a holder lifted with it, in generations
const LIFT_BUDGET = 400;  // lifts tried for one holder
const LOOKUPS = 16;  // registry lookups of a licence that run at the same time
const REPORTS = path.join('build', 'reports');
const RAW = path.join('build', 'deps-audit');

// Set by make where the analyser runs in a container: the Node the app declares,
// mounted beside the Node this runs on. Its bin goes first on PATH, so the audit
// runs with the npm, pnpm or yarn of the app's Node line, as the build does.
const APP_NODE = process.env.NCMAKE_APP_NODE;

// == Command line ==
function usage() {
	return `deps-audit - does a dependency that ships have a published vulnerability

Usage: deps-audit.mjs [options] [dir]

  dir                   the app checkout (default: ${defaults.dir}); for an app with
                        a composer.lock, make deps-audit must have run in it, which
                        leaves the composer audit in ${RAW}

Options:
  --details             every advisory and package of a finding, not the first ${SAMPLE}
  --json                emit the full result as JSON and nothing else
  --json-file=<file>    write that JSON to <file> as well, beside the report
  --licences=<file>     the licence table (default: licences.json beside this file)
  --no-advisories       leave the vulnerabilities out: abandoned packages and
                        licences only, for a run whose output is public
  --bundle=<file>       what the bundle holds, from the JSON of an earlier run of
                        the same release, in place of the build output
  --self-test          test the licence table against its own examples and
                        its ids against the SPDX licence list, and nothing else
  -h, --help            this text

The report is written to ${REPORTS}/deps-audit.txt and ${REPORTS}/deps-audit.json
as well. The exit code is 0 with or without findings, and 2 when the run itself
could not be carried out.`;
}

function die(msg) {
	process.stderr.write(`deps-audit: ${msg}\n`);
	process.exit(2);
}

function parseArgs(argv) {
	const opt = { ...defaults };
	let dir = null;
	for (const arg of argv) {
		switch (arg) {
			case '-h': case '--help': process.stdout.write(`${usage()}\n`); process.exit(0); break;
			case '--json': opt.json = true; break;
			case '--details': opt.details = true; break;
			case '--self-test': opt.selfTest = true; break;
			case '--no-advisories': opt.advisories = false; break;
			default:
				if (arg.startsWith('--json-file=')) { opt.jsonFile = arg.slice('--json-file='.length); break; }
				if (arg.startsWith('--licences=')) { opt.licences = arg.slice('--licences='.length); break; }
				if (arg.startsWith('--bundle=')) { opt.bundle = arg.slice('--bundle='.length); break; }
				if (arg.startsWith('-')) die(`unknown option: ${arg}`);
				if (dir !== null) die(`only one directory can be checked: ${dir}, ${arg}`);
				dir = arg;
		}
	}
	if (dir !== null) opt.dir = dir;
	if (opt.jsonFile === '') die('--json-file needs a file');
	if (opt.licences === '') die('--licences needs a file');
	if (opt.bundle === '') die('--bundle needs a file');
	return opt;
}

// == Reading ==
const read = (file) => (fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null);
const readJson = (file) => {
	try { return JSON.parse(read(file)); } catch { return null; }
};

// info.xml is read textually, as the other analysers do.
function readInfo(root) {
	const xml = read(path.join(root, 'appinfo', 'info.xml'))?.replace(/<!--[\s\S]*?-->/g, '');
	if (!xml) return null;
	const tag = (name) => xml.match(new RegExp(`<${name}(?:\\s[^>]*)?>([\\s\\S]*?)</${name}>`))?.[1].trim() ?? null;
	// The App Store takes any number of <licence> elements, and <license> as well.
	const licences = [...xml.matchAll(/<licen[cs]e(?:\s[^>]*)?>([\s\S]*?)<\/licen[cs]e>/g)].map((m) => m[1].trim()).filter(Boolean);
	return { id: tag('id'), version: tag('version'), licences };
}

// == The licence table ==
// licences.json: the group of every licence it names, which groups of dependency
// licences go with the group of the app's licence, the licences that are not
// free, the ids among them a package manager writes that are not SPDX, and the
// aliases of ids that are deprecated or not SPDX. Ids are matched regardless of
// case, as SPDX does.
function loadTable(file) {
	let t;
	try { t = JSON.parse(fs.readFileSync(file, 'utf8')); } catch (e) { die(`the licence table ${file} could not be read: ${e.message}`); }
	const groups = new Map();
	for (const [group, ids] of Object.entries(t.groups ?? {})) for (const id of ids) groups.set(id.toLowerCase(), { id, group });
	return {
		file,
		groups,
		compatible: new Map(Object.entries(t.compatible ?? {}).map(([g, list]) => [g, new Set(list)])),
		notes: t.notes ?? {},
		nonFree: new Map((t['non-free'] ?? []).map((id) => [id.toLowerCase(), id])),
		notSpdx: t['not-spdx'] ?? [],
		aliases: new Map(Object.entries(t.aliases ?? {}).map(([k, v]) => [k.toLowerCase(), v])),
		examples: t.examples ?? [],
	};
}

// An SPDX expression as a tree: OR binds weaker than AND, parentheses group, and
// WITH names an exception, which only adds permissions and so leaves the licence
// as it is. Anything else, SEE LICENSE IN <file> among it, is no expression: null.
function parseExpression(text) {
	const tokens = String(text).replace(/[()]/g, ' $& ').trim().split(/\s+/).filter(Boolean);
	let i = 0;
	const or = () => {
		const list = [and()];
		while (/^or$/i.test(tokens[i] ?? '')) { i++; list.push(and()); }
		return list.includes(null) ? null : list.length === 1 ? list[0] : { op: 'OR', list };
	};
	const and = () => {
		const list = [atom()];
		while (/^and$/i.test(tokens[i] ?? '')) { i++; list.push(atom()); }
		return list.includes(null) ? null : list.length === 1 ? list[0] : { op: 'AND', list };
	};
	const atom = () => {
		const t = tokens[i++];
		if (t === '(') {
			const inner = or();
			return tokens[i++] === ')' ? inner : null;
		}
		if (!t || /^(?:and|or|with|\)|\()$/i.test(t)) return null;
		if (/^with$/i.test(tokens[i] ?? '')) i += 2;
		return { id: t };
	};
	if (!tokens.length) return null;
	const tree = or();
	return i === tokens.length ? tree : null;
}

// The licence ids an expression names.
const leaves = (node) => (!node ? [] : node.list ? node.list.flatMap(leaves) : [node.id]);

// One licence id as the table knows it: free in a group, not free, or unknown.
function classify(table, id) {
	const key = id.toLowerCase();
	const alias = table.aliases.has(key) ? table.aliases.get(key) : undefined;
	if (alias === null) return { id, kind: 'unknown' };
	const canonical = alias ?? id;
	const g = table.groups.get(canonical.toLowerCase());
	if (g) return { id: g.id, kind: 'free', group: g.group };
	const nf = table.nonFree.get(canonical.toLowerCase());
	if (nf) return { id: nf, kind: 'non-free' };
	return { id, kind: 'unknown' };
}

// The verdict on a licence for an app under the licence groups given: OR takes
// the best alternative, AND the worst part. Without a group of the app, a free
// licence passes, as no compatibility can be judged.
const VERDICT_RANK = { compatible: 0, unknown: 1, incompatible: 2, 'non-free': 3 };
function judge(table, licence, appGroups) {
	const tree = licence === null ? null : parseExpression(licence);
	if (!tree) return 'unknown';
	const walk = (node) => {
		if (node.list) {
			const parts = node.list.map(walk);
			return parts.reduce((a, b) => ((node.op === 'OR' ? VERDICT_RANK[b] < VERDICT_RANK[a] : VERDICT_RANK[b] > VERDICT_RANK[a]) ? b : a));
		}
		const c = classify(table, node.id);
		if (c.kind !== 'free') return c.kind;
		return appGroups.every((g) => table.compatible.get(g)?.has(c.group)) ? 'compatible' : 'incompatible';
	};
	return walk(tree);
}

// The app's licences as groups of the table. info.xml may name several, and a
// dependency then has to go with every one of them.
function appLicences(table, info) {
	return (info?.licences ?? []).map((value) => {
		const tree = parseExpression(value);
		const c = tree && !tree.list ? classify(table, tree.id) : { kind: 'unknown' };
		return { value, id: c.kind === 'free' ? c.id : null, group: c.kind === 'free' ? c.group : null };
	});
}

// What the examples of the table promise: each licence gets its verdict for an
// app under the licence named.
function selfTest(table) {
	const failures = [];
	for (const ex of table.examples) {
		const app = appLicences(table, { licences: [ex.app] })[0];
		if (!app.group) { failures.push(`the app licence ${ex.app} of an example is in no group`); continue; }
		const got = judge(table, ex.licence, [app.group]);
		if (got !== ex.verdict) failures.push(`${ex.licence} for an app under ${ex.app} is ${got}, not ${ex.verdict}`);
	}
	return failures;
}

// Every id the table judges by is on the SPDX licence list, save those it names
// as not SPDX, which must not be on it: a typo would leave a licence without a
// verdict, and nothing would say so. The keys of aliases are left out, they are
// the ids that are not SPDX or no longer are.
function spdxTest(table) {
	const list = readData('spdx-licenses')?.values?.ids;
	if (!list) return ['data/spdx-licenses.json, the SPDX licence list, is not there'];
	const spdx = new Set(list.map((id) => id.toLowerCase()));
	const notSpdx = new Set(table.notSpdx.map((id) => id.toLowerCase()));
	const ids = [...[...table.groups.values()].map((g) => g.id), ...table.nonFree.values(),
		...[...table.aliases.values()].filter(Boolean)];
	return [
		...ids.filter((id) => !spdx.has(id.toLowerCase()) && !notSpdx.has(id.toLowerCase()))
			.map((id) => `${id} is not on the SPDX licence list`),
		...table.notSpdx.filter((id) => spdx.has(id.toLowerCase()))
			.map((id) => `${id} is named as not SPDX, and is on the SPDX licence list`),
	];
}

const released = (v) => /^\d+\.\d+\.\d+$/.test(v);

// The first released version above the locked one that the advisory range spares.
function firstFixed(versions, locked, range) {
	if (!versions) return null;
	return versions.filter(released).sort(cmpVersions)
		.find((v) => cmpVersions(v, locked) > 0 && satisfies(v, range) === false) ?? null;
}

// == The composer half ==
// What lib/deps-audit.php printed in the floor image. A missing file means the
// composer half did not run, which make reports itself; composer.failed holds the
// exit code of a run that did not finish. Without advisories the composer half has
// dropped them already; they are skipped here as well, for a run of the analyser
// on a build/deps-audit an earlier run left.
function readComposer(root, opt) {
	const lock = readJson(path.join(root, 'composer.lock'));
	if (!lock) return null;
	const raw = path.join(root, RAW);
	const failed = read(path.join(raw, 'composer.failed'))?.trim() || null;
	const out = readJson(path.join(raw, 'composer.json'));
	const r = {
		manager: 'composer',
		lock: 'composer.lock',
		shipped: (lock.packages ?? []).length,
		licensed: shippedComposer(lock),
		locked: Object.fromEntries((lock.packages ?? []).map((p) => [p.name, p.version])),
		name: readJson(path.join(root, 'composer.json'))?.name ?? null,
		packages: [],
		dev: [],
		abandoned: [],
		unavailable: null,
		devUnavailable: null,
	};
	const lockedDev = Object.fromEntries((lock['packages-dev'] ?? []).map((p) => [p.name, p.version]));
	const vulnerable = (name, list, version) => {
		const fix = out?.fixes?.[name] ?? {};
		const verdict = composerVerdict(fix, r.name);
		// The holders composer update --with-dependencies lifts with the package, and
		// what the package reaches with them.
		const up = (fix.holders ?? []).map((h) => ({ name: h.name, version: h.from.replace(/^v/, ''), to: h.to.replace(/^v/, '') }));
		const full = fix.liftFixes === list.length;
		const lift = fix.lift ? {
			holders: up,
			overrides: [],
			reach: fix.lift.replace(/^v/, ''),
			fixes: fix.liftFixes,
			full,
			next: false,
			kept: full ? [] : verdict.by.filter((l) => !up.some((h) => l.startsWith(`${h.name} `))),
		} : null;
		return {
			name,
			version: (version ?? '').replace(/^v/, ''),
			advisories: list.map((a) => ({
				id: a.cve || a.advisoryId,
				advisory: a.advisoryId,
				cve: a.cve || null,
				title: a.title,
				url: a.link || null,
				severity: severity(a.severity),
				range: a.affectedVersions,
				fixed: fix.first?.[a.advisoryId]?.replace(/^v/, '') ?? null,
			})),
			fixed: fix.all?.replace(/^v/, '') ?? null,
			verdict,
			step: fix.step?.replace(/^v/, '') ?? null,
			stepFixes: fix.stepFixes ?? 0,
			lift,
		};
	};
	// The second audit, over the packages of require-dev as well, which the composer
	// half runs with advisories when composer.lock has one. composer audit sets bit
	// 1 for an advisory and bit 2 for an abandoned package; every other code, or no
	// JSON at all, is an audit that did not answer.
	if (opt.advisories && Object.keys(lockedDev).length) {
		if (failed || !out?.dev?.advisories || (out.dev.rc & ~3) !== 0) {
			r.devUnavailable = {
				why: failed ? `the run ended with exit code ${failed}` : `composer audit --locked ended with exit code ${out?.dev?.rc ?? 'unknown'}`,
				lines: composerError(out?.dev?.error ?? ''),
			};
		} else {
			for (const [name, list] of Object.entries(out.dev.advisories)) r.dev.push({ ...vulnerable(name, list, lockedDev[name]), dev: true });
		}
	}
	// A composer.lock without a runtime package has nothing to audit, whatever
	// composer audit made of it: it prints a note instead of JSON, and Composer
	// 2.11.3 ends with 1 and asks for composer install, although --locked is given.
	if (!r.shipped) return r;
	if (failed || !out?.audit || (out.rc & ~3) !== 0) {
		const why = failed ? `the run ended with exit code ${failed}` : `composer audit ended with exit code ${out?.rc ?? 'unknown'}`;
		r.unavailable = { why, lines: composerError(out?.error ?? read(path.join(raw, 'composer.err')) ?? '') };
		return r;
	}
	for (const [name, list] of Object.entries(opt.advisories ? out.audit.advisories ?? {} : {})) {
		r.packages.push(vulnerable(name, list, r.locked[name]));
	}
	for (const [name, replacement] of Object.entries(out.audit.abandoned ?? {})) {
		r.abandoned.push({ name, version: r.locked[name]?.replace(/^v/, '') ?? null, replacement: replacement || null });
	}
	return r;
}

// composer prints an error as a framed message below a line that names where it
// came from, In <file> line <n>:, and its usage after it; the message explains it.
function composerError(text) {
	const lines = String(text).split('\n').map((l) => l.trim());
	const at = lines.findIndex((l) => /^In \S+ line \d+:$/.test(l));
	if (at < 0) return tail(text);
	const end = lines.findIndex((l, i) => i > at + 1 && !l);
	return lines.slice(at + 1, end < 0 ? undefined : end).filter(Boolean);
}

// composer why-not for the first version that fixes every advisory: exit code 0
// when nothing keeps the update from it, 1 with the constraints that do. The app
// is named by the name in its composer.json, and __root__ without one.
function composerVerdict(fix, rootName) {
	if (!fix.whyNot) return { allowed: null, by: [] };
	const by = fix.whyNot.lines.map((l) => l.trim())
		.filter((l) => l && !/^(?:Not finding|Package ".*" could not be found|There is no installed package)/.test(l))
		.map((l) => l.replace(/^(\S+)( -)? /, (m, who, dash) => (who === rootName || who === '__root__' ? 'composer.json ' : `${who}${dash ?? ''} `)));
	return { allowed: fix.whyNot.rc === 0, by };
}

// == The npm half ==
const AUDIT = {
	npm: ['npm', 'audit', '--omit=dev', '--json'],
	pnpm: ['pnpm', 'audit', '--prod', '--json'],
	yarn: ['yarn', 'audit', '--groups', 'dependencies', '--json'],
	// Without --recursive, yarn npm audit reports the direct dependencies only.
	'yarn-berry': ['yarn', 'npm', 'audit', '--environment', 'production', '--recursive', '--json'],
};
// The same audits over every package of the lock file, dev dependencies included,
// which each of them covers without a filter. --json stays last, as above: the
// message of an audit that did not answer names the command without it.
const AUDIT_ALL = {
	npm: ['npm', 'audit', '--json'],
	pnpm: ['pnpm', 'audit', '--json'],
	yarn: ['yarn', 'audit', '--json'],
	'yarn-berry': ['yarn', 'npm', 'audit', '--recursive', '--json'],
};
const UPDATE = {
	npm: (n) => `make npm ARGS="update ${n}"`,
	pnpm: (n) => `pnpm update ${n}`,
	yarn: (n) => `yarn upgrade ${n}`,
	'yarn-berry': (n) => `yarn up -R ${n}`,
};

function exec(cmd, args, cwd, env) {
	return spawnSync(cmd, args, { cwd, env: { ...process.env, ...env }, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
}

// pnpm and yarn come through corepack, as in make build (node_pm_setup), in the
// version the packageManager field of package.json names. Node 25 and later no
// longer ship corepack, so there it is installed from npm first. The shims go into
// a temporary directory, never into the checkout; AUTO_PIN=0 keeps corepack from
// writing a packageManager field into package.json. Yarn 2 and later would write
// their install state into .yarn/ of the checkout, so it goes there too. They
// would also read YARN_CACHE_FOLDER, the Yarn 1 cache of the container, as their
// project cache, so it is unset for them, as in make build.
function managerEnv(pm, root, scratch) {
	const env = {};
	if (APP_NODE) env.PATH = `${path.join(APP_NODE, 'bin')}${path.delimiter}${process.env.PATH}`;
	if (pm === 'npm') {
		const npm = npmEngines(root, path.join(scratch, 'npm'), { ...process.env, ...env });
		if (npm) process.stderr.write(`deps-audit: ${npmEnginesNote(npm)}\n`);
		if (npm?.bin) env.PATH = `${npm.bin}${path.delimiter}${env.PATH ?? process.env.PATH}`;
		return { env };
	}
	const prefix = path.join(scratch, 'node-pm');
	const bin = path.join(prefix, 'bin');
	fs.mkdirSync(bin, { recursive: true });
	Object.assign(env, {
		PATH: `${bin}${path.delimiter}${env.PATH ?? process.env.PATH}`,
		COREPACK_ENABLE_AUTO_PIN: '0',
		COREPACK_ENABLE_DOWNLOAD_PROMPT: '0',
		YARN_INSTALL_STATE_PATH: path.join(scratch, 'install-state.gz'),
		YARN_ENABLE_TELEMETRY: '0',
	});
	// spawnSync leaves out a variable whose value is undefined.
	if (pm === 'yarn-berry') env.YARN_CACHE_FOLDER = undefined;
	const setup = exec('sh', ['-c', `{ command -v corepack >/dev/null || npm install --global --prefix '${prefix}' corepack; }`
		+ ` && corepack enable --install-directory '${bin}' ${pm === 'pnpm' ? 'pnpm' : 'yarn'}`], root, env);
	if (setup.status !== 0) return { env, error: `corepack could not provide ${pm === 'pnpm' ? 'pnpm' : 'yarn'}`, lines: tail(setup.stderr) };
	return { env };
}

const ndjson = (text) => text.split('\n').map((l) => { try { return JSON.parse(l); } catch { return null; } }).filter(Boolean);
// What a tool printed when it did not answer: the line that names the error where
// there is one, rather than the end of a stack trace, else its last lines.
function tail(text) {
	const lines = String(text).trim().split('\n').map((l) => l.trim()).filter(Boolean);
	const error = lines.find((l) => /^(?:\w*Error\b|error\b|npm error\b|ERR)/i.test(l));
	return error ? [error] : lines.slice(-3);
}

// npm writes the severity of an advisory as moderate where composer writes medium.
function severity(s) {
	const x = String(s ?? '').toLowerCase();
	if (x === 'moderate') return 'medium';
	return ['critical', 'high', 'medium', 'low', 'info'].includes(x) ? x : 'unknown';
}
const RANK = { critical: 5, high: 4, medium: 3, low: 2, info: 1, unknown: 0 };
const highest = (list) => list.reduce((a, b) => (RANK[b] > RANK[a] ? b : a), 'unknown');

// The advisories of each audit as { name, version, id, title, url, severity, range },
// one per vulnerable version, or null when the output says the audit did not answer.
const READERS = {
	npm(out, lock) {
		const json = (() => { try { return JSON.parse(out); } catch { return null; } })();
		if (!json?.vulnerabilities) return null;
		const list = [];
		for (const v of Object.values(json.vulnerabilities)) {
			const versions = [...new Set((v.nodes ?? []).map((n) => lock?.packages?.[n]?.version).filter(Boolean))];
			for (const a of v.via ?? []) {
				if (typeof a !== 'object' || a.name !== v.name) continue;
				for (const version of versions) {
					list.push({ name: v.name, version, id: ghsa(a.url) ?? String(a.source), title: a.title, url: a.url,
						severity: severity(a.severity), range: a.range,
						nodes: (v.nodes ?? []).filter((n) => lock?.packages?.[n]?.version === version) });
				}
			}
		}
		return list;
	},
	pnpm(out) {
		const json = (() => { try { return JSON.parse(out); } catch { return null; } })();
		if (!json?.advisories) return null;
		const transitive = new Set();
		for (const a of json.actions ?? []) {
			for (const r of a.resolves ?? []) if (r.path.split('>').length > 2) transitive.add(r.id);
		}
		return Object.values(json.advisories).flatMap((a) => [...new Set((a.findings ?? []).map((f) => f.version))]
			.map((version) => ({ name: a.module_name, version, id: a.github_advisory_id ?? String(a.id), title: a.title, url: a.url,
				severity: severity(a.severity), range: a.vulnerable_versions, transitive: transitive.has(a.id) })));
	},
	yarn(out) {
		const lines = ndjson(out);
		if (!lines.some((l) => l.type === 'auditSummary')) return null;
		const seen = new Set();
		return lines.filter((l) => l.type === 'auditAdvisory').flatMap((l) => {
			const a = l.data.advisory;
			return [...new Set((a.findings ?? []).map((f) => f.version))].filter((version) => !seen.has(`${a.id}\0${version}`))
				.map((version) => {
					seen.add(`${a.id}\0${version}`);
					return { name: a.module_name, version, id: a.github_advisory_id ?? String(a.id), title: a.title, url: a.url,
						severity: severity(a.severity), range: a.vulnerable_versions };
				});
		});
	},
	'yarn-berry'(out, lock, rc) {
		const lines = ndjson(out).filter((l) => l.value && l.children);
		if (!lines.length && rc !== 0) return null;
		return lines.flatMap((l) => (l.children['Tree Versions'] ?? []).map((version) => ({
			name: l.value, version, id: ghsa(l.children.URL) ?? String(l.children.ID), title: l.children.Issue, url: l.children.URL,
			severity: severity(l.children.Severity), range: l.children['Vulnerable Versions'] })));
	},
};
const ghsa = (url) => /\b(GHSA(?:-[0-9a-z]{4}){3})\b/i.exec(url ?? '')?.[1] ?? null;

// The advisories a reader returned, one entry per package and version.
function byPackage(list) {
	const out = new Map();
	for (const a of list) {
		const key = `${a.name}\0${a.version}`;
		if (!out.has(key)) out.set(key, { name: a.name, version: a.version, advisories: [], nodes: a.nodes ?? [], transitive: false });
		const pkg = out.get(key);
		if (pkg.advisories.some((x) => x.id === a.id)) continue;
		pkg.advisories.push({ id: a.id, title: a.title, url: a.url ?? null, severity: a.severity, range: a.range, fixed: null });
		pkg.transitive ||= Boolean(a.transitive);
	}
	return out;
}

// The released versions of a package, from the registry the app's .npmrc names.
function registryVersions(name, root, env) {
	const r = exec('npm', ['view', name, 'versions', '--json'], root, env);
	if (r.status !== 0) return null;
	try {
		const v = JSON.parse(r.stdout);
		return Array.isArray(v) ? v : [v];
	} catch { return null; }
}

// The constraints an update of a package has to stay within: the range package.json
// declares for it, and the one each shipped package that depends on it declares.
// package-lock.json records both, with the node each one resolves to; yarn.lock
// records the ranges, not who declares them; pnpm-lock.yaml only the ones of
// package.json. A list that may be incomplete is marked so. For a dev dependency
// the devDependencies of package.json and the dev packages count as well.
function constraints(pm, root, lock, pkg) {
	const manifest = readJson(path.join(root, 'package.json')) ?? {};
	const direct = manifest.dependencies?.[pkg.name] ?? manifest.optionalDependencies?.[pkg.name]
		?? (pkg.dev ? manifest.devDependencies?.[pkg.name] : undefined);
	if (pm === 'npm' && lock?.packages) {
		const out = [];
		const nodes = new Set(pkg.nodes);
		for (const [p, e] of Object.entries(lock.packages)) {
			if ((e.dev && !pkg.dev) || e.link) continue;
			const range = e.dependencies?.[pkg.name] ?? e.optionalDependencies?.[pkg.name] ?? e.peerDependencies?.[pkg.name]
				?? (pkg.dev ? e.devDependencies?.[pkg.name] : undefined);
			if (range === undefined || !nodes.has(resolveNode(lock.packages, p, pkg.name))) continue;
			out.push({ from: p === '' ? 'package.json' : `${e.name ?? nodeName(p)} ${e.version}`, range, node: p });
		}
		return { list: out, complete: true };
	}
	if (pm === 'yarn' || pm === 'yarn-berry') {
		const out = yarnEntries(read(path.join(root, 'yarn.lock')) ?? '')
			.filter((e) => e.version === pkg.version)
			.flatMap((e) => e.descriptors.filter((d) => d.name === pkg.name))
			.map((d) => ({ from: d.range === direct ? 'package.json' : 'yarn.lock', range: d.range }));
		return { list: out, complete: true };
	}
	return { list: direct === undefined ? [] : [{ from: 'package.json', range: direct }], complete: pm === 'npm' ? direct !== undefined : !pkg.transitive };
}

// == Holders and overrides (package-lock.json) ==
// The manifests of the releases of a package from a version on, newest first:
// one npm view over the range prints an array for several versions, a single
// object for one and nothing for none.
function registryManifests(name, from, root, env) {
	const r = exec('npm', ['view', `${name}@>=${from}`, 'version', 'dependencies', 'optionalDependencies', 'peerDependencies', '--json'], root, env);
	if (r.status !== 0) return null;
	if (!r.stdout.trim()) return [];
	try {
		const v = JSON.parse(r.stdout);
		return (Array.isArray(v) ? v : [v]).filter((m) => released(m?.version ?? '')).sort((a, b) => cmpVersions(b.version, a.version));
	} catch { return null; }
}

const rangeIn = (m, name) => m.dependencies?.[name] ?? m.optionalDependencies?.[name] ?? m.peerDependencies?.[name];
const newestIn = (versions, range) => (versions ?? []).filter(released).filter((v) => satisfies(v, range) === true).sort(cmpVersions).at(-1) ?? null;
const fixesOf = (pkg, v) => (v ? pkg.advisories.filter((a) => satisfies(v, a.range) === false).length : 0);
const specName = (k) => /^((?:@[^/@]+\/)?[^/@]+)/.exec(k)?.[1] ?? k;
// The form of override this writes: one exact version of a holder, with the
// packages below it and their ranges.
const ownOverride = (k, v) => /^(?:@[^/@]+\/)?[^/@]+@\d+\.\d+\.\d+$/.test(k) && v !== null && typeof v === 'object' && !Array.isArray(v)
	&& Object.entries(v).every(([c, s]) => typeof s === 'string' && /^(?:@[^/@]+\/)?[^/@]+$/.test(c));

// The lock file as edges: what each node requires, resolved to the node npm
// takes for it, and who requires each node with which range. The releases of the
// holders come from the registry once per package.
function holderContext(root, lock, manifest, env, versions) {
	const packages = lock.packages;
	const deps = new Map();
	const edges = new Map();
	for (const [p, e] of Object.entries(packages)) {
		if (e.link) continue;
		const ranges = { ...(p === '' ? e.devDependencies : {}), ...e.peerDependencies, ...e.optionalDependencies, ...e.dependencies };
		const list = [];
		for (const [name, range] of Object.entries(ranges)) {
			const node = resolveNode(packages, p, name);
			if (!node) continue;
			list.push({ name, node, range });
			if (!edges.has(node)) edges.set(node, []);
			edges.get(node).push({ from: p, range });
		}
		deps.set(p, list);
	}
	const manifests = new Map();
	const byVersion = new Map();
	return {
		packages,
		deps,
		edges,
		manifest,
		budget: 0,
		manifests(name, from) {
			const key = `${name}@${from}`;
			if (!manifests.has(key)) {
				const list = registryManifests(name, from, root, env);
				manifests.set(key, list);
				for (const m of list ?? []) byVersion.set(`${name}@${m.version}`, m);
			}
			return manifests.get(key);
		},
		manifestOf: (name, version) => byVersion.get(`${name}@${version}`),
		versions(name) {
			if (!versions.has(name)) versions.set(name, registryVersions(name, root, env));
			return versions.get(name);
		},
	};
}

// A node npm update can move: installed from the registry under its own name,
// not bundled into another package.
function liftable(ctx, p) {
	const e = ctx.packages[p];
	return Boolean(p && e && !e.link && !e.inBundle && (!e.name || e.name === nodeName(p)) && released(e.version ?? ''));
}

// The node at hp lifted to release v, with each node that requires it with a
// range v leaves lifted as well, to the newest release of its own whose manifest
// allows v: node -> { name, version, to }, or null where no such set exists
// within LIFT_DEPTH generations. package.json is never changed.
function lift(ctx, hp, v, plan, depth) {
	if (plan.has(hp)) return plan.get(hp).to === v ? plan : null;
	if (--ctx.budget < 0) return null;
	const name = nodeName(hp);
	let out = new Map(plan).set(hp, { name, version: ctx.packages[hp].version, to: v });
	for (const { from, range } of ctx.edges.get(hp) ?? []) {
		if (out.has(from) || satisfies(v, range) === true) continue;
		if (!depth || !liftable(ctx, from)) return null;
		const g = ctx.packages[from];
		let next = null;
		for (const m of ctx.manifests(nodeName(from), g.version) ?? []) {
			if (cmpVersions(m.version, g.version) <= 0) break;
			const r = rangeIn(m, name);
			if (r !== undefined && satisfies(v, r) !== true) continue;
			if ((next = lift(ctx, from, m.version, out, depth - 1))) break;
		}
		if (!next) return null;
		out = next;
	}
	return out;
}

// Whether each node of a plan lies within the range every node that requires it
// declares, in its locked release or the one the plan lifts it to, and whether
// each lifted release finds its peers within the ranges it declares for them: a
// peer is not nested, so npm refuses the update otherwise.
function consistent(ctx, plan) {
	const at = (p) => (plan.has(p) ? plan.get(p).to : ctx.packages[p].version);
	for (const [hp, t] of plan) {
		for (const { from, range } of ctx.edges.get(hp) ?? []) {
			const m = plan.has(from) ? ctx.manifestOf(nodeName(from), plan.get(from).to) : null;
			if (plan.has(from) && !m) return false;
			const r = m ? rangeIn(m, t.name) : range;
			if (r !== undefined && satisfies(t.to, r) !== true) return false;
		}
		const own = ctx.manifestOf(t.name, t.to);
		if (!own) return false;
		for (const [peer, range] of Object.entries(own.peerDependencies ?? {})) {
			const node = resolveNode(ctx.packages, hp, peer);
			if (node && satisfies(at(node), range) !== true) return false;
		}
	}
	return true;
}

// An override below a holder reaches every package of that name among its
// dependencies, so each of them must take the fix within its own major.
function subtreeAllows(ctx, hp, name, fixed) {
	const seen = new Set([hp]);
	const queue = [hp];
	while (queue.length) {
		for (const d of ctx.deps.get(queue.shift()) ?? []) {
			if (d.name === name && satisfies(fixed, `^${ctx.packages[d.node].version}`) !== true) return false;
			if (!seen.has(d.node)) {
				seen.add(d.node);
				queue.push(d.node);
			}
		}
	}
	return true;
}

// Whether an override of the package below the holder leaves the app's own
// overrides alone: none may name either of them, save the overrides of one exact
// version this writes, and the one for this holder and version must not hold the
// package yet. npm refuses an override of a package that package.json requires
// directly with another range, so such a package gets none.
function overridable(ctx, name, holder, key) {
	const m = ctx.manifest;
	if ([m.dependencies, m.devDependencies, m.optionalDependencies, m.peerDependencies].some((d) => d && name in d)) return false;
	const o = m.overrides;
	if (o === undefined) return true;
	if (o === null || typeof o !== 'object' || Array.isArray(o)) return false;
	const names = (x) => (x !== null && typeof x === 'object' ? Object.entries(x).flatMap(([k, v]) => [specName(k), ...names(v)]) : []);
	return Object.entries(o).every(([k, v]) => (ownOverride(k, v) ? !(k === key && name in v)
		: !names({ [k]: v }).some((n) => n === name || n === holder)));
}

// What lets the fix in past one holder, in this order: a lift whose release
// requires a range that allows the fix, or requires the package no more; a lift
// whose range lets in a release that an override within its major then lifts to
// the fix; an override below the holder as it is locked; a lift whose range lets
// in a release that fixes more of the advisories than the range of now.
function holderAction(ctx, pkg, x) {
	const hp = x.node;
	if (!liftable(ctx, hp)) return null;
	const n = pkg.advisories.length;
	const holder = nodeName(hp);
	const version = ctx.packages[hp].version;
	const known = ctx.versions(pkg.name);
	const gain = (r) => (r === undefined ? n : fixesOf(pkg, newestIn(known, r)));
	const base = gain(x.range);
	const newer = (ctx.manifests(holder, version) ?? []).filter((m) => cmpVersions(m.version, version) > 0);
	const tryLift = (ok) => {
		for (const m of newer) {
			const r = rangeIn(m, pkg.name);
			if (!ok(r, m)) continue;
			ctx.budget = LIFT_BUDGET;
			const plan = lift(ctx, hp, m.version, new Map(), LIFT_DEPTH);
			if (plan && consistent(ctx, plan)) return { plan, range: r };
		}
		return null;
	};
	const full = tryLift((r) => gain(r) === n);
	if (full) return { plan: full.plan, reach: pkg.fixed, full: true };
	const then = tryLift((r, m) => {
		const u = r === undefined ? null : newestIn(known, r);
		return u && gain(r) >= base && satisfies(pkg.fixed, `^${u}`) === true && overridable(ctx, pkg.name, holder, `${holder}@${m.version}`);
	});
	if (then) return { plan: then.plan, reach: newestIn(known, then.range), next: true };
	const key = `${holder}@${version}`;
	if (satisfies(pkg.fixed, `^${pkg.version}`) === true && overridable(ctx, pkg.name, holder, key) && subtreeAllows(ctx, hp, pkg.name, pkg.fixed)) {
		return { plan: new Map(), reach: pkg.fixed, full: true, override: { key, holder, version, package: pkg.name, range: `^${pkg.fixed}` } };
	}
	const part = tryLift((r) => gain(r) > base);
	return part ? { plan: part.plan, reach: newestIn(known, part.range) } : null;
}

// The lifts and overrides that let the fix in past the holders that exclude it,
// one holder after the other, each kept where it agrees with those before it: an
// override below a holder the plan lifts away would do nothing. The package
// reaches the lowest of what they let in, or the fix where each of them lets it in.
function planHolders(ctx, pkg, excluding) {
	let plan = new Map();
	const overrides = [];
	const kept = [];
	let reach = null;
	let full = true;
	let next = false;
	const lifted = (m) => new Set([...m.values()].map((h) => `${h.name}@${h.version}`));
	for (const x of excluding) {
		const a = x.node ? holderAction(ctx, pkg, x) : null;
		const merged = a && new Map([...plan, ...a.plan]);
		if (!a || [...a.plan].some(([p, t]) => plan.has(p) && plan.get(p).to !== t.to) || !consistent(ctx, merged)
			|| [...overrides, a.override].some((o) => o && lifted(merged).has(o.key))) {
			kept.push(x);
			continue;
		}
		plan = merged;
		if (a.override && !overrides.some((o) => o.key === a.override.key)) overrides.push(a.override);
		if (!reach || cmpVersions(a.reach, reach) < 0) reach = a.reach;
		full &&= Boolean(a.full);
		next ||= Boolean(a.next);
	}
	const holders = [...new Map([...plan.values()].map((h) => [`${h.name}@${h.version}`, h])).values()]
		.sort((a, b) => a.name.localeCompare(b.name));
	if (!holders.length && !overrides.length) return null;
	return {
		holders,
		overrides,
		reach,
		fixes: fixesOf(pkg, reach),
		full: full && !kept.length,
		next,
		kept: kept.map((x) => `${x.from} requires ${pkg.name} (${x.range})`),
	};
}

// The overrides of one exact version, the form this writes, that no node of the
// lock file has the version of any more: they do nothing.
function inertOverrides(overrides, packages) {
	if (overrides === null || typeof overrides !== 'object') return [];
	const held = new Set(Object.entries(packages).filter(([p, e]) => p && !e.link)
		.flatMap(([p, e]) => [`${nodeName(p)}@${e.version}`, `${e.name ?? nodeName(p)}@${e.version}`]));
	return Object.entries(overrides).filter(([k, v]) => ownOverride(k, v) && !held.has(k)).map(([k]) => k);
}

// package.json with the overrides set and dropped, in its own indent and line
// ends; a new overrides object goes last.
function writeOverrides(file, set, drop) {
	const text = fs.readFileSync(file, 'utf8');
	const json = JSON.parse(text);
	const indent = /\n([ \t]+)"/.exec(text)?.[1] ?? '  ';
	const eol = text.includes('\r\n') ? '\r\n' : '\n';
	const o = json.overrides ?? {};
	for (const k of drop) delete o[k];
	for (const s of set) (o[s.key] ??= {})[s.package] = s.range;
	if (Object.keys(o).length) json.overrides = o;
	else delete json.overrides;
	const out = `${JSON.stringify(json, null, indent).replace(/\n/g, eol)}${/\n$/.test(text) ? eol : ''}`;
	if (out !== text) fs.writeFileSync(file, out);
}

// == The shipped packages ==
// Every package a production install of the lock file brings, as name and
// version, with the licence where the lock file records it. undefined for a
// licence means the lock file does not say; null that the package states none.
function shippedComposer(lock) {
	return (lock.packages ?? []).map((p) => ({
		name: p.name,
		version: String(p.version).replace(/^v/, ''),
		// composer lists the licences a package is offered under, any one of them.
		licence: Array.isArray(p.license) && p.license.length ? p.license.join(' OR ') : null,
	}));
}

// package-lock.json from version 2 on lists every node with its flags; version 1
// nests the dependencies under each other and names no licence.
function shippedNpm(lock) {
	if (lock?.packages) {
		return Object.entries(lock.packages).filter(([p, e]) => p && !e.dev && !e.link)
			.map(([p, e]) => ({ name: e.name ?? nodeName(p), version: e.version, licence: licenceOf(e) }));
	}
	const out = [];
	const walk = (deps) => {
		for (const [name, e] of Object.entries(deps ?? {})) {
			if (e.dev) continue;
			out.push({ name, version: e.version, licence: undefined });
			walk(e.dependencies);
		}
	};
	walk(lock?.dependencies);
	return out;
}
// A manifest states its licence as an SPDX expression, or, in old packages, as
// an object with a type or a list of them.
function licenceOf(e) {
	if (typeof e.license === 'string') return e.license;
	if (e.license?.type) return e.license.type;
	if (Array.isArray(e.licenses) && e.licenses.length) return e.licenses.map((l) => l.type ?? l).join(' OR ');
	return undefined;
}

// yarn.lock: from the dependencies of package.json through the descriptors of
// each entry. A descriptor of another protocol than npm, a patch for instance,
// is looked up as written and skipped where yarn.lock has no entry for it.
function shippedYarn(text, manifest) {
	const entries = yarnEntries(text);
	const byDescriptor = new Map();
	for (const e of entries) for (const d of e.descriptors) byDescriptor.set(`${d.name}@${d.range}`, e);
	const out = new Map();
	const queue = Object.entries({ ...manifest.dependencies, ...manifest.optionalDependencies })
		.map(([name, range]) => ({ name, range: String(range).replace(/^npm:/, '') }));
	const seen = new Set();
	while (queue.length) {
		const d = queue.shift();
		const e = byDescriptor.get(`${d.name}@${d.range}`);
		if (!e || seen.has(e)) continue;
		seen.add(e);
		if (e.version && !/^0\.0\.0-use\.local$/.test(e.version)) out.set(`${d.name}@${e.version}`, { name: d.name, version: e.version, licence: undefined });
		queue.push(...e.dependencies);
	}
	return [...out.values()];
}

// pnpm 9 lists what the app depends on under importers and the dependencies of
// each package under snapshots, keyed name@version with the peers in
// parentheses; pnpm 6 to 8 keep both under packages, keyed /name@version and
// flagged dev: true or false; pnpm 5 keys /name/version.
function shippedPnpm(text) {
	const lock = pnpmLock(text);
	const v5 = String(lock.lockfileVersion ?? '').startsWith('5');
	const identity = (key) => pnpmIdentity(key, v5);
	const out = new Map();
	const add = (id) => { if (id && /^\d/.test(id.version)) out.set(`${id.name}@${id.version}`, { ...id, licence: undefined }); };
	if (lock.snapshots || lock.importers?.['.']) {
		const graph = lock.snapshots ?? lock.packages ?? {};
		const importer = lock.importers?.['.'] ?? {};
		const queue = Object.entries({ ...importer.dependencies, ...importer.optionalDependencies })
			.map(([name, d]) => [name, typeof d === 'object' ? d.version : d]);
		const seen = new Set();
		while (queue.length) {
			const [name, version] = queue.shift();
			if (!version || version.startsWith('link:')) continue;
			// An alias resolves to another package: version is then name@version.
			const key = /^(?:@[^@/]+\/)?[^@]+@/.test(version) ? version : `${name}@${version}`;
			if (seen.has(key)) continue;
			seen.add(key);
			add(identity(key));
			const node = graph[key] ?? graph[`/${key}`] ?? {};
			queue.push(...Object.entries({ ...node.dependencies, ...node.optionalDependencies }));
		}
	} else {
		for (const [key, e] of Object.entries(lock.packages ?? {})) if (e.dev !== 'true') add(identity(key));
	}
	return [...out.values()];
}

// Which packages each package of the lock file requires, by name. A package
// inlined into the prebuilt file of another one, which the bundle takes as it
// is, appears in neither the source maps nor the .license files of the build.
function lockRequires(pm, text) {
	const out = new Map();
	const add = (name, deps) => {
		if (!out.has(name)) out.set(name, new Set());
		for (const d of deps) out.get(name).add(d);
	};
	if (pm === 'npm') {
		let lock;
		try { lock = JSON.parse(text); } catch { return out; }
		if (lock.packages) {
			for (const [p, e] of Object.entries(lock.packages)) if (p) add(e.name ?? nodeName(p), Object.keys({ ...e.dependencies, ...e.optionalDependencies }));
		} else {
			const walk = (deps) => {
				for (const [name, e] of Object.entries(deps ?? {})) {
					add(name, Object.keys(e.requires ?? {}));
					walk(e.dependencies);
				}
			};
			walk(lock.dependencies);
		}
	} else if (pm === 'yarn') {
		for (const e of yarnEntries(text)) for (const d of e.descriptors) add(d.name, e.dependencies.map((x) => x.name));
	} else {
		const lock = pnpmLock(text);
		const v5 = String(lock.lockfileVersion ?? '').startsWith('5');
		for (const [key, node] of Object.entries(lock.snapshots ?? lock.packages ?? {})) {
			const id = pnpmIdentity(key, v5);
			if (id) add(id.name, Object.keys({ ...node.dependencies, ...node.optionalDependencies }));
		}
	}
	return out;
}

// The licence of name@version from its manifest in the registry the app's .npmrc
// names: undefined where the registry did not answer, null where it states none.
function registryLicence(name, version, root, env) {
	return new Promise((resolve) => {
		const child = spawn('npm', ['view', `${name}@${version}`, 'license', 'licenses', '--json'],
			{ cwd: root, env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'ignore'] });
		let out = '';
		child.stdout.on('data', (d) => { out += d; });
		child.on('error', () => resolve(undefined));
		child.on('close', (code) => {
			if (code !== 0) return resolve(undefined);
			if (!out.trim()) return resolve(null);
			try {
				const v = JSON.parse(out);
				// npm 7 to 9 print a licenses list of one entry as that entry alone.
				const e = Array.isArray(v) ? { licenses: v } : v?.type ? { license: v } : v;
				resolve(typeof v === 'string' ? v : (licenceOf(e) ?? null));
			} catch { resolve(undefined); }
		});
	});
}

// The packages whose licence the lock file leaves open, looked up a few at a time.
async function lookUpLicences(packages, root, env) {
	const open = packages.filter((p) => p.licence === undefined);
	let next = 0;
	const worker = async () => {
		while (next < open.length) {
			const p = open[next++];
			p.licence = await registryLicence(p.name, p.version, root, env);
			p.unread = p.licence === undefined;
		}
	};
	await Promise.all(Array.from({ length: Math.min(LOOKUPS, open.length) }, worker));
	return open.length;
}

// npm audit reports no abandoned packages, so without advisories it does not run.
// The package manager runs in the frontend directory, where make build installs.
function readNode(root, opt) {
	const front = frontendDir(root);
	const at = (f) => path.relative(root, path.join(front, f)).split(path.sep).join('/');
	const manifest = readJson(path.join(front, 'package.json'));
	if (!manifest) return null;
	const { name: pm, lock } = nodeManager(front);
	const r = { manager: pm, lock: lock && at(lock), manifest: at('package.json'), shipped: null, licensed: [], packages: [], dev: [], unavailable: null, devUnavailable: null, missing: false };
	if (!lock) {
		r.missing = Object.keys({ ...manifest.dependencies, ...manifest.optionalDependencies }).length > 0;
		return r.missing ? r : null;
	}
	const lockJson = pm === 'npm' ? readJson(path.join(front, lock)) : null;
	const lockText = pm === 'npm' ? null : read(path.join(front, lock)) ?? '';
	r.licensed = pm === 'npm' ? shippedNpm(lockJson) : pm === 'pnpm' ? shippedPnpm(lockText) : shippedYarn(lockText, manifest);
	r.shipped = r.licensed.length;
	if (!opt.advisories) return r;

	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'deps-audit-'));
	try {
		const { env, error, lines } = managerEnv(pm, front, scratch);
		if (error) {
			r.unavailable = { why: error, lines };
			return r;
		}
		fs.mkdirSync(path.join(root, RAW), { recursive: true });
		// One audit, its output kept in build/deps-audit as <name>.json and
		// <name>.err: the advisories, or why the audit did not answer.
		const audit = (command, name) => {
			const [cmd, ...args] = command;
			const run = exec(cmd, args, front, env);
			if (run.error) return { unavailable: { why: `could not run ${cmd}: ${run.error.message}`, lines: [] } };
			fs.writeFileSync(path.join(root, RAW, `${name}.json`), run.stdout);
			fs.writeFileSync(path.join(root, RAW, `${name}.err`), run.stderr);
			const list = READERS[pm](run.stdout, lockJson, run.status);
			if (list) return { list };
			const json = (() => { try { return JSON.parse(run.stdout); } catch { return null; } })();
			return { unavailable: { why: `${command.slice(0, -1).join(' ')} ended with exit code ${run.status}`,
				lines: json?.message ? [json.message] : json?.error?.message ? [json.error.message] : tail(run.stderr || run.stdout) } };
		};
		const shipped = audit(AUDIT[pm], 'node');
		if (shipped.unavailable) {
			r.unavailable = shipped.unavailable;
			return r;
		}
		const all = audit(AUDIT_ALL[pm], 'node-all');
		r.devUnavailable = all.unavailable ?? null;
		// What the audit over every package finds beyond the production audit is a
		// dev dependency.
		const prod = byPackage(shipped.list);
		const dev = [...byPackage(all.list ?? []).entries()].filter(([key]) => !prod.has(key)).map(([, pkg]) => ({ ...pkg, dev: true }));
		const versions = new Map();
		let ctx = null;
		for (const pkg of [...prod.values(), ...dev]) {
			if (!versions.has(pkg.name)) versions.set(pkg.name, registryVersions(pkg.name, root, env));
			const known = versions.get(pkg.name);
			for (const a of pkg.advisories) a.fixed = firstFixed(known, pkg.version, a.range);
			pkg.fixed = known?.filter(released).sort(cmpVersions)
				.find((v) => cmpVersions(v, pkg.version) > 0 && pkg.advisories.every((a) => satisfies(v, a.range) === false)) ?? null;
			pkg.versionsKnown = Boolean(known);
			const c = constraints(pm, front, lockJson, pkg);
			const excluding = c.list.filter((x) => pkg.fixed && satisfies(pkg.fixed, x.range) === false);
			const unreadable = c.list.filter((x) => pkg.fixed && satisfies(pkg.fixed, x.range) === null);
			pkg.verdict = !pkg.fixed ? { allowed: null, by: [] }
				: excluding.length ? { allowed: false, by: excluding.map((x) => `${x.from} requires ${pkg.name} (${x.range})`) }
					: !c.complete || unreadable.length ? { allowed: null, by: unreadable.map((x) => `${x.from} requires ${pkg.name} (${x.range})`) }
						: { allowed: true, by: [] };
			// When a constraint excludes that release, the newest one the constraints
			// allow may still fix some of the advisories, and the update reaches it.
			pkg.step = null;
			if (pkg.verdict.allowed === false && c.complete) {
				const step = known.filter(released).filter((v) => cmpVersions(v, pkg.version) > 0
					&& c.list.every((x) => satisfies(v, x.range) === true)).sort(cmpVersions).at(-1);
				const spared = step ? pkg.advisories.filter((a) => satisfies(step, a.range) === false).length : 0;
				if (spared) [pkg.step, pkg.stepFixes] = [step, spared];
			}
			// A newer release of a holder that excludes the fix, or an override below it,
			// may let the fix in all the same.
			pkg.lift = null;
			if (pm === 'npm' && pkg.verdict.allowed === false && lockJson?.packages) {
				ctx ??= holderContext(front, lockJson, manifest, env, versions);
				pkg.lift = planHolders(ctx, pkg, excluding);
			}
			delete pkg.nodes;
			(pkg.dev ? r.dev : r.packages).push(pkg);
		}
		if (pm === 'npm' && lockJson?.packages) {
			const set = [...new Map([...r.packages, ...r.dev].flatMap((p) => p.lift?.overrides ?? []).map((o) => [`${o.key}\0${o.package}`, o])).values()];
			r.overrides = { set, drop: inertOverrides(manifest.overrides, lockJson.packages) };
		}
		return r;
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

// What the build output in the checkout delivers, read off its source maps and
// .license files: null where there is none, or none of its files carries either.
function bundleOf(root) {
	const { dir, candidates } = builtDirOf(root);
	const dirs = (dir ? [dir] : candidates).filter((d) => fs.existsSync(path.join(root, d)));
	const out = { dirs, maps: 0, licences: 0, packages: new Set() };
	for (const d of dirs) {
		const files = listFiles(path.join(root, d)).filter((f) => /\.[mc]?js$/.test(f));
		const found = deliveredPackages(path.join(root, d), files);
		out.maps += found.maps;
		out.licences += found.licences;
		for (const pkg of found.packages) out.packages.add(pkg);
	}
	return out.maps || out.licences ? out : null;
}

// What the bundle held when the JSON of an earlier run was written: null where
// that run found no build output to read. A file that is no such JSON stops the
// run, since every package would otherwise count as shipped without a word.
function bundleFrom(file) {
	const earlier = readJson(file);
	if (!earlier || !Array.isArray(earlier.sources)) die(`--bundle: ${file} is no JSON of deps-audit`);
	const b = earlier.sources.find((s) => s.manager !== 'composer' && s.bundle)?.bundle;
	if (!b) return null;
	if (!Array.isArray(b.packages)) die(`--bundle: ${file} does not name the packages of the bundle; it was written before deps-audit did`);
	return { dirs: b.dirs, maps: b.maps, licences: b.licences, packages: new Set(b.packages) };
}

// == The check ==
async function check(opt, table) {
	const root = path.resolve(opt.dir);
	if (!fs.existsSync(root)) die(`no such directory: ${opt.dir}`);
	const sources = [readComposer(root, opt), readNode(root, opt)].filter(Boolean);
	const composerJson = readJson(path.join(root, 'composer.json'));
	const composerMissing = !fs.existsSync(path.join(root, 'composer.lock'))
		&& Object.keys(composerJson?.require ?? {}).some((k) => k !== 'php' && !/^(ext|lib|php)-/.test(k));
	const env = APP_NODE ? { PATH: `${path.join(APP_NODE, 'bin')}${path.delimiter}${process.env.PATH}` } : {};
	for (const s of sources) s.lookedUp = await lookUpLicences(s.licensed ?? [], root, env);
	// Read whether or not a package has an advisory, so that the JSON of a run
	// without advisories names the bundle for a later run with --bundle.
	const node = sources.find((s) => s.manager !== 'composer' && s.lock);
	const bundle = node ? (opt.bundle ? bundleFrom(opt.bundle) : bundleOf(root)) : null;
	if (bundle) {
		node.bundle = { dirs: bundle.dirs, maps: bundle.maps, licences: bundle.licences, packages: [...bundle.packages].sort() };
		const requires = lockRequires(node.manager, read(path.join(root, node.lock)) ?? '');
		const reached = new Set(bundle.packages);
		const queue = [...reached];
		while (queue.length) {
			for (const d of requires.get(queue.shift()) ?? []) {
				if (reached.has(d)) continue;
				reached.add(d);
				queue.push(d);
			}
		}
		for (const p of node.packages) p.bundled = reached.has(p.name);
	}
	const app = readInfo(root);
	const licences = appLicences(table, app);
	const groups = licences.map((l) => l.group).filter(Boolean);
	for (const s of sources) {
		for (const p of s.licensed ?? []) {
			p.verdict = p.unread ? 'unread' : p.licence === null ? 'missing' : judge(table, p.licence, groups);
		}
	}
	return { root, app, advisories: opt.advisories, licences: { app: licences, table: table.file }, composerMissing, sources, findings: [] };
}

// == Findings ==
function findings(r, opt, table) {
	const out = [];
	r.fix = [];
	r.holders = [];
	r.overrides = [];
	const how = howToRun('DEPS_AUDIT_CMDLINE', 'deps-audit.mjs %s');
	for (const s of r.sources) {
		const update = s.manager === 'composer' ? (n) => `make composer ARGS="update ${n} --with-dependencies"` : UPDATE[s.manager];
		for (const o of s.overrides?.set ?? []) r.overrides.push(`set ${o.key} ${o.package} ${o.range}`);
		for (const k of s.overrides?.drop ?? []) r.overrides.push(`drop ${k}`);
		for (const p of [...s.packages, ...s.dev ?? []]) {
			const sev = highest(p.advisories.map((a) => a.severity));
			const n = p.advisories.length;
			const head = `${p.name} ${p.version} (${s.lock}${p.dev ? ', dev' : ''}) has ${plural(n, 'published advisory', 'published advisories')}, the highest ${sev}: `
				+ (p.fixed ? `${p.fixed} fixes ${n === 1 ? 'it' : 'all of them'}.`
					: s.manager !== 'composer' && !p.versionsKnown ? 'which release fixes them is not known.'
						: `no release fixes ${n === 1 ? 'it' : 'all of them'} yet.`);
			const advisories = sample(p.advisories.map((a) => `${a.id}, ${a.severity}: ${a.title}; `
				+ `${a.fixed ? `fixed in ${a.fixed}` : 'no fixed release'}${a.url ? ` ${a.url}` : ''}`), opt.details, `see ${how('--details')}`);
			const pinned = p.verdict.allowed === false;
			const unbundled = p.bundled === false;
			const lift = pinned ? p.lift ?? null : null;
			if (p.fixed && !pinned) r.fix.push(`${s.manager} ${p.name} ${p.version} ${p.fixed}`);
			else if (lift) r.fix.push(`${s.manager} ${p.name} ${p.version} ${lift.reach}`);
			else if (pinned && p.step) r.fix.push(`${s.manager} ${p.name} ${p.version} ${p.step}`);
			for (const h of lift?.holders ?? []) r.holders.push(`${s.manager} ${h.name} ${h.version} ${h.to} ${p.name}`);
			const of = `of ${s.bundle?.dirs.join(', ')}`;
			const bundle = p.dev ? ['  It is a dev dependency: it builds or tests the app, a release does not ship it.']
				: !unbundled ? []
					: [`  It is in the lock file, not in the bundle: ${s.bundle.maps && s.bundle.licences
						? `neither the source maps nor the .license files ${of} name it or a package that requires it`
						: `the ${s.bundle.maps ? 'source maps' : '.license files'} ${of} name neither it nor a package that requires it`}.`
						+ ' They can miss a package, so it may ship all the same.'];
			let verdict;
			if (!p.fixed) {
				verdict = s.manager !== 'composer' && !p.versionsKnown
					? '  The released versions could not be read from the registry, so no fixed release could be named.'
					: '  Until a release fixes it, the app can only drop the package or replace it.';
			} else if (pinned && lift) {
				verdict = `  ${p.fixed} is excluded by ${p.verdict.by.join('; ')}.`;
				if (lift.holders.length) {
					verdict += ` ${update([...lift.holders.map((h) => h.name), p.name].join(' '))} updates `
						+ `${lift.holders.map((h) => `${h.name} ${h.version} to ${h.to}`).join(', ')} with it, within their constraints, and `
						+ `${lift.full ? `lets ${p.fixed} in` : lift.fixes === n ? `lets ${p.fixed} in below them`
							: `brings ${lift.reach}, which fixes ${lift.fixes} of the ${n}`}`
						+ `${lift.next ? `; then FIX=1 overrides it within its major to reach ${p.fixed}` : ''}.`;
				}
				for (const o of lift.overrides) {
					verdict += ` FIX=1 overrides it with ${o.range} below ${o.holder} ${o.version} in the overrides of ${s.manifest} and runs ${update(p.name)};`
						+ ` once ${s.lock} holds no ${o.holder} ${o.version}, FIX=1 removes that override again.`;
				}
				if (lift.kept.length) verdict += ` ${lift.kept.join('; ')}: widen that constraint, then ${update(p.name)}.`;
			} else if (pinned) {
				verdict = `  ${p.fixed} is excluded by ${p.verdict.by.join('; ')}: widen that constraint, then ${update(p.name)}.`;
				if (p.step) verdict += ` Within the constraints ${p.step} fixes ${p.stepFixes} of the ${n}, and ${update(p.name)} reaches it now.`;
			} else if (p.verdict.allowed) {
				verdict = `  The declared constraints allow ${p.fixed}: ${update(p.name)} updates the lock file.`;
			} else {
				verdict = `  Whether the packages that depend on it allow ${p.fixed} is not recorded in ${s.lock}`
					+ `${p.verdict.by.length ? ` (${p.verdict.by.join('; ')})` : ''}; ${update(p.name)} tells.`;
			}
			out.push({
				level: p.dev || unbundled ? 'info' : 'warn',
				id: p.dev ? 'vulnerable-dependency-dev'
					: unbundled ? 'vulnerable-dependency-not-bundled' : pinned ? 'vulnerable-dependency-pinned' : 'vulnerable-dependency',
				security: true,
				manager: s.manager === 'yarn-berry' ? 'yarn' : s.manager,
				lock: s.lock,
				package: p.name,
				version: p.version,
				severity: sev,
				fixed: p.fixed,
				step: p.step ?? null,
				allowed: p.verdict.allowed,
				constraints: p.verdict.by,
				reach: lift?.reach ?? null,
				holders: lift?.holders ?? [],
				overrides: lift?.overrides.map(({ key, package: name, range }) => ({ key, package: name, range })) ?? [],
				advisories: p.advisories,
				bundled: p.bundled ?? null,
				lines: [head, ...advisories, ...bundle, verdict],
			});
		}
		for (const a of s.abandoned ?? []) {
			out.push({
				level: 'info',
				id: 'abandoned-dependency',
				manager: s.manager,
				lock: s.lock,
				package: a.name,
				version: a.version,
				replacement: a.replacement,
				lines: [
					`${a.name}${a.version ? ` ${a.version}` : ''} (${s.lock}) is abandoned: ${a.replacement ? `its maintainers suggest ${a.replacement} instead.` : 'its maintainers suggest no replacement.'}`,
					'  An abandoned package gets no fix for an advisory published later.',
				],
			});
		}
		if (s.unavailable) {
			out.push({
				level: 'info',
				id: 'audit-unavailable',
				manager: s.manager === 'yarn-berry' ? 'yarn' : s.manager,
				lock: s.lock,
				lines: [
					r.advisories
						? `The advisories for ${s.lock} could not be read: ${s.unavailable.why}. Nothing in it was checked.`
						: `The audit of ${s.lock} could not be read: ${s.unavailable.why}. Its abandoned packages were not checked.`,
					...s.unavailable.lines.map((l) => `  ${l}`),
				],
			});
		} else if (s.devUnavailable) {
			out.push({
				level: 'info',
				id: 'audit-unavailable',
				manager: s.manager === 'yarn-berry' ? 'yarn' : s.manager,
				lock: s.lock,
				lines: [
					`The advisories of the dev dependencies in ${s.lock} could not be read: ${s.devUnavailable.why}. Only what ships was checked.`,
					...s.devUnavailable.lines.map((l) => `  ${l}`),
				],
			});
		}
		if (s.missing) {
			out.push({
				level: 'info',
				id: 'lock-missing',
				manager: 'npm',
				lines: [
					`${s.manifest} has dependencies but the app ships no lock file, so there is nothing to audit.`,
					'  The audits read what a lock file pins; a build without one resolves anew each time.',
				],
			});
		}
	}
	if (r.composerMissing) {
		out.push({
			level: 'info',
			id: 'lock-missing',
			manager: 'composer',
			lines: [
				'composer.json requires packages but the app has no composer.lock, so there is nothing to audit.',
				'  composer audit reads what composer.lock pins; make build writes it.',
			],
		});
	}
	out.push(...licenceFindings(r, table, opt, how));
	const audited = r.sources.filter((s) => !s.unavailable && !s.missing);
	if (!r.advisories) {
		// The same finding for every app: without it, a public report would tell the
		// vulnerable apps by the ok finding they lack.
		out.push({
			level: 'info',
			id: 'advisories-unchecked',
			lines: [
				'The advisories were not checked (NO_ADVISORIES=1 or --no-advisories): this report says nothing about vulnerable packages.',
			],
		});
	} else if (audited.length && !out.some((f) => f.id.startsWith('vulnerable-') && f.id !== 'vulnerable-dependency-dev')) {
		out.push({
			level: 'ok',
			id: 'deps-audit',
			lines: [`No shipped package has a published advisory: ${audited.map((s) => `${s.lock}${s.shipped !== null ? `, ${plural(s.shipped, 'package', 'packages')}` : ''}`).join('; ')}.`],
		});
	}
	return sortFindings(out);
}

// The licences of the shipped packages, grouped by the licence as each states it:
// one finding per licence that cannot ship with the app, and one summary.
function licenceFindings(r, table, opt, how) {
	const out = [];
	const all = r.sources.flatMap((s) => (s.licensed ?? []).map((p) => ({ ...p, lock: s.lock })));
	if (!all.length) return out;
	const app = r.licences.app.filter((l) => l.id);
	const appNames = app.map((l) => l.id).join(' and ');
	const byLicence = (verdict) => {
		const m = new Map();
		for (const p of all.filter((x) => x.verdict === verdict)) {
			const k = p.licence ?? '';
			if (!m.has(k)) m.set(k, []);
			m.get(k).push(p);
		}
		return [...m].sort((a, b) => b[1].length - a[1].length);
	};
	const named = (list) => sample(list.map((p) => `${p.name} ${p.version} (${p.lock})`), opt.details, `see ${how('--details')}`);
	const entry = (level, id, licence, list, lines) => out.push({
		level, id, licence: licence || null, app: app.map((l) => l.id),
		packages: list.map((p) => ({ name: p.name, version: p.version, lock: p.lock })), lines,
	});
	for (const [licence, list] of byLicence('incompatible')) {
		const notes = [...new Set(leaves(parseExpression(licence)).map((id) => classify(table, id))
			.filter((c) => c.kind === 'free' && !app.every((l) => table.compatible.get(l.group)?.has(c.group)))
			.map((c) => table.notes[c.group]).filter(Boolean))];
		entry('warn', 'licence-incompatible', licence, list, [
			`${plural(list.length, 'shipped package is', 'shipped packages are')} under ${licence}, which cannot be combined with ${appNames}, the licence of the app:`,
			...named(list),
			...notes.map((n) => `  ${n}`),
			'  A bundle is one work under one licence: replace the package, or take it under another licence it is offered under.',
		]);
	}
	for (const [licence, list] of byLicence('non-free')) {
		entry('warn', 'licence-non-free', licence, list, [
			`${plural(list.length, 'shipped package is', 'shipped packages are')} under ${licence}, which forbids redistribution or commercial use:`,
			...named(list),
			'  A release that ships it cannot be published as free software; replace the package.',
		]);
	}
	const missing = all.filter((p) => p.verdict === 'missing');
	if (missing.length) {
		entry('warn', 'licence-missing', null, missing, [
			`${plural(missing.length, 'shipped package states', 'shipped packages state')} no licence:`,
			...named(missing),
			'  Without a licence a package may not be distributed at all; ask its maintainers for one, or replace it.',
		]);
	}
	for (const [licence, list] of byLicence('unknown')) {
		entry('info', 'licence-unknown', licence, list, [
			`${plural(list.length, 'shipped package is', 'shipped packages are')} under "${licence}", a licence ${parseExpression(licence) ? `${path.basename(table.file)} gives no verdict on` : 'that is no SPDX expression'}:`,
			...named(list),
			'  Read the licence itself to decide whether it can ship with the app.',
		]);
	}
	const unread = all.filter((p) => p.verdict === 'unread');
	if (unread.length) {
		entry('info', 'licence-unknown', null, unread, [
			`The registry did not return the licence of ${plural(unread.length, 'shipped package', 'shipped packages')}, so it was not checked:`,
			...named(unread),
		]);
	}
	const counts = new Map();
	for (const p of all) {
		const k = p.verdict === 'unread' ? 'not read' : p.licence ?? 'none';
		counts.set(k, (counts.get(k) ?? 0) + 1);
	}
	const sorted = [...counts].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]));
	const shown = opt.details ? sorted : sorted.slice(0, 8);
	out.push({
		level: 'info',
		id: 'licence-summary',
		app: app.map((l) => l.id),
		licences: Object.fromEntries(sorted),
		lines: [
			`The ${plural(all.length, 'shipped package', 'shipped packages')} by licence: ${shown.map(([k, n]) => `${k} ${num(n)}`).join(', ')}`
			+ `${shown.length < sorted.length ? `, and ${plural(sorted.length - shown.length, 'licence', 'licences')} more` : ''}.`,
			app.length
				? `  The app is under ${appNames}, as appinfo/info.xml declares; ${path.basename(table.file)} held each licence against it.`
				: `  appinfo/info.xml declares ${r.licences.app.length ? `${r.licences.app.map((l) => l.value).join(', ')}, which ${path.basename(table.file)} does not know,` : 'no licence'}, so no compatibility was judged.`,
		],
	});
	return out;
}

// == Human-readable output ==
function render(r) {
	const out = [];
	const p = (s = '') => out.push(s);
	const how = howToRun('DEPS_AUDIT_CMDLINE', 'deps-audit.mjs %s');
	const app = r.app;
	const what = r.sources.filter((s) => s.lock).map((s) => `${s.lock}${s.shipped !== null ? ` (${plural(s.shipped, 'shipped package', 'shipped packages')})` : ''}`);
	p(`deps-audit  ${r.root}`);
	p(`  ${app ? `${app.id ?? 'no app id'}${app.version ? ` ${app.version}` : ''}` : 'no appinfo/info.xml'}, `
		+ `${what.length ? `audited ${what.join(' and ')}` : 'no lock file to audit'}${r.advisories ? '' : ', advisories not checked'}.`);
	p();
	p('FINDINGS');
	if (!r.findings.length) p('  Nothing to audit: the app has neither composer.lock nor an npm lock file.');
	for (const l of renderFindings(r.findings)) p(l);
	p();
	p(LEGEND);
	if (r.advisories) {
		p('composer audit --locked --no-dev read composer.lock in the build image of the');
		p('PHP floor; the npm lock file was read by the audit of its package manager,');
		p('production dependencies only; a second audit of each lock file took in the');
		p('dev dependencies, and what it found beyond the first does not ship and is');
		p('[i]. A fixed release is the first released version above the locked one that');
		p('the advisory spares. Where a package that depends on it excludes the fix, a');
		p('newer release of that holder within its own constraints, or for npm an');
		p('override within the major of the locked version, may let it in; FIX=1 does');
		p('both, and removes such an override again once it does nothing. The licences');
		p('come from the lock');
	} else {
		p('composer audit --locked --no-dev read composer.lock in the build image of the');
		p('PHP floor for the abandoned packages alone; no advisory was kept, and the npm');
		p('lock file was not audited. The licences come from the lock');
	}
	p('files, or from the registry where a lock file has none, and are held against');
	p('the licence in appinfo/info.xml by the licence table.');
	if (r.sources.some((s) => s.bundle && s.packages.length)) {
		p('A vulnerable npm package that neither the source maps nor the .license files');
		p('of the build output name, nor a package they name requires, is in the lock');
		p('file, not in the bundle, and is [i].');
	}
	p(`The report is in ${REPORTS}/deps-audit.txt, the JSON in ${REPORTS}/deps-audit.json.`);
	p();
	p(`Machine-readable: ${how('--json')}`);
	return out.join('\n');
}

// == Main ==
const opt = parseArgs(process.argv.slice(2));
const table = loadTable(opt.licences);
const failures = selfTest(table);
const unknown = opt.selfTest ? spdxTest(table) : [];
if (opt.selfTest || failures.length) {
	for (const f of [...failures, ...unknown]) process.stdout.write(`  [!] ${f}\n`);
	process.stdout.write(failures.length
		? `${shortPath(table.file)}: ${plural(failures.length, 'example fails', 'examples fail')}.\n`
		: `${shortPath(table.file)}: ${plural(table.examples.length, 'example holds', 'examples hold')}.\n`);
	if (opt.selfTest) {
		process.stdout.write(unknown.length
			? `${shortPath(table.file)}: ${plural(unknown.length, 'check fails', 'checks fail')} against the SPDX licence list.\n`
			: `${shortPath(table.file)}: every id agrees with the SPDX licence list.\n`);
	}
	process.exit(failures.length || unknown.length ? 1 : 0);
}
const report = await check(opt, table);
report.findings = findings(report, opt, table);
const json = toJson(report, die);
const text = `${render(report)}\n`;
process.stdout.write(opt.json ? json : text);
const reports = path.join(report.root, REPORTS);
try { fs.mkdirSync(reports, { recursive: true }); } catch (e) { die(`could not create ${REPORTS}: ${e.message}`); }
writeJsonFile(path.join(reports, 'deps-audit.json'), json, die);
writeJsonFile(path.join(reports, 'deps-audit.txt'), text, die);
if (opt.jsonFile) writeJsonFile(opt.jsonFile, json, die);
if (report.advisories) {
	for (const [name, lines] of [['fix.txt', report.fix], ['holders.txt', report.holders], ['overrides.txt', report.overrides]]) {
		const plan = path.join(report.root, RAW, name);
		try {
			fs.mkdirSync(path.dirname(plan), { recursive: true });
			fs.writeFileSync(plan, lines.map((l) => `${l}\n`).join(''));
		} catch (e) { die(`could not write ${path.join(RAW, name)}: ${e.message}`); }
	}
	if (opt.fix) {
		for (const s of report.sources.filter((x) => x.overrides?.set.length || x.overrides?.drop.length)) {
			try {
				writeOverrides(path.join(report.root, s.manifest), s.overrides.set, s.overrides.drop);
			} catch (e) { die(`could not write the overrides into ${s.manifest}: ${e.message}`); }
		}
	}
}
