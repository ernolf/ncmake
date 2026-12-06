<?php
// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// deps-audit.php - the composer half of make deps-audit.
//
// Runs in the app, on the PHP of the floor build image, and prints one JSON
// object that deps-audit.mjs turns into findings:
//   audit       composer audit --locked --no-dev over composer.lock: the
//               advisories and the abandoned packages of what ships
//   rc, error   its exit code, and what it printed when it did not answer
//   dev         composer audit --locked over every package, with its exit code
//               and error: the advisories of the packages of require-dev, which
//               build and test the app and do not ship
//   fixes       per package with an advisory: its released versions, the first
//               one above the locked version that each advisory spares and the
//               first one all of them spare, and composer why-not for that one,
//               so the analyser can tell whether composer.json allows it; when
//               it does not, the newest of the first ones that composer allows,
//               and what composer update --dry-run --with-dependencies over the
//               package and the holders why-not names reaches: the holders it
//               lifts, the version the package gets and how many advisories that
//               one spares
// Composer decides everything that depends on the constraints; this only picks
// the version to ask about. Plugins stay off: a plugin of the app would run code
// of a package the audit is about.
//
// With DEPS_AUDIT_NO_ADVISORIES=1 (make deps-audit NO_ADVISORIES=1) only the
// abandoned packages are kept, the bit of the exit code that says an advisory
// was found is cleared and the dev packages are not audited, so build/deps-audit
// holds nothing about a vulnerability.

$composer = getenv('DEPS_AUDIT_COMPOSER') ?: 'composer';
$advisories = getenv('DEPS_AUDIT_NO_ADVISORIES') !== '1';
// composer why-not names the app by the name in its composer.json, and __root__
// without one.
$rootName = json_decode((string) @file_get_contents('composer.json'), true)['name'] ?? '__root__';
// composer frames an error to the width of the terminal and breaks its words
// there; a wide one keeps the message on one line.
putenv('COLUMNS=1000');

