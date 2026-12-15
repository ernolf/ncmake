# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# ncmake developer module: the lint workflows of ncmake-workflows as make targets.
#
# Each lint workflow of ernolf/ncmake-workflows gets a target here of the same name,
# which collects the same files, runs the same tool in the same version and fails
# where the workflow fails. A finding so shows on the maintainer's machine before it
# shows in a public CI log, and gh-nc-appsdiag runs the targets with JSON= next to
# the audits. Which release of a tool runs, and the digest it is checked against,
# is generated data of the ncmake repo, data/tools.json.
#
# The targets read the checkout and write nothing into it, and none needs a token.
# make lint runs all of them.
#
# Names here must stay distinct from the other modules, which are read before and
# after this one and would otherwise overwrite its variables without a word.
# ncmake_libs is the exception and is appended to: it is the core's list.

# == Fetching the tools ==
# Every linter runs in the analyser's Node container, or on the host with
# RUNTIME=bare, from tools/ of the per-machine ncmake cache: fetched once per
# version, checked against its digest, and mounted read-only into the container.
# The host needs none of them. A version a newer one supersedes is removed once no
# ncmake container runs, since a running one may have it mounted.
lint_tools_dir  = $(ncmake_cache)/tools
lint_tools_idle = ! { for c in $(image_engines); do "$$c" ps -q --filter label=ncmake 2>/dev/null; done | grep -q .; }
lint_empty :=
lint_space := $(lint_empty) $(lint_empty)

# $(call lint_release,<keys>) is the value of data/tools.json the keys lead to, as
# $(call ncmake_data,tools,<keys>) reads it. A value it lacks, offline before the
# first fetch or with a core older than this module, stops the target that needs
# it, instead of a fetch of nothing.
lint_release = $(or $(call ncmake_data,tools,$(1)),$(error data/tools.json of ncmake names no $(1): the file could not be fetched, or the core is older than this module - run 'make self-update'))

# $(lint_bin_fetch) <name> <version> <url x86_64> <sha256> <url aarch64> <sha256>
# [<tar member>] prints the directory that holds the binary <name>, the Linux build
# of a GitHub release. Without a member the asset is the binary itself.
# $(call lint_bin,<name>) is what it takes for <name> before the member.
lint_bin = $(1) $(call lint_release,$(1) version) $(foreach a,x86_64 aarch64,$(call lint_release,$(1) $(a) url) $(call lint_release,$(1) $(a) sha256))
lint_bin_fetch = sh -c ' \
	name=$$1 ver=$$2 member=$$7; \
	case "$$(uname -m)" in x86_64|amd64) arch=x86_64 url=$$3 sum=$$4 ;; aarch64|arm64) arch=aarch64 url=$$5 sum=$$6 ;; \
		*) echo "ERROR: $$name has no Linux build for $$(uname -m)" >&2; exit 1 ;; esac; \
	asset=$${url\#\#*/} dir=$(lint_tools_dir)/$$name-$$ver-$$arch; \
	if [ ! -x "$$dir/$$name" ]; then \
		mkdir -p "$(lint_tools_dir)" && t=$$(mktemp -d "$(lint_tools_dir)/.fetch.XXXXXX") || exit 1; \
		echo "==> Fetching $$name $$ver for linux-$$arch from GitHub" >&2; \
		if $(retry) curl -fsSL "$$url" -o "$$t/$$asset" && echo "$$sum  $$t/$$asset" | sha256sum -c - >/dev/null \
			&& mkdir "$$t/x" "$$t/bin" \
			&& if [ -n "$$member" ]; then tar -xf "$$t/$$asset" -C "$$t/x" --no-same-owner "$$member" && mv "$$t/x/$$member" "$$t/bin/$$name"; \
				else mv "$$t/$$asset" "$$t/bin/$$name"; fi \
			&& chmod 755 "$$t/bin/$$name"; then \
			[ -e "$$dir" ] || mv "$$t/bin" "$$dir"; \
		else echo "==> Fetching $$name $$ver failed, or the download does not match its digest" >&2; fi; \
		rm -rf "$$t"; \
		if [ -x "$$dir/$$name" ] && $(lint_tools_idle); then \
			for d in "$(lint_tools_dir)/$$name"-*-$$arch; do [ "$$d" = "$$dir" ] || [ ! -d "$$d" ] || rm -rf "$$d"; done; \
		fi; \
	fi; \
	[ -x "$$dir/$$name" ] || { echo "ERROR: no $$name $$ver for linux-$$arch on this host, and GitHub could not provide it" >&2; exit 1; }; \
	echo "$$dir"' lint-bin-fetch

