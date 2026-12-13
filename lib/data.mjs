// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// data - the facts of the world outside an analyser goes by.
//
// What changes over time and can be read from a source, such as the majors of
// nextcloud/server or the Node.js release schedule, is never written into an
// analyser. It is data/<name>.json in the ncmake repo, which a workflow regenerates
// from the sources the file names (data/update/). The core fetches each file a
// goal needs into data/ beside the analysers and refreshes it like them, so an
// analyser reads no upstream source itself. In a checkout of the ncmake repo the
// files are data/ beside lib/.

import fs from 'node:fs';
import { fileURLToPath } from 'node:url';

// { values, read, sources, file } of data/<name>.json, or null where the file is
// not there, offline before the first fetch. A file that is there and cannot be
// parsed throws: the run cannot be carried out, and says why.
export function readData(name) {
	for (const dir of ['./data/', '../data/']) {
		const file = fileURLToPath(new URL(`${dir}${name}.json`, import.meta.url));
		let text;
		try {
			text = fs.readFileSync(file, 'utf8');
		} catch {
			continue;
		}
		let doc;
		try {
			doc = JSON.parse(text);
		} catch (e) {
			throw new Error(`data/${name}.json cannot be parsed: ${e.message}`);
		}
		return { values: doc.values, read: doc.read, sources: doc.sources, file: `data/${name}.json` };
	}
	return null;
}

// The PHP extensions every PHP build carries: PHP cannot be built without them.
const PHP_BUILTIN_EXTENSIONS = ['core', 'date', 'hash', 'json', 'pcre', 'random', 'reflection', 'spl', 'standard'];

// The PHP extensions every maintained Nextcloud server has, from the data of
// nextcloud-server: the builtins, and those the composer.json or the admin
// manual of each maintained major requires. The manual names filter, which
// composer.json does not. Only an extension beyond these needs a <lib> in
// info.xml, which the server checks before it enables the app. null where the
// data cannot be read.
export function serverExtensions(data) {
	const v = data?.values;
	const lists = (v?.maintained ?? []).map((m) => v.extensions?.[m]
		&& [...v.extensions[m], ...(v.manual_extensions?.[m] ?? [])]);
	if (!lists.length || lists.some((l) => !Array.isArray(l))) return null;
	return {
		names: new Set([...PHP_BUILTIN_EXTENSIONS, ...lists.reduce((a, l) => a.filter((e) => l.includes(e)))]),
		majors: v.maintained,
		file: data.file,
	};
}

// The global classes and functions that 3rdparty/ of every major in majors
// declares, lowercase, from the data of nextcloud-3rdparty: polyfills such as
// Normalizer, which an app may use whether or not the extension is loaded.
export function serverGlobals(data, majors) {
	const g = data?.values?.globals ?? {};
	const every = (names) => new Set(Object.entries(names ?? {})
		.filter(([, has]) => majors.every((m) => has.includes(m))).map(([name]) => name));
	return { classes: every(g.classes), functions: every(g.functions) };
}
