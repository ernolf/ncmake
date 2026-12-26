# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# ncmake developer module: ten checks on a checkout.
#
# consistency-audit reads the metadata of a checkout and holds the statements it
# finds against each other: the version in appinfo/info.xml against the ones in
# package.json, package-lock.json and composer.json, the PHP floor in info.xml
# against composer.json, the Node version in package.json against .nvmrc and
# against the installed workflows, the scripts of package.json against the
# workflows that run them. To
# that it adds what a release needs and a checkout can be missing - the link from
# a published version back to its source, a server range that names a server that
# exists, a lockfile, a linter that a script calls but no configuration backs.
# Metadata only: it builds nothing and installs nothing. From the network make reads
# the server majors and the Node schedule, and the analyser asks whether the links
# of info.xml answer, which NO_NETWORK=1 leaves out.
#
# build-verify asks the other question about the same checkout: does the build
# output in it come from the source beside it. It copies the tracked files into a
# scratch tree outside the app, installs and builds them there - twice - and
# compares what came out against what the checkout carries. Twice, because a single
# build cannot tell a difference of the source from a build that is not
# reproducible. It installs and builds, so unlike the audit it needs the network
# and takes minutes, and it writes nothing into the app.
#
# changelog-lint reads the changelogs the way the App Store reads them when a
# release is published: CHANGELOG.md and CHANGELOG.<code>.md under exactly those
# names, decoded as UTF-8, and the section that names the version in info.xml. A
# misspelled name or a heading the store does not recognise publishes the release
# without a changelog, silently. Like the audit, it reads the checkout only.
# make tag runs it before the confirmation, through the core's tag_check.
#
# php-compat runs the checkout on the PHP versions a server of its declared range
# runs it on: the floor make build resolves against, and the ceiling, the newest
# PHP minor the highest declared server accepts. On each it asks composer whether
# the installed packages accept that PHP, and lints the PHP files that ship. A
# dependency resolved on the floor can require a PHP below the ceiling, and code
# that parses on one PHP can fail on the next; neither shows before a server runs
# it. The runs use the core's build image, one make per minor, and leave their
# output under build/php-compat, which the analyser then reads. It also resolves
# every require and include with a fixed path against the files that ship: one
# that names a file outside them fails on every server.
#
# install-test asks what no reading of the checkout answers: does the packaged app
# install and run on a server. It starts an installed Nextcloud server per major,
# the image ncmake-server of the ncmake-images repository, copies the staged app
# or, with TARBALL=, a shipped tarball
# into it, enables it, sends a few requests, runs cron.php and reads the log of
# the server afterwards. An app that ships without a file it requires enables
# without a word and fails on every request; only the log says so. The runs
# leave their output under build/install-test, which the analyser then reads.
#
# runtime-audit goes further on the same server: it uses what make php-audit
# lists in its inventory. Every route is requested without credentials and as a
# user or the admin, every command of the app runs with --help, every background
# job of the app once, then come the setup checks, the settings pages, the
# capabilities, WebDAV, and disabling and enabling the app again, all at log
# level 0. Each step marks the lines of the log it wrote, so the analyser can
# tell which request, command or job logged what. It exits 0 with findings.
#
# profile asks what the app costs a server: the same server with nextcloud/profiler
# enabled and its caches on Redis, the Redis image of Nextcloud All-in-One in a
# container beside it. A fixed set of requests that are not the app's - WebDAV,
# the dashboard, OCS - runs without the app, with its previous release and with
# the staged app, and the GET routes of the app and the requests profile_requests
# names run with both releases. Each phase warms up first and then repeats its
# requests; the analyser compares the lowest query count of each request, which
# is stable where times are not, and names the queries the app adds, the ones it
# repeats, and the ones it has more than its previous release. It exits 0 with
# findings.
#
# deps-audit asks the package managers' own audits whether a dependency that
# ships has a published vulnerability: composer audit over composer.lock in the
# build image of the PHP floor, and the audit of npm, pnpm or yarn over the npm
# lock file on the Node the app declares, dev dependencies left out on both
# sides. A second audit of each lock file takes them in, and what it finds
# beyond the first is reported as not shipping. For each vulnerable package it
# names the release that fixes it and whether the declared constraints let an
# update reach that release. The same packages are held against the licence in
# appinfo/info.xml, by the licence table lib/licences.json. It reads the
# advisories from the network, writes its report to build/reports and exits 0
# with findings: the gates are workflows of ernolf/ncmake-workflows. FIX=1 runs
# the update each finding names, where the declared constraints allow the fix or
# a part of it, lifts with it the holders whose newer release lets it in, writes
# an npm override within the major of the locked version where none does, and
# audits again, round by round.
#
# php-audit asks what the PHP source of the app has and whether the server can
# load and run it the way the developer manual describes. lib/php-audit.php
# parses appinfo/, lib/ and templates/ with nikic/php-parser in the build image
# of the PHP floor and states what the source says; the analyser holds that
# against info.xml, the Composer setup and the public API of the server over the
# majors the app declares, which data/nextcloud-ocp.json and
# data/nextcloud-3rdparty.json have. The parser is the release data/tools.json
# names, the tarball of its commit, kept in tools/ of the ncmake cache and
# mounted into the container: nothing is installed into the app. It exits 0
# with findings, like deps-audit.
#
# secrets-audit asks gitleaks whether a key or a token is in what the release
# ships, or anywhere in the history of the checkout, and names a key, a key store,
# an .env file, the auth.json of composer and an .npmrc with a credential by their
# names as well. make tag and make dist run it on what ships through the core's
# ship_check and stop on a finding. secrets-ignore lists its findings and adds
# the fingerprints of those the maintainer marks as false positives to
# .gitleaksignore, with a comment that says why. gitleaks is the binary of its GitHub release,
# checked against its digest and kept in tools/ of the ncmake cache, fetched with
# the fetcher of the lint module.
#
# This is its own module rather than a third target in mk/bundle.mk because a
# module file cannot be renamed: the core includes every *.mk-<ref> it finds in the
# per-machine cache and dev-init only ever adds files, so a renamed bundle.mk would
# stay behind in every existing cache and define its targets a second time. The
# separate file costs nothing beyond its own header: fetching the analysers is the
# core's, under "Analyser libraries" there.
#
# The same discovery rule is why build-verify, changelog-lint, php-compat, install-test, runtime-audit, profile, deps-audit, php-audit and secrets-audit are
# targets in this file and not modules of their own: a new module file reaches a machine only on the
# next dev-init, while a target added to a file the cache already holds arrives with
# the next refresh.
#
# Names here must stay distinct from mk/bundle.mk: that file is read after this one
# and would otherwise overwrite this module's variables without a word. ncmake_libs
# is the exception and is appended to rather than set - it is the core's list, and
# every analyser module adds to it.

# == Analyser configuration ==
# What each analyser needs next to it. bundler-config.mjs reads the bundler and its
# config, report-text.mjs prints; the analyser itself decides what is worth saying.
# data.mjs reads the generated data of the ncmake repo, the data/ entries.
consistency_libs = consistency-audit.mjs bundler-config.mjs data.mjs lockfile.mjs report-text.mjs data/appstore.json data/nextcloud-server.json data/nextcloud-enterprise.json data/node-schedule.json data/tool-configs.json data/spdx-licenses.json data/workflow-scripts.json data/nextcloud-app-icon.json
verify_libs      = build-verify.mjs bundler-config.mjs lockfile.mjs report-text.mjs scratch-build.mjs
changelog_libs   = changelog-lint.mjs data.mjs report-text.mjs data/appstore.json
compat_libs      = php-compat.mjs report-text.mjs
install_libs     = install-test.mjs install-test.sh server-setup.sh server-deps.mjs data.mjs report-text.mjs data/tool-configs.json
runtime_libs     = runtime-audit.mjs runtime-audit.sh runtime-audit.php server-setup.sh server-deps.mjs route-plan.mjs report-text.mjs
profile_libs     = profile.mjs profile.sh profile.php route-plan.mjs report-text.mjs
deps_libs        = deps-audit.mjs built-assets.mjs bundler-config.mjs data.mjs deps-audit.php licences.json lockfile.mjs report-text.mjs scratch-build.mjs data/spdx-licenses.json
php_audit_libs   = php-audit.mjs php-audit.php data.mjs report-text.mjs data/nextcloud-3rdparty.json data/nextcloud-hooks.json data/nextcloud-ocp.json data/nextcloud-server.json data/php-extensions.json
secrets_libs     = secrets-audit.mjs data.mjs secrets-placeholders.json report-text.mjs data/composer-auth.json data/gitleaks-rules.json

# What the goals on this command line need, handed to the core's analyser library
# section: appended, never set, because every analyser module adds its own.
ncmake_libs += $(if $(filter consistency-audit,$(MAKECMDGOALS)),$(consistency_libs)) $(if $(filter build-verify,$(MAKECMDGOALS)),$(verify_libs)) $(if $(filter changelog-lint,$(MAKECMDGOALS)),$(changelog_libs)) $(if $(filter php-compat,$(MAKECMDGOALS)),$(compat_libs)) $(if $(filter deps-audit,$(MAKECMDGOALS)),$(deps_libs)) $(if $(filter secrets-audit,$(MAKECMDGOALS)),$(secrets_libs))
ncmake_libs += $(if $(filter install-test,$(MAKECMDGOALS)),$(install_libs))
ncmake_libs += $(if $(filter runtime-audit,$(MAKECMDGOALS)),$(runtime_libs))
ncmake_libs += $(if $(filter profile,$(MAKECMDGOALS)),$(profile_libs))
ncmake_libs += $(if $(filter php-audit,$(MAKECMDGOALS)),$(php_audit_libs))

# The app is mounted at /app inside the container, so the mount point cannot tell
# the analyser what the app directory is called - the one thing it needs the host
# name for, and the only judgement in the audit that is about the checkout rather
# than its contents. It is handed in per run, in the recipe below.
#
# The analyser tells the reader how to run it again with other options, and has to
# name the command that was typed rather than the path of the file inside the
# container, so the invocation is handed in as a template with %s for the options.
# The inner quotes are resolved by the shell that runs the analyser.
consistency_cmdline = make consistency-audit ARGS=\"%s\"

# The paths a release ships, so the audit can name a directory the app reads at run
# time that the tarball lacks. The patterns as the core packs them, keep_extra
# included, not what exists of them: the audit decides what a path covers.
consistency_keep = $(keep_dirs) $(keep_files) $(keep_extra)

# The verifier prints how to run it again as well, and has nothing to say about the
# name of the checkout: it names the root it resolved, which inside the container
# is the mount point, so no second variable is handed in.
verify_cmdline = make build-verify ARGS=\"%s\"
changelog_cmdline = make changelog-lint ARGS=\"%s\"
compat_cmdline    = make php-compat ARGS=\"%s\"
install_cmdline   = make install-test $(if $(install_tarball),TARBALL=$(install_tarball) )ARGS=\"%s\"
runtime_cmdline   = make runtime-audit ARGS=\"%s\"
profile_cmdline   = make profile ARGS=\"%s\"
deps_cmdline      = make deps-audit ARGS=\"%s\"
php_audit_cmdline = make php-audit ARGS=\"%s\"
secrets_cmdline   = make secrets-audit ARGS=\"%s\"

# In a container the scratch tree is in the container's own /tmp and goes with it,
# so the verifier must neither offer to keep it nor name it as kept. The condition
# is the one under which the core runs the analysers in a container.
verify_transient = $(if $(filter $(RUNTIME),bare none),,BUILD_VERIFY_TRANSIENT=1)

# A module is refreshed on its own terms, and an app that carries a committed core
# Makefile refreshes that one by hand - so the core here can be older than the
# analyser section this module expects. Say which side is behind rather than run an
# empty command.
audit_core = $(if $(ncmake_lib_read_run),$(if $(and $(JSON),$(if $(value ncmake_json_arg),,1)),echo "ERROR: JSON= needs a newer ncmake core - run 'make self-update'" >&2; exit 1,:),echo "ERROR: this module needs a newer ncmake core - run 'make self-update'" >&2; exit 1)

# make tag checks the changelog the way the App Store reads it rather than by the
# core's heading grep. A second make, so that the goal changelog-lint fetches the
# analyser it needs.
tag_check = $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory changelog-lint || { echo "ERROR: make tag stops on the [!] findings above - fix the changelog, or tag regardless with NO_CHANGELOG_LINT=1." >&2; exit 1; }

# php-compat needs the PHP ceiling and a build image per PHP minor from the core.
compat_core = $(if $(value php_server_max),:,echo "ERROR: php-compat needs a newer ncmake core - run 'make self-update'" >&2; exit 1)

# The newest PHP minor any Nextcloud server runs on, the ceiling of master. Called
# without a major, the core's nc_php_ceiling reads master, as it does for an app
# without a <nextcloud max-version>. A <php max-version> raises the ceiling no further than
# this: no server has run the app on a newer PHP, and the analyser reports the
# declaration instead of a run that could not be checked.
compat_master = $(if $(nc_max),$(call nc_php_ceiling,),$(php_server_max))

# Each minor runs in a make of its own, because the build image is chosen while a
# make reads its variables: php_version picks the minor, PHP=min the build image
# rather than analysis_image. A php_image of one's own names a single minor, so the
# published image stands in for it; a host that builds its images locally keeps
# doing so. The run records the PHP it actually ran on, so the analyser can tell a
# runtime that ignores the minor, RUNTIME=bare above all, from one that did not.
compat_dir   = build/php-compat
compat_image = $(if $(filter local,$(php_floor_mode)),localhost/ncmake-php,$(php_image_repo))
# The PHP ahead of master runs once more, in the image the ncmake-images repository
# publishes for it: <minor>-next for a <php max-version> above master, next, the
# newest minor it publishes, for NEXT=1. Only the published image carries that
# PHP, as php_base_image names no alpha, beta or RC, so php_floor_mode is emptied and
# the run uses it as an image of one's own, with nothing built in its place.
compat_next  = $(php_image_repo)
# Every PHP file that ships, linted by as many PHP processes as the runtime has
# processors. busybox xargs stops at the first command that fails, and php -l fails
# on every file it cannot parse, so each batch exits 0 and the output tells.
# The lint runs without the ini files: a parse calls no extension, and loading the
# ones of the build image costs about 150 ms per process, smbclient most of it. It
# also runs without a memory limit, as only the parser runs: a file that exhausts
# the limit ends the process, and the files after it in its batch go unchecked.
# From PHP 8.3 on php -l takes several files and lints each of them; below, it
# lints only the first, so there every file gets a process of its own.
compat_php   = php -n -d error_reporting=-1 -d display_errors=stderr -d log_errors=0 -d memory_limit=-1
compat_lint  = many=$$(php -n -r "echo PHP_VERSION_ID >= 80300 ? 1 : 0;"); find appinfo lib templates vendor -type f -name "*.php" -print0 2>/dev/null | LINT_MANY=$$many xargs -0 -n 64 -P "$$(nproc)" sh -c "if [ \"\$$LINT_MANY\" = 1 ]; then $(compat_php) -l \"\$$@\"; else for f; do $(compat_php) -l \"\$$f\"; done; fi 2>&1; exit 0" php-lint | { grep -v "^No syntax errors detected in " || :; }
# The version is read without the ini files too: the CLI prints the startup warning
# of an extension that does not load to stdout, which would end up in the file.
# The files a release ships, as make stage takes them from the checkout, listed
# on the host by a dry run of the same rsync: the analyser resolves the includes
# against them.
compat_shipped = rsync -an --relative --out-format='%n' $(stage_excludes) $(addprefix ./,$(keep_existing)) "$(compat_dir)/stage/" >$(compat_dir)/shipped
compat_run   = out=$(compat_dir)/$(php_version); php -n -r "echo PHP_VERSION;" >"$$out/version"; if [ -f vendor/composer/installed.json ] || [ -f composer.lock ]; then composer check-platform-reqs --no-dev --format=json >"$$out/platform.json" 2>"$$out/platform.err"; echo $$? >"$$out/platform.rc"; fi; $(compat_lint) >"$$out/lint.txt"