// One composer command, with its exit code and its two outputs apart.
function run(array $args): array
{
	global $composer;
	$p = proc_open(array_merge([$composer, '--no-interaction', '--no-plugins', '--no-ansi'], $args),
		[1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
	if (!is_resource($p)) {
		return ['rc' => 127, 'out' => '', 'err' => "could not run $composer"];
	}
	$out = stream_get_contents($pipes[1]);
	$err = stream_get_contents($pipes[2]);
	fclose($pipes[1]);
	fclose($pipes[2]);
	return ['rc' => proc_close($p), 'out' => $out, 'err' => $err];
}

// A version as version_compare reads it the same way however many parts it names:
// v1.2 and 1.2.0.0 are one version, and the suffix of a pre-release stays.
function norm(string $v): string
{
	$v = ltrim(trim($v), 'vV');
	if (!preg_match('/^(\d+(?:\.\d+)*)(.*)$/', $v, $m)) {
		return $v;
	}
	$parts = explode('.', $m[1]);
	return implode('.', array_pad($parts, 4, '0')) . $m[2];
}

// affectedVersions of an advisory, as Packagist writes it: alternatives split by
// |, each a list of comparisons split by commas or spaces.
function affected(string $version, string $constraint): bool
{
	$v = norm($version);
	foreach (preg_split('/\s*\|\|?\s*/', trim($constraint)) as $alt) {
		$all = true;
		foreach (preg_split('/\s*,\s*|\s+/', trim($alt), -1, PREG_SPLIT_NO_EMPTY) as $c) {
			if ($c === '*') {
				continue;
			}
			if (!preg_match('/^(<=|>=|<|>|==|=|!=)?\s*(.+)$/', $c, $m)) {
				$all = false;
				break;
			}
			$op = $m[1] === '' || $m[1] === '=' ? '==' : $m[1];
			if (!version_compare($v, norm($m[2]), $op)) {
				$all = false;
				break;
			}
		}
		if ($all) {
			return true;
		}
	}
	return false;
}

// A released version: no branch, no alpha, beta or RC.
function stable(string $v): bool
{
	return (bool) preg_match('/^v?\d+(\.\d+){0,3}$/', $v);
}

// The released versions of a package with advisories, the first fixed release of
// each advisory and of all of them, and composer why-not for the latter.
function fixOf(string $name, string $locked, array $list): array
{
	$show = run(['show', '--all', '--format=json', $name]);
	$versions = array_values(array_filter(json_decode($show['out'], true)['versions'] ?? [], 'stable'));
	usort($versions, fn($a, $b) => version_compare(norm($a), norm($b)));
	$above = array_values(array_filter($versions, fn($v) => version_compare(norm($v), norm($locked), '>')));
	$fix = ['versions' => $show['rc'] === 0 ? $versions : null, 'first' => [], 'all' => null, 'whyNot' => null];
	foreach ($list as $a) {
		$fix['first'][$a['advisoryId']] = null;
		foreach ($above as $v) {
			if (!affected($v, $a['affectedVersions'] ?? '*')) {
				$fix['first'][$a['advisoryId']] = $v;
				break;
			}
		}
	}
	foreach ($above as $v) {
		$hit = false;
		foreach ($list as $a) {
			$hit = $hit || affected($v, $a['affectedVersions'] ?? '*');
		}
		if (!$hit) {
			$fix['all'] = $v;
			break;
		}
	}
	if ($fix['all'] !== null) {
		$why = run(['why-not', '--locked', $name, ltrim($fix['all'], 'vV')]);
		$fix['whyNot'] = ['rc' => $why['rc'], 'lines' => preg_split('/\R/', trim($why['out']))];
	}
	// When the constraints keep the update from that release, the newest first
	// fixed release of a single advisory they allow still fixes some of them, and
	// composer update reaches it.
	$fix['step'] = null;
	$fix['stepFixes'] = 0;
	if ($fix['whyNot'] !== null && $fix['whyNot']['rc'] !== 0) {
		$firsts = array_values(array_unique(array_filter($fix['first'], fn($v) => $v !== null && $v !== $fix['all'])));
		usort($firsts, fn($a, $b) => version_compare(norm($b), norm($a)));
		foreach ($firsts as $v) {
			if (run(['why-not', '--locked', $name, ltrim($v, 'vV')])['rc'] === 0) {
				$fix['step'] = $v;
				$fix['stepFixes'] = count(array_filter($list, fn($a) => !affected($v, $a['affectedVersions'] ?? '*')));
				break;
			}
		}
		$fix += lift($name, $list, $fix);
	}
	return $fix;
}

// A newer release of the packages that keep the update from the fix may require
// a range that lets it in. composer update --dry-run over them and the package
// tells which releases their own constraints allow and where the package gets;
// it prints the operations on stderr. A package it removes is required no more.
function lift(string $name, array $list, array $fix): array
{
	global $rootName;
	$holders = [];
	foreach ($fix['whyNot']['lines'] as $line) {
		if (preg_match('/^(\S+) \S+ requires /', trim($line), $m) && $m[1] !== $rootName && $m[1] !== '__root__') {
			$holders[$m[1]] = true;
		}
	}
	if (!$holders) {
		return [];
	}
	$dry = run(array_merge(['update', '--dry-run', '--no-install', '--with-dependencies'], array_keys($holders), [$name]));
	if ($dry['rc'] !== 0) {
		return [];
	}
	preg_match_all('/^\s*- (Upgrading|Downgrading|Removing) (\S+) \((\S+)(?: => (\S+))?\)/m', $dry['err'] . "\n" . $dry['out'], $ops, PREG_SET_ORDER);
	$to = null;
	$up = [];
	foreach ($ops as $op) {
		if ($op[2] === $name) {
			$to = $op[1] === 'Removing' ? $fix['all'] : ($op[4] ?? null);
		} elseif (isset($holders[$op[2]]) && $op[1] === 'Upgrading') {
			$up[] = ['name' => $op[2], 'from' => $op[3], 'to' => $op[4]];
		}
	}
	if ($to === null || !$up) {
		return [];
	}
	$fixes = count(array_filter($list, fn($a) => !affected($to, $a['affectedVersions'] ?? '*')));
	return $fixes > $fix['stepFixes'] ? ['holders' => $up, 'lift' => $to, 'liftFixes' => $fixes] : [];
}

$audit = run(['audit', '--locked', '--no-dev', '--format=json', '--abandoned=report']);
$json = json_decode($audit['out'], true);
if (!$advisories && is_array($json)) {
	$json = ['abandoned' => $json['abandoned'] ?? []];
	$audit['rc'] &= ~1;
}
$result = [
	'rc' => $audit['rc'],
	'audit' => is_array($json) ? $json : null,
	'error' => is_array($json) ? null : trim($audit['err'] . "\n" . $audit['out']),
	'dev' => null,
	'fixes' => [],
];

$lock = json_decode((string) @file_get_contents('composer.lock'), true);
$locked = [];
foreach ($lock['packages'] ?? [] as $p) {
	$locked[$p['name']] = $p['version'];
}
$lockedDev = [];
foreach ($lock['packages-dev'] ?? [] as $p) {
	$lockedDev[$p['name']] = $p['version'];
}

// An audit without --no-dev reports the packages of require-dev as well; those
// are the ones composer.lock lists under packages-dev. The abandoned ones stay
// out, since a dev tool that is abandoned concerns no release.
if ($advisories && $lockedDev) {
	$all = run(['audit', '--locked', '--format=json', '--abandoned=ignore']);
	$allJson = json_decode($all['out'], true);
	$result['dev'] = [
		'rc' => $all['rc'],
		'advisories' => is_array($allJson) ? array_intersect_key($allJson['advisories'] ?? [], $lockedDev) : null,
		'error' => is_array($allJson) ? null : trim($all['err'] . "\n" . $all['out']),
	];
}

foreach ($result['audit']['advisories'] ?? [] as $name => $list) {
	if (isset($locked[$name])) {
		$result['fixes'][$name] = fixOf($name, $locked[$name], $list);
	}
}
foreach ($result['dev']['advisories'] ?? [] as $name => $list) {
	$result['fixes'][$name] = fixOf($name, $lockedDev[$name], $list);
}

echo json_encode($result, JSON_PRETTY_PRINT | JSON_UNESCAPED_SLASHES), "\n";
