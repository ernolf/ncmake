<?php

// SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
// SPDX-License-Identifier: MIT
//
// runtime-audit.php - what lib/runtime-audit.sh asks the server and occ does not
// answer.
//
//   runtime-audit.php settings
//   runtime-audit.php commands <app id>
//
// Runs as the user of the web server in a container of ncmake-server, with the
// server in /var/www/html. settings prints one line per settings form the server
// has, "<admin|personal> <section> <class>", read from the settings manager of
// the public API. The page of a section is where its forms are built, and the
// id of a section is in no file of an app that could be read without running
// it.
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
use Psr\Container\ContainerExceptionInterface;
use Symfony\Component\Console\Command\Command;

$mode = $argv[1] ?? '';
if ($mode !== 'settings' && ($mode !== 'commands' || !isset($argv[2]))) {
	fwrite(STDERR, "usage: runtime-audit.php settings | commands <app id>\n");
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
foreach (['admin' => $manager->getAdminSections(), 'personal' => $manager->getPersonalSections()] as $kind => $byPriority) {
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