# == install-test ==
# The server image of each Nextcloud major, ghcr.io/ernolf/ncmake-server:<major>
# and :master, as the ncmake-images repository publishes them: the release
# tarball of the major, or the daily one of master, installed on SQLite, on the
# newest PHP the major runs on. An image exists for every maintained major, the
# ones above the newest end-of-life major, and for master.
install_image ?= ghcr.io/ernolf/ncmake-server
install_dir    = build/install-test
# TARBALL= installs a shipped tarball instead of the stage. It is unpacked here,
# outside install_dir, which every run empties first, and the run then starts
# again with the id and the majors of the info.xml it ships, so it needs no
# checkout.
install_tarball_dir = build/install-tarball
install_source      = stage
# PHPUNIT=1 runs the app's PHPUnit suite against the same servers, COVERAGE=1
# with pcov switched on. The suite needs what the stage leaves out: tests/, the
# configuration and the dev dependencies. The checkout is copied into
# install_tests and composer install runs there, in the container and with the
# PHP of make composer, so the checkout keeps the vendor/ make build left. The
# composer scripts of the app install a vendor-bin/phpunit, as make composer
# ARGS=install does.
install_phpunit = $(if $(filter 1,$(PHPUNIT) $(COVERAGE)),1)
install_tests   = $(install_dir)/phpunit/$(app_id)
install_phpunit_prep = echo "==> PHPUnit: the checkout with its dev dependencies" >&2; \
	mkdir -p $(install_tests) && rsync -a --exclude=/build --exclude=/.git --exclude=node_modules ./ $(install_tests)/ || exit 1; \
	if [ -f $(install_tests)/composer.json ]; then \
		rc=0; $(php_run) 'cd $(install_tests) && composer install --no-interaction --no-progress' >$(install_dir)/phpunit.composer.txt 2>&1 || rc=$$?; \
		echo "$$rc" >$(install_dir)/phpunit.composer.rc; \
	fi;
# The server half, lib/install-test.sh, runs as root in the container: it writes
# into the server and starts its web server. Under docker that is the run without
# --user; the script hands its output to the owner of the checkout. Each tag runs
# in a make of its own, because image_prep takes the image as make expands it.
# The container publishes no port: the requests come from inside it. container_dns
# is taken out, because a container that joins the network of another refuses it;
# the one that owns the network gets it instead.
install_container = $(subst $(container_dns),,$(or $(container_root),$(container)))
server_core = $(if $(filter bare none,$(RUNTIME)),echo "ERROR: $(1) starts a server image and needs podman or docker (RUNTIME=$(RUNTIME))" >&2; exit 1,$(if $(value container_prep),:,echo "ERROR: $(1) needs a newer ncmake core - run 'make self-update'" >&2; exit 1))
# The majors a server target runs on, as shell for the start of its recipe: the
# lowest and the highest the app declares that a server image exists for; NC=all
# adds the ones in between, NC="<tag> ..." names them. It sets min, max, first,
# master and tags.
server_tags = eol='$(nc_eol)'; master='$(nc_master)'; min='$(nc_min)'; max='$(nc_max)'; \
	[ -n "$$eol" ] && [ -n "$$master" ] || { echo "ERROR: no Nextcloud majors - $(ncmake_raw)/data/nextcloud-server.json could not be fetched - network?" >&2; exit 1; }; \
	first=$$((eol + 1)); lo=$${min:-$$first}; [ "$$lo" -ge "$$first" ] || lo=$$first; hi=$${max:-$$master}; [ "$$hi" -le "$$master" ] || hi=$$master; \
	case '$(NC)' in \
		'') tags=; [ "$$lo" -gt "$$hi" ] || tags=$$(printf '%s\n' "$$lo" "$$hi" | sort -un) ;; \
		all) tags=; [ "$$lo" -gt "$$hi" ] || tags=$$(seq "$$lo" "$$hi") ;; \
		*[!0-9a-z\ ]*) echo "ERROR: NC names server majors or master, separated by spaces: '$(NC)'" >&2; exit 1 ;; \
		*) tags='$(NC)' ;; \
	esac; \
	tags=$$(for t in $$tags; do if [ "$$t" = "$$master" ]; then echo master; else echo "$$t"; fi; done | sort -u | sort -V | tr '\n' ' '); tags=$${tags% };

# The database a server target runs the app on. The image is installed on
# SQLite, and Nextcloud refuses an app whose <database> entries in info.xml do
# not name the database it runs on. Without entries, or with sqlite among them,
# the server stays on SQLite; with pgsql among them it runs beside a container of
# install_pg_image, on the network of Redis, so neither publishes a port, and
# lib/server-setup.sh installs the server anew on it before the app is
# copied in. The All-in-One image creates the owner of the database as
# oc_<POSTGRES_USER> and needs a log level. An app that names neither sqlite nor
# pgsql is not run at all. $(call server_db,<info.xml>) prints the database,
# sqlite, pgsql or none, and the entries.
install_pg_image ?= ghcr.io/nextcloud-releases/aio-postgresql:latest
install_pg_user   = nextcloud
install_pg_pass   = ncmake
install_pg_name   = nextcloud
server_db = python3 -c 'import sys, xml.etree.ElementTree as E; d = [(e.text or "").strip() for e in E.parse(sys.argv[1]).getroot().findall("dependencies/database")]; print("sqlite" if not d or "sqlite" in d else "pgsql" if "pgsql" in d else "none", ",".join(d))' '$(1)'
# $(call server_run,<command>,<run directory>) runs the command in the server
# image of install_tag, on the database install_db names, and where
# install_redis says why, beside a Redis container of profile_redis_image, as
# profile does; the run directory then has redis with the reason. The first
# container owns the network, and the others join it, so that no container joins
# one that joined another. The server reaches Redis on 127.0.0.1:6379, where it
# looks for Redis when config.php names none, and an app that asks the server
# for Redis finds it there; the caches and the file locking of the server stay
# where the image has them. The PostgreSQL container goes with its volume when
# the run ends, whatever its outcome, and Redis goes with it. Redis runs without
# --rm, so that a run the server stopped for want of it can keep its status and
# its log in redis.log of the run directory before it goes.
server_run = $(call container_prep,$(install_image):$(install_tag)) && $(if $(install_redis),$(call container_prep,$(profile_redis_image)) && )\
	$(if $(filter pgsql,$(install_db)),$(call container_prep,$(install_pg_image)) && )redis=; db=; net=; run=$(2); \
	trap 'if [ -n "$$redis" ] && [ "$$(cat "$$run/stopped" 2>/dev/null)" = redis ]; then { $(container_cli) ps -a --filter name="$$redis" --format "{{.Status}}"; $(container_cli) logs "$$redis"; } >"$$run/redis.log" 2>&1; fi; [ -z "$$db" ] || $(container_cli) rm -fv "$$db" >/dev/null 2>&1; [ -z "$$redis" ] || $(container_cli) rm -f "$$redis" >/dev/null 2>&1' EXIT; \
	$(if $(install_redis),redis=ncmake-redis-$$$$ && echo '$(install_redis)' >"$$run/redis" && $(container_cli) run -d --label ncmake --name "$$redis" $(container_dns) -e AIO_LOG_LEVEL=warn $(profile_redis_image) >/dev/null && net="--network container:$$redis" && )\
	$(if $(filter pgsql,$(install_db)),db=ncmake-db-$$$$ && $(container_cli) run -d --label ncmake --name "$$db" $${net:-$(container_dns)} -e POSTGRES_USER=$(install_pg_user) -e POSTGRES_PASSWORD=$(install_pg_pass) -e POSTGRES_DB=$(install_pg_name) -e AIO_LOG_LEVEL=warn $(install_pg_image) >/dev/null && net="$${net:---network container:$$db}" && )\
	$(install_container) $${net:-$(container_dns)} $(install_image):$(install_tag) $(1)
server_db_arg = $(if $(filter pgsql,$(install_db)),pgsql oc_$(install_pg_user) $(install_pg_pass) $(install_pg_name))
# $(call server_runs,<directory>,<run target>) runs each tag of the shell
# variable run, on the database of db, with Redis where redis says why. Where
# the server refused the app for its <php max-version> and the app did not
# enable with it raised either, the server half leaves retry with the minor of
# max-version, and the tag runs once more on the image of that PHP,
# <tag>-php<minor>, as ncmake-images publishes one for each PHP minor a major
# allows.
# Where the run lacked the app of a namespace an error names, server_deps
# fetches it from the App Store and the tag runs again with it, up to three
# times for the apps those apps need in turn.
server_runs = for t in $$run; do \
		echo "==> Nextcloud $$t" >&2; round=0; \
		while :; do \
			rm -rf $(1)/$$t && mkdir -p $(1)/$$t || exit 1; \
			$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory $(2) install_tag=$$t install_db=$$db install_redis=$$redis || echo "$$?" >$(1)/$$t/failed; \
			round=$$((round + 1)); \
			[ "$$round" -le 3 ] && [ -s $(1)/$$t/missing ] && { $(call server_deps,$(1),$(2)) } || break; \
			echo "==> Nextcloud $$t once more, with the apps it needs" >&2; \
		done; \
		if [ -s $(1)/$$t/retry ]; then \
			p=$$(cat $(1)/$$t/retry); echo "==> Nextcloud $$t on PHP $$p, the max-version of the app" >&2; mkdir -p $(1)/$$t-php$$p; \
			$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory $(2) install_tag=$$t-php$$p install_db=$$db install_redis=$$redis || echo "$$?" >$(1)/$$t-php$$p/failed; \
		fi; \
	done;
# $(call server_deps,<directory>,<run target>), within server_runs, looks the
# namespaces the run of tag t lacked up in the list of apps of the App Store,
# which the App Store module fetches, through lib/server-deps.mjs. The release
# it picks is downloaded into deps/<tag>, where lib/server-setup.sh finds it,
# once its info.xml shows that namespace. picked records per namespace what came
# of it, and a namespace looked up once is not looked up again. It succeeds
# when it fetched an app.
server_dl_ns = python3 -c 'import sys, xml.etree.ElementTree as E; r = E.parse(sys.argv[1]).getroot(); print(((r.findtext("namespace") or "").strip() or (r.findtext("id") or "").strip()).lower())'
server_deps = d=$(1)/deps/$$t; added=; tab=$$(printf '\t'); mkdir -p $$d || exit 1; \
	if [ -z '$(value apps_cache)' ]; then sed "s/$$/$${tab}-$${tab}-$${tab}-$${tab}no-appstore/" $(1)/$$t/missing >$$d/pick; \
	elif [ -s $(1)/apps.json ] || { $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory fetch-apps >&2 && cp '$(apps_cache)' $(1)/apps.json; }; then \
		$(ncmake_lib_read_run) '$(call ncmake_lib_guard,$(patsubst %-run,%,$(2))) node $(ncmake_lib_path)/server-deps.mjs --pick=$(1)/apps.json $(1)/'"$$t" >$$d/pick || exit 1; \
	else sed "s/$$/$${tab}-$${tab}-$${tab}-$${tab}catalogue/" $(1)/$$t/missing >$$d/pick; fi; \
	while IFS="$$tab" read -r ns id version url state; do \
		grep -qi "^$$ns$$tab" $$d/picked 2>/dev/null && continue; \
		if [ "$$state" = ok ]; then \
			echo "==> Nextcloud $$t lacks the app of OCA\\$$ns: $$id $$version from the App Store" >&2; \
			state=download-failed; rm -rf $$d/.dl && mkdir -p $$d/.dl || exit 1; \
			if $(retry) curl -fsSL --proto '=https' --max-filesize 209715200 "$$url" -o $$d/.dl/app.tar.gz \
				&& tar xzf $$d/.dl/app.tar.gz -C $$d/.dl --no-same-owner --no-same-permissions 2>/dev/null \
				&& [ -f $$d/.dl/$$id/appinfo/info.xml ]; then \
				state=namespace; \
				[ "$$($(server_dl_ns) $$d/.dl/$$id/appinfo/info.xml 2>/dev/null)" = "$$(printf '%s' "$$ns" | tr '[:upper:]' '[:lower:]')" ] \
					&& rm -rf $$d/$$id && mv $$d/.dl/$$id $$d/$$id && state=installed && added=1; \
			fi; \
			rm -rf $$d/.dl; \
		fi; \
		printf '%s\t%s\t%s\t%s\n' "$$ns" "$$id" "$$version" "$$state" >>$$d/picked; \
	done <$$d/pick; \
	[ -n "$$added" ];
# The database, Redis and the tags the server half runs on, as shell for the
# start of the loop: it appends db, databases and redis to the range file in the
# directory and sets run, which stays empty when the app names no database the
# server offers. redis says why a Redis container runs beside the server: lib
# where info.xml names redis as <lib>, code where the inventory of php-audit
# in the JSON it is given has a use of redis, guarded or not, as notify_push
# makes; empty, and no Redis, otherwise. For a tarball the JSON comes from
# php-audit on a copy of the unpacked tree, as the code is the tarball's, not
# the checkout's.
# $(call server_plan,<directory>,<info.xml>,<php-audit JSON or nothing>)
server_redis = python3 -c 'import json, sys, xml.etree.ElementTree as E; libs = [(e.text or "").strip().lower() for e in E.parse(sys.argv[1]).getroot().findall("dependencies/lib")]; inv = json.load(open(sys.argv[2], encoding="utf-8"))["inventory"] if sys.argv[2:] else {}; print("lib" if "redis" in libs else "code" if any(e["name"] == "redis" for e in inv.get("extensions", [])) else "")' '$(1)' $(if $(2),'$(2)')
server_plan = r=$$($(call server_db,$(2))) || exit 1; set -- $$r; db=$$1; \
	redis=$$($(call server_redis,$(2),$(3))) || exit 1; \
	printf 'db=%s\ndatabases=%s\nredis=%s\n' "$$db" "$${2:-}" "$$redis" >>$(1)/range; \
	run=$$tags; if [ "$$db" = none ]; then run=; echo "==> the app names no database the server offers ($${2:-}); nothing runs" >&2; fi;

# == runtime-audit ==
# The same server images. The plan, the server half and its settings helper are
# copied into build/runtime-audit, where the container sees them; each tag runs
# in a make of its own, as install-test does. runtime_params in ncmake.mk names
# values for route parameters, "<name>=<value> ...": a route whose path has a
# parameter with neither a default nor a value there is not requested.
runtime_dir     = build/runtime-audit
runtime_params ?=

# == profile ==
# The same server images, each beside a Redis container whose network it shares:
# neither publishes a port, and the server reaches Redis on 127.0.0.1, so it
# runs without a password. The All-in-One image needs a log level. The highest
# major the app declares runs unless NC names others: the costs of a request
# are what is compared, not whether the app runs everywhere, which install-test
# asks.
# profile_rounds is how many rounds count after the two that warm up;
# profile_requests names requests of the app sent as the admin, "<VERB> <path>
# ...", beside its GET routes. The previous release is PREVIOUS=<tarball or URL>,
# or else the release before this version in the catalogue of the App Store
# module, which make fetch-apps keeps; PREVIOUS=none leaves it out.
profile_dir         = build/profile
profile_rounds     ?= 5
profile_requests   ?=
profile_redis_image ?= ghcr.io/nextcloud-releases/aio-redis:latest

