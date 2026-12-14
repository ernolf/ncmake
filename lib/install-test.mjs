#!/usr/bin/env node
// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// install-test - does the packaged app install and run on the servers it declares.
//
// make install-test starts an installed Nextcloud server per major it checks,
// the image ghcr.io/ernolf/ncmake-server:<tag>, and lib/install-test.sh leaves
// what happened there under build/install-test/<tag>:
//   php             the PHP the server ran on
//   status.json     occ status, with the version of the server
//   enable.txt      the output of occ app:enable, enable.rc its exit code
//   requests        one line per request: name, HTTP status, path
//   cron.txt        the output of cron.php, cron.rc its exit code
//   apps.json       occ app:list after the run
//   nextcloud.log   the log of the server after the run
//   apache.log      what the web server and PHP wrote to stderr
//   stopped         the step a run did not get past
//   failed          the exit code of a container that did not finish
//   db              the database the server ran on, sqlite or pgsql
//   pgsql.txt       the output of installing the server on pgsql, pgsql.rc its exit code
//   redis           why a Redis container ran beside the server, lib or code,
//                   where the app needs one
//   redis.err, redis.log where the server did not reach Redis, the error of
//                   the last check, and the status and the log of the Redis
//                   container
//   php-cap         the <php max-version> of the app, where the server refused it
//   php-raised      the minor max-version was raised to in the copy of the app
//   retry           the minor of max-version, where the app did not enable with it
//                   raised either; the run on that PHP is <tag>-php<minor>
//   missing, deps   the apps the run lacked and those it got from the App Store,
//                   which lib/server-deps.mjs reads, with deps/<tag>/picked
// and with make install-test PHPUNIT=1:
//   phpunit.state   ran, none (no configuration), nobin (no PHPUnit) or copy
//   phpunit.config  the configuration the suite ran with
//   phpunit.txt     the output of PHPUnit, phpunit.rc its exit code
//   junit.xml       the JUnit log of the run
//   coverage.xml    the Clover report of COVERAGE=1, coverage/ its HTML pages
// build/install-test/phpunit.composer.rc is the exit code of the composer
// install that prepared the checkout for the suite.
// build/install-test/range names the majors the app declares, the ones a server
// image exists for, the tags that ran and the database they ran on, none when
// the app names only databases the server image does not offer. This reads those files together with
// appinfo/info.xml and turns them into findings. It runs nothing and reads no
// network, and has no npm dependency. Node 18 or newer.

import fs from 'node:fs';
import path from 'node:path';

import { readData } from './data.mjs';
import {
	LEGEND,
	howToRun,
	plural,
	renderFindings,
	sample,
	SAMPLE,
	sortFindings,
	toJson,
	writeJsonFile,
} from './report-text.mjs';
import { causedBy, needsAppText, readDeps, unreadText } from './server-deps.mjs';

// == Config ==
const defaults = {
	dir: '.',        // the app checkout; build/install-test is read inside it
	details: false,  // every log entry behind a finding instead of the first few
	json: false,
	jsonFile: null,
};
const LOG_LEVEL = 3; // the lowest level of nextcloud.log that counts: 3 error, 4 fatal
const LEVELS = ['debug', 'info', 'warning', 'error', 'fatal'];

// == Command line ==
function usage() {
	return `install-test - does the packaged app install and run on the servers it declares

Usage: install-test.mjs [options] [dir]

  dir                   the app checkout (default: ${defaults.dir}); make install-test
                        must have run in it, which leaves its runs in
                        build/install-test

Options:
  --details             every log entry behind a finding, not the first ${SAMPLE}
  --json                emit the full result as JSON and nothing else
  --json-file=<file>    write that JSON to <file> as well, beside the report
  -h, --help            this text

The exit code is 0 when nothing is worth changing, 1 when at least one finding
is, and 2 when the run itself could not be carried out.`;
}