# $(lint_py_fetch) <name> <version> {<path> <sha256> <member>}... prints a
# directory to put on PYTHONPATH: the members of source distributions from PyPI,
# each the import package of a pure-Python project, which so needs no pip. <path>
# is the one below packages/source/ of files.pythonhosted.org. <version> names the
# set, so it changes with the version of any member.
lint_py_fetch = sh -c ' \
	name=$$1 ver=$$2; shift 2; dir=$(lint_tools_dir)/$$name-$$ver; \
	if [ ! -f "$$dir/.complete" ]; then \
		mkdir -p "$(lint_tools_dir)" && t=$$(mktemp -d "$(lint_tools_dir)/.fetch.XXXXXX") || exit 1; \
		echo "==> Fetching $$name $$ver from PyPI" >&2; ok=1; mkdir "$$t/x" "$$t/py"; \
		while [ $$\# -ge 3 ]; do \
			f=$${1\#\#*/}; \
			$(retry) curl -fsSL "https://files.pythonhosted.org/packages/source/$$1" -o "$$t/$$f" && echo "$$2  $$t/$$f" | sha256sum -c - >/dev/null \
				&& tar -xzf "$$t/$$f" -C "$$t/x" --no-same-owner "$$3" && mv "$$t/x/$$3" "$$t/py/" || { ok=; break; }; \
			shift 3; \
		done; \
		if [ -n "$$ok" ] && touch "$$t/py/.complete"; then [ -e "$$dir" ] || mv "$$t/py" "$$dir"; \
		else echo "==> Fetching $$name $$ver failed, or a download does not match its digest" >&2; fi; \
		rm -rf "$$t"; \
		if [ -f "$$dir/.complete" ] && $(lint_tools_idle); then \
			for d in "$(lint_tools_dir)/$$name"-*; do [ "$$d" = "$$dir" ] || [ ! -d "$$d" ] || rm -rf "$$d"; done; \
		fi; \
	fi; \
	[ -f "$$dir/.complete" ] || { echo "ERROR: no $$name $$ver on this host, and PyPI could not provide it" >&2; exit 1; }; \
	echo "$$dir"' lint-py-fetch

# $(call lint_npm_fetch,<group>,<packages>) sets npmdir to the directory whose
# node_modules holds the npm packages, each pinned to a version, as
# $(call lint_npm,<names>) pins them to data/tools.json; npm checks every
# tarball against the integrity the registry records. npm runs in the analyser's
# Node container, so the host needs no Node. A recipe fragment, not a command:
# the container call carries quotes of its own. npm runs in the tools directory,
# so it reads no .npmrc of the checkout; its summary on stdout is dropped, its
# errors on stderr are not.
lint_npm       = $(foreach p,$(1),$(p)@$(call lint_release,$(p) version))
lint_npm_key   = $(1)-$(subst /,-,$(subst @,-,$(subst $(lint_space),+,$(patsubst @%,%,$(strip $(2))))))
lint_npm_flags = --no-audit --no-fund --no-package-lock --loglevel=error --update-notifier=false
ifeq ($(filter $(RUNTIME),bare none),)
  lint_npm_in     = $(call node_in,$(lib_node_image),lts,-v "$(lint_tools_dir)":/ncmake-tools) sh -lc
  lint_npm_prefix = /ncmake-tools
else ifeq ($(RUNTIME),bare)
  lint_npm_in     = sh -lc
  lint_npm_prefix = $(lint_tools_dir)
else
  lint_npm_in     = $(no_runtime)
  lint_npm_prefix = $(lint_tools_dir)
endif
lint_npm_fetch = npmdir="$(lint_tools_dir)/$(call lint_npm_key,$(1),$(2))"; \
	if [ ! -f "$$npmdir/.complete" ]; then \
		mkdir -p "$(lint_tools_dir)" && t=$$(mktemp -d "$(lint_tools_dir)/.fetch.XXXXXX") || exit 1; \
		echo "==> Installing $(strip $(2)) from npm" >&2; \
		if $(lint_npm_in) 'cd "$(lint_npm_prefix)" && npm install --prefix "$(lint_npm_prefix)/'"$${t\#\#*/}"'" $(lint_npm_flags) $(strip $(2))' >/dev/null && touch "$$t/.complete"; then \
			[ -e "$$npmdir" ] || mv "$$t" "$$npmdir"; \
		else echo "==> Installing $(strip $(2)) failed" >&2; fi; \
		rm -rf "$$t"; \
		if [ -f "$$npmdir/.complete" ] && $(lint_tools_idle); then \
			for d in "$(lint_tools_dir)/$(1)"-*; do [ "$$d" = "$$npmdir" ] || [ ! -d "$$d" ] || rm -rf "$$d"; done; \
		fi; \
	fi; \
	[ -f "$$npmdir/.complete" ] || { echo "ERROR: no $(strip $(2)) on this host, and npm could not provide it" >&2; exit 1; }

# == Running an analyser ==
# $(call lint_tool,<variable>,<shell variable>,<path>) hands the analyser a tool
# from the directory a fetcher printed into <shell variable>: the directory is
# mounted read-only and <variable> names <path> in it. npm packages are mounted as
# /node_modules, where Node looks last for a package that a configuration in the
# checkout imports, so a repository configuration finds them without anything
# written into the checkout. With RUNTIME=bare the analyser hands LINT_MODULES to
# the linter as that last place itself (moduleEnv in lint-common.mjs).
# $(call lint_node,<target>,<tools>) runs the analyser of <target> with them.
ifeq ($(filter $(RUNTIME),bare none),)
  lint_tool    = -v "$$$(2)":/ncmake-$(2):ro -e $(1)=/ncmake-$(2)/$(3)
  lint_modules = -v "$$npmdir/node_modules":/node_modules:ro -e LINT_MODULES=/node_modules
  lint_run     = $(call ncmake_lib_in,$(lib_node_image),$(1))
else
  lint_tool    = $(1)="$$$(2)/$(3)"
  lint_modules = LINT_MODULES="$$npmdir/node_modules"
  lint_run     = $(if $(strip $(1)),export $(1) && )$(ncmake_lib_read_run)
endif