# deps-audit runs composer audit where make build resolves the dependencies, in
# the build image of the PHP floor, in a make of its own as php-compat does. The
# container sees only the app, so the composer half, lib/deps-audit.php, is
# copied into build/deps-audit beside the output it leaves there. The npm half
# runs in the analyser, which carries the app's Node line as build-verify does.
deps_dir = build/deps-audit
# NO_ADVISORIES=1, or --no-advisories in ARGS, reaches both halves, so the
# composer half drops the advisories before they are written to build/deps-audit.
deps_no_advisories = $(if $(or $(filter 1,$(NO_ADVISORIES)),$(filter --no-advisories,$(ARGS))),1)
# FIX=1 reads the plan the analyser leaves in build/deps-audit: fix.txt, the
# packages and the release each update reaches, holders.txt, the holders lifted
# with them, and overrides.txt, the overrides it wrote into package.json with
# DEPS_AUDIT_FIX=1 or removed from it. It runs one update per package manager
# over the packages and holders, in the containers make npm and make composer
# use, and audits again, since a lifted holder can let in a release that an
# override then lifts to the fix. A round whose plan has no line the rounds
# before it had, or the last of deps_fix_rounds, ends with the audit alone. The
# plans gather in build/reports/deps-audit-{fix,holders,overrides}.txt, since
# each round clears build/deps-audit; they name what the updates aimed at, the
# last report what is left. The commands are the ones the findings name:
# composer resolves against the PHP floor, as make build does.
deps_fix_reports = build/reports/deps-audit
deps_fix_rounds  = 5
deps_fix_round  ?= 1
deps_fix_cmd  = case $$m in \
	composer) $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory composer PHP=min ARGS="update $$names --with-dependencies" ;; \
	npm) $(node_run) '$(node_cd)$(node_npm_setup)npm update '"$$names" ;; \
	pnpm) $(node_run) '$(node_cd)$(node_pm_setup)pnpm update '"$$names" ;; \
	yarn) $(node_run) '$(node_cd)$(node_pm_setup)yarn upgrade '"$$names" ;; \
	yarn-berry) $(node_run) '$(node_cd)$(node_pm_setup)yarn up -R '"$$names" ;; \
	esac
# COMMIT=1 / PR=1 with FIX=1 run the rounds in a make of their own between
# flow_branch_start and flow_branch_finish, so the branch exists before the
# first update and the commit follows the last. Only the tracked manifests and
# lock files are staged, those of a committed vendor/ left out since composer
# update rewrites them, and an uncommitted change in one of them stops the run
# before the branch, since the commit would carry it along.
deps_fix_flow      = $(if $(FIX),$(if $(filter 1,$(COMMIT) $(PR)),1))
deps_fix_manifests = git ls-files | grep -E '(^|/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|pnpm-lock\.yaml|yarn\.lock|composer\.json|composer\.lock)$$' | grep -vE '(^|/)(vendor|node_modules)/'
# One bullet per line of the three reports; yarn-berry is yarn, as the findings name it.
deps_fix_bullets   = awk '{ m = ($$1 == "yarn-berry") ? "yarn" : $$1 } \
	FILENAME ~ /-fix\.txt$$/ { print "- " m ": " $$2 " " $$3 " → " $$4; next } \
	FILENAME ~ /-holders\.txt$$/ { print "- " m ": " $$2 " " $$3 " → " $$4 ", holder of " $$5; next } \
	$$1 == "set" { print "- package.json: override " $$3 " under " $$2 " with " $$4; next } \
	$$1 == "drop" { print "- package.json: remove the override under " $$2 }' \
	$(deps_fix_reports)-fix.txt $(deps_fix_reports)-holders.txt $(deps_fix_reports)-overrides.txt
define deps_fix_body
`make deps-audit FIX=1` updated the dependencies with a published vulnerability whose fix, or a part of it, the declared constraints allow, together with the holders that kept them from it, and wrote or removed the npm overrides that lift a pinned package within its major. `make deps-audit` names the advisories and what is left.
endef
export deps_fix_body

# == php-audit ==
# nikic/php-parser has no dependency, so its lib/ is all the PHP half loads: no
# Composer run, and nothing of it in the app. data/tools.json names the release
# with the commit Packagist records for it and the tarball of that commit, which
# is what Composer itself would install. $(php_audit_fetch) <version> <url>
# prints the directory that holds it; an older release goes once no ncmake
# container runs that could have it mounted.
php_audit_dir     = build/php-audit
php_audit_version = $(call ncmake_data,tools,php-parser version)
php_audit_url     = $(call ncmake_data,tools,php-parser url)
php_audit_tools   = $(ncmake_cache)/tools
php_audit_idle    = ! { for c in $(image_engines); do "$$c" ps -q --filter label=ncmake 2>/dev/null; done | grep -q .; }
php_audit_fetch = sh -c ' \
	ver=$$1 url=$$2 dir=$(php_audit_tools)/php-parser-$$1; \
	[ -n "$$ver" ] && [ -n "$$url" ] || { echo "ERROR: no php-parser release - $(ncmake_raw)/data/tools.json could not be fetched - network?" >&2; exit 1; }; \
	if [ ! -e "$$dir/.complete" ]; then \
		mkdir -p "$(php_audit_tools)" && t=$$(mktemp -d "$(php_audit_tools)/.fetch.XXXXXX") || exit 1; \
		echo "==> Fetching nikic/php-parser $$ver from GitHub" >&2; \
		if $(retry) curl -fsSL "$$url" -o "$$t/src.tar.gz" && mkdir "$$t/x" \
			&& tar -xzf "$$t/src.tar.gz" -C "$$t/x" --strip-components=1 --no-same-owner \
			&& [ -f "$$t/x/lib/PhpParser/ParserFactory.php" ] && : >"$$t/x/.complete"; then \
			[ -e "$$dir" ] || mv "$$t/x" "$$dir"; \
		else echo "==> Fetching nikic/php-parser $$ver failed, or the download is not its source" >&2; fi; \
		rm -rf "$$t"; \
		if [ -e "$$dir/.complete" ] && $(php_audit_idle); then \
			for d in "$(php_audit_tools)"/php-parser-*; do [ "$$d" = "$$dir" ] || [ ! -d "$$d" ] || rm -rf "$$d"; done; \
		fi; \
	fi; \
	[ -e "$$dir/.complete" ] || { echo "ERROR: no nikic/php-parser $$ver on this host, and GitHub could not provide it" >&2; exit 1; }; \
	echo "$$dir"' php-audit-fetch
# The PHP half sees the parser at a mount point of its own; with RUNTIME=bare it
# is the directory in the cache.
php_audit_bare   = $(filter bare none,$(RUNTIME))
php_audit_mount  = /ncmake-php-parser

# == secrets-audit ==
# gitleaks runs as the Linux binary of its GitHub release, checked against the
# digest GitHub publishes for it, in the analyser's Node container, which carries
# the git it calls. The release is the one data/tools.json names, and it is
# fetched by lint_bin_fetch of the lint module, which make dev-init brings along
# with this one.
gitleaks_version = $(call ncmake_data,tools,gitleaks version)
secrets_gitleaks = $(call lint_bin,gitleaks) gitleaks
secrets_core     = $(if $(and $(value lint_bin_fetch),$(value lint_bin)),:,echo "ERROR: secrets-audit fetches gitleaks through the lint module - run 'make dev-init'" >&2; exit 1)

# What ships, as a tree inside the app, since the container sees only the app:
# secrets_tree when ship_check names one (make dist, the staged tree), else the
# unpacked TARBALL=<file>, else the files make stage takes from the checkout,
# copied as make stage copies them. A checkout without an app id has no keep
# model, so its tracked files stand for what ships. The copy goes when the run
# ends.
secrets_dir   = build/secrets-audit
SCOPE        ?= all
secrets_scope = $(if $(filter shipped history all,$(SCOPE)),$(SCOPE),$(error SCOPE is shipped, history or all))
secrets_ship  = $(if $(filter history,$(secrets_scope)),, \
	$(if $(secrets_tree),tree='$(secrets_tree)' from=stage, \
	$(if $(TARBALL),mkdir -p $(secrets_dir)/tarball && tar -xzf "$(TARBALL)" -C $(secrets_dir)/tarball --no-same-owner || exit 1; tree=$(secrets_dir)/tarball from=tarball, \
	$(if $(app_id),mkdir -p "$(secrets_dir)/stage/$(app_id)" && rsync -a --relative $(stage_excludes) $(addprefix ./,$(keep_existing)) "$(secrets_dir)/stage/$(app_id)/" || exit 1; tree=$(secrets_dir)/stage/$(app_id) from=checkout, \
	mkdir -p "$(secrets_dir)/tracked" && git ls-files -z | rsync -a --from0 --files-from=- --ignore-missing-args ./ "$(secrets_dir)/tracked/" || exit 1; tree=$(secrets_dir)/tracked from=tracked)));)
# The tree is named by the shell of the recipe, so the analyser's command, which
# runs in another shell, gets it from outside its quotes.
secrets_args  = --scope=$(secrets_scope) $(if $(filter history,$(secrets_scope)),,--shipped="'"$$tree"'" --from='"$$from"') $(if $(COMMITS),--commits="$(COMMITS)")
ifeq ($(filter $(RUNTIME),bare none),)
  secrets_run = $(call ncmake_lib_in,$(lib_node_image),-v "$$gdir":/ncmake-gitleaks:ro -e SECRETS_AUDIT_GITLEAKS=/ncmake-gitleaks/gitleaks)
else
  secrets_run = export SECRETS_AUDIT_GITLEAKS="$$gdir/gitleaks" && $(ncmake_lib_read_run)
endif

# make tag and make dist check what ships through the core's ship_check: $(1) is
# the staged tree of make dist, empty for make tag. NO_SECRETS_AUDIT=1 skips it.
ship_check = $(if $(filter 1,$(NO_SECRETS_AUDIT)),echo "==> NO_SECRETS_AUDIT=1: what ships is not checked for secrets.", \
	$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory secrets-audit SCOPE=shipped $(if $(1),secrets_tree=$(1)) \
	|| { echo "ERROR: stopped on the secret above - take it out of what ships and revoke it, or go on regardless with NO_SECRETS_AUDIT=1." >&2; exit 1; })

# == secrets-ignore ==
# The findings come from a run of secrets-audit with JSON= into the build cache,
# with the SCOPE=, TARBALL=, COMMITS= and ARGS= of the command line. The tool
# that lists them and asks which are false positives runs on the host, since it
# needs the terminal: plain python3, written to the build cache at run time, as
# the core writes the integrity tool. It writes nothing into the checkout; the
# lines it returns are appended to .gitleaksignore by the recipe, on the branch of
# COMMIT=1 or PR=1 where one is asked for. REASON reaches it from the
# environment, where make puts every variable of its command line.
secrets_ignore_json = $(cache_dir)/secrets-ignore.json
secrets_ignore_add  = $(cache_dir)/secrets-ignore.add
secrets_ignore_list = $(cache_dir)/secrets-ignore.bullets

define secrets_ignore_tool
import json
import os
import re
import sys


# An app set up for REUSE, as make reuse tells one: LICENSES/, REUSE.toml or
# .reuse/dep5. A new .gitleaksignore there carries a header of its own, as the
# other ignore files of an app do, with the copyright and the licence REUSE.toml
# states for itself, as make l10n-init takes them for its files.
def reuse_app():
    return os.path.isdir('LICENSES') or os.path.isfile('REUSE.toml') or os.path.isfile('.reuse/dep5')


def reuse_header():
    try:
        with open('REUSE.toml', encoding='utf-8') as f:
            text = f.read()
    except OSError:
        return []
    # REUSE-IgnoreStart
    copyright = re.search(r'^#\s*SPDX-FileCopyrightText:\s*(.+?)\s*$$', text, re.M)
    licence = re.search(r'^#\s*SPDX-License-Identifier:\s*(.+?)\s*$$', text, re.M)
    if not (copyright and licence):
        return []
    return ['# SPDX-FileCopyrightText: ' + copyright.group(1), '# SPDX-License-Identifier: ' + licence.group(1)]
    # REUSE-IgnoreEnd


def picked(answer, count):
    if answer == 'all':
        return list(range(count))
    out = []
    for word in answer.replace(',', ' ').split():
        first, _, last = word.partition('-')
        if not first.isdigit() or (last and not last.isdigit()):
            sys.exit(f'secrets-ignore: {word} is no number or range; nothing is changed.')
        a, b = int(first), int(last or first)
        if not 1 <= a <= b <= count:
            sys.exit(f'secrets-ignore: {word} is outside 1-{count}; nothing is changed.')
        out.extend(i - 1 for i in range(a, b + 1) if i - 1 not in out)
    return out


def main():
    report, ignore_file, add_file, list_file = sys.argv[1:5]
    reason = os.environ.get('REASON', '').strip()
    try:
        with open(report, encoding='utf-8') as f:
            data = json.load(f)
    except (OSError, ValueError) as e:
        sys.exit(f'secrets-ignore: the report of secrets-audit could not be read: {e}')
    known = set()
    if os.path.exists(ignore_file):
        with open(ignore_file, encoding='utf-8') as f:
            known = {line.strip() for line in f if line.strip() and not line.lstrip().startswith('#')}
    found = [f for f in data.get('findings', [])
             if f.get('id', '').startswith('secret-') and f.get('fingerprint') and f['fingerprint'] not in known]
    for path in (add_file, list_file):
        open(path, 'w').close()
    if not found:
        print('==> secrets-audit reports no finding that is not in .gitleaksignore already.')
        return
    print()
    print('Findings of secrets-audit:')
    rows = []
    for f in found:
        where = f['file'] + (f":{f['line']}" if f.get('line') else '')
        when = f"{f['commit'][:12]} ({(f.get('date') or '')[:10]})" if f.get('commit') else 'in what ships'
        rows.append((f, where, when))
    width = max(len(f['rule']) for f in found)
    for i, (f, where, when) in enumerate(rows, 1):
        print(f'  {i:>3}  {f["rule"]:<{width}}  {where}  {when}')
    if not sys.stdin.isatty():
        print('No terminal to ask on: nothing is changed.')
        return
    answer = input('Which are false positives? Numbers or ranges (1 3-5), all, Enter for none: ').strip().lower()
    chosen = picked(answer, len(rows))
    if not chosen:
        print('==> None picked; .gitleaksignore is left as it is.')
        return
    if not reason:
        reason = input('Why are they false positives? (Enter to leave the reason out): ').strip()
    block, bullets = [], []
    if reuse_app() and not os.path.exists(ignore_file):
        block = reuse_header()
        if block:
            bullets.append('- Give .gitleaksignore the copyright and licence REUSE.toml states')
        else:
            print('REUSE.toml states no copyright and licence of its own: give .gitleaksignore a header, or make reuse fails.')
    elif reuse_app():
        with open(ignore_file, encoding='utf-8') as f:
            if 'SPDX-License-Identifier' not in f.read():
                print('.gitleaksignore has no licence header: add one, or make reuse fails.')
    for i in chosen:
        f, where, when = rows[i]
        comment = f"# {f['rule']} in {where}, {when}" + (f': {reason}' if reason else '')
        block += [comment, f['fingerprint']]
        bullets.append(f"- {f['rule']} in {where}" + (f': {reason}' if reason else ''))
    with open(add_file, 'w', encoding='utf-8') as f:
        f.write('\n'.join(block) + '\n')
    with open(list_file, 'w', encoding='utf-8') as f:
        f.write('\n'.join(bullets) + '\n')


main()
endef
export secrets_ignore_tool

define secrets_ignore_body
`make secrets-ignore` added the fingerprints of findings of `make secrets-audit` that were marked as false positives to `.gitleaksignore`, each under a comment that names the rule, the file and the commit, and the reason where one was given. `.gitleaksignore` is outside the keep model, so it does not ship.
endef
export secrets_ignore_body

# Appends what the tool returned, after a newline where the file lacks one at its end.
secrets_ignore_append = f=.gitleaksignore; if [ -s "$$f" ] && [ -n "$$(tail -c1 "$$f")" ]; then echo >> "$$f"; fi; cat "$(secrets_ignore_add)" >> "$$f"

.PHONY: consistency-audit build-verify changelog-lint php-compat php-compat-run install-test install-test-run runtime-audit runtime-audit-run profile profile-run deps-audit deps-audit-composer php-audit php-audit-run secrets-audit secrets-ignore