function die(msg) {
	process.stderr.write(`install-test: ${msg}\n`);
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
			default:
				if (arg.startsWith('--json-file=')) { opt.jsonFile = arg.slice('--json-file='.length); break; }
				if (arg.startsWith('-')) die(`unknown option: ${arg}`);
				if (dir !== null) die(`only one directory can be checked: ${dir}, ${arg}`);
				dir = arg;
		}
	}
	if (dir !== null) opt.dir = dir;
	if (opt.jsonFile === '') die('--json-file needs a file');
	return opt;
}

// == Reading ==
const read = (file) => (fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null);
const readJson = (file) => {
	try { return JSON.parse(read(file)); } catch { return null; }
};
const lines = (text) => (text ?? '').split('\n').map((l) => l.trimEnd()).filter(Boolean);

function readApp(root) {
	const xml = read(path.join(root, 'appinfo/info.xml'));
	if (xml === null) return null;
	const tag = (name) => new RegExp(`<${name}>\\s*([^<]*?)\\s*</${name}>`).exec(xml)?.[1] || null;
	return { id: tag('id'), version: tag('version') };
}

// Why the recipe started Redis beside the server, as redis= of the range says,
// in lines of the footer.
const REDIS_REASON = {
	lib: ['The app names <lib>redis</lib> in appinfo/info.xml, so each server ran', 'beside a Redis container whose network it shares.'],
	code: ['make php-audit found a use of the extension redis in the code of the app, so', 'each server ran beside a Redis container whose network it shares.'],
};

// key=value lines, as the recipe writes them.
function readRange(file) {
	const text = read(file);
	if (text === null) return null;
	const range = {};
	for (const l of lines(text)) {
		const i = l.indexOf('=');
		if (i > 0) range[l.slice(0, i)] = l.slice(i + 1);
	}
	return range;
}

// An entry names the app when the server logged it for the app, or when a path
// in its message, its exception or its trace lies in the directory of the app.
function namesApp(entry, raw, id) {
	if (!id) return false;
	if (entry.app === id) return true;
	return raw.includes(`custom_apps\\/${id}\\/`) || raw.includes(`custom_apps/${id}/`);
}

// The message of an entry in one line: that of the exception when there is one.
function messageOf(entry) {
	const ex = entry.exception;
	const text = ex && typeof ex === 'object'
		? `${ex.Exception ?? 'Exception'}: ${ex.Message ?? ''}${ex.File ? ` in ${ex.File}${ex.Line ? `:${ex.Line}` : ''}` : ''}`
		: String(entry.message ?? '');
	return text.replace(/\s+/g, ' ').trim();
}

function readLog(file, id) {
	const text = read(file);
	if (text === null) return null;
	const entries = [];
	let unread = 0;
	for (const raw of lines(text)) {
		let entry;
		try { entry = JSON.parse(raw); } catch { unread++; continue; }
		if (typeof entry?.level !== 'number' || entry.level < LOG_LEVEL) continue;
		entries.push({
			level: entry.level,
			app: entry.app ?? null,
			url: entry.url ?? null,
			message: messageOf(entry),
			namesApp: namesApp(entry, raw, id),
		});
	}
	return { entries, unread };
}

// The totals of the outermost testsuite of a JUnit log.
function readJunit(file) {
	const xml = read(file);
	if (xml === null) return null;
	const m = /<testsuite\b([^>]*)>/.exec(xml);
	if (!m) return null;
	const attr = (name) => Number(new RegExp(`\\b${name}="(\\d+)"`).exec(m[1])?.[1] ?? 0);
	return { tests: attr('tests'), assertions: attr('assertions'), failures: attr('failures'), errors: attr('errors'), skipped: attr('skipped') };
}