# The analyser tells the reader how to run it again with other options, so the
# invocation is handed in as a template with %s for the options. The inner quotes
# are resolved by the shell that runs the analyser.
lint_cmdline = make $(1) ARGS=\"%s\"
lint_node    = $(call lint_run,$(2)) '$(call ncmake_lib_guard,$(1)) LINT_CMDLINE="$(call lint_cmdline,$(1))" node $(ncmake_lib_path)/$(1).mjs $(ARGS) $(ncmake_json_arg)'

# What an analyser needs next to it, handed to the core's analyser library
# section: appended, never set, because every analyser module adds its own.
# lint_data_<target> is the generated data of the ncmake repo one of them reads,
# and for a target that hands LINT_MODULES to its linter the resolve hook.
lint_libs    = lint-common.mjs report-text.mjs
lint_resolve = lint-resolve.mjs lint-resolve-hooks.mjs
lint_data_lint-actions        = data.mjs data/github-runners.json data/tool-configs.json
lint_data_lint-containerfiles = data.mjs data/tool-configs.json
lint_data_lint-markdown       = data.mjs data/tool-configs.json $(lint_resolve)
lint_data_lint-web            = data.mjs data/nextcloud-eslint.json data/tool-configs.json $(lint_resolve) lint-stylelint-config.mjs
lint_data_lint-yaml           = data.mjs data/tool-configs.json

# == lint-actions-security ==
# zizmor runs as the Linux binary of its GitHub release, and not from its image
# ghcr.io/zizmorcore/zizmor: on an older x86-64 CPU such as the Pentium E5700 the
# binary in that image stops with an illegal instruction, while the release binary
# runs. It needs glibc 2.34 or newer, which the analyser's Node image has.
zizmor_version = $(call ncmake_data,tools,zizmor version)
lint_zizmor    = $(call lint_bin,zizmor) zizmor

# Its analyser has a report of its own and needs no lint-common.mjs.
security_libs = lint-actions-security.mjs actions-security-audits.json report-text.mjs data.mjs data/tool-configs.json
ncmake_libs += $(if $(filter lint-actions-security,$(MAKECMDGOALS)),$(security_libs))

security_cmdline = make lint-actions-security ARGS=\"%s\"

# SARIF=<file> is mounted like JSON=<file>: the container sees only its own mounts,
# so the directory of the file is mounted writable and the analyser gets the path
# in there. The binary goes in the same way, read-only.
security_sarif_file  = $(abspath $(SARIF))
security_sarif_mkdir = $(if $(SARIF),mkdir -p "$(dir $(security_sarif_file))" && )
ifeq ($(filter $(RUNTIME),bare none),)
  security_sarif_arg = $(if $(SARIF),--sarif-file="/ncmake-sarif/$(notdir $(security_sarif_file))")
  security_run       = $(call ncmake_lib_in,$(lib_node_image),-v "$$zdir":/ncmake-zizmor:ro -e LINT_ACTIONS_SECURITY_ZIZMOR=/ncmake-zizmor/zizmor $(if $(SARIF),-v "$(dir $(security_sarif_file))":/ncmake-sarif))
else
  security_sarif_arg = $(if $(SARIF),--sarif-file="$(security_sarif_file)")
  security_run       = export LINT_ACTIONS_SECURITY_ZIZMOR="$$zdir/zizmor" && $(ncmake_lib_read_run)
endif

# A module is refreshed on its own terms, and an app that carries a committed core
# Makefile refreshes that one by hand - so the core here can be older than the
# analyser section this module expects. Say which side is behind rather than run an
# empty command.
lint_core = $(if $(and $(ncmake_lib_read_run),$(or $(filter bare none,$(RUNTIME)),$(value ncmake_lib_in))),$(if $(and $(JSON),$(if $(value ncmake_json_arg),,1)),echo "ERROR: JSON= needs a newer ncmake core - run 'make self-update'" >&2; exit 1,:),echo "ERROR: this module needs a newer ncmake core - run 'make self-update'" >&2; exit 1)

# == lint-actions ==
# actionlint calls shellcheck on the run: scripts, so it gets the same shellcheck
# as lint-shell.
actionlint_version = $(call ncmake_data,tools,actionlint version)
lint_actionlint    = $(call lint_bin,actionlint) actionlint

# == lint-shell ==
shellcheck_version = $(call ncmake_data,tools,shellcheck version)
lint_shellcheck    = $(call lint_bin,shellcheck) shellcheck-v$(shellcheck_version)/shellcheck

# == lint-containerfiles ==
# hadolint's release assets are the binaries themselves.
hadolint_version = $(call ncmake_data,tools,hadolint version)
lint_hadolint    = $(call lint_bin,hadolint)

# == lint-yaml ==
# yamllint and the two packages it imports are pure Python, so their source
# distributions run as they are on the Python of the analyser's Node image.
# $(call lint_sdist,<name>,<member>) is what lint_py_fetch takes for one of them.
yamllint_version = $(call ncmake_data,tools,yamllint version)
lint_sdist       = $(call lint_release,$(1) path) $(call lint_release,$(1) sha256) $(1)-$(call lint_release,$(1) version)/$(2)
lint_yamllint    = yamllint $(subst $(lint_space),-,$(foreach p,yamllint pathspec pyyaml,$(call lint_release,$(p) version))) \
	$(call lint_sdist,yamllint,yamllint) $(call lint_sdist,pathspec,pathspec) $(call lint_sdist,pyyaml,lib/yaml)