consistency-audit:
	@$(audit_core)
	@$(call ncmake_lib_need,$(consistency_libs))
	@echo "==> consistency-audit$(if $(strip $(ARGS)), $(ARGS)) (RUNTIME=$(RUNTIME))" >&2
	@$(ncmake_lib_read_run) '$(call ncmake_lib_guard,consistency-audit) CONSISTENCY_AUDIT_CMDLINE="$(consistency_cmdline)" CONSISTENCY_AUDIT_APPDIR="$(notdir $(CURDIR))" CONSISTENCY_AUDIT_KEEP="$(consistency_keep)" CONSISTENCY_AUDIT_NO_NETWORK="$(NO_NETWORK)" node $(ncmake_lib_path)/consistency-audit.mjs $(ARGS) $(ncmake_json_arg)'

build-verify:
	@$(audit_core)
	@$(call ncmake_lib_need,$(verify_libs))
	@echo "==> build-verify$(if $(strip $(ARGS)), $(ARGS)) (RUNTIME=$(RUNTIME))" >&2
	@$(ncmake_lib_run) '$(call ncmake_lib_guard,build-verify) $(verify_transient) BUILD_VERIFY_CMDLINE="$(verify_cmdline)" node $(ncmake_lib_path)/build-verify.mjs $(ARGS) $(ncmake_json_arg)'

changelog-lint:
	@$(audit_core)
	@$(call ncmake_lib_need,$(changelog_libs))
	@echo "==> changelog-lint$(if $(strip $(ARGS)), $(ARGS)) (RUNTIME=$(RUNTIME))" >&2
	@$(ncmake_lib_read_run) '$(call ncmake_lib_guard,changelog-lint) CHANGELOG_LINT_CMDLINE="$(changelog_cmdline)" node $(ncmake_lib_path)/changelog-lint.mjs $(ARGS) $(ncmake_json_arg)'

php-compat: check-app
	@$(audit_core)
	@$(compat_core)
	@$(call ncmake_lib_need,$(compat_libs))
	@floor='$(php_min)'; server='$(php_server_max)'; declared='$(php_declared_max)'; master='$(compat_master)'; \
	[ -n "$$server" ] || { echo "ERROR: no PHP ceiling of Nextcloud $(or $(nc_max),master) - $(ncmake_raw)/data/nextcloud-server.json could not be fetched - network?" >&2; exit 1; }; \
	raise=$$declared; [ -z "$$declared" ] || [ -z "$$master" ] || raise=$$(printf '%s\n' "$$declared" "$$master" | sort -V | head -1); \
	ceiling=$$(printf '%s\n' "$$server" $$raise | sort -V | tail -1); \
	if [ "$(PHP)" = all ]; then \
		minors=$$(for M in $$(seq "$${floor%%.*}" "$${ceiling%%.*}"); do for n in $$(seq 0 9); do v=$$M.$$n; \
			[ "$$(printf '%s\n' "$$floor" "$$v" | sort -V | head -1)" = "$$floor" ] && [ "$$(printf '%s\n' "$$v" "$$ceiling" | sort -V | tail -1)" = "$$ceiling" ] && echo "$$v"; \
		done; done); \
	else minors=$$(printf '%s\n' "$$floor" "$$ceiling" | sort -uV); fi; \
	echo "==> php-compat on PHP" $$minors "(RUNTIME=$(RUNTIME))" >&2; \
	rm -rf $(compat_dir) && mkdir -p $(compat_dir) || exit 1; \
	printf 'floor=%s\nceiling=%s\nserver=%s\ndeclared=%s\nmaster=%s\nnextcloud=%s\n' "$$floor" "$$ceiling" "$$server" "$$declared" "$$master" '$(nc_max)' >$(compat_dir)/range; \
	$(compat_shipped) || exit 1; \
	for m in $$minors; do \
		echo "==> PHP $$m" >&2; mkdir -p $(compat_dir)/$$m; \
		$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory php-compat-run php_version=$$m php_image=$(compat_image):$$m PHP=min || echo "$$?" >$(compat_dir)/$$m/failed; \
	done; \
	next=; \
	if [ -n "$$declared" ] && [ -n "$$master" ] && [ "$$(printf '%s\n' "$$declared" "$$master" | sort -V | tail -1)" != "$$master" ]; then next=$$declared-next; \
	elif [ "$(NEXT)" = 1 ]; then next=next; fi; \
	if [ -n "$$next" ]; then \
		$(if $(filter bare none,$(RUNTIME)),echo "==> PHP ahead of master: RUNTIME=$(RUNTIME) runs no image; $(compat_next):$$next is left out" >&2;, \
		echo "==> PHP ahead of master ($(compat_next):$$next)" >&2; mkdir -p $(compat_dir)/next; printf 'next=%s\nnext_image=%s:%s\n' "$$next" '$(compat_next)' "$$next" >>$(compat_dir)/range; \
		$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory php-compat-run php_version=next php_image=$(compat_next):$$next php_floor_mode= PHP=min || echo "$$?" >$(compat_dir)/next/failed;) \
	fi; \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,php-compat) PHP_COMPAT_CMDLINE="$(compat_cmdline)" node $(ncmake_lib_path)/php-compat.mjs $(ARGS) $(ncmake_json_arg)'

php-compat-run:
	@$(php_run) '$(compat_run)'