// The line coverage of the whole project in a Clover report.
function readClover(file) {
	const xml = read(file);
	if (xml === null) return null;
	const m = /<project\b[^>]*>[\s\S]*?<metrics\b([^>]*)\/>\s*<\/project>/.exec(xml);
	if (!m) return null;
	const attr = (name) => Number(new RegExp(`\\b${name}="(\\d+)"`).exec(m[1])?.[1] ?? 0);
	return { statements: attr('statements'), covered: attr('coveredstatements') };
}

function readPhpunit(dir) {
	const state = read(path.join(dir, 'phpunit.state'))?.trim() || null;
	if (state === null) return null;
	const rc = read(path.join(dir, 'phpunit.rc'));
	return {
		state,
		config: read(path.join(dir, 'phpunit.config'))?.trim() || null,
		rc: rc === null ? null : Number(rc.trim()),
		output: lines(read(path.join(dir, 'phpunit.txt'))),
		totals: readJunit(path.join(dir, 'junit.xml')),
		coverage: readClover(path.join(dir, 'coverage.xml')),
	};
}

function readRun(dir, tag, id) {
	const status = readJson(path.join(dir, 'status.json'));
	const rc = (name) => {
		const v = read(path.join(dir, name));
		return v === null ? null : Number(v.trim());
	};
	const requests = lines(read(path.join(dir, 'requests'))).map((l) => {
		const [name, code, ...rest] = l.split(' ');
		return { name, status: Number(code), path: rest.join(' ') };
	});
	const apps = readJson(path.join(dir, 'apps.json'));
	return {
		tag,
		server: status?.versionstring ?? null,
		php: read(path.join(dir, 'php'))?.trim() || null,
		failed: rc('failed'),
		stopped: read(path.join(dir, 'stopped'))?.trim() || null,
		db: read(path.join(dir, 'db'))?.trim() || null,
		pgsql: { rc: rc('pgsql.rc'), output: lines(read(path.join(dir, 'pgsql.txt'))) },
		phpCap: read(path.join(dir, 'php-cap'))?.trim() || null,
		phpRaised: read(path.join(dir, 'php-raised'))?.trim() || null,
		retry: read(path.join(dir, 'retry'))?.trim() || null,
		enable: { rc: rc('enable.rc'), output: lines(read(path.join(dir, 'enable.txt'))) },
		enabled: apps && id ? Object.hasOwn(apps.enabled ?? {}, id) : null,
		requests,
		cron: { rc: rc('cron.rc'), output: lines(read(path.join(dir, 'cron.txt'))) },
		log: readLog(path.join(dir, 'nextcloud.log'), id),
		phpunit: readPhpunit(dir),
	};
}

function check(opt) {
	const root = opt.dir;
	const base = path.join(root, 'build/install-test');
	const range = readRange(path.join(base, 'range'));
	if (range === null) die(`${path.join(base, 'range')} is missing: make install-test has to run first`);
	// A run from a tarball names the unpacked tree; its info.xml is the one installed.
	const app = readApp(range.src || root);
	const tags = (range.tags ?? '').split(' ').filter(Boolean);
	return {
		root,
		app,
		source: range.source === 'tarball' ? 'tarball' : 'stage',
		tarball: range.source === 'tarball' ? range.tarball || null : null,
		range,
		phpunit: range.phpunit === '1' ? { composer: read(path.join(base, 'phpunit.composer.rc')) === null ? null : Number(read(path.join(base, 'phpunit.composer.rc')).trim()) } : null,
		runs: range.db === 'none' ? [] : tags.map((tag) => {
			const run = { ...readRun(path.join(base, tag), tag, app?.id), deps: readDeps(base, tag) };
			// The run on the PHP of max-version, which the cap finding reports.
			if (run.retry) {
				const t = `${tag}-php${run.retry}`;
				run.fallback = { ...readRun(path.join(base, t), t, app?.id), deps: readDeps(base, t) };
			}
			return run;
		}),
	};
}