# == lint-markdown and lint-web ==
# A recipe expands a list several times, so each is read from data/tools.json once,
# on first use. The help names the versions without that check, so it shows
# offline too.
lint_markdown_pkgs = markdownlint-cli2
lint_web_pkgs      = eslint @eslint/js globals stylelint stylelint-config-standard html-validate
lint_markdown_npm  = $(eval lint_markdown_npm := $$(call lint_npm,$$(lint_markdown_pkgs)))$(lint_markdown_npm)
lint_web_npm       = $(eval lint_web_npm := $$(call lint_npm,$$(lint_web_pkgs)))$(lint_web_npm)
lint_npm_shown     = $(foreach p,$(1),$(p)@$(call ncmake_data,tools,$(p) version))

# == lint-php-syntax ==
# The PHP versions come from PHP_VERSIONS, a .php-version file or the default, as
# in the workflow. Only a word of digits and dots is a version: the words are
# written into the recipe, and a .php-version is part of the checkout, which may be
# someone else's. In an app the default is the range its servers run on, the floor
# the build resolves against and the ceiling of the highest declared server, as
# php-compat derives them; elsewhere it is lint_php_fallback.
lint_php_fallback = 8.2 8.4
lint_php_default = $(if $(wildcard appinfo/info.xml),$(shell printf '%s\n' $(php_min) $(php_server_max) | sort -uV),$(lint_php_fallback))
lint_comma      := ,
lint_php_given   = $(or $(strip $(subst ;, ,$(subst $(lint_comma), ,$(PHP_VERSIONS)))),$(strip $(subst ;, ,$(subst $(lint_comma), ,$(if $(wildcard .php-version),$(shell cat .php-version))))),$(lint_php_default))
lint_php_digits  = $(subst .,,$(subst 0,,$(subst 1,,$(subst 2,,$(subst 3,,$(subst 4,,$(subst 5,,$(subst 6,,$(subst 7,,$(subst 8,,$(subst 9,,$(1))))))))))))
lint_php_versions = $(foreach v,$(lint_php_given),$(if $(call lint_php_digits,$(v)),,$(if $(subst .,,$(v)),$(v))))
# The files, as git pathspecs: the tracked PHP files outside a dependency tree,
# whose shipped part php-compat checks, outside a stubs directory, whose
# declarations for psalm or phpstan are never loaded and need not compile (a stub
# gives an interface method a body, or declares a function PHP already has), and
# outside the template of a generator, whose path holds {{.
lint_php_files = '*.php' '*.phtml' ':(exclude,glob)**/vendor/**' ':(exclude,glob)**/node_modules/**' ':(exclude,glob)**/stubs/**' ':(exclude)*{{*'
# php -l per version over the tracked files on stdin, the exact version first. The
# image is the plain PHP image: php -l needs no extension. With RUNTIME=bare the
# host's php<version> runs, or its php when that is the version; without either
# the run reports that the version did not run. php -l runs without a memory limit,
# as only the parser runs: a large generated file exhausts the 128M of the image,
# and php stops on it without having checked it. php -l exits with 255 on a file it
# cannot parse, and xargs stops at a command that exits with 255, so a call that
# fails exits with 1 and xargs goes on to the next file.
lint_php_lint = "$$p" -r "echo PHP_VERSION, PHP_EOL;" && xargs -0 -r -n 1 -P 4 sh -c "\"\$$1\" -d display_errors=1 -d log_errors=0 -d error_reporting=-1 -d memory_limit=-1 -l \"\$$2\" || exit 1" php-lint "$$p"
ifeq ($(filter $(RUNTIME),bare none),)
  lint_php_run = $(call container_run,docker.io/library/php:$(1)-cli-alpine,-i) sh -c 'p=php; $(lint_php_lint)'
else ifeq ($(RUNTIME),bare)
  lint_php_run = sh -c 'p=php$(1); command -v "$$p" >/dev/null || p=php; \
		case "$$("$$p" -r "echo PHP_VERSION;" 2>/dev/null)" in $(1)|$(1).*) ;; *) echo "no php$(1) on this host, and its php is no PHP $(1)"; exit 1 ;; esac; $(lint_php_lint)'
else
  lint_php_run = $(no_runtime)
endif

# == make lint ==
# Every target of this module, in the order make lint runs them.
lint_targets = lint-actions lint-actions-security lint-agents lint-containerfiles lint-markdown lint-php-syntax lint-shell lint-version lint-vue-imports lint-web lint-yaml
lint_plain   = $(filter-out lint-actions-security,$(lint_targets))
ncmake_libs += $(foreach t,$(filter $(lint_plain),$(MAKECMDGOALS)),$(t).mjs $(lint_libs) $(lint_data_$(t)))

.PHONY: lint lint-applicable $(lint_targets)

# The banner every target prints first.
lint_banner = echo "==> $(1)$(if $(strip $(ARGS)), $(ARGS)) ($(2), RUNTIME=$(RUNTIME))" >&2

lint-actions:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,actionlint $(actionlint_version) with shellcheck $(shellcheck_version))
	@adir=$$($(lint_bin_fetch) $(lint_actionlint)) && sdir=$$($(lint_bin_fetch) $(lint_shellcheck)) || exit 1; \
	$(call lint_node,$@,$(call lint_tool,LINT_ACTIONLINT,adir,actionlint) $(call lint_tool,LINT_SHELLCHECK,sdir,shellcheck))

# lint-agents runs the markdownlint-cli2 of lint-markdown, from the same
# directory of the cache, and reads the frontmatter of a skill with the js-yaml
# that package depends on.
lint-agents:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,the Agent Skills specification and $(lint_markdown_npm))
	@$(call lint_npm_fetch,markdown,$(lint_markdown_npm)); \
	$(call lint_node,$@,$(lint_modules))

