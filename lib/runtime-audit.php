<?php

// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// runtime-audit.php - what lib/runtime-audit.sh asks the server and occ does not
// answer.
//
//   runtime-audit.php settings
//   runtime-audit.php settings-unloaded <app id>
//   runtime-audit.php commands <app id>
//
// Runs as the user of the web server in a container of ncmake-server, with the
// server in /var/www/html. settings prints one line per settings form the server
// has, "<admin|personal> <section> <class>", read from the settings manager of
// the public API. The page of a section is where its forms are built, and the
// id of a section is in no file of an app that could be read without running
// it.
//
// settings-unloaded prints, per settings class in the info.xml of the app, why
// settings leaves it out where the server has a reason: "delegation <class>" for
// a form only for delegation, which the server keeps apart from the settings
// pages (Nextcloud 33 and later); "hidden <class>" where getSection() returns
// null, which hides a form; "section <class> <section>" where no section of
// that id is listed. A class the server cannot build gets no line.
//
// commands prints the class of each command in the info.xml of the app that the
// console leaves out because its isEnabled() returns false. occ registers it
// nowhere, so no list of occ names it.

declare(strict_types=1);

use OCP\App\IAppManager;
use OCP\IUserManager;
use OCP\IUserSession;
use OCP\Server;
use OCP\Settings\IManager;
use OCP\Settings\ISettings;
use Psr\Container\ContainerExceptionInterface;
use Symfony\Component\Console\Command\Command;

$mode = $argv[1] ?? '';
if ($mode !== 'settings' && (!in_array($mode, ['settings-unloaded', 'commands'], true) || !isset($argv[2]))) {
	fwrite(STDERR, "usage: runtime-audit.php settings | settings-unloaded <app id> | commands <app id>\n");
	exit(2);
}

require '/var/www/html/lib/base.php';

Server::get(IAppManager::class)->loadApps();

if ($mode === 'commands') {
	// Built as Application::loadCommandsFromInfoXml() of the server builds them.
	// A class of #[AsCommand] the server wraps in a command of its own, which is
	// always enabled; servers before the attribute have no such class.
	$attribute = 'OCP\\Console\\Attribute\\AsCommand';
	foreach (Server::get(IAppManager::class)->getAppInfo($argv[2])['commands'] ?? [] as $class) {
		try {
			$reflection = new ReflectionClass($class);
			if ($reflection->getAttributes($attribute) !== []
				|| array_filter($reflection->getMethods(ReflectionMethod::IS_PUBLIC), fn (ReflectionMethod $m) => $m->getAttributes($attribute) !== []) !== []) {
				continue;
			}
			try {
				$command = Server::get($class);
			} catch (ContainerExceptionInterface) {
				$command = new $class();
			}
			if ($command instanceof Command && !$command->isEnabled()) {
				echo $class, "\n";
			}
		} catch (Throwable) {
			// A class the server cannot build occ does not register either, and
			// command-not-registered counts it.
		}
	}
	exit(0);
}

// The personal sections are those of a user: without one in the session,
// reading them ends the process without a word.
Server::get(IUserSession::class)->setUser(Server::get(IUserManager::class)->get('admin'));
$manager = Server::get(IManager::class);
$listed = ['admin' => $manager->getAdminSections(), 'personal' => $manager->getPersonalSections()];

if ($mode === 'settings-unloaded') {
	// The settings manager builds a form as the server container builds it, and
	// skips one whose section is null. getAdminDelegatedSettings() has each
	// IDelegatedSettings by its section, of the admin sections and of those for
	// delegation.
	$sections = [];
	foreach ($listed as $kind => $byPriority) {
		foreach ($byPriority as $list) {
			foreach ($list as $section) {
				$sections[$kind][$section->getID()] = true;
			}
		}
	}
	$delegated = method_exists($manager, 'getAdminDelegatedSettings') ? $manager->getAdminDelegatedSettings() : [];
	$sections['admin-delegation'] = $delegated;
	$forDelegation = [];
	foreach ($delegated as $entry) {
		foreach ($entry['settings'] as $form) {
			$forDelegation[get_class($form)] = true;
		}
	}
	$named = Server::get(IAppManager::class)->getAppInfo($argv[2])['settings'] ?? [];
	foreach (['admin', 'personal', 'admin-delegation'] as $kind) {
		// Before Nextcloud 33 a single <admin-delegation> stays a string.
		foreach ((array)($named[$kind] ?? []) as $class) {
			try {
				$form = Server::get($class);
				if (!$form instanceof ISettings) {
					continue;
				}
				$id = $form->getSection();
			} catch (Throwable) {
				continue;
			}
			if ($kind === 'admin-delegation' && isset($forDelegation[get_class($form)])) {
				echo 'delegation ', $class, "\n";
			} elseif ($id === null) {
				echo 'hidden ', $class, "\n";
			} elseif (!isset($sections[$kind][$id])) {
				echo 'section ', $class, ' ', $id, "\n";
			}
		}
	}
	exit(0);
}

foreach ($listed as $kind => $byPriority) {
	foreach ($byPriority as $sections) {
		foreach ($sections as $section) {
			$id = $section->getID();
			$forms = $kind === 'admin' ? $manager->getAdminSettings($id) : $manager->getPersonalSettings($id);
			foreach ($forms as $list) {
				foreach ($list as $form) {
					echo $kind, ' ', $id, ' ', get_class($form), "\n";
				}
			}
		}
	}
}