// == Findings ==
const nameOf = (run) => `Nextcloud ${run.server ?? run.tag}${run.php ? ` on PHP ${run.php}` : ''}`;
const entryLine = (e) => `${LEVELS[e.level] ?? `level ${e.level}`}${e.app ? ` (${e.app})` : ''}: ${e.message}`;

function findings(r, opt) {
	const list = [];
	const add = (level, id, text, extra = {}) => list.push({ level, id, lines: text, ...extra });
	const how = howToRun('INSTALL_TEST_CMDLINE', 'install-test.mjs %s');
	const more = `see ${how('--details')}`;
	const { range } = r;

	// Before the server range: with no database to run on, no run exists either.
	if (range.db === 'none') {
		add('info', 'install-db-untestable', [
			`The app names ${range.databases || 'no database'} in <database> of info.xml, and neither SQLite nor PostgreSQL,`
			+ ' the databases the server images run on: Nextcloud refuses to enable it there. Nothing was installed.',
		]);
		return list;
	}
	if (!r.runs.length) {
		const declared = `${range.min || 'no min-version'} to ${range.max || 'no max-version'}`;
		add('info', 'install-no-server', [
			`No server image for a Nextcloud major the app declares (${declared}): images exist for`
			+ ` ${range.first} to ${range.master}, the maintained majors and master. Nothing was installed.`,
		]);
		return list;
	}
	if (range.min && range.first && Number(range.min) < Number(range.first)) {
		add('info', 'install-below-images', [
			`The app declares Nextcloud ${range.min} as its lowest server, and the lowest server image is ${range.first}:`
			+ ' the end-of-life majors below it are not installed.',
		]);
	}

	// A run on the PHP of max-version follows the run it stands in for.
	const runs = r.runs.flatMap((run) => (run.fallback ? [run, { ...run.fallback, fallbackOf: run }] : [run]));
	for (const run of runs) {
		const name = nameOf(run);
		const at = { tag: run.tag };
		if (run.phpCap) capFinding(run, name, at, opt, add, more);
		if (run.fallbackOf && run.enable.rc === null && !run.stopped) continue;
		if (run.failed !== null && run.enable.rc === null && !run.stopped) {
			add('warn', 'install-not-run', [
				`Nextcloud ${run.tag}: the server did not run (exit code ${run.failed}).`,
				'  The image could not be pulled or the container did not start; the lines above the report say which.',
			], at);
			continue;
		}
		if (run.stopped) {
			if (run.stopped === 'database') {
				add('warn', 'install-stopped', [
					`${name}: the server could not be installed on PostgreSQL${run.pgsql.rc ? ` (exit code ${run.pgsql.rc})` : ''},`
					+ ' the database the app names; nothing was installed.',
					...sample(run.pgsql.output, opt.details, more),
					`  The whole output is build/install-test/${run.tag}/pgsql.txt.`,
				], at);
				continue;
			}
			if (run.stopped === 'redis') {
				add('warn', 'install-stopped', [
					`${name}: the server did not reach the Redis container beside it, so the app was not installed.`,
					`  The error of the last check is in build/install-test/${run.tag}/redis.err, the status and the log of the Redis container in redis.log.`,
				], at);
				continue;
			}
			add('warn', 'install-stopped', [
				run.stopped === 'copy'
					? `${name}: ${r.source === 'tarball' ? 'the app of the tarball' : 'the staged app'} could not be copied into custom_apps.`
					: `${name}: the web server did not answer, so no request was sent.`,
				`  What it wrote is in build/install-test/${run.tag}.`,
			], at);
			if (run.stopped === 'copy') continue;
		}
		if (run.deps.unread.length) add('info', 'install-needs-app-unknown', unreadText(name, run.deps), { ...at, covers: ['runtime-audit/needs-app-unknown'] });
		// What the lack of an app causes goes into the finding about that app,
		// install-needs-app, and is not reported on its own. A request or
		// cron.php that fails counts as caused by it where the log has no error
		// but those that name a class of the missing app.
		const cause = causedBy(run.deps.missing);
		const folded = [];
		const evidence = [];
		const report = (byDep, level, id, text, extra) => {
			if (byDep) folded.push(`${id}: ${text[0].slice(name.length + 2)}`);
			else add(level, id, text, extra);
		};
		const entries = run.log?.entries ?? [];
		const depEntries = entries.filter((e) => cause(e.message));
		const rest = entries.filter((e) => !cause(e.message));
		const onlyDep = depEntries.length > 0 && rest.length === 0;
		let bad = false;
		if (run.enable.rc !== 0 && run.phpCap) {
			// The cap finding carries the output of occ app:enable.
			bad = true;
		} else if (run.enable.rc !== 0) {
			bad = true;
			const byDep = run.enable.output.filter((l) => cause(l));
			evidence.push(...byDep);
			report(byDep.length > 0, 'warn', 'install-enable-failed', [
				`${name}: occ app:enable fails${run.enable.rc === null ? '' : ` with exit code ${run.enable.rc}`}.`,
				...sample(run.enable.output, opt.details, more),
			], { ...at, covers: ['runtime-audit/enable-failed'] });
		} else if (run.enabled === false) {
			bad = true;
			add('warn', 'install-not-enabled', [
				`${name}: occ app:enable ends with 0, and the app is not among the enabled apps afterwards.`,
				...sample(run.enable.output, opt.details, more),
			], at);
		}
		const broken = run.requests.filter((q) => q.status >= 500 || q.status === 0);
		if (broken.length) {
			bad = true;
			report(onlyDep, 'warn', 'install-request-failed', [
				`${name}: ${plural(broken.length, 'request is', 'requests are')} answered with a server error once the app is enabled.`,
				...broken.map((q) => `  ${q.status || 'no answer'}  ${q.path}`),
			], at);
		}
		if (run.cron.rc !== null && run.cron.rc !== 0) {
			bad = true;
			const byDep = run.cron.output.filter((l) => cause(l));
			evidence.push(...byDep);
			report(onlyDep || byDep.length > 0, 'warn', 'install-cron-failed', [
				`${name}: cron.php ends with exit code ${run.cron.rc} once the app is enabled.`,
				...sample(run.cron.output, opt.details, more),
			], at);
		}
		const own = rest.filter((e) => e.namesApp);
		const other = rest.filter((e) => !e.namesApp);
		const depOwn = depEntries.filter((e) => e.namesApp);
		evidence.push(...depEntries.map(entryLine));
		if (depOwn.length) {
			bad = true;
			report(true, 'warn', 'install-log-errors', [
				`${name}: the server logs ${plural(depOwn.length, 'entry', 'entries')} of level ${LOG_LEVEL} or higher that`
				+ ` ${depOwn.length === 1 ? 'names' : 'name'} the app.`,
			], at);
		}
		if (own.length) {
			bad = true;
			add('warn', 'install-log-errors', [
				`${name}: the server logs ${plural(own.length, 'entry', 'entries')} of level ${LOG_LEVEL} or higher that`
				+ ` ${own.length === 1 ? 'names' : 'name'} the app.`,
				...sample([...new Set(own.map(entryLine))], opt.details, more),
			], at);
		}
		if (other.length) {
			add('info', 'install-log-other', [
				`${name}: the server logs ${plural(other.length, 'entry', 'entries')} of level ${LOG_LEVEL} or higher that`
				+ ` ${other.length === 1 ? 'does' : 'do'} not name the app. The server alone logs none on these requests.`,
				...sample([...new Set(other.map(entryLine))], opt.details, more),
			], at);
		}
		if (run.deps.missing.length || run.deps.installed.length) {
			add('info', 'install-needs-app', needsAppText(name, run.deps, folded,
				sample([...new Set(evidence)], opt.details, more, { indent: '    ' })), { ...at, covers: ['runtime-audit/needs-app'] });
		}
		if (!bad && !run.stopped) {
			add('ok', 'install', [
				`${name}: the app is enabled, ${plural(run.requests.length, 'request', 'requests')} and cron.php ran`
				+ ` without a server error, and the log has no entry of level ${LOG_LEVEL} or higher that names the app.`,
			], at);
		}
		phpunitFindings(run, name, at, r, opt, add, more);
	}
	return sortFindings(list);
}