lint-containerfiles:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,hadolint $(hadolint_version))
	@hdir=$$($(lint_bin_fetch) $(lint_hadolint)) || exit 1; \
	$(call lint_node,$@,$(call lint_tool,LINT_HADOLINT,hdir,hadolint))

lint-markdown:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,$(lint_markdown_npm))
	@$(call lint_npm_fetch,markdown,$(lint_markdown_npm)); \
	$(call lint_node,$@,$(lint_modules))

# The files are listed and linted outside the analyser, which then reads one
# output per version from a directory of its own.
lint-php-syntax:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(if $(filter-out $(lint_php_versions),$(lint_php_given)),echo "ERROR: PHP_VERSIONS or .php-version holds a word that is no PHP version (digits and dots, as in 8.2)" >&2; exit 1,:)
	@$(call lint_banner,$@,PHP $(lint_php_versions))
	@pdir=$$(mktemp -d) && trap 'rm -rf "$$pdir"' EXIT && mkdir "$$pdir/runs" \
		&& git -c safe.directory='*' ls-files -z -- $(lint_php_files) > "$$pdir/files" || exit 1; \
	if [ -s "$$pdir/files" ]; then :; $(foreach v,$(lint_php_versions),$(call lint_php_run,$(v)) < "$$pdir/files" > "$$pdir/runs/$(v).out" 2>&1; echo $$? > "$$pdir/runs/$(v).rc";) fi; \
	$(call lint_node,$@,$(call lint_tool,LINT_PHP_OUTPUT,pdir,runs))

lint-shell:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,shellcheck $(shellcheck_version))
	@sdir=$$($(lint_bin_fetch) $(lint_shellcheck)) || exit 1; \
	$(call lint_node,$@,$(call lint_tool,LINT_SHELLCHECK,sdir,shellcheck))

lint-version:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,the version files against appinfo/info.xml)
	@$(call lint_node,$@,)

lint-vue-imports:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,the root-import pattern)
	@$(call lint_node,$@,)

lint-web:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,$(lint_web_npm))
	@$(call lint_npm_fetch,web,$(lint_web_npm)); \
	$(call lint_node,$@,$(lint_modules))

lint-yaml:
	@$(lint_core)
	@$(call ncmake_lib_need,$@.mjs $(lint_libs) $(lint_data_$@))
	@$(call lint_banner,$@,yamllint $(yamllint_version))
	@ydir=$$($(lint_py_fetch) $(lint_yamllint)) || exit 1; \
	$(call lint_node,$@,$(call lint_tool,LINT_YAMLLINT,ydir,.))

lint-actions-security:
	@$(lint_core)
	@$(call ncmake_lib_need,$(security_libs))
	@echo "==> lint-actions-security$(if $(strip $(ARGS)), $(ARGS)) (zizmor $(zizmor_version), RUNTIME=$(RUNTIME))" >&2
	@zdir=$$($(lint_bin_fetch) $(lint_zizmor)) || exit 1; \
	$(security_sarif_mkdir)$(security_run) '$(call ncmake_lib_guard,lint-actions-security) LINT_ACTIONS_SECURITY_CMDLINE="$(security_cmdline)" node $(ncmake_lib_path)/lint-actions-security.mjs $(ARGS) $(ncmake_json_arg) $(security_sarif_arg)'

# Every analyser lists its files with --files, all of them in one container and
# none with its tool, so the answer costs no download; make workflows-update reads
# it to add the lint workflows a repository lacks.
lint_applicable_libs = $(foreach t,$(lint_plain),$(t).mjs $(lint_data_$(t))) $(lint_libs) $(security_libs)
ncmake_libs += $(if $(filter lint-applicable,$(MAKECMDGOALS)),$(lint_applicable_libs))

lint-applicable:
	@$(lint_core)
	@$(call ncmake_lib_need,$(sort $(lint_applicable_libs)))
	@$(call lint_run,) '$(call ncmake_lib_guard,$@) for t in $(lint_targets); do f=$$(node $(ncmake_lib_path)/$$t.mjs --files) || exit 1; [ -z "$$f" ] || echo "$$t"; done'

# Each target runs in a make of its own, so one that fails does not keep the next
# from running, and each fetches what its own goal needs. The sub-make reads the
# makefile this one was given with -f, as the workflows' bootstrap is.
lint:
	@if [ -n "$(strip $(ARGS)$(JSON)$(SARIF))" ]; then echo "ERROR: make lint runs several targets; give ARGS, JSON= and SARIF= to one of them, e.g. make lint-actions-security JSON=<file>" >&2; exit 1; fi
	@failed=; for t in $(lint_targets); do $(MAKE) -f $(firstword $(MAKEFILE_LIST)) --no-print-directory $$t || failed="$$failed $$t"; done; \
	if [ -n "$$failed" ]; then echo "==> make lint: failed:$$failed" >&2; exit 1; fi

define help_lint-actions-security
make lint-actions-security [ARGS="<options>"] [JSON=<file>] [SARIF=<file>]

Runs zizmor $(zizmor_version) over every tracked GitHub Actions workflow and action
definition, as the lint-actions-security workflow of ncmake-workflows does, and
fails where that workflow fails. zizmor finds what makes a workflow attackable:
pull_request_target or workflow_run running the code of a pull request,
$${{ github.event.* }} expanded into run:, an action not pinned to a commit,
permissions broader than the job needs, credentials that actions/checkout leaves
behind, cache poisoning in a release workflow.