# The staging runs first, its output on stderr, so ARGS=--json prints the JSON
# and nothing else. With TARBALL= nothing is staged: the tarball is fetched and
# unpacked, and the second make installs that tree with the id and the majors of
# its own info.xml. A checkout of another app is refused, so a run never mixes
# the tarball of one app with the checkout of another. php-audit, whose
# inventory says whether the app needs Redis, reads a copy of that tree: it
# writes build/ where it runs, and the tree is what the server installs.
install-test: $(if $(or $(TARBALL),$(install_src)),,check-app)
ifneq ($(TARBALL),)
	@$(call server_core,install-test)
	$(if $(install_phpunit),@echo "ERROR: PHPUNIT=1 and COVERAGE=1 run the tests of the checkout; a tarball does not ship them - leave TARBALL= out" >&2; exit 1)
	@src='$(TARBALL)'; dir=$(install_tarball_dir); rm -rf $$dir && mkdir -p $$dir/tree || exit 1; \
	case "$$src" in \
		https://*) echo "==> Downloading $$src" >&2; $(retry) curl -fsSL --proto '=https' --max-filesize 209715200 -o $$dir/app.tar.gz "$$src" || { echo "ERROR: could not download $$src" >&2; exit 1; }; file=$$dir/app.tar.gz ;; \
		*://*) echo "ERROR: TARBALL= takes a file or an https URL, not $$src" >&2; exit 1 ;; \
		*) file=$$src; [ -f "$$file" ] || { echo "ERROR: $$file is no file" >&2; exit 1; } ;; \
	esac; \
	tar xzf "$$file" -C $$dir/tree --no-same-owner --no-same-permissions || { echo "ERROR: $$src is no gzipped tar archive" >&2; exit 1; }; \
	set -- $$dir/tree/*; \
	[ $$# -eq 1 ] && [ -f "$$1/appinfo/info.xml" ] || { echo "ERROR: $$src does not hold exactly one directory with appinfo/info.xml" >&2; exit 1; }; \
	tree=$$1; \
	set -- $$(python3 -c 'import sys, xml.etree.ElementTree as E; r = E.parse(sys.argv[1]).getroot(); n = r.find("dependencies/nextcloud"); v = lambda k: ((n.get(k) or "") if n is not None else "").split(".")[0] or "-"; print((r.findtext("id") or "").strip() or "-", v("min-version"), v("max-version"))' "$$tree/appinfo/info.xml") || exit 1; \
	id=$$1; min=$$2; max=$$3; \
	echo "$$id" | grep -qxE '[a-z][a-z0-9_]*[a-z0-9]' || { echo "ERROR: no valid <id> in appinfo/info.xml of $$src" >&2; exit 1; }; \
	[ -z '$(app_id)' ] || [ '$(app_id)' = "$$id" ] || { echo "ERROR: $$src is the app $$id, the checkout here is $(app_id)" >&2; exit 1; }; \
	[ "$$min" != - ] || min=; [ "$$max" != - ] || max=; \
	mkdir -p $$dir/audit && cp -a "$$tree" $$dir/audit/$$id || exit 1; \
	$(MAKE) -C $$dir/audit/$$id -f $(abspath $(firstword $(MAKEFILE_LIST))) --no-print-directory php-audit TARBALL= ARGS= JSON= >/dev/null || exit 1; \
	$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory install-test TARBALL= install_tarball='$(TARBALL)' \
		install_src="$$tree" install_source=tarball app_id="$$id" nc_min="$$min" nc_max="$$max" install_audit=$$dir/audit/$$id/build/reports/php-audit.json
else
	$(if $(install_src),,@$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory stage build_skip=install-test >&2)
	@$(audit_core)
	@$(call server_core,install-test)
	@$(call ncmake_lib_need,$(install_libs))
	$(if $(install_src),,@$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory php-audit ARGS= JSON= >/dev/null || exit 1)
	@$(server_tags) \
	echo "==> install-test on Nextcloud $${tags:-none} (RUNTIME=$(RUNTIME))" >&2; \
	rm -rf $(install_dir) && mkdir -p $(install_dir) || exit 1; \
	printf 'min=%s\nmax=%s\nfirst=%s\nmaster=%s\ntags=%s\nsource=%s\nsrc=%s\ntarball=%s\nphpunit=%s\ncoverage=%s\n' "$$min" "$$max" "$$first" "$$master" "$$tags" '$(install_source)' '$(install_src)' '$(notdir $(install_tarball))' '$(install_phpunit)' '$(filter 1,$(COVERAGE))' >$(install_dir)/range; \
	cp "$(ncmake_lib_dir)/install-test.sh" "$(ncmake_lib_dir)/data/tool-configs.json" $(install_dir)/ || exit 1; \
	cp "$(ncmake_lib_dir)/server-setup.sh" $(install_dir)/ || exit 1; \
	$(call server_plan,$(install_dir),$(or $(install_src),build/stage/$(app_id))/appinfo/info.xml,$(if $(install_src),$(install_audit),build/reports/php-audit.json)) \
	$(if $(install_phpunit),$(install_phpunit_prep)) \
	$(call server_runs,$(install_dir),install-test-run) \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,install-test) INSTALL_TEST_CMDLINE="$(install_cmdline)" node $(ncmake_lib_path)/install-test.mjs $(ARGS) $(ncmake_json_arg)'
endif

install-test-run:
	@$(call server_run,sh $(install_dir)/install-test.sh '$(app_id)' $(install_dir)/$(install_tag) '$(or $(install_src),build/stage/$(app_id))' '$(if $(install_phpunit),$(install_tests))' '$(filter 1,$(COVERAGE))' '$(server_db_arg)',$(install_dir)/$(install_tag))

# php-audit runs first: its inventory, build/reports/php-audit.json, is what the
# plan and the analyser read. Its own report is not printed here, and the
# staging prints on stderr, as for install-test.
runtime-audit: check-app
	@$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory stage build_skip=runtime-audit >&2
	@$(audit_core)
	@$(call server_core,runtime-audit)
	@$(call ncmake_lib_need,$(runtime_libs))
	@$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory php-audit ARGS= JSON= >/dev/null || exit 1
	@$(server_tags) \
	echo "==> runtime-audit on Nextcloud $${tags:-none} (RUNTIME=$(RUNTIME))" >&2; \
	rm -rf $(runtime_dir) && mkdir -p $(runtime_dir) || exit 1; \
	printf 'min=%s\nmax=%s\nfirst=%s\nmaster=%s\ntags=%s\n' "$$min" "$$max" "$$first" "$$master" "$$tags" >$(runtime_dir)/range; \
	cp "$(ncmake_lib_dir)/runtime-audit.sh" "$(ncmake_lib_dir)/runtime-audit.php" "$(ncmake_lib_dir)/server-setup.sh" $(runtime_dir)/ || exit 1; \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,runtime-audit) RUNTIME_AUDIT_PARAMS="$(runtime_params)" node $(ncmake_lib_path)/runtime-audit.mjs --plan' || exit 1; \
	$(call server_plan,$(runtime_dir),build/stage/$(app_id)/appinfo/info.xml,build/reports/php-audit.json) \
	$(call server_runs,$(runtime_dir),runtime-audit-run) \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,runtime-audit) RUNTIME_AUDIT_CMDLINE="$(runtime_cmdline)" RUNTIME_AUDIT_PARAMS="$(runtime_params)" node $(ncmake_lib_path)/runtime-audit.mjs $(ARGS) $(ncmake_json_arg)'

runtime-audit-run:
	@$(call server_run,sh $(runtime_dir)/runtime-audit.sh '$(app_id)' $(runtime_dir)/$(install_tag) '$(server_db_arg)',$(runtime_dir)/$(install_tag))

# php-audit runs first, as for runtime-audit: its routes are the requests of the
# app. The previous release is unpacked into build/profile/previous on the host,
# where the server half finds it; previous.txt says which one it is, or why
# there is none.
profile: check-app
	@$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory stage >&2
	@$(audit_core)
	@$(call server_core,profile)
	@case '$(profile_rounds)' in ''|*[!0-9]*|0) echo "ERROR: profile_rounds is a number of rounds, 1 or more: '$(profile_rounds)'" >&2; exit 1 ;; esac
	@$(call ncmake_lib_need,$(profile_libs))
	@$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory php-audit ARGS= JSON= >/dev/null || exit 1
	@$(server_tags) \
	[ -n '$(NC)' ] || tags=$${tags##* }; \
	echo "==> profile on Nextcloud $${tags:-none} (RUNTIME=$(RUNTIME))" >&2; \
	rm -rf $(profile_dir) && mkdir -p $(profile_dir) || exit 1; \
	printf 'min=%s\nmax=%s\nfirst=%s\nmaster=%s\ntags=%s\nrounds=%s\n' "$$min" "$$max" "$$first" "$$master" "$$tags" '$(profile_rounds)' >$(profile_dir)/range; \
	cp "$(ncmake_lib_dir)/profile.sh" "$(ncmake_lib_dir)/profile.php" $(profile_dir)/ || exit 1; \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,profile) PROFILE_PARAMS="$(runtime_params)" PROFILE_REQUESTS="$(profile_requests)" node $(ncmake_lib_path)/profile.mjs --plan' || exit 1; \
	state=; source='$(PREVIOUS)'; version=; \
	case "$$source" in \
		none) state=none ;; \
		'') if [ -z '$(value apps_cache)' ]; then state=no-appstore; \
			elif $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory fetch-apps >&2 && cp '$(apps_cache)' $(profile_dir)/apps.json; then \
				$(ncmake_lib_read_run) '$(call ncmake_lib_guard,profile) node $(ncmake_lib_path)/profile.mjs --previous=$(profile_dir)/apps.json >$(profile_dir)/previous.release' || exit 1; \
				IFS="$$(printf '\t')" read -r version source <$(profile_dir)/previous.release || state=not-found; \
			else state=download-failed; fi ;; \
	esac; \
	if [ -z "$$state" ]; then \
		echo "==> previous release $${version:-$$source}" >&2; \
		case "$$source" in \
			http://*|https://*) $(retry) curl -fsSL "$$source" -o $(profile_dir)/previous.tar.gz || state=download-failed ;; \
			*) cp "$$source" $(profile_dir)/previous.tar.gz || state=download-failed ;; \
		esac; \
	fi; \
	if [ -z "$$state" ]; then \
		mkdir -p $(profile_dir)/previous && tar -xzf $(profile_dir)/previous.tar.gz -C $(profile_dir)/previous 2>/dev/null && [ -f $(profile_dir)/previous/$(app_id)/appinfo/info.xml ] && state=ok || state=unpack; \
	fi; \
	[ "$$state" = ok ] || rm -rf $(profile_dir)/previous; \
	printf 'state=%s\nsource=%s\nversion=%s\n' "$$state" "$$source" "$$version" >$(profile_dir)/previous.txt; \
	for t in $$tags; do \
		echo "==> Nextcloud $$t" >&2; mkdir -p $(profile_dir)/$$t; \
		$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory profile-run install_tag=$$t || echo "$$?" >$(profile_dir)/$$t/failed; \
	done; \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,profile) PROFILE_CMDLINE="$(profile_cmdline)" PROFILE_PARAMS="$(runtime_params)" PROFILE_REQUESTS="$(profile_requests)" node $(ncmake_lib_path)/profile.mjs $(ARGS) $(ncmake_json_arg)'

# The Redis container goes when the run ends, whatever its outcome. It runs
# without --rm, so that a run the server stopped for want of Redis can keep its
# status and its log in redis.log first.
profile-run:
	@$(call container_prep,$(profile_redis_image)) && $(call container_prep,$(install_image):$(install_tag)) && \
	redis=ncmake-profile-$$$$; run=$(profile_dir)/$(install_tag); \
	trap 'if [ "$$(cat "$$run/stopped" 2>/dev/null)" = redis ]; then { $(container_cli) ps -a --filter name="$$redis" --format "{{.Status}}"; $(container_cli) logs "$$redis"; } >"$$run/redis.log" 2>&1; fi; $(container_cli) rm -f "$$redis" >/dev/null 2>&1' EXIT; \
	$(container_cli) run -d --label ncmake --name "$$redis" $(container_dns) -e AIO_LOG_LEVEL=warn $(profile_redis_image) >/dev/null && \
	$(install_container) --network container:"$$redis" $(install_image):$(install_tag) sh $(profile_dir)/profile.sh '$(app_id)' $(profile_dir)/$(install_tag) $(profile_rounds)

deps-audit: check-app
ifneq ($(FIX),)
	@test -z "$(deps_no_advisories)" || { echo "ERROR: FIX=1 updates by the advisories, which NO_ADVISORIES=1 leaves out." >&2; exit 1; }
else
	@test -z "$(filter 1,$(COMMIT) $(PR))" || { echo "ERROR: COMMIT=1 and PR=1 commit what FIX=1 writes, and FIX=1 is not given." >&2; exit 1; }
endif
ifneq ($(deps_fix_flow),)
	@$(if $(BODY),test -r "$(BODY)" || { echo "BODY=$(BODY) is not a readable file" >&2; exit 1; };) pr="$(PR)"; \
	manifests=$$($(deps_fix_manifests)); \
	[ -n "$$manifests" ] || { echo "ERROR: COMMIT=1 and PR=1 commit the manifests and lock files, and git tracks none here." >&2; exit 1; }; \
	dirty=$$(git status --porcelain -- $$manifests); \
	[ -z "$$dirty" ] || { echo "ERROR: FIX=1 writes these files and COMMIT=1 would commit their uncommitted changes along:" >&2; printf '%s\n' "$$dirty" >&2; exit 1; }; \
	eval "$$branch_flow"; \
	flow_branch_start ncmake/deps/audit-fix || exit 1; \
	$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory deps-audit FIX=1 COMMIT=0 PR=0 || { flow_branch_abort "$$branch"; exit 1; }; \
	mkdir -p "$(cache_dir)" && git add -- $$manifests || { flow_branch_abort "$$branch"; exit 1; }; \
	flow_branch_finish "$$branch" "build(deps): update vulnerable dependencies" "$$($(deps_fix_bullets))" "$$deps_fix_body" "$$pr" || exit 1
else
	@$(audit_core)
	@$(call ncmake_lib_need,$(deps_libs))
	@echo "==> deps-audit$(if $(strip $(ARGS)), $(ARGS))$(if $(filter 1,$(NO_ADVISORIES)), NO_ADVISORIES=1) (RUNTIME=$(RUNTIME))" >&2
	@rm -rf $(deps_dir) && mkdir -p $(deps_dir) || exit 1; \
	if [ -f composer.lock ]; then \
		echo "==> composer audit on PHP $(php_min)" >&2; \
		cp "$(ncmake_lib_dir)/deps-audit.php" $(deps_dir)/ && \
		$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory deps-audit-composer PHP=min || echo "$$?" >$(deps_dir)/composer.failed; \
	fi; \
	$(ncmake_lib_run) '$(call ncmake_lib_guard,deps-audit) DEPS_AUDIT_CMDLINE="$(deps_cmdline)" DEPS_AUDIT_NO_ADVISORIES="$(deps_no_advisories)" DEPS_AUDIT_FIX="$(if $(FIX),1)" node $(ncmake_lib_path)/deps-audit.mjs $(ARGS) $(ncmake_json_arg)'$(if $(FIX), >/dev/null)
ifneq ($(FIX),)
	@new=; \
	for f in fix holders overrides; do \
		test -f $(deps_dir)/$$f.txt || { echo "ERROR: the audit left no $(deps_dir)/$$f.txt to update by." >&2; exit 1; }; \
		if [ "$(deps_fix_round)" = 1 ]; then : >$(deps_fix_reports)-$$f.txt || exit 1; fi; \
		lines=$$(grep -vxF -f $(deps_fix_reports)-$$f.txt $(deps_dir)/$$f.txt); \
		[ -n "$$lines" ] || continue; \
		new=1; \
		printf '%s\n' "$$lines" >>$(deps_fix_reports)-$$f.txt || exit 1; \
		if [ $$f = overrides ]; then printf '%s\n' "$$lines" | sed 's/^/==> FIX=1: npm, override /' >&2; fi; \
	done; \
	if [ -z "$$new" ]; then \
		[ -s $(deps_fix_reports)-fix.txt ] || [ -s $(deps_fix_reports)-overrides.txt ] \
			|| echo "==> FIX=1: no vulnerable dependency whose fix or a part of it an update reaches" >&2; \
		exec $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory deps-audit FIX=; \
	fi; \
	for m in composer npm pnpm yarn yarn-berry; do \
		names=$$(awk -v m=$$m '$$1 == m { print $$2 }' $(deps_dir)/fix.txt $(deps_dir)/holders.txt | sort -u | paste -sd ' ' -); \
		[ -n "$$names" ] || continue; \
		echo "==> FIX=1: $$m, update $$names" >&2; \
		$(deps_fix_cmd) || exit 1; \
	done; \
	if [ $(deps_fix_round) -lt $(deps_fix_rounds) ]; then \
		exec $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory deps-audit FIX=1 deps_fix_round=$$(($(deps_fix_round) + 1)); \
	fi; \
	echo "==> FIX=1: $(deps_fix_rounds) rounds, the audit that follows tells what is left" >&2; \
	exec $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory deps-audit FIX=
endif
endif

deps-audit-composer:
	@$(php_run) 'DEPS_AUDIT_NO_ADVISORIES="$(deps_no_advisories)" php $(deps_dir)/deps-audit.php >$(deps_dir)/composer.json 2>$(deps_dir)/composer.err'

php-audit: check-app
	@$(audit_core)
	@$(call ncmake_lib_need,$(php_audit_libs))
	@echo "==> php-audit$(if $(strip $(ARGS)), $(ARGS)) (nikic/php-parser $(php_audit_version) on PHP $(php_min), RUNTIME=$(RUNTIME))" >&2
	@pdir=$$($(php_audit_fetch) '$(php_audit_version)' '$(php_audit_url)') || exit 1; \
	rm -rf $(php_audit_dir) && mkdir -p $(php_audit_dir) && cp "$(ncmake_lib_dir)/php-audit.php" $(php_audit_dir)/ || exit 1; \
	$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory php-audit-run PHP=min php_audit_parser="$$pdir" || :; \
	$(ncmake_lib_read_run) '$(call ncmake_lib_guard,php-audit) PHP_AUDIT_CMDLINE="$(php_audit_cmdline)" PHP_AUDIT_PARSER_VERSION="$(php_audit_version)" node $(ncmake_lib_path)/php-audit.mjs $(ARGS) $(ncmake_json_arg)'

# A failed run leaves no facts.json the analyser can read, and it says so with
# what the PHP half wrote to facts.err.
php-audit-run: php_env += $(if $(php_audit_bare),,-v "$(php_audit_parser)":$(php_audit_mount):ro)
php-audit-run:
	@$(php_run) 'PHP_AUDIT_PARSER="$(if $(php_audit_bare),$(php_audit_parser),$(php_audit_mount))" php $(php_audit_dir)/php-audit.php appinfo lib templates >$(php_audit_dir)/facts.json 2>$(php_audit_dir)/facts.err'

secrets-audit:
	@$(audit_core)
	@$(secrets_core)
	@$(if $(and $(CI)$(GITHUB_ACTIONS),$(filter --reveal,$(ARGS))),echo "ERROR: ARGS=--reveal shows the secrets and is refused where CI is set" >&2; exit 1,:)
	@$(call ncmake_lib_need,$(secrets_libs))
	@echo "==> secrets-audit$(if $(strip $(ARGS)), $(ARGS)) (gitleaks $(gitleaks_version), SCOPE=$(secrets_scope), RUNTIME=$(RUNTIME))" >&2
	@gdir=$$($(lint_bin_fetch) $(secrets_gitleaks)) || exit 1; \
	trap 'rm -rf $(secrets_dir)' EXIT; rm -rf $(secrets_dir) && mkdir -p $(secrets_dir) || exit 1; \
	$(secrets_ship) \
	$(secrets_run) '$(call ncmake_lib_guard,secrets-audit) SECRETS_AUDIT_CMDLINE="$(secrets_cmdline)" node $(ncmake_lib_path)/secrets-audit.mjs $(secrets_args) $(ARGS) $(ncmake_json_arg)'

# secrets-audit exits 1 with findings, which is what this target is for, so its
# status is not taken: a run that completed is one that wrote its JSON.
secrets-ignore:
	@$(if $(BODY),test -r "$(BODY)" || { echo "BODY=$(BODY) is not a readable file" >&2; exit 1; };) commit="$(COMMIT)"; pr="$(PR)"; if [ "$$pr" = "1" ]; then commit=1; fi; \
	mkdir -p "$(cache_dir)" && rm -f "$(secrets_ignore_json)" "$(secrets_ignore_add)" "$(secrets_ignore_list)" || exit 1; \
	$(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory secrets-audit JSON="$(secrets_ignore_json)"; \
	[ -s "$(secrets_ignore_json)" ] || { echo "ERROR: secrets-audit did not complete, so there is nothing to pick from." >&2; exit 1; }; \
	printf '%s\n' "$$secrets_ignore_tool" > "$(cache_dir)/secrets-ignore.py" \
		&& python3 "$(cache_dir)/secrets-ignore.py" "$(secrets_ignore_json)" .gitleaksignore "$(secrets_ignore_add)" "$(secrets_ignore_list)" || exit 1; \
	[ -s "$(secrets_ignore_add)" ] || exit 0; \
	if [ "$$commit" != "1" ]; then \
		$(secrets_ignore_append) || exit 1; \
		echo "==> Added to .gitleaksignore:"; sed 's/^/    /' "$(secrets_ignore_add)"; \
		echo "Review and commit: git add .gitleaksignore"; \
	else \
		eval "$$branch_flow"; \
		flow_branch_start ncmake/secrets/ignore || exit 1; \
		{ $(secrets_ignore_append); } || { flow_branch_abort "$$branch"; exit 1; }; \
		git add -- .gitleaksignore; \
		flow_branch_finish "$$branch" "chore: mark false positives of secrets-audit" "$$(cat "$(secrets_ignore_list)")" "$$secrets_ignore_body" "$$pr" || exit 1; \
	fi

define help_consistency-audit
make consistency-audit [ARGS="<audit arguments>"] [JSON=<file>] [NO_NETWORK=1]

Checks whether the checkout agrees with itself. An app states the same fact in
several files, and each file is valid on its own: appinfo/info.xml,
package.json, package-lock.json and composer.json each carry a version, info.xml
and composer.json both bound the PHP version, package.json, .nvmrc and the
installed workflows each name a Node version. A linter checks one file against a
rule and cannot see any of that; this holds the files against each other and
reports where they disagree.

The second half is what a release needs and a checkout can be missing: the
<repository> and <bugs> links, which are the only way from a published release
back to the project; a <nextcloud> range that names servers that exist and
reaches no further than the App Store rules allow, the newest released major plus
one; an app name without Nextcloud in it, which those rules also demand; a
lockfile, and one rather than two; a licence stated the same way everywhere; a
linter that a script calls while no configuration for it is in the tree; a
directory the code reads at run time, through __DIR__ in PHP or linkTo in the
frontend, that the shipped file set leaves out. Each of those is reported once,
with the reason it matters, and never as a score.

The scripts of package.json are held against the workflows under
.github/workflows/. A workflow that runs a script package.json does not declare
fails on every run, and one that installs with another package manager than the
one of the lockfile does not run on the tree the lockfile pins; both are [!]. A
script that a workflow template of make workflows-install runs, while no
installed workflow does, is named [i] with the template and the command that
installs it; which template runs which script is data/workflow-scripts.json of
ncmake. A script that rebuilds on every change or makes a development build
under another name than watch or dev, the names of the Developer Manual, is
named [i] as well.

The links of the App Store listing in info.xml, <website>, <bugs>,
<repository>, the <documentation> links, <screenshot> and <donation>, are asked
whether they answer: one HEAD each, a GET where a server refuses HEAD, each URL
once per run, 10 seconds at most. A link that answers 404 or 410 or whose host
does not resolve is dead [!], and so is a screenshot that is not served as an
image, such as the page of a github.com blob URL; an error, a timeout or a
refusal may be temporary and is named [i], as are a permanent redirect, with the
address to write instead, and an http link that answers over https as well. A
screenshot pinned to a release tag of the app's own repository (make version
moves those along) whose tag is not in the checkout yet is named [i] while its
file is in the working tree. NO_NETWORK=1 leaves the links unchecked, and the
report says so. A redirect or an error that is known and meant to stay, such as
a short donation address, is left out once its URL, as info.xml states it, is a
line of .ncmake/ignore/consistency-audit/link-redirect or link-error; # starts
a comment.

From Nextcloud 34 on, the app list inlines the SVG of the app icon and removes
fill declarations from it first; what is left without a fill takes the text
colour. Where <nextcloud max-version> reaches such a major, the icon the server
picks from img/ is read as the list draws it, and app-icon-inline is [!] for a
shape that relies on a removed fill: one without a fill that the list fills, a
fill inside a <mask> or <pattern>, or shapes of different colours that all
become the text colour. It names the file and each element with its line. Which
majors inline, which files the server tries and what it removes is
data/nextcloud-app-icon.json of ncmake, read from the server's sources.

Findings are marked [!] worth changing, [i] worth knowing, [ok] nothing found,
and each says which files it was read from. What the checkout does not state is
named as not stated instead of being guessed at. What the audit goes by about
the world outside is data/nextcloud-server.json and data/node-schedule.json of
ncmake, which a workflow there regenerates from their sources, and which the core
fetches beside the analyser: the oldest Nextcloud major still maintained, from
the server's Maintenance and Release Schedule, the newest released major, from
the release tags of nextcloud/server, and the major it develops on master, from
its version.php. A <nextcloud max-version> beyond that names servers nobody has
run the app on, and a min-version beyond it a release no server installs; a
min-version above the newest released major that master reaches is a release for
the major in development and no finding. Below the oldest maintained major,
data/nextcloud-enterprise.json of ncmake holds the oldest major that still
receives fixes, read from the pull requests merged into the stable branches of
nextcloud/server: a min-version from that major on is named [i] as a major that
receives security backports only for Nextcloud Enterprise customers, one below it
[i] as a major that has ended. The Node.js release schedule, from
nodejs/Release, tells an engines.node that admits only end-of-life Node lines,
which is reported with the line the release is built on and the oldest line
still maintained. The report names the source of each.

It reads metadata only: no build, no install, no installed dependency tree, no
bytes, and from the network only the links. That makes it useful on a fresh clone, and on an app that never heard of
ncmake. The analyser runs in the throwaway Node container, so the host needs no
Node, and it is mounted in from the ncmake cache, so nothing is written into the
app.

ARGS is passed to the analyser; a bare word in it is the checkout to audit
(default: the current directory):
  make consistency-audit                      this app
  make consistency-audit ARGS=--details       every table behind the findings
  make consistency-audit ARGS="--details --top=0"  and no row limit in them
  make consistency-audit ARGS=--json > audit.json  machine-readable, nothing else
  make consistency-audit JSON=audit.json      the report, and the JSON in audit.json
  make consistency-audit ARGS=--help          the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

Only the app itself is mounted into the container, so auditing a checkout outside
it needs RUNTIME=bare and Node on the host.
endef

define help_php-compat
make php-compat [PHP=all] [NEXT=1] [ARGS="<analyser arguments>"] [JSON=<file>]

Checks whether the app runs on the PHP versions its servers run it on. A server
states the PHP it accepts in lib/versioncheck.php, and the app states the servers
in appinfo/info.xml. Two of those PHP versions are checked:
  the floor     the PHP make build resolves the dependencies against
  the ceiling   the newest PHP minor that Nextcloud <max-version> accepts, read
                from its stable branch, or from master for a max-version that
                has none; <php max-version> in info.xml can only raise it,
                and no further than the ceiling of master
PHP=all checks every minor in between as well.

Each runs in the build image of that minor, ghcr.io/ernolf/ncmake-php:<minor>,
with the extensions a Nextcloud server offers, and does two things there:
  composer check-platform-reqs --no-dev
      whether every installed package accepts this PHP. A package that requires
      a PHP below the ceiling installs on the floor and breaks on a newer server.
  php -l over appinfo/, lib/, templates/ and vendor/
      whether every PHP file that ships parses on this PHP, and what it reports
      as deprecated there. The lint loads no extension, since a parse calls
      none, and from PHP 8.3 on lints 64 files per process.
Beside the runs, every require and include of a shipped PHP file whose path
starts at __DIR__ or dirname(__FILE__) has to name a file that ships, as make
stage takes the files from the checkout. A path that leaves the app, or one
built at run time, is counted, not checked.
Findings are marked [!] worth changing, [i] worth knowing, [ok] nothing found:
[!] for a package that refuses one of the PHP versions, a file that does not
parse, a require or include of a file that does not ship, a
<php max-version> below the server's ceiling, which keeps the app
off servers that run a newer PHP, and a <php max-version> above the ceiling of
master, a PHP no server runs yet: once one allows it, the server enables the
app on it although nobody has checked the app there; [i] for a deprecation,
an extension the build image lacks, a file of a dev package, which make build
does not ship, an include after a check that the file exists, one inside a
dependency, and one of vendor/ before make build installed it.

The check reads what is installed: run make build first, so vendor/ holds what
ships. Without vendor/, composer reads composer.lock and only the app's own files
are linted; without either, composer has nothing to check. The output of each
run stays in build/php-compat/<minor>.

A <php max-version> above the ceiling of master names a PHP no server runs yet.
That minor runs once more, in ghcr.io/ernolf/ncmake-php:<minor>-next, which the
ncmake-images repository builds for every PHP minor above master: from its
release, or before it from the newest alpha, beta or RC.
NEXT=1 runs the newest of them, ghcr.io/ernolf/ncmake-php:next, for an app that
does not declare it. The findings of that run are marked [i] and named after the
exact PHP, for example 8.6.0RC3: they are for preparing the app, not proof that
a server runs it, and they leave the exit code alone. The report says whether
that PHP has a release yet. Its output stays in build/php-compat/next.

The exit code is 1 when a finding is marked [!], so a CI job that runs it after
make build fails on it. ARGS is passed to the analyser:
  make php-compat                       the floor and the ceiling
  make php-compat PHP=all               every minor in between too
  make php-compat NEXT=1                and the newest PHP ahead of master
  make php-compat ARGS=--details        every file behind the findings
  make php-compat ARGS=--json > compat.json  machine-readable, nothing else
  make php-compat JSON=compat.json      the report, and the JSON in compat.json
  make php-compat ARGS=--help           the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

It needs the network for the images, and on the first run for
data/nextcloud-server.json of ncmake, which holds what versioncheck.php says. With RUNTIME=bare it
runs on the PHP of the host, once per minor, and says so; the PHP ahead of
master, which only its image carries, is left out there.
endef

define help_runtime-audit
make runtime-audit [NC=all|"<major> ..."] [ARGS="<analyser arguments>"] [JSON=<file>]

Uses what the app registers on a real Nextcloud server and reads the log of
the server for each step. Run make build first.

It runs make php-audit first, whose inventory lists the routes, commands,
background jobs, setup checks, settings and capabilities of the app, then
starts the same servers as make install-test: the lowest and the highest
major the app declares that an image exists for, NC=all every major in
between as well, each from $(install_image), on the database,
with the PHP cap of the app and with the apps it needs from the App Store as
make install-test treats them, each beside a Redis container where the app
needs Redis, as make install-test decides it.
On each the staged app is enabled at log level 0, with occ upgrade where
a newer release of an app the server ships asks for it, and then:
  every route is requested once without credentials and once as a user, or
  as the admin where the route declares neither NoAdminRequired nor
  PublicPage; a route parameter is filled from the defaults of the route or
  from runtime_params in ncmake.mk ("<name>=<value> ..."), and a route with
  a parameter left over is not requested; occ router:match names the route
  the server matches each request to, from Nextcloud 31 on
  every command of the app runs with --help, every background job in the
  namespace of the app once with occ background-job:execute --force-execute
  occ setupchecks, the settings pages of the app as the admin, the
  capabilities, a PROPFIND with Depth: 1, and disabling and enabling the app
  again

  [!] the PHP of the server is above <php max-version> of the app, with what
      the app did with the cap raised and on the PHP it declares
  [!] the server cannot be installed on PostgreSQL, or does not reach Redis
  [!] occ app:enable fails, or the occ upgrade it asks for
  [!] a route of the inventory is not in occ router:list
  [!] a route answers with a server error, or the server cannot build its
      controller
  [!] a route without PublicPage answers 2xx without credentials
  [!] a command of info.xml is missing, or --help fails
  [!] a job of info.xml is not listed, or it fails
  [!] a setup check of the app is not listed, or it throws
  [!] a settings form of info.xml is not loaded, or its page is no 200
  [!] the capabilities, WebDAV, or disabling and enabling again fail
  [!] the log has an error, a transaction longer than 1s or a deadlock that
      reaches the app: logged for the app, or with a file or a class of the
      app in its trace; an error of a step reported above is not counted
      again
  [i] a route answers with a server error only because the request has no
      value for a parameter outside the path whose type allows no null;
      from Nextcloud 33 on, the server answers 400 where the parameter
      stands on the line of the method name
  [i] "dirty table reads" that reach the app, where it built the query or
      only calls one the server builds; it matters with a read replica
  [i] an error about what the test server does not have: a service outside
      it, an address it cannot reach, a rate limit, a setting
  [i] a PHP deprecation that reaches the app
  [i] the app needs an app the server does not have: the one fetched for it,
      or why there is none, with what its lack causes
  [i] routes not requested for want of a parameter value
  [i] a request does not reach its route: the server matches it to another
      route, or to none and answers 404 or 405 itself; no finding of the
      route counts its status
  [i] occ router:list or occ router:match does not answer, as before
      Nextcloud 31: whether each route is registered, or which route each
      request reached, is not known
  [i] the app registers a capability, and no new key appears
  [i] the app names only databases the server images do not offer

The route that answers without credentials carries "security": true in the
JSON: a report published about the apps of others leaves it out, and the
maintainer sees it here in full.

The container publishes no port and is removed after the run. What each run
left stays in build/runtime-audit/<tag>: the steps with their status, the
route occ router:match finds for each request, the output of occ, and
nextcloud.log.

Examples:
  make build && make runtime-audit      the lowest and the highest major
  make runtime-audit NC=master          only master
  make runtime-audit ARGS=--details     every entry behind the findings
  make runtime-audit JSON=runtime.json  the report, and the JSON in runtime.json
  make runtime-audit ARGS=--help        the analyser's own option list

The report is written to build/reports/runtime-audit.txt and
build/reports/runtime-audit.json, and the exit code is 0 with or without
findings.
endef

define help_profile
make profile [NC=all|"<major> ..."] [PREVIOUS=<tarball|URL>|none]
             [ARGS="<analyser arguments>"] [JSON=<file>]

Measures what the app costs a Nextcloud server: the queries, cache operations
and events of each request, without the app and with it. Run make build first.

It runs make php-audit first, whose inventory lists the routes of the app,
then starts the highest major the app declares that an image exists for,
NC=all every declared major, NC="<major> ..." the ones named, each from
$(install_image),
with nextcloud/profiler enabled, the server in debug mode, which the profiler
requires, and its caches on Redis: the image $(profile_redis_image)
in a container beside it. Three phases run in the same container:
  base      the server without the app; an app the server ships is disabled
  previous  the previous release of the app
  app       the staged app, replacing the previous release as an update would,
            with occ upgrade where the server asks for it; a copy of the same
            version counts as an update, and Apache restarts on an emptied
            Redis, so no request runs what the previous release left cached
Each phase sends its requests twice to warm up and then profile_rounds times
($(profile_rounds)) to count. The requests that are not the app's: PROPFIND
with Depth: 1 on the files of the admin and on a folder of 200 files, PUT, GET
and DELETE of a file, the dashboard, and the OCS capabilities and user.
status.php is not among them: the profiler records nothing for it. With the
previous release and the staged app the GET routes of the inventory run as
well, their parameters filled from runtime_params as for make runtime-audit,
and the requests profile_requests in ncmake.mk names, "<VERB> <path> ...",
sent as the admin.

The previous release is the one PREVIOUS names, a tarball or its URL, or else
the newest release below this version in the App Store catalogue, which the
App Store module fetches with make fetch-apps; a pre-release counts only when
this version is one. PREVIOUS=none leaves the phase out.

Each figure is the lowest of the rounds: what the server does now and then
besides a request only adds to it. A difference counts where both sides
reached their lowest in two rounds or more, or where it is larger than the
spread of the rounds; times and memory are shown, and no finding rests on them.

  [!] the app adds queries to a request that is not its own, with the SQL it
      adds and the frame of the app in its backtrace
  [!] a request that is not the app's answers otherwise with the app
  [!] the app runs the same query with the same parameters twice in one
      request, or the same query with 5 or more different parameters
  [!] a request has more queries than with the previous release; a route only
      one of the two releases has, by occ router:match, is not compared
  [!] a request fails worse than with the previous release: with an error
      where there was none, or with a server error where there was a client
      error
  [!] the server recorded no profile for a request with the app, so nothing
      of it was measured
  [!] the server did not start, did not reach Redis, or the app does not enable
  [!] profile_requests is no list of "<VERB> <path>" pairs
  [i] no server image for a major the app declares
  [i] the app adds cache operations to a request that is not its own
  [i] no previous release, or it does not enable on this server
  [i] routes not measured: no GET, or a parameter without a value
  [i] occ router:match finds another route for a request of the app than
      the one it was sent for, or none: its figures are those of that route,
      or of the 404 or 405 of the server; "Requests of the app" says which
  [i] a request reached its lowest query count in one round only

Neither container publishes a port, and both are removed after the run. What
each run left stays in build/profile/<tag>: per phase and round the queries
with their parameters and backtrace frame, the cache operations, and the
status curl received for each request, also one without a profile, and per
phase the route occ router:match finds for each request.

Examples:
  make build && make profile        the highest declared major
  make profile NC=all               every declared major
  make profile PREVIOUS=none        without the previous release
  make profile ARGS=--details       every query behind the findings
  make profile ARGS=--help          the analyser's own option list

The report is written to build/reports/profile.txt and
build/reports/profile.json, and the exit code is 0 with or without findings.
endef

define help_install-test
make install-test [NC=all|"<major> ..."] [TARBALL=<file>|<https URL>] [PHPUNIT=1] [COVERAGE=1] [ARGS="<analyser arguments>"] [JSON=<file>]

Installs the staged app, what make dist packs, on a real Nextcloud server and
checks whether it runs there. Run make build first.

TARBALL= installs a release tarball instead, a file or an https URL, the one
the App Store ships for example: nothing is staged, and the id and the majors
come from the appinfo/info.xml in the tarball, which must hold exactly one
directory. It runs without a checkout as well, with
make -f <ncmake Makefile> install-test TARBALL=...; in the checkout of another
app it stops. The tarball is unpacked in build/install-tarball.

Two servers are started: the lowest and the highest Nextcloud major of
<nextcloud min-version> and max-version in appinfo/info.xml that a server
image exists for. Images exist for the maintained majors and for master,
$(install_image):<major> and :master: the release tarball of the major, or
the daily one of master, installed on SQLite, on the newest PHP the major runs
on. NC=all starts every major in between as well, NC="34 master" the ones it
names.

The database is the one <database> in appinfo/info.xml allows: SQLite where
the app names none or sqlite among them; where it names pgsql and not sqlite,
each server runs beside a container of $(install_pg_image)
and is installed anew on it before the app comes. An app
that names neither sqlite nor pgsql is not installed.

Where the app needs Redis, each server runs beside a Redis container of
$(profile_redis_image)
as well, whose network it shares, as for make profile: an app that asks the
server for Redis finds it on 127.0.0.1:6379, where the server looks for it
when config.php names none. Its caches and its file locking stay where the
image has them. The app needs Redis where appinfo/info.xml names
<lib>redis</lib>, or where the inventory of make php-audit, which runs first,
has a use of the extension redis, guarded or not. The range file of
build/install-test says which, redis=lib or redis=code, and is empty where no
Redis runs. With TARBALL= php-audit reads a copy of the unpacked tarball, in
build/install-tarball/audit, not the checkout.

On each server the app is copied into custom_apps and enabled with
occ app:enable. Then the server answers requests to the login page, the
dashboard, the files app, the user and admin settings, the page of the app,
the OCS capabilities and WebDAV, and cron.php runs once.
Where the PHP of the server is above <php max-version> of the app, Nextcloud
refuses to enable it. The max-version of the copy is then raised to that PHP,
to see whether the app runs on it anyway, and where it still does not enable,
the major runs once more on the image of the PHP the app declares,
$(install_image):<major>-php<minor>, in build/install-test/<major>-php<minor>.
Some apps build on another app, which info.xml has no way to name. Where an
error of the run says a class of a namespace OCA\<X> does not exist and no
enabled app has that namespace, the app of the App Store whose id that
namespace stands for is fetched, in the newest release for the server, once
its info.xml shows the namespace; the major runs again with it enabled before
the app, up to three times for the apps those apps need in turn. What the
missing app causes is reported in one finding, not on its own. The list of
apps comes from the App Store module (make dev-init).
  [!] the PHP of the server is above <php max-version> of the app, with what
      the app did with the cap raised and on the PHP it declares
  [!] the server cannot be installed on PostgreSQL, or does not reach Redis
  [!] occ app:enable fails, or the app is not enabled afterwards
  [!] a request is answered with a server error (5xx)
  [!] cron.php fails
  [!] nextcloud.log has an entry of level 3 (error) or higher that names the
      app: logged for the app, or with a path in custom_apps/<app id>/
  [i] an entry of that level that does not name the app
  [i] the app needs an app the server does not have: the one fetched for it,
      or why there is none, with what its lack causes
  [i] the app declares majors below the lowest image, which are not installed
  [i] the app names only databases the server images do not offer

PHPUNIT=1 then runs the app's PHPUnit suite on each server, with the app in
custom_apps/<app id>, where its tests/bootstrap.php expects it. The checkout is
copied into build/install-test/phpunit and composer install runs there, as
make composer ARGS=install runs it, so PHPUnit is the app's own, from
vendor-bin/phpunit or require-dev. The configuration is the one the test:unit
script of composer.json names, otherwise the first configuration file PHPUnit
looks for, in the root or in tests/. The suite runs after nextcloud.log is read, so what it logs
is no finding of the install. COVERAGE=1 implies PHPUNIT=1 and switches pcov of
the server on: coverage.xml (Clover) and coverage/ (HTML) stay beside the
other output. Without it the suite runs with --no-coverage, so a coverage
report of the configuration cannot fail it for want of a driver. A tarball
ships no tests, so TARBALL= takes neither.
  [!] the suite fails: a test fails or errs, or PHPUnit does not finish
  [!] the app has a PHPUnit configuration, and composer install brings no
      PHPUnit
  [i] the app has no PHPUnit configuration, so no suite ran

The container publishes no port and is removed after the run. What each run
left stays in build/install-test/<tag>: the output of occ and cron.php, the
status of each request, nextcloud.log and the output of the web server, and
with PHPUNIT=1 phpunit.txt and junit.xml.

Examples:
  make build && make install-test       the lowest and the highest major
  make install-test NC=all              every major in between too
  make install-test NC=master           only master
  make install-test PHPUNIT=1           and the app's PHPUnit suite on them
  make install-test COVERAGE=1          the suite with its coverage report
  make install-test ARGS=--details      every log entry behind the findings
  make install-test TARBALL=https://example.org/app-1.0.0.tar.gz
                                        the tarball a release ships
  make install-test ARGS=--json > install.json  machine-readable, nothing else
  make install-test JSON=install.json   the report, and the JSON in install.json
  make install-test ARGS=--help         the analyser's own option list

The exit code is 0 when nothing is worth changing, 1 when at least one finding
is, and 2 when the run itself could not be carried out.

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

It needs podman or docker and the network for the images, about 1.6 GB each.
endef

define help_deps-audit
make deps-audit [ARGS="<audit arguments>"] [JSON=<file>] [NO_ADVISORIES=1]
                [FIX=1 [COMMIT=1|PR=1 [BODY=<path>]]]

Checks whether a dependency that ships has a published vulnerability, or a
licence the app cannot ship it under. A release
ships the runtime packages of composer.lock in vendor/ and the production
packages of the npm lock file bundled into js/; this asks the package managers'
own audits about exactly those, dev dependencies, build tools and test
frameworks left out:
  composer audit --locked --no-dev
      in the build image of the PHP floor, ghcr.io/ernolf/ncmake-php:<floor>;
      it reports abandoned packages as well
  npm audit --omit=dev, pnpm audit --prod, yarn npm audit --environment
  production --recursive, or for Yarn 1 yarn audit --groups dependencies
      as the lock file decides, on the Node line the app declares; pnpm and
      yarn come through corepack, as in make build

Each vulnerable package is reported once, with its advisories, the highest
severity among them and the first released version above the locked one that
fixes them all. Whether the declared constraints let an update reach that
version decides between the two findings:
  [!] vulnerable-dependency         they allow it, and the update command named
                                    in the finding is enough
  [!] vulnerable-dependency-pinned  a constraint excludes it, and the finding
                                    names the constraint to widen and who
                                    declares it
composer decides that itself, with composer why-not. For npm the ranges come
from package-lock.json or yarn.lock; pnpm-lock.yaml records only those of
package.json, so for a package further down the finding says so.
Where a package that depends on the vulnerable one, its holder, excludes the
fix, a newer release of the holder within its own constraints may let it in:
for composer.lock composer update --dry-run over the holders and the package
tells, for package-lock.json the manifests of the holder's releases in the
registry, the holders of a holder lifted with it and a family that pins each
other exactly lifted as one. The finding then names that update. For
package-lock.json, where no release of a holder lets the fix in and the fix
lies within the major of the locked version, it names an override in the
overrides of package.json, scoped to the holder and its version, and a lifted
holder that still pins below the fix gets one in the next round. Only a holder
that neither reaches keeps the constraint to widen. A fix in another major is
never forced.
Not every production package of the npm lock file reaches the bundle. Where
the build output, after make build or committed, carries source maps or the
.license files beside its chunks, a vulnerable npm package that neither names,
and that no package they name requires in the lock file, is reported as
  [i] vulnerable-dependency-not-bundled  in the lock file, not in the bundle
with the same advisories and fix; both sources can miss a package, so it may
ship all the same. Without a build output every package counts as shipped.
The JSON names the packages they name, and ARGS=--bundle=<file> reads them
from the JSON of an earlier run of the same release in place of the build
output, so an audit with today's advisories needs no build. <file> has to lie
in the checkout, the only directory the analyser sees.
composer is not affected: vendor/ ships whole.
A second audit of each lock file takes in the dev dependencies as well:
  composer audit --locked, npm audit, pnpm audit, yarn npm audit --recursive,
  or for Yarn 1 yarn audit
A vulnerable package it finds beyond the first builds or tests the app and
does not ship; it is reported with the same advisories and fix as
  [i] vulnerable-dependency-dev  a dev dependency, not in a release
[i] marks an abandoned package with its suggested replacement, an advisory
source that did not answer, in which case nothing of that lock file was
checked, or of its dev dependencies when only the second audit failed, and a
dependency without a lock file to audit. Every vulnerability finding carries
"security": true in the JSON.

NO_ADVISORIES=1 (or ARGS=--no-advisories) leaves the vulnerabilities out, for
a run whose output is public: no npm audit runs, composer audit keeps only the
abandoned packages of what ships, the dev dependencies are not audited, and the
report and the JSON say nothing about an advisory.
In its place is the same [i] advisories-unchecked for every app, and the JSON
has "advisories": false.

The same packages are held against the licence appinfo/info.xml declares, by
the licence table lib/licences.json of ncmake, a data file: a bundle is one
work, so a copyleft package in it puts its terms on the whole app. composer.lock
records the licence of every package, package-lock.json from lockfile version
2 on; for pnpm-lock.yaml, yarn.lock and an older package-lock.json the licence
is read from the package's manifest in the registry. The findings:
  [!] licence-incompatible  a licence that cannot be combined with the app's,
                            GPL-2.0-only in an AGPL-3.0-or-later app, or GPL
                            and AGPL in an app under MIT or Apache-2.0
  [!] licence-non-free      a licence that forbids redistribution or
                            commercial use, CC-BY-NC-* or UNLICENSED
  [!] licence-missing       a package that states no licence
  [i] licence-unknown       a licence that is no SPDX expression, or one the
                            table gives no verdict on; shown as written
  [i] licence-summary       the shipped packages grouped by licence, for the
                            release notes and the App Store listing
An expression with OR passes when one of its licences does, one with AND when
all of them do.

The report is written to build/reports/deps-audit.txt and
build/reports/deps-audit.json, and the exit code is 0 with or without findings:
the gates are the lint-deps and lint-licences workflows of
ernolf/ncmake-workflows, lint-deps with a severity threshold of its own. The
raw output of the audits stays in build/deps-audit.
ARGS is passed to the analyser:
  make deps-audit                       composer.lock and the npm lock file
  make deps-audit ARGS=--details        every advisory and package of a finding
  make deps-audit ARGS=--json > deps.json  machine-readable, nothing else
  make deps-audit JSON=deps.json        the report, and the JSON in deps.json
  make deps-audit NO_ADVISORIES=1       abandoned packages and licences only
  make deps-audit ARGS=--bundle=build/deps.json  the bundle of an earlier run
  make deps-audit ARGS=--self-test      the licence table against its examples
  make deps-audit ARGS=--help           the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

FIX=1 writes the lock files, and the overrides of package.json: for every
vulnerable package whose fixed release the declared constraints do not
exclude, vulnerable-dependency, vulnerable-dependency-not-bundled and
vulnerable-dependency-dev, it runs the update the finding names, one per
package manager over all its packages, and then audits again. Where the finding
names holders to lift, they are updated with the package; where it names an
override, FIX=1 writes it into package.json before the update, and removes an
override of that shape again once no package in package-lock.json matches its
holder and version. Since a lifted holder can let in a release that an override
then lifts to the fix, the audit and the updates repeat until a round plans
nothing the rounds before it did, at most five times; only the last report is
printed. What a holder pins, a vulnerable-dependency-pinned and a dev
dependency alike, stays where neither reaches the fix: only a wider constraint
in package.json or composer.json, or a new major, lets it in. When a release the
constraints allow fixes some of its advisories, the finding names it and FIX=1
updates to it all the same. Over all the rounds,
build/reports/deps-audit-fix.txt lists what the updates aimed at, one package
per line: manager, package, locked version, and the release that fixes every
advisory or else the one the update reaches;
build/reports/deps-audit-holders.txt the holders lifted with it: manager,
holder, locked version, new version, package; and
build/reports/deps-audit-overrides.txt the overrides written and removed:
set <holder>@<version> <package> <range>, drop <holder>@<version>. The updates
run as make npm and make composer run them, composer with PHP=min; an update
that fails stops the run. FIX=1 does not go together with NO_ADVISORIES=1. The
deps-updater workflow of ernolf/ncmake-workflows runs it every day on the
default branch and the stable* branches and opens a pull request with the
result. COMMIT=1 runs from main or a stable* branch, puts the rounds on the
branch ncmake/deps/audit-fix and commits the manifests and lock files they
changed, one bullet per line of the three reports, and prints the push command;
an uncommitted change in one of those files stops it before the branch. PR=1
implies COMMIT=1 and also pushes and opens the pull request, with BODY=<path>
as for the workflow targets.
  make deps-audit FIX=1                 update what a fix is allowed for
  make deps-audit FIX=1 PR=1            the same on a branch, as a pull request

It needs the network for the advisories, the released versions and the
licences the lock file does not record. With
RUNTIME=bare composer, npm and corepack run on the host.
endef

define help_php-audit
make php-audit [ARGS="<audit arguments>"] [JSON=<file>]

What the PHP source of the app has, and whether the server can load and run
it the way the developer manual describes. Every PHP file in appinfo/, lib/
and templates/ is parsed with nikic/php-parser; nothing of the app is run.

It reports an inventory: the classes, what Application::register() registers,
what info.xml names and the background jobs with their kind, interval and
time sensitivity. And every endpoint the app adds to a server: the routes of
appinfo/routes.php and of the route attributes with verb, path, controller
method, access attributes and OpenAPI scope, the DAV plugins and the
capabilities. And the PHP extensions the code uses beyond those every
maintained server has, optional where every use is guarded. And it reports
findings:

  class loading    no composer/autoload.php, an autoloader without a class
                   map or beyond level 1, one that does not map the app
                   namespace or requires a vendor/ no build writes, a class
                   in lib/ off its PSR-4 path that no Composer installation
                   below lib/, classmap or psr-4 entry of another namespace
                   loads, psr-0
  dependencies     a package in vendor/ that the server ships as well, and
                   development tools in require-dev of the root
  PHP extensions   an extension not every maintained server has that the
                   code uses unguarded, without a <lib> in info.xml, or
                   without ext-<name> in composer.json. A use is guarded
                   where the same file asks extension_loaded(),
                   class_exists() or function_exists() first, or where a
                   try that catches Error or Throwable is around it: the
                   extension is then optional, as Memcached, LDAP or
                   Imagick usually are, and no finding
  public API       OC\ and OC_ classes and OC::$$server, a class that
                   implements what the API marks Consumable, a class,
                   method or constant of the API, or a method of it the app
                   overrides, that a declared major no longer has, that the
                   oldest ones do not have yet, that is deprecated, or that
                   is deprecated and Nextcloud master no longer has, and a
                   listener on a legacy hook of the server
  templates        an inline script the Content Security Policy of the
                   server does not run, and inline style
  registrations    a class info.xml names that is missing or is not what the
                   server expects there, the same for a setup check, an
                   expensive repair step outside post-migration,
                   appinfo/install.php and update.php
  performance      a DAV plugin on propFind without preloadCollection, a
                   user loaded for its display name, transactions by hand,
                   a timed job without time sensitivity, a listener or a
                   service query in boot()
  platform         time() and new DateTime() in lib/, app config without a
                   lexicon, HTTP requests past IClientService
  endpoints        a route whose controller class or method is missing, a
                   route declared twice, one an earlier route takes every
                   request of, one nothing in the app calls, a URL of the
                   frontend no route matches, a public controller method no
                   route reaches, CSRF switched off on a route that changes
                   state, a public page without rate limit, access declared
                   by annotation only, an OpenAPI specification that differs
                   from the OCS routes or is missing
  migrations       a name longer than the server allows, a boolean column
                   that is NotNull, a NotNull column added to an existing
                   table with '' as its default, a string column longer than
                   4000, one index or foreign key name on two tables, a file
                   without the class the server loads from its name

What the server has in which major is not written into ncmake: it is the
package nextcloud/ocp and composer.lock of nextcloud/3rdparty per major, kept
in data/ of ncmake, and so is the list of apps whose routes may state their
root, from the route parser of nextcloud/server, the PHP extensions every
server has, from its composer.json and the admin manual, and the extension
each class and function of PHP belongs to, from JetBrains/phpstorm-stubs. A
class or a function 3rdparty/ declares as a polyfill is no use of the
extension. A finding that depends on a major is held against the
range info.xml declares, so "the last major that has it" is read, not known.
The findings on a use of the public API over the majors carry uses in the
JSON: for each place the symbol, the first and the last major that have it
(majors) and the majors without it (missing), of the declared range, or for
ocp-removed-soon those after the last one that has it.
A class is judged by what it extends only where all of that is a class of the
app, of the public API or of PHP.

The finding on HTTP requests and the three on access (CSRF, rate limit,
annotations) carry "security": true in the JSON: a report published about the
apps of others leaves such a finding out, and the maintainer sees it here in
full.

The routes are read, not requested: a route that is no constant in the source
is named as unread, and what needs the full list of routes is then left out.

The parser is the release data/tools.json names, fetched once as the tarball
of its commit into tools/ of the ncmake cache and mounted read-only into the
build image of the PHP floor. Nothing is installed into the app, and no
composer.json or composer.lock changes.

Examples:
  make php-audit                        the inventory and the findings
  make php-audit ARGS=--details         every place of a finding
  make php-audit ARGS=--json > php.json  machine-readable, nothing else
  make php-audit JSON=php.json          the report, and the JSON in php.json
  make php-audit ARGS=--help            the analyser's own option list

The report is written to build/reports/php-audit.txt and
build/reports/php-audit.json, and the exit code is 0 with or without findings:
it is 2 when the run itself could not be carried out. What the PHP half read
stays in build/php-audit. The gates are workflows of ernolf/ncmake-workflows,
and a [!] finding one of them fails on names it: lint-routes, lint-autoloader,
lint-info-xml-classes, lint-openapi, lint-migrations and lint-ocp.

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

It needs the network once, for the parser. With RUNTIME=bare php runs on the
host.
endef

define help_secrets-audit
make secrets-audit [SCOPE=shipped|history|all] [TARBALL=<file>]
                   [COMMITS=<range>] [ARGS="<audit arguments>"] [JSON=<file>]

Checks whether a key or a token is in what the release ships, or in the history
of the checkout. A secret committed to an app repository is public as soon as it
is pushed, stays in the history after a later commit removes it, and inside the
shipped file set it is in every tarball on the App Store.

gitleaks looks for secrets by its own rules, in two scopes:
  shipped   the files make stage takes from the checkout, copied aside as make
            stage copies them, or the tarball TARBALL=<file> names; in a
            checkout without appinfo/info.xml, which ships nothing make
            stage knows of, the tracked files of the checkout
  history   every commit of the checkout, or the commits of COMMITS=<range>,
            a git log range such as main..HEAD; it may take several words,
            such as "--all --not <commit>..." for every branch and tag
            without the commits a previous scan read; for an app below the
            top of its repository only the commits that touch its directory
SCOPE=all, the default, checks both. Next to the gitleaks rules a file is
reported by its name: a private key (*.key, id_rsa, id_ed25519 and their
siblings, a *.pem with a private key block), a key store (*.p12, *.pfx), an
.env file (not .env.example, .env.dist and the like), the auth.json of composer
with a credential and an .npmrc with a token. The files that are public by
design are never reported: the certificate of the integrity signature,
.ncmake/certificate.crt, the signature appinfo/signature.json and the
checksums appinfo/checksum.json an older app carried, wherever the repository
keeps them. The two .json files only where they hold what that file holds, in
the history as of each commit; a file of that name with anything else in it
is checked like any other. A signature.json that is no valid JSON cannot be
told from a signature by its content: only the matches of generic-api-key and
sourcegraph-access-token are left out in it, and signature-invalid names it.
A private key block without a key in it, no base64 run of 64 characters, is
the template of a library that writes keys, and no match.

Generated files are full of strings gitleaks takes for a key: hashes, minified
names, digests and embedded data. A source map (*.map), a minified file
(*.min.js, *.min.css), a chunk of a bundle (*.chunk.js, *.chunk.mjs), the cache
of a tool (.php-cs-fixer.cache, .phpunit.result.cache, .eslintcache), a page of
built documentation (assets/js/<name>.<8 hex digits>.js) and every file below a
directory .gitignore takes for build output, as js/ and vendor/ for make, count
as generated. There, a match of generic-api-key, or of sourcegraph-access-token
on a line without an sgp_ token, is [i] and not a secret: both rules take any
string of high entropy. In a page of built documentation so is a match of
curl-auth-user and curl-auth-header, which copies the curl lines of its source;
the source is scanned itself. Every other rule, a private key or the token of a
provider, stays [!] there as well.

Some values are no secret by their form, their key or their file: the name of
a constant, a run of the alphabet, a property access in code, a hash under a
key that says so (hash, sha256, integrity, fingerprint, ...), the checksum of a
file under the file's name, the nonce of a WebSocket handshake, the text of an
HTML element after an attribute that holds the word, a Stripe test key and a
match in a translation below l10n/. Their matches are [i].

Test data, the report of a test run and example code carry keys and tokens
made up for them: files below test/, tests/, fixtures/, __fixtures__/,
testdata/ or a source set src/<name>Test/, *.test.*, *.spec.*, *.golden.*,
*.mock.*, *Test.php and *_test.go, below newman/ or a Postman collection, and
files below example/, examples/, example-<name>/ or the demo/ of a vendor
package. Their matches are [i], but those of a private key and of a GitHub
token: a real one ends up in a test as easily as anywhere else.

Docs, examples and test scripts are full of credentials that only stand for
one: admin:admin, "$USER:$PASS", app-password or <password> in a curl line. A match whose
value is such a placeholder is [i] and not a secret. The placeholders are a
data file, lib/secrets-placeholders.json of ncmake, one regular expression per
entry, tested against the value gitleaks matched and for a user:password pair
against the password as well; ARGS=--placeholders=<file> reads another one.

Findings are marked [!] worth changing, [i] worth knowing, [ok] nothing found:
  [!] secret-shipped     a secret in what ships: take it out and revoke it
  [!] secret-in-history  a secret in a commit, with the commit that added it: it
                         has to be revoked, removing it does not make it secret
                         again
  [i] public-files       the matches left out in each public file, by scope
  [i] signature-invalid  each signature.json that is no valid JSON, by scope
  [i] generated-files    the matches without a format in each generated file,
                         by scope; the ten with the most, all with --details
  [i] not-secrets        the matches that are no secret by their form, their
                         key or their file, by scope; the ten with the most,
                         all with --details
  [i] placeholders       the matches that are placeholders in each file, by
                         scope; the ten with the most, all with --details
  [i] samples            the matches in test data, test reports and example
                         code, by scope; the ten with the most, all with
                         --details
Each finding gives the rule, the file, the line and the commit, and never the
secret: gitleaks runs with --redact. ARGS=--reveal shows the line of each
finding on the terminal, for the maintainer who has to find it; it never
reaches the JSON, and a run where CI is set refuses it. Both findings carry
"security": true in the JSON, and a fingerprint, which .gitleaksignore of the
repository takes to silence a finding that is revoked and meant to stay, or no
secret at all; make secrets-ignore writes it for the findings picked.
.gitleaks.toml of the repository configures gitleaks for both scopes.

"rules" in the JSON is a sha256 over everything besides the commits that
decides the result: the gitleaks version, the analyser, the placeholders and
the repository's .gitleaks.toml and .gitleaksignore. A tool that keeps a
history result and later scans only COMMITS="--all --not <tips>" scans in full
again once it changes.

make tag checks what ships before its confirmation, and make dist checks the
staged tree before it packs it; both stop on secret-shipped, and
NO_SECRETS_AUDIT=1 goes on regardless. The history has its own gate, the
lint-secrets workflow of ernolf/ncmake-workflows.

The exit code is 1 when a finding is marked [!]. ARGS is passed to the analyser:
  make secrets-audit                    what ships and every commit
  make secrets-audit SCOPE=shipped      what ships, as make tag checks it
  make secrets-audit TARBALL=<file>     a tarball, e.g. the one make dist packs
  make secrets-audit SCOPE=history COMMITS=main..HEAD  the commits of a branch
  make secrets-audit ARGS=--details     every commit that changed a file found
                                        by its name, and every file whose
                                        matches are set aside
  make secrets-audit ARGS=--reveal      the line of each finding, on the
                                        terminal only
  make secrets-audit ARGS=--json > secrets.json  machine-readable, nothing else
  make secrets-audit JSON=secrets.json  the report, and the JSON in secrets.json
  make secrets-audit ARGS=--help        the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

gitleaks is the Linux binary of its GitHub release, checked against its
digest, kept in tools/ of the ncmake cache and run in the throwaway Node
container, which carries git; the lint module, which make dev-init brings
along, fetches it. It reads no network. With RUNTIME=bare it runs on the host,
with the host's git.
endef

define help_secrets-ignore
make secrets-ignore [SCOPE=...] [TARBALL=<file>] [COMMITS=<range>]
                    [REASON=<text>] [ARGS="--reveal"]
                    [COMMIT=1|PR=1 [BODY=<path>]]    (maintainer)

Adds the findings of make secrets-audit that are no secrets to .gitleaksignore.
gitleaks takes some values for secrets that are none, the test vectors of an
RFC in a unit test for instance. A finding of an old commit cannot be silenced
in the file, only by its fingerprint in .gitleaksignore, and this writes it.

It runs make secrets-audit with the SCOPE=, TARBALL=, COMMITS= and ARGS= given,
and lists its findings numbered: rule, file, line, commit and date, never the
secret; ARGS=--reveal shows the lines in the report above the list. It asks
which are false positives, by number or range (1 3-5) or all, and then for the
reason, which Enter leaves out; REASON=<text> gives it up front. Each finding
picked is appended to .gitleaksignore in the root of the checkout:
  # generic-api-key in tests/OtpTest.php:34, 072899102f2e (2026-06-26): <reason>
  072899102f2e...:tests/OtpTest.php:generic-api-key:34
A finding already in the file is not listed. Without a terminal it only lists,
and changes nothing. .gitleaksignore is outside the keep model and never ships.
In an app set up for REUSE (LICENSES/, REUSE.toml or .reuse/dep5), a new
.gitleaksignore starts with the copyright and licence REUSE.toml states for
itself, as the other ignore files of an app carry them; an existing one without
a licence header is named, since make reuse fails on it.

Without flags it only writes the file and names it for git add. COMMIT=1 runs
from main or a stable* branch, commits it on the branch ncmake/secrets/ignore
and prints the push command; PR=1 implies COMMIT=1 and also pushes and opens
the pull request, with BODY=<path> as for the workflow targets.

  make secrets-ignore SCOPE=history
  make secrets-ignore SCOPE=history REASON="RFC 6238 test secret" PR=1
endef

define help_build-verify
make build-verify [ARGS="<verify arguments>"] [JSON=<file>]

Answers one question: does the build output in this checkout come from the source
beside it. It copies the tracked files into a scratch tree outside the app,
installs the locked dependencies there, runs the build - twice - and compares
what came out against what the checkout carries.

Twice, because a single build cannot tell the two answers apart. A file that
differs after one build was either built from another source or is written
differently every time, and only a second build separates them: what both builds
wrote byte for byte the same way is what this source produces, so a difference
against the checkout is the checkout's. A file the two builds disagree on is
named and gets no verdict, because no build reproduces it. The second build runs
in another directory, so output that depends on where the build ran counts as
not reproducible too. ARGS=--once builds once and states the open question
instead of answering it.

A difference both builds reproduce means the output in the checkout was built
from another source, and make build is the remedy. Where git ignores the output
and make build has just run on this working tree, that cannot be the reason:
ARGS=--fresh says so, and the same difference then reads as a build that depends
on something a fresh clone does not have, or on the directory it ran in. That
output is a build of this source in another directory as well: where it matches
the first build on every file name and every byte but build metadata, it stands
in for the second build, which then does not run.

Hashed file names are paired by content, so app-3f9c1a2b.js and app-8b20de41.js
are read as one file under two names, and a reference that carries the hash
counts as build metadata rather than a difference. A source map is compared as
the map it is: what it was compiled from decides, the directory it records its
sources under does not.

Findings are marked [!] worth changing, [i] worth knowing, [ok] nothing found.
The checkout is read and never written to - the build output in it stays where it
is, nothing is installed into it, and the scratch tree is removed again.

ARGS is passed to the analyser; a bare word in it is the checkout to verify
(default: the current directory):
  make build-verify                         this app, where its bundler config
                                            writes, else js/ and css/
  make build-verify ARGS=--build=dist       another output directory
  make build-verify ARGS=--details          every table behind the findings
  make build-verify ARGS=--once             one build instead of two
  make build-verify ARGS=--step-timeout=120  two hours for each install and build
  make build && make build-verify ARGS=--fresh  output built right before
  make build-verify ARGS=--json > verify.json  machine-readable, nothing else
  make build-verify JSON=verify.json        the report, and the JSON in verify.json
  make build-verify ARGS=--help             the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

It installs and builds, so unlike consistency-audit it needs the network and
takes minutes rather than a second. Where it runs it needs git and npm. In a
container it runs on the newest Node LTS line in ncmake's Node image, which carries
git, and the build steps run on the Node line the app declares, mounted beside it
together with its npm, so an app on an end-of-life Node line is rebuilt like any
other. In a container the scratch
tree lives in the container's own /tmp and goes with it, so ARGS=--keep and the
log each build step writes only survive with RUNTIME=bare and Node on the host.
Where a step fails, the last lines of its output and of its error output are
printed apart, which in a container is the only record of why.

Each install and build step may take 60 minutes. A step still running then is
stopped together with every process it started, its last lines are printed as for
a failed step, and the report says the rebuild could not be completed, without a
verdict on the output. ARGS=--step-timeout=<minutes> sets another limit, 0 none.
endef

define help_changelog-lint
make changelog-lint [ARGS="<lint arguments>"] [JSON=<file>]

Checks whether the App Store finds this release in the changelog. The store takes
the changelog from the tarball and reads exactly two kinds of file there:
  CHANGELOG.md          English
  CHANGELOG.<code>.md   one per language of its language list, such as
                        CHANGELOG.de.md or CHANGELOG.pt-br.md
Each is decoded as UTF-8, and what it shows is the section under the heading that
names the version in appinfo/info.xml: a line that begins with ## 1.2.3, ## [1.2.3]
or ## v1.2.3. A version with a '-' is a pre-release and is read from the
## [Unreleased] section, as a nightly is. Whatever the store does not find, the
release is published without, and nothing reports it.

A tagged pre-release (1.2.3-rc.1) is a release of its own, and the check asks for
the section that names it, ## [1.2.3-rc.1], as make changelog writes it. The
store shows that section with the stable 1.2.3, below its own. On the page of
the pre-release itself it shows ## [Unreleased]; that is reported with [i], not
demanded.

That is what this reports: [!] for no CHANGELOG.md, for a name that differs only
in its spelling (changelog.md, CHANGELOG.MD, CHANGELOG.De.md) together with the
git mv that fixes it, for a language code the store does not know, for a file that
is not UTF-8, and for a changelog without a section for this version or with an
empty one; [i] for a changelog under a name the store never reads (CHANGES.md,
HISTORY.md, CHANGELOG);
[ok] with the lines of the section in each language. The rules are those of the
App Store's release parser, and its language list is written into the analyser.

ncmake ships CHANGELOG.md and every CHANGELOG.*.md, each with its .license
sidecar. make changelog writes the English section; a translation is written by
hand.

The exit code is 1 when a finding is marked [!]. make tag runs this check before
its confirmation and refuses on that exit code; make tag NO_CHANGELOG_LINT=1 tags
regardless. Elsewhere the exit code stops a chain of commands, or fails a CI job.
ARGS is passed to the analyser; a bare word in it is the checkout to check
(default: the current directory):
  make changelog-lint                      this app, this version
  make changelog-lint ARGS=--nightly       the section a nightly is read from
  make changelog-lint ARGS=--json > changelog.json  machine-readable, nothing else
  make changelog-lint JSON=changelog.json  the report, and the JSON in changelog.json
  make changelog-lint ARGS=--help          the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run,
and the report is printed as without it. The file can lie outside the app; it is
replaced once the run is complete, and a run that stops on an error writes none.

It reads the checkout only: no build, no network. The analyser runs in the
throwaway Node container and is mounted in from the ncmake cache, so nothing is
written into the app.
endef

help::
	@echo ""
	@echo "$(ch)Checkout audit (developer module):$(c0)"
	@echo "  $(ct)consistency-audit$(c0)    Whether the checkout agrees with itself, and what a release still needs"
	@echo "    $(cd)optional $(cv)ARGS=\"--details\"$(cd), $(cv)NO_NETWORK=1$(cd), see $(cv)make help-consistency-audit$(c0)"
	@echo "  $(ct)build-verify$(c0)         Whether the committed build output comes from the source beside it"
	@echo "    $(cd)optional $(cv)ARGS=\"--details\"$(cd), see $(cv)make help-build-verify$(c0)"
	@echo "  $(ct)changelog-lint$(c0)       Whether the App Store finds this release in the changelog"
	@echo "    $(cd)optional $(cv)ARGS=\"--nightly\"$(cd), see $(cv)make help-changelog-lint$(c0)"
	@echo "  $(ct)php-compat$(c0)           Whether the app runs on the PHP floor and ceiling of its servers"
	@echo "    $(cd)optional $(cv)PHP=all$(cd), see $(cv)make help-php-compat$(c0)"
	@echo "  $(ct)install-test$(c0)         Whether the packaged app installs and runs on the servers it declares"
	@echo "    $(cd)optional $(cv)NC=all$(cd), see $(cv)make help-install-test$(c0)"
	@echo "  $(ct)runtime-audit$(c0)        Whether the routes, commands, jobs and settings of the app work on a real server"
	@echo "    $(cd)optional $(cv)NC=all$(cd), $(cv)ARGS=\"--details\"$(cd), see $(cv)make help-runtime-audit$(c0)"
	@echo "  $(ct)profile$(c0)              What the app costs the requests of a server, against the server without it and its previous release"
	@echo "    $(cd)optional $(cv)NC=all$(cd), $(cv)PREVIOUS=<tarball|URL>|none$(cd), see $(cv)make help-profile$(c0)"
	@echo "  $(ct)deps-audit$(c0)           Whether a dependency that ships has a published vulnerability or a licence the app cannot ship"
	@echo "    $(cd)optional $(cv)ARGS=\"--details\"$(cd), $(cv)NO_ADVISORIES=1$(cd), $(cv)FIX=1$(cd) (with $(cv)COMMIT=1$(cd) or $(cv)PR=1$(cd)), see $(cv)make help-deps-audit$(c0)"
	@echo "  $(ct)php-audit$(c0)            What the PHP source has, and whether the server can load and run it as the manual describes"
	@echo "    $(cd)optional $(cv)ARGS=\"--details\"$(cd), see $(cv)make help-php-audit$(c0)"
	@echo "  $(ct)secrets-audit$(c0)        Whether a key or a token is in what ships, or in the history"
	@echo "    $(cd)optional $(cv)SCOPE=shipped|history$(cd), $(cv)ARGS=\"--reveal\"$(cd), see $(cv)make help-secrets-audit$(c0)"
	@echo "  $(ct)secrets-ignore$(c0)       Add the findings of secrets-audit that are false positives to .gitleaksignore  $(cm)[m]$(c0)"
	@echo "    $(cd)add $(cv)COMMIT=1$(cd) to commit on a branch, or $(cv)PR=1$(cd) to commit and open the PR$(c0)"