// Nextcloud refuses an app whose <php max-version> is below the PHP of the
// server, so the app is not fit for that server as it is declared: a warning,
// whatever the run with the cap raised shows. That run, and the one on the PHP
// of max-version where it failed, say whether the cap or the code is the cause.
// php-compat and runtime-audit report the same cap.
function capFinding(run, name, at, opt, add, more) {
	const raised = run.phpRaised ? `With max-version raised to ${run.phpRaised} in the copy of the app` : 'max-version could not be raised in the copy of the app, and';
	const text = [
		`${name}: the app declares PHP ${run.phpCap} as its highest, and Nextcloud refuses to enable it on PHP ${run.php ?? 'of the server'}.`
		+ ' The app is not fit for this server as it is declared.',
	];
	if (run.enable.rc === 0) {
		text.push(`  ${raised} it enables, and the run went on with it: the code runs on this PHP, the declaration lags behind it.`);
	} else {
		text.push(`  ${raised} it does not enable either.`, ...sample(run.enable.output, opt.details, more));
		const f = run.fallback;
		if (f && f.enable.rc === null && !f.stopped) {
			text.push(`  No server of Nextcloud ${run.tag} on PHP ${run.retry} ran (ncmake-server:${f.tag}); its findings are missing.`);
		} else if (f) {
			text.push(`  On PHP ${f.php ?? run.retry}, the PHP the app declares, it ${f.enable.rc === 0 ? 'enables' : 'does not enable either'};`
				+ ` the findings of that run are those of ${f.tag}.`);
		}
	}
	add('warn', 'install-php-max-below-server', text, {
		...at,
		covers: ['php-compat/php-max-below-server', 'runtime-audit/php-max-below-server'],
	});
}