The files are the tracked ones: everything under .github/workflows and
.ncmake/workflows, every action.yml or action.yaml outside node_modules/ and
vendor/, and every YAML file with a .properties.json beside it, the form of a
workflow template in ncmake-workflows. zizmor runs offline, needs no token, and
reads the repository's own configuration when there is one. A repository
without workflows passes.

Findings of medium and high severity are [!] and exit 1; low and informational
ones are [i]. Each names the file and line, the zizmor audit and its page, which
says how to fix the finding or ignore it.

Each finding also says whether its audit describes an attack or hardening, as
lib/actions-security-audits.json of ncmake sorts them. Only an attack is marked
as security in the JSON; a hardening finding, such as an action not pinned to a
commit, keeps its level and still fails the check. An audit the table does not
know yet counts as an attack.

The zizmor binary is the one of its GitHub release, checked against its digest
and kept in tools/ of the ncmake cache. It runs in the throwaway Node container
of the analysers, so the host needs neither zizmor nor Node, and nothing is
written into the checkout.

ARGS is passed to the analyser; a bare word in it is the checkout to check
(default: the current directory):
  make lint-actions-security                       this repository
  make lint-actions-security ARGS=--details        and the files it checked
  make lint-actions-security ARGS=--persona=pedantic   zizmor's code smells too
  make lint-actions-security ARGS=--json > z.json  machine-readable, nothing else
  make lint-actions-security JSON=z.json           the report, and the JSON in z.json
  make lint-actions-security SARIF=z.sarif         the report, and SARIF for code scanning
  make lint-actions-security ARGS=--help           the analyser's own option list

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same run.
Every finding in it is marked "security": true, because it says how a workflow
can be attacked. SARIF=<file> writes the findings in the form GitHub code
scanning reads. Both files can lie outside the checkout; each is replaced once it
is complete, and a run that stops on an error writes none.
endef

# The part every help text of a target here ends with.
define lint_help_common
The files are the tracked ones; nothing is written into the checkout, and no
token is needed. The tool runs in the throwaway Node container of the
analysers, so the host needs neither the tool nor Node. Every finding names the
file and line, the rule and the page that explains it; [!] fails the check and
exits 1, [i] does not.

ARGS is passed to the analyser; a bare word in it is the checkout to check
(default: the current directory):
  this repository                 make $(1)
  and the files it checked        make $(1) ARGS=--details
  machine-readable, nothing else  make $(1) ARGS=--json > l.json
  the report, JSON in l.json      make $(1) JSON=l.json
  the analyser's own options      make $(1) ARGS=--help

JSON=<file> writes the JSON of ARGS=--json to <file> as well, from the same
run. The file can lie outside the checkout; it is replaced once it is
complete, and a run that stops on an error writes none.
endef

define help_lint-actions
make lint-actions [ARGS="<options>"] [JSON=<file>]

Runs actionlint $(actionlint_version), with shellcheck $(shellcheck_version) over the
scripts of run: steps, over every tracked GitHub Actions workflow, as the
lint-actions workflow of ncmake-workflows does, and fails where that workflow
fails. The workflows are everything under .github/workflows and
.ncmake/workflows, and every YAML file with a .properties.json beside it, the
form of a workflow template in ncmake-workflows. actionlint reads the
repository's configuration; without one it runs with a default that declares
the self-hosted runners of Nextcloud, as data/github-runners.json of ncmake
names them, as known runner labels. A repository without workflows passes.

A shellcheck finding of severity error or warning is [!], one of severity info
or style [i], with the shellcheck code and severity as fields of the finding
and the line and column it has in the file. Untrusted input in a run: script
is [!] and carries "security": true in the JSON. actionlint runs shellcheck
without a .shellcheckrc, so the disable= and enable= of the repository's
.shellcheckrc are handed on to it, and a run: script is judged by the rules
lint-shell applies; disable=all leaves shellcheck out.

Both binaries are the ones of their GitHub releases, checked against their
digests and kept in tools/ of the ncmake cache.

$(call lint_help_common,lint-actions)
endef

define help_lint-agents
make lint-agents [ARGS="<options>"] [JSON=<file>]