// The configuration files PHPUnit looks for, as its source lists them:
// data/tool-configs.json, which a workflow of ncmake regenerates.
const PHPUNIT_FILES = readData('tool-configs')?.values?.phpunit?.files ?? null;

// The tail of the output of PHPUnit carries the failures and the summary.
const tail = (output, details) => (details ? output : output.slice(-SAMPLE * 3)).map((l) => `  ${l}`);

function phpunitFindings(run, name, at, r, opt, add, more) {
	const u = run.phpunit;
	if (!r.phpunit || run.stopped === 'copy') return;
	if (u === null) {
		add('warn', 'phpunit-not-run', [`${name}: the PHPUnit suite did not run; the server stopped before it.`], at);
		return;
	}
	if (u.state === 'none') {
		add('info', 'phpunit-no-suite', [
			`${name}: no PHPUnit configuration, neither named by the test:unit script of composer.json nor`
			+ ` ${PHPUNIT_FILES ? PHPUNIT_FILES.join(', ') : 'a file PHPUnit looks for'} in the root or in tests/; no suite ran.`,
		], at);
		return;
	}
	if (u.state === 'nobin') {
		add('warn', 'phpunit-missing', [
			`${name}: the app has a PHPUnit configuration, and composer install brings no PHPUnit, neither in`
			+ ' vendor-bin/phpunit nor in require-dev.',
			r.phpunit.composer
				? `  composer install ended with exit code ${r.phpunit.composer}; its output is build/install-test/phpunit.composer.txt.`
				: '  Its output is build/install-test/phpunit.composer.txt.',
		], at);
		return;
	}
	if (u.state === 'copy') {
		add('warn', 'phpunit-not-run', [`${name}: the checkout could not be copied into custom_apps for the suite.`, `  What it wrote is in build/install-test/${run.tag}.`], at);
		return;
	}
	const t = u.totals;
	const counts = t
		? `${plural(t.tests, 'test', 'tests')}, ${plural(t.assertions, 'assertion', 'assertions')}`
		+ `${t.failures ? `, ${t.failures} failed` : ''}${t.errors ? `, ${t.errors} with an error` : ''}${t.skipped ? `, ${t.skipped} skipped` : ''}`
		: 'no JUnit log';
	const cov = u.coverage && u.coverage.statements
		? `, ${(100 * u.coverage.covered / u.coverage.statements).toFixed(1)} % of ${u.coverage.statements} lines covered`
		: '';
	if (u.rc === 0) {
		add('ok', 'phpunit', [`${name}: the PHPUnit suite (${u.config}) passes: ${counts}${cov}.`], at);
		return;
	}
	add('warn', 'phpunit-failed', [
		`${name}: the PHPUnit suite (${u.config}) fails with exit code ${u.rc ?? 'none'}: ${counts}${cov}.`,
		...tail(u.output, opt.details),
		`  The whole output is build/install-test/${run.tag}/phpunit.txt; ${more}.`,
	], at);
}

// == Human-readable output ==
function render(r) {
	const out = [];
	const p = (s = '') => out.push(s);
	const how = howToRun('INSTALL_TEST_CMDLINE', 'install-test.mjs %s');
	const { app } = r;
	p(`install-test  ${path.resolve(r.root)}`);
	p(`  ${app ? `${app.id ?? 'no app id'}${app.version ? ` ${app.version}` : ''}` : 'no appinfo/info.xml'}, `
		+ `installed on ${r.runs.length ? r.runs.map((x) => `Nextcloud ${x.server ?? x.tag}`).join(', ') : 'no server'}.`);
	p();
	p('FINDINGS');
	for (const l of renderFindings(r.findings)) p(l);
	p();
	p(LEGEND);
	p('Each server is the image ncmake-server of that major, a release tarball');
	p('installed on SQLite, on the newest PHP the major runs on.');
	if (r.range.redis) for (const l of REDIS_REASON[r.range.redis] ?? [`Each server ran beside a Redis container (redis=${r.range.redis}).`]) p(l);
	if (r.range.db === 'pgsql') p('The app names pgsql and not sqlite, so each server was installed on PostgreSQL.');
	if (r.runs.some((x) => x.phpCap)) {
		p('Where the server refused the <php max-version> of the app, it was raised in');
		p('the copy; where the app did not enable even so, it ran once more on the server');
		p('image of that PHP, <tag>-php<minor>.');
	}
	p(r.source === 'tarball' ? `The app of ${r.tarball ?? 'the tarball'} was copied into custom_apps` : 'The staged app was copied into custom_apps');
	p('and enabled; then came requests to the login page, the dashboard, the files');
	p('app, the settings, the app itself, OCS and WebDAV, and cron.php. What each');
	p('run left is in build/install-test.');
	if (r.phpunit) {
		p('The PHPUnit suite ran afterwards on the same server, from the checkout with');
		p(`its dev dependencies in custom_apps${r.range.coverage === '1' ? ', with pcov switched on' : ''}.`);
	}
	p();
	p(`Machine-readable: ${how('--json')}`);
	return out.join('\n');
}

// == Main ==
const opt = parseArgs(process.argv.slice(2));
const report = check(opt);
report.findings = findings(report, opt);
const json = opt.json || opt.jsonFile ? toJson(report, die) : null;
if (opt.json) {
	process.stdout.write(json);
} else {
	process.stdout.write(`${render(report)}\n`);
}
if (opt.jsonFile) writeJsonFile(opt.jsonFile, json, die);
process.exitCode = report.findings.some((f) => f.level === 'warn') ? 1 : 0;