Checks the tracked files written for coding agents, as the lint-agents workflow
of ncmake-workflows does, and fails where that workflow fails. The files are
AGENTS.md, AGENTS.override.md, CLAUDE.md, CLAUDE.local.md and GEMINI.md at
any depth; every Markdown file below .agents/ and .claude/; for GitHub Copilot
.github/copilot-instructions.md, .github/instructions/*.instructions.md,
.github/prompts/*.prompt.md and .github/agents/*.md; for Cursor
.cursor/rules/*.mdc and .cursorrules; for Windsurf .windsurf/rules/*.md and
.devin/rules/*.md at any depth and .windsurfrules; for Cline .clinerules, a
file or a folder of .md and .txt files, and .cline/rules/; for Kiro
.kiro/steering/*.md; and every skill: the directory of a SKILL.md with
everything below it. make lint-markdown leaves these files out. A repository
without them passes.

A skill is held against the Agent Skills specification,
agentskills.io/specification, and fails where its validator skills-ref validate
fails: a frontmatter that is missing, not closed or no YAML mapping, a name
that is missing, longer than 64 characters, not lowercase a-z, 0-9 and single
hyphens or not the name of its directory, a description that is missing or
longer than 1024 characters, a compatibility longer than 500. A field outside
the specification, a body over 500 lines, a reference that leads on to another
reference and a file of the skill that SKILL.md never names are [i].

A relative link in any of the files that leads to no file of the checkout is
[!]; a link that leaves the repository, as ../../wiki on GitHub, is not
checked. A skill kept in .agents/skills/<name>/ has a stub in
.claude/skills/<name>/SKILL.md for Claude Code, which finds project skills only
there: a stub whose frontmatter differs from the skill's is [!], a skill
without one [i].

markdownlint runs over the files with the rules that change what a reader
takes from the text: a heading that is none or skips a level, emphasis in
place of a heading, a broken table, link or code span, a fence without its
language, a $$ before a command. Each of its findings is [i]. The repository's
markdownlint configuration does not apply here.

It runs the $(call lint_npm_shown,$(lint_markdown_pkgs)) of make lint-markdown, from the same
directory of the ncmake cache, and reads YAML with the js-yaml that package
depends on. Each finding carries a kind in the JSON: spec, link, stub or
style.

$(call lint_help_common,lint-agents)
endef

define help_lint-containerfiles
make lint-containerfiles [ARGS="<options>"] [JSON=<file>]

Runs hadolint $(hadolint_version), with shellcheck over the RUN instructions built
in, over every tracked Containerfile and Dockerfile outside node_modules/ and
vendor/, as the lint-containerfiles workflow of ncmake-workflows does, and
fails where that workflow fails. hadolint reads the repository's configuration;
its failure-threshold decides what is [!], info unless it is set. A repository
without Containerfiles passes.

The binary is the one of hadolint's GitHub release, checked against its digest
and kept in tools/ of the ncmake cache.

$(call lint_help_common,lint-containerfiles)
endef

define help_lint-markdown
make lint-markdown [ARGS="<options>"] [JSON=<file>]

Runs $(call lint_npm_shown,$(lint_markdown_pkgs)) over every tracked Markdown file outside
node_modules/ and vendor/, as the lint-markdown workflow of ncmake-workflows
does, and fails where that workflow fails. The files for coding agents are left
to make lint-agents, which checks them by what an agent needs of them. A
markdownlint configuration of the
repository wins; without one the workflow's default applies: every rule except
line length, blank lines in a block quote, inline HTML, a first line that is no
heading, link fragments and table column style, and a heading may repeat under
another parent, as a changelog repeats its sections in every release. A
repository without Markdown passes.

The package comes from npm, checked against the integrity npm records, and is
kept in tools/ of the ncmake cache. A configuration of the repository can
import it or require it, with RUNTIME=bare as in the container; a package of
the checkout's own node_modules/ wins.

$(call lint_help_common,lint-markdown)
endef

define help_lint-php-syntax
make lint-php-syntax [PHP_VERSIONS="<versions>"] [ARGS="<options>"] [JSON=<file>]

Runs php -l over the tracked PHP files, once per PHP version, as the
lint-php-syntax workflow of ncmake-workflows does, and fails where that
workflow fails: on a parse or fatal error under any of the versions. A
dependency tree under vendor/ or node_modules/ is left out, as make php-compat
checks what of it ships, and so are a stubs/ directory, which only psalm or
phpstan reads, and a path with {{, the template of a generator. A warning or
deprecation php -l prints is [i]. The versions are, in this order, those of
PHP_VERSIONS, those of a .php-version file in the checkout, or the default; they
are separated by spaces, commas or semicolons, and only digits and dots make a
version. The default in an app is the PHP range its servers run on: the floor
the build resolves against and the newest PHP minor of the highest declared
server, both from the lib/versioncheck.php of the server, as php-compat checks
them. Outside an app it is $(lint_php_fallback). A repository without PHP files
passes. php -l runs without a memory limit, as only the parser runs.

Each version runs in a throwaway container of docker.io/library/php:<version>-cli-alpine;
with RUNTIME=bare the host's php<version> runs, or its php when that is the
version.
  make lint-php-syntax PHP_VERSIONS="8.1 8.5"   other versions

$(call lint_help_common,lint-php-syntax)
endef

define help_lint-shell
make lint-shell [ARGS="<options>"] [JSON=<file>]

Runs shellcheck $(shellcheck_version) with -x, which follows a sourced file, over
every tracked shell script, as the lint-shell workflow of ncmake-workflows does,
and fails where that workflow fails: on every finding shellcheck reports. A
shell script is a file named *.sh or *.bash, or one whose first line is a
shebang that names sh, bash, dash or ksh. shellcheck reads the repository's
.shellcheckrc. A repository without shell scripts passes.

Beside shellcheck it applies the rule unset-local, which fails as well: in a
script that runs set -u (set -euo pipefail, set -o nounset, ...), every name
local, declare or typeset declares gets a value, local x="" or local -a x=().
A name declared without one is unset, and every path that reads it before it
assigns it ends the script with "unbound variable"; shellcheck does not see
it. local -, declare -p, -f and -F declare nothing and are left alone. A
variable that is meant to stay unset, because the script asks for it with
$${x+x}, takes the directive on the line before, with the reason:
  # ncmake disable=unset-local -- the caller tells set from empty

The binary is the one of shellcheck's GitHub release, checked against its
digest and kept in tools/ of the ncmake cache.

$(call lint_help_common,lint-shell)
endef

define help_lint-version
make lint-version [ARGS="<options>"] [JSON=<file>]

Holds the version in appinfo/info.xml, which the App Store and the server
read, against version in package.json and composer.json and the root entries
version and packages[""].version of package-lock.json, where the file is
tracked and states one, and fails where the lint-version workflow of
ncmake-workflows fails: on every version that differs, compared as written,
and on a manifest that is not valid JSON. A version that differs is one
finding, which names every place that states it. make version bumps them all
in one step. A file that states no version is not checked, and a repository
without appinfo/info.xml passes.

$(call lint_help_common,lint-version)
endef

define help_lint-vue-imports
make lint-vue-imports [ARGS="<options>"] [JSON=<file>]

Finds every import of the root of @nextcloud/vue in the tracked Vue,
JavaScript and TypeScript files outside node_modules/ and vendor/, as the
lint-vue-imports workflow of ncmake-workflows does, and fails where that
workflow fails. The root loads the whole component library into the bundle;
an entry point such as @nextcloud/vue/components/NcButton loads one component.
A static or dynamic import, a re-export, a require and a vi.mock or jest.mock
of the root all count. A repository without such files passes.

$(call lint_help_common,lint-vue-imports)
endef

define help_lint-web
make lint-web [ARGS="<options>"] [JSON=<file>]

Runs ESLint over the JavaScript, Stylelint over the CSS and html-validate over
the HTML of a repository without a package.json, as the lint-web workflow of
ncmake-workflows does, and fails where that workflow fails: on an error of any
of them. The files are the tracked ones outside node_modules/ and vendor/,
without minified copies and without the output of a bundler: a JavaScript or
CSS file with a .map or .LICENSE.txt of its name beside it, or with
__webpack_require__ or a sourceMappingURL comment in it. A configuration of
the repository for a linter wins; without one the workflow's default applies:
ESLint's recommended rules with the browser globals, in an app
(appinfo/info.xml present) also the globals of the Nextcloud server as
@nextcloud/eslint-config declares them, the Node globals in test/ and tests/,
stylelint-config-standard, html-validate's recommended preset. A repository
with a package.json, or with its frontend in js/ and js/package.json there,
lints through its own scripts and passes here, as it passes the workflow.

The packages, $(call lint_npm_shown,$(lint_web_pkgs)), come from npm, checked against the integrity
npm records, and are kept in tools/ of the ncmake cache. A configuration of the
repository can import them, require them or extend them, with RUNTIME=bare as
in the container; a package of the checkout's own node_modules/ wins. Nothing
is written into the checkout.

$(call lint_help_common,lint-web)
endef

define help_lint-yaml
make lint-yaml [ARGS="<options>"] [JSON=<file>]

Runs yamllint $(yamllint_version) over every tracked YAML file, as the lint-yaml
workflow of ncmake-workflows does, and fails where that workflow fails. A
configuration of the repository wins; without one the workflow's default
applies: yamllint's default, with true and false as the only truthy values, keys
not checked for them, and neither line length nor document start. A repository
without YAML passes.

yamllint and the two packages it needs are the source distributions from PyPI,
checked against their digests and kept in tools/ of the ncmake cache; they run
on the Python of the analysers' container.

$(call lint_help_common,lint-yaml)
endef

define help_lint
make lint

Runs every lint target of this module, one after the other, each the way it
runs alone: $(lint_targets). A target that finds nothing to check passes. A
failed target does not stop the next one, and make lint fails when one failed.

ARGS, JSON= and SARIF= belong to a single target; make lint refuses them.
endef

define help_lint-applicable
make lint-applicable

Prints the lint targets that would find a tracked file to check, one per line,
out of $(lint_targets). Each analyser collects its files as it does for its
check, and no linter runs or is fetched.

Every target has a workflow of the same name in ncmake-workflows, and make
workflows-update installs the ones this prints that the repository lacks, see
make help-workflows-update. ARGS=--files to one target lists its files.
endef

help::
	@echo ""
	@echo "$(ch)Lint (developer module):$(c0)"
	@echo "  $(ct)lint$(c0)                 Every lint target below, as the lint workflows run them"
	@echo "  $(ct)lint-applicable$(c0)      The lint targets that would find a file to check"
	@echo "  $(ct)lint-actions$(c0)         actionlint over the workflows: are they valid"
	@echo "  $(ct)lint-actions-security$(c0) zizmor over the workflows: how they can be attacked"
	@echo "    $(cd)optional $(cv)SARIF=<file>$(cd), see $(cv)make help-lint-actions-security$(c0)"
	@echo "  $(ct)lint-agents$(c0)          skills, links and stubs of the files for coding agents"
	@echo "  $(ct)lint-containerfiles$(c0)  hadolint over the Containerfiles"
	@echo "  $(ct)lint-markdown$(c0)        markdownlint over the Markdown files"
	@echo "  $(ct)lint-php-syntax$(c0)      php -l over the PHP files, per PHP version"
	@echo "    $(cd)optional $(cv)PHP_VERSIONS=\"8.2 8.4\"$(cd), see $(cv)make help-lint-php-syntax$(c0)"
	@echo "  $(ct)lint-shell$(c0)           shellcheck and unset-local over the shell scripts"
	@echo "  $(ct)lint-version$(c0)         version files against appinfo/info.xml"
	@echo "  $(ct)lint-vue-imports$(c0)     imports of the @nextcloud/vue root"
	@echo "  $(ct)lint-web$(c0)             ESLint, Stylelint, html-validate without a package.json"
	@echo "  $(ct)lint-yaml$(c0)            yamllint over the YAML files"
	@echo "    $(cd)each takes $(cv)ARGS=\"<options>\" JSON=<file>$(cd), see $(cv)make help-<target>$(c0)"
