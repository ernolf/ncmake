# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# ncmake - the generic Makefile for Nextcloud app build, release and App Store management
#
# Everything is derived from the app itself (appinfo/info.xml, composer.json,
# package.json); there is nothing to configure for a standard app. The optional
# ncmake.mk (plain make syntax) overrides single variables where an app deviates
# from the conventions, e.g.:
#   keep_extra     = resources          # extra runtime paths to ship
#   php_build_cmd  = composer install --no-dev && php bin/generate.php
#   node_build_cmd =                    # empty = skip the npm build

# == Self-update ==
# this_ncmake is this very file: the per-machine cache when included via the
# bootstrap stub (NCMAKE set there), or the committed copy in the app repo.
# In stub mode the cache refreshes itself at most once per TTL via a conditional
# GET (ETag); offline or unchanged keeps the cache. A committed copy never
# modifies itself; use 'make self-update' explicitly.
this_ncmake    := $(abspath $(lastword $(MAKEFILE_LIST)))
ncmake_ref      = $(or $(NCMAKE_REF),main)
ncmake_raw      = https://raw.githubusercontent.com/ernolf/ncmake/$(ncmake_ref)
ncmake_url      = $(ncmake_raw)/core/Makefile
NCMAKE_TTL_MIN ?= 1440
ncmake_cache   := $(if $(NCMAKE),$(patsubst %/,%,$(dir $(NCMAKE))),$(if $(XDG_CACHE_HOME),$(XDG_CACHE_HOME),$(HOME)/.cache)/ncmake)
# Every network call runs through lib/retry.sh of the ncmake repo: it tries a call
# up to RETRY_MAX times, 1, 2 and 5 seconds apart and then RETRY_PAUSE seconds,
# and says itself which failures it tries again. It reads both from the environment, so they can be set there, on
# the command line or in ncmake.mk. The script is cached as retry.sh-<ref> beside
# this file and refreshed like it.
RETRY_MAX   ?= 30
RETRY_PAUSE ?= 10
export RETRY_MAX RETRY_PAUSE
ncmake_retry_path = $(ncmake_cache)/retry.sh-$(ncmake_ref)
# ncmake_curl_fn defines ncmake_curl, which runs curl through the script with
# --fail-offline, for a fetch while make reads its makefiles and for the refresh of
# a cached copy: both go on without the network, so an offline host must not wait.
# Where the script is missing, it is fetched first. A lookup or a connection that
# fails ends that at once, for the same offline host; after any other failure curl
# goes on with its own retry, as the bootstrap does: up to RETRY_MAX tries within
# RETRY_MAX_TIME seconds (600 unless set), since without the script every call of
# the run would have a single try. Where it cannot be had, curl runs once. The
# variables are passed by hand, since before make 4.4 a $(shell) does not get what
# make exports.
ncmake_curl_fn = ncmake_retry_get() { [ ! -s "$(ncmake_retry_path)" ] || return 0; mkdir -p "$(ncmake_cache)"; set -- "$(ncmake_raw)/lib/retry.sh" -o "$(ncmake_retry_path).new"; curl -fsL "$$@" || case $$? in 5|6|7) ;; *) curl -fsSL --retry $$(($(RETRY_MAX) - 1)) --retry-max-time $(or $(RETRY_MAX_TIME),600) "$$@" ;; esac; if [ -s "$(ncmake_retry_path).new" ]; then mv "$(ncmake_retry_path).new" "$(ncmake_retry_path)"; else rm -f "$(ncmake_retry_path).new"; return 1; fi; }; ncmake_curl() { if ncmake_retry_get; then RETRY_MAX="$(RETRY_MAX)" RETRY_PAUSE="$(RETRY_PAUSE)" sh "$(ncmake_retry_path)" --fail-offline curl "$$@"; else curl "$$@"; fi; };
# A recipe puts $(retry) in front of a call, or $(retry_offline) for one that goes
# on without the network. The script is fetched or refreshed where a recipe uses it,
# as the analyser libraries are, so no other target pays for it; where it cannot be
# had, the prefix is empty and the call runs once.
ncmake_retry_sh = $(shell $(ncmake_fetch_fn) ncmake_retry_get && ncmake_fetch "$(ncmake_retry_path)" "$(ncmake_raw)/lib/retry.sh"; test -s "$(ncmake_retry_path)" && echo "$(ncmake_retry_path)")
retry           = $(if $(ncmake_retry_sh),sh "$(ncmake_retry_path)")
retry_offline   = $(if $(ncmake_retry_sh),sh "$(ncmake_retry_path)" --fail-offline)
# retry_fn defines the shell function ncmake_retry, the same prefix for shell code
# that make exports, such as branch_flow: make expands an exported variable for
# every recipe it runs, where $(retry) would look for the script each time.
retry_fn        = ncmake_retry() { ( $(ncmake_fetch_fn) ncmake_retry_get && ncmake_fetch "$(ncmake_retry_path)" "$(ncmake_raw)/lib/retry.sh" ); if [ -s "$(ncmake_retry_path)" ]; then sh "$(ncmake_retry_path)" "$$@"; else "$$@"; fi; }
# net_create <check> <command...> is for a call that creates something on GitHub.
# A lost answer can hide a call that went through, so before each further try the
# shell command <check> runs; when it prints the object, that is the result and
# nothing is created twice. The check is a command of the recipe's shell, which
# retry.sh cannot run, so net_create counts the tries itself, on the same terms; a
# check that fails counts as a failed try. A recipe defines it with $(net_create);
# before the first use.
net_create      = net_create() { _nc_check=$$1; shift; _nc_n=1; "$$@" && return 0; _nc_rc=$$?; while [ $$_nc_n -lt $$RETRY_MAX ]; do case $$_nc_n in 1) _nc_p=1 ;; 2) _nc_p=2 ;; 3) _nc_p=5 ;; *) _nc_p=$$RETRY_PAUSE ;; esac; [ $$_nc_p -le $$RETRY_PAUSE ] || _nc_p=$$RETRY_PAUSE; _nc_u=seconds; [ $$_nc_p -ne 1 ] || _nc_u=second; _nc_n=$$((_nc_n + 1)); echo "WARNING: $$1 $$2 $$3 failed (exit $$_nc_rc); checking in $$_nc_p $$_nc_u whether it went through, then try $$_nc_n of $$RETRY_MAX." >&2; sleep $$_nc_p; if _nc_found=$$(eval "$$_nc_check"); then if [ -n "$$_nc_found" ]; then printf '%s\n' "$$_nc_found"; return 0; fi; "$$@" && return 0; _nc_rc=$$?; else _nc_rc=$$?; fi; done; echo "ERROR: $$1 $$2 $$3 failed $$_nc_n times (exit $$_nc_rc)." >&2; return $$_nc_rc; }
ifneq ($(NCMAKE),)
  ifneq ($(shell find "$(NCMAKE)" -mmin +$(NCMAKE_TTL_MIN) 2>/dev/null),)
    $(shell $(ncmake_curl_fn) ncmake_curl -fsL --etag-compare "$(NCMAKE).etag" --etag-save "$(NCMAKE).etag" "$(ncmake_url)" -o "$(NCMAKE).new"; \
      if [ -s "$(NCMAKE).new" ]; then mv "$(NCMAKE).new" "$(NCMAKE)"; else rm -f "$(NCMAKE).new"; fi; touch "$(NCMAKE)")
  endif
endif

# == Developer modules ==
# Optional target packs live in the ncmake repo under mk/ and are fetched into
# the per-machine cache via 'make dev-init' - a user who only builds and
# installs an app never sees their targets. Cached next to the core Makefile
# and refreshed with the same TTL mechanism; included at the END of this file
# so module help:: sections print after the core help.
# A module that is not newer than this file is refreshed as well: a new core no
# longer defines what an older module may still call, and every check of the core
# touches it. A failed refresh leaves such a module untouched, so the next run
# tries again; one that has only outlived the TTL waits for the next.
ncmake_modules := $(wildcard $(ncmake_cache)/*.mk-$(ncmake_ref))
ifneq ($(ncmake_modules),)
  ifneq ($(shell find $(ncmake_modules) \( -mmin +$(NCMAKE_TTL_MIN) -o ! -newer "$(this_ncmake)" \) 2>/dev/null),)
    $(shell $(ncmake_curl_fn) for f in $(ncmake_modules); do \
        m=$$(basename "$$f"); m=$${m%-$(ncmake_ref)}; \
        if ncmake_curl -fsL --etag-compare "$$f.etag" --etag-save "$$f.etag" "$(ncmake_raw)/mk/$$m" -o "$$f.new"; then \
          if [ -s "$$f.new" ]; then mv "$$f.new" "$$f"; else rm -f "$$f.new"; fi; touch "$$f"; \
        else rm -f "$$f.new"; test -n "$$(find "$$f" ! -newer "$(this_ncmake)")" || touch "$$f"; fi; done)
  endif
endif

-include ncmake.mk

# App id and version come from appinfo/info.xml - the checkout directory name is
# NOT the app id (they often differ), so it is never used for anything.
# $(call info_xml,<path below info>,<attribute or empty>,<pattern>) reads one value.
# xmllint is preferred but not always present (e.g. minimal CI runners); python3's
# ElementTree, which ncmake needs anyway, stands in for it. Both parse the XML, so an
# <id> inside a comment is never taken for the real one, as it was by a plain grep.
# Only a value that matches the pattern as a whole comes back: nothing read from
# info.xml can carry shell syntax into a recipe.
info_xml      = $(shell { xmllint --xpath 'string(/info/$(1)$(if $(2),/@$(2)))' appinfo/info.xml 2>/dev/null || python3 -c 'import sys, xml.etree.ElementTree as E; e = E.parse("appinfo/info.xml").getroot().find(sys.argv[1]); v = None if e is None else (e.get(sys.argv[2]) if len(sys.argv) > 2 else e.text); print((v or "").strip())' $(1) $(2) 2>/dev/null; } | grep -xE '$(3)')
app_id        = $(call info_xml,id,,[a-z][a-z0-9_]*[a-z0-9])
version       = $(call info_xml,version,,[0-9A-Za-z.+-]+)
dist_dir      = $(CURDIR)/build/artifacts/dist
stage_dir     = $(CURDIR)/build/stage
cache_dir     = $(CURDIR)/build/cache
tarball       = $(dist_dir)/$(app_id)-$(version).tar.gz
# owner/repo from the origin remote (ssh or https) - the changelog link reference
# and the appstore module derive their URLs from it.
gh_slug       = $(shell git remote get-url origin 2>/dev/null | sed -E 's#^git@github.com:##; s#^https://github.com/##; s#\.git$$##')
# The directory below which skill-install puts the skills for AI coding assistants:
# each skill into .agents/skills/<name>/, where Codex, Copilot and Gemini CLI read it,
# and a stub into .claude/skills/<name>/, because Claude Code reads no other place.
# The home directory serves every repository of the user; "." scopes the skills to
# this one.
skill_root   ?= $(HOME)
# == Help palette ==
# Real ESC bytes (not the literal \033 string) so plain `echo` in the recipes
# passes them straight through. Colors are on when writing to a terminal and
# off otherwise (piped/redirected output stays clean) or when NO_COLOR is set
# (https://no-color.org). MAKE_TERMOUT is empty when stdout is not a terminal;
# on make < 4.1 it is undefined, so colors default on there.
ncmake_tty := $(if $(filter undefined,$(origin MAKE_TERMOUT)),1,$(MAKE_TERMOUT))
ifeq ($(strip $(NO_COLOR)),)
  ifneq ($(strip $(ncmake_tty)),)
    ESC := $(shell printf '\033')
    c0  := $(ESC)[0m
    ch  := $(ESC)[1;36m
    ct  := $(ESC)[32m
    cd  := $(ESC)[2m
    cv  := $(ESC)[33m
    cm  := $(ESC)[35m
    cok := $(ESC)[32m
    cno := $(ESC)[31m
  endif
endif

# == Shipped file set (keep model) ==
# The runtime file set is an allowlist, not an exclude list: ship these paths when
# they exist, nothing else. A forgotten exclude can never leak into the tarball,
# and a missing runtime directory fails loudly. keep_extra (ncmake.mk) extends it.
# composer/ holds the autoloader the server loads in place of its PSR-4 fallback
# for lib/ (see need_composer).
keep_dirs     = appinfo lib l10n templates img css js vendor composer LICENSES
# CHANGELOG.<code>.md is a translated changelog, which the App Store reads next to
# CHANGELOG.md; make changelog-lint names a file whose code it does not know.
keep_files    = CHANGELOG.md CHANGELOG.*.md AUTHORS AUTHORS.md REUSE.toml COPYING COPYING.md LICENSE LICENSE.md
# A kept file takes its REUSE sidecar <file>.license along, so the tarball states
# the license of every file it carries.
keep_existing = $(wildcard $(keep_dirs) $(keep_files) $(keep_extra) $(addsuffix .license,$(keep_files) $(keep_extra)))
# Optional excludes WITHIN the shipped set come from .nextcloudignore (the
# ecosystem convention; rsync exclude syntax: anchored /path, dir/, wildcards).
# js/node_modules is where a frontend in js/ installs its dependencies (see
# node_root); the build bundles from it, and the server never loads it.
stage_excludes = --exclude=/js/node_modules/ $(if $(wildcard .nextcloudignore),--exclude-from=.nextcloudignore)

# == Build heuristics ==
# composer runs when composer.json declares real runtime requirements (anything
# besides php/ext-* and bamarni/composer-bin-plugin, a composer plugin that
# installs tools into vendor-bin/ and nothing the app loads); npm runs when
# package.json has a build script. Both are overridable in ncmake.mk (set to
# empty to skip).
# composer runs as well when the app has composer/autoload.php: the server loads
# it instead of its PSR-4 fallback for lib/, and it requires vendor/autoload.php,
# which only the composer step writes, even for an app that requires nothing.
# Without composer.json there is nothing composer could install; such an app
# commits vendor/, which already is the build output.
# So does a PHP file of the shipped set that requires vendor/autoload.php by a
# fixed path: without vendor/ the server stops at that require.
# composer_vendor_require names the first such file, which make build prints.
composer_requires      = $(shell python3 -c 'import json;d=json.load(open("composer.json"));print(1 if [k for k in d.get("require",{}) if k not in ("php","bamarni/composer-bin-plugin") and not k.startswith("ext-")] else "")' 2>/dev/null)
composer_vendor_require = $(firstword $(shell grep -rlsE --include='*.php' "(require|include)(_once)?[^;]*['\"]/?(\.\./)*vendor/autoload\.php['\"]" $(filter-out vendor composer,$(keep_existing)) 2>/dev/null))
need_composer = $(if $(wildcard composer.json),$(if $(or $(wildcard composer/autoload.php),$(composer_requires),$(composer_vendor_require)),1))
# The frontend sits at the root of the app; an app without a package.json there
# may keep it in js/, beside what its build writes. node_root is the directory
# npm runs in, node_cd the cd into it, and every file the npm step reads, the
# lock files and engines included, is the one in node_root.
node_root     = $(if $(wildcard package.json),.,$(if $(wildcard js/package.json),js,.))
node_cd       = $(if $(filter js,$(node_root)),cd js && )
need_npm      = $(shell python3 -c 'import json;d=json.load(open("$(node_root)/package.json"));print(1 if "build" in d.get("scripts",{}) else "")' 2>/dev/null)
# .gitignore classifies the outputs: an ignored js/ or vendor/ is a build
# artifact that must be built before shipping; a committed one (apps that ship
# built js/ in git) makes a fresh checkout dist-ready. git check-ignore applies
# the full .gitignore semantics.
# The trailing slash matters: it makes directory-only patterns like "/js/" match
# even while the directory does not exist yet (fresh checkout before the build).
js_ignored     = $(shell git check-ignore -q js/ 2>/dev/null && echo 1)
vendor_ignored = $(shell git check-ignore -q vendor/ 2>/dev/null && echo 1)
# A frontend in js/ keeps its sources there, so js/ itself is committed and its
# build output is whatever an ignore rule for js/ names besides node_modules: a
# line of .gitignore under js/, or one of js/.gitignore.
js_out_ignored = $(if $(filter js,$(node_root)),$(shell { sed -n 's|^/\{0,1\}js/||p' .gitignore 2>/dev/null; cat js/.gitignore 2>/dev/null; } | grep -v '^[[:space:]]*\(#\|$$\)' | grep -vq '^/\{0,1\}node_modules/\{0,1\}$$' && echo 1))
# The app's own post-install-cmd runs with the install: it is where an app moves
# dependencies into a prefixed namespace under lib/Vendor.
php_build_default = $(if $(need_composer),composer install --no-dev --prefer-dist --no-progress)
php_build_cmd  ?= $(php_build_default)
# An app may keep that step in a script of its own that no install event runs,
# for its release tooling to call. After the default install, composer_scope_tool
# names such a script, and the build runs it; a php_build_cmd of ncmake.mk is left
# as it is.
php_build_scope = $(if $(subst x$(php_build_default)x,,x$(php_build_cmd)x),,1)
scope_dirs     = $(filter-out vendor composer,$(keep_dirs) $(keep_extra))
# Composer resolves against every extension the build runtime loads, so a locked
# package that conflicts with one the image carries but nothing requires (as
# symfony/cache does with ext-redis < 6.1) would fail the build. The extensions
# that neither composer.json nor a locked package requires are ignored instead.
# The reverse case stops it as well: a required extension the image lacks (the CI
# images ship neither bcmath nor soap). Installing the dependencies does not load
# it, the server that runs the app does, so it is ignored too, and named.
php_ignored_ext = php -r "\$$r = []; foreach ([\"composer.json\", \"composer.lock\"] as \$$f) { \$$j = json_decode((string) @file_get_contents(\$$f), true) ?: []; \$$r += \$$j[\"platform\"] ?? []; foreach (array_merge([\$$j], \$$j[\"packages\"] ?? [], \$$j[\"packages-dev\"] ?? []) as \$$p) { \$$r += \$$p[\"require\"] ?? []; } } \$$r = array_change_key_case(\$$r); \$$l = []; foreach (get_loaded_extensions() as \$$e) { \$$l[\"ext-\" . str_replace(\" \", \"-\", strtolower(\$$e))] = true; } \$$m = array_values(array_filter(array_keys(array_diff_key(\$$r, \$$l)), fn(\$$n) => strncmp(\$$n, \"ext-\", 4) === 0)); if (\$$m) { fwrite(STDERR, \"composer: ignoring \" . implode(\", \", \$$m) . \" - required, but missing from the build image\" . PHP_EOL); } echo implode(\",\", array_merge(array_keys(array_diff_key(\$$l, \$$r)), \$$m));"
# The lock file names the package manager, and installing from it is what makes
# the frontend build reproducible; npm-shrinkwrap.json wins over package-lock.json,
# as in npm. Without a lock file the dependencies are resolved anew: the build
# still runs, with npm install, and says that it is not reproducible.
# yarn.lock tells the two yarn lines apart: Yarn 2 and later write a __metadata
# block and take --immutable, Yarn 1 writes "yarn lockfile v1" and takes
# --frozen-lockfile.
node_lock      = $(notdir $(firstword $(wildcard $(addprefix $(node_root)/,npm-shrinkwrap.json package-lock.json pnpm-lock.yaml yarn.lock))))
node_pm        = $(if $(filter pnpm-lock.yaml,$(node_lock)),pnpm,$(if $(filter yarn.lock,$(node_lock)),yarn,npm))
yarn_berry     = $(if $(filter yarn,$(node_pm)),$(shell grep -q '^__metadata:' $(node_root)/yarn.lock 2>/dev/null && echo 1))
yarn_frozen    = $(if $(yarn_berry),--immutable,--frozen-lockfile)
node_install   = $(if $(filter pnpm,$(node_pm)),pnpm install --frozen-lockfile,$(if $(filter yarn,$(node_pm)),yarn install $(yarn_frozen),$(if $(node_lock),npm ci,npm install)))
node_build_cmd ?= $(if $(need_npm),$(node_cd)$(node_install) && $(node_pm) run build)
# engines.npm in package.json names the npm the app builds with, as engines.node
# names its Node line. Each Node release ships one npm; where that one is outside
# the range, the newest npm release in the range whose own engines.node admits the
# Node of the build is installed below node_pm_prefix and goes first on PATH. The
# pick is made with the semver of the shipped npm, because npm 6 installs the
# newest release in a range whatever Node it needs. Where no release fits or the
# install fails, the shipped npm runs and the build says so.
node_npm_range = $(if $(wildcard $(node_root)/package.json),$(shell python3 -c 'import json,re; e=json.load(open("$(node_root)/package.json", encoding="utf-8")).get("engines"); r=e.get("npm") if isinstance(e,dict) else None; print(r.strip() if isinstance(r,str) and re.fullmatch(r"[0-9A-Za-z.<>=^~|*+ -]+",r.strip()) else "")' 2>/dev/null))
node_npm_setup = $(if $(node_npm_range),$(node_npm_pick))
node_npm_pick  = r="$(node_npm_range)" s=$$(npm root -g)/npm/node_modules/semver h=$$(npm --version); \
	node -e "process.exit(require(process.argv[1]).satisfies(process.argv[2],process.argv[3])?0:1)" "$$s" "$$h" "$$r" \
	|| { v=$$(npm view "npm@$$r" version engines.node --json 2>/dev/null | node -e "const s=require(process.argv[1]);console.log([].concat(JSON.parse(String(require(\`fs\`).readFileSync(0)).trim()||\`[]\`)).filter(m=>!m[\`engines.node\`]||s.satisfies(process.version,m[\`engines.node\`])).map(m=>m.version).sort(s.rcompare)[0]||\`\`)" "$$s"); \
	if [ -z "$$v" ]; then echo "npm: no npm release that engines.npm $$r in package.json allows runs on Node $$(node --version) - running npm $$h, which it ships" >&2; \
	elif npm install --global --prefix $(node_pm_prefix)/npm "npm@$$v" >/dev/null; then export PATH=$(node_pm_prefix)/npm/bin:$$PATH; echo "npm: engines.npm $$r in package.json - running npm $$v, Node $$(node --version) ships npm $$h" >&2; \
	else echo "npm: npm $$v, which engines.npm $$r in package.json asks for, could not be installed - running npm $$h" >&2; fi; };
# pnpm and yarn come through corepack, in the version the packageManager field of
# package.json names. Node 25 and later no longer ship corepack, so there it is
# installed from npm first. The shims go to a directory on PATH, where a script
# that calls pnpm or yarn itself finds them too; corepack enable does not create
# that directory, and where the image ships corepack nothing else does. AUTO_PIN=0
# keeps corepack from writing a packageManager field into the app's package.json.
# Yarn 2 and later read YARN_CACHE_FOLDER, the Yarn 1 cache of node_cache_opts, as
# their cacheFolder: Yarn 2 and 3 would move the project cache out of the checkout
# and point .pnp.cjs there. For them it is unset; they download to the global
# folder.
node_pm_prefix = /tmp/.node-pm
node_pm_setup  = $(if $(filter pnpm yarn,$(node_pm)),export PATH=$(node_pm_prefix)/bin:$$PATH COREPACK_ENABLE_AUTO_PIN=0 COREPACK_ENABLE_DOWNLOAD_PROMPT=0; $(if $(yarn_berry),unset YARN_CACHE_FOLDER; )mkdir -p $(node_pm_prefix)/bin && { command -v corepack >/dev/null || npm install --global --prefix $(node_pm_prefix) corepack; } && corepack enable --install-directory $(node_pm_prefix)/bin $(node_pm) && )

# == Container runtime (used by 'make version' and 'make build') ==
# composer/npm run in throwaway containers, so the host needs no PHP/Node toolchain.
# The runtime is auto-detected
# (podman preferred, then docker); if neither is installed, the container targets abort with
# a hint to install podman. Override on the command line, e.g. 'make build RUNTIME=docker':
#   podman           podman (rootless by design)
#   docker           standard rootful docker (maps your uid to avoid root-owned files)
#   docker-rootless  rootless docker
#   bare             no container; composer and npm must be on PATH
have_podman := $(shell command -v podman 2>/dev/null)
have_docker := $(shell command -v docker 2>/dev/null)
ifneq ($(have_podman),)
  default_runtime := podman
else ifneq ($(have_docker),)
  default_runtime := docker
else
  default_runtime := none
endif
RUNTIME     ?= $(default_runtime)
no_runtime   = sh -c 'echo >&2; echo "ERROR: no container runtime found (podman/docker). Install podman: apt-get install podman, or use RUNTIME=bare to build on the host." >&2; echo >&2; exit 1'
# Two PHP images, picked per task:
#   php_image      - the PHP floor (php_min) with the extensions a Nextcloud server offers
#                    and Composer, published by ncmake-images for every PHP minor a
#                    Nextcloud server supports, see php_containerfile. 'make build'
#                    uses it so dependencies resolve against the support floor, which
#                    is what package-correct output needs. 'make php-compat' runs it
#                    for other minors too, through php_version.
#   analysis_image - the same image at the ceiling of Nextcloud master, the newest PHP
#                    minor a server runs on. Everything interactive (composer, psalm) runs
#                    here, where a current runtime matters - psalm needs a recent patch -
#                    while the analysed PHP level stays pinned through psalm.xml. The
#                    coding style is the exception: 'make cs' runs on php_image, as PHP CS
#                    Fixer refuses a PHP minor newer than the syntax it knows. The
#                    official composer image is no such runtime: it moves to a PHP before
#                    Nextcloud supports it, and its PHP 8.6 came without mbstring.
#   composer_image - the official composer image, only the source of the Composer binary
#                    of a php_image built on the host.
# The Node line comes from package.json's engines.node, see node_major, and runs in
# node_tool_image.
# What changes over time and can be read from a source, the majors of
# nextcloud/server with the PHP and the extensions each needs, the Node.js release
# schedule, what the App Store accepts, the globals of @nextcloud/eslint-config,
# the self-hosted runners of Nextcloud and the releases of the tools the developer
# modules fetch, is data of the ncmake repo: data/<name>.json, which a workflow
# there regenerates from the sources the file names. No run reads those sources itself. A file is fetched into
# data/ of the analyser library directory, where the analysers read it too, when a
# value of it is first needed, and refreshed on the same TTL and ETag terms as this
# file. ncmake_fetch_fn defines the shell function that fetches one file, here and
# for the analyser libraries. Offline before the first fetch, a value is empty.
ncmake_fetch_fn = $(ncmake_curl_fn) ncmake_fetch() { t=$$1 u=$$2; mkdir -p "$${t%/*}"; if [ ! -s "$$t" ]; then ncmake_curl -fsL "$$u" -o "$$t"; test -s "$$t" || rm -f "$$t"; elif [ -n "$$(find "$$t" -mmin +$(NCMAKE_TTL_MIN) 2>/dev/null)" ]; then ncmake_curl -fsL --etag-compare "$$t.etag" --etag-save "$$t.etag" "$$u" -o "$$t.new"; if [ -s "$$t.new" ]; then mv "$$t.new" "$$t"; else rm -f "$$t.new"; fi; touch "$$t"; fi; };
# $(call ncmake_data_file,<name>) fetches data/<name>.json where needed and names
# the cached file. $(call ncmake_data,<name>,<keys>) is the value the keys lead to
# below "values", one key per word: a list comes back as words, anything missing
# as nothing.
ncmake_data_file = $(shell $(ncmake_fetch_fn) ncmake_fetch "$(ncmake_lib_dir)/data/$(1).json" "$(ncmake_raw)/data/$(1).json"; echo "$(ncmake_lib_dir)/data/$(1).json")
ncmake_data      = $(shell python3 -c 'import functools,json,sys; v=functools.reduce(lambda v,k: v.get(k) if isinstance(v,dict) else None, sys.argv[2:], json.load(open(sys.argv[1], encoding="utf-8"))["values"]); print(" ".join(map(str,v)) if isinstance(v,list) else "" if v is None or isinstance(v,dict) else v)' "$(call ncmake_data_file,$(1))" $(2) 2>/dev/null)
# An info.xml without <php> still has a PHP floor: the one its oldest declared server
# refuses to run below. Each server states it in its own lib/versioncheck.php, of
# its stable branch, or of master for the major in development, and
# data/nextcloud-server.json holds what each says. A major the file does not name,
# one that does not exist yet, goes by master.
nc_master     = $(call ncmake_data,nextcloud-server,master)
nc_php        = $(or $(call ncmake_data,nextcloud-server,php $(1) $(2)),$(call ncmake_data,nextcloud-server,php $(nc_master) $(2)))
php_declared  = $(call info_xml,dependencies/php,min-version,[0-9.]+)
nc_min        = $(firstword $(subst ., ,$(call info_xml,dependencies/nextcloud,min-version,[0-9.]+)))
nc_php_floor  = $(call nc_php,$(1),min)
# The PHP images are tagged by major and minor, so a declared "8" means 8.0 and a
# patch level is dropped.
php_major_minor = $(if $(1),$(word 1,$(subst ., ,$(1))).$(or $(word 2,$(subst ., ,$(1))),0))
php_app       = $(or $(call php_major_minor,$(php_declared)),$(call nc_php_floor,$(nc_min)))
# The floor never drops below the one of the newest end-of-life Nextcloud major,
# whatever the app declares: an app in the App Store supports current servers, none
# of which runs on an older PHP. That major is the newest under "EOL Versions" in
# the server's Maintenance and Release Schedule, as data/nextcloud-server.json holds it.
nc_eol        = $(call ncmake_data,nextcloud-server,eol)
php_eol_floor = $(call nc_php_floor,$(nc_eol))
php_min       = $(or $(lastword $(shell printf '%s\n' $(php_app) $(php_eol_floor) | sort -V)),$(error No PHP floor: neither appinfo/info.xml nor $(ncmake_raw)/data/nextcloud-server.json gave one - network?))
# The ceiling is the newest PHP minor the highest declared server runs on, from the
# same file: it refuses PHP_VERSION_ID >= N, so the ceiling is the minor below N. A
# max-version without a stable branch, a major in development or one that does not
# exist, goes by master. <php max-version> can only raise it.
nc_max          = $(firstword $(subst ., ,$(call info_xml,dependencies/nextcloud,max-version,[0-9.]+)))
nc_php_ceiling  = $(call nc_php,$(1),max)
php_declared_max = $(call php_major_minor,$(call info_xml,dependencies/php,max-version,[0-9.]+))
php_server_max  = $(call nc_php_ceiling,$(nc_max))
# The PHP minor of the build images. make php-compat sets it per run, for each minor
# it checks.
php_version     = $(php_min)
# The build Node is the newest LTS line that engines.node allows and that is not
# end of life by the Node.js release schedule: an open range such as >=18 is a
# floor, not the version to build on. When no LTS line fits, the newest current
# line that does; when only end-of-life lines fit, the newest of them, with a
# warning. A line the schedule lists before its start date has no image yet and
# counts in none of these. Without engines.node it is the newest LTS line. The
# schedule is data/node-schedule.json; offline before its first fetch the pick is
# empty, and node_line builds on the newest LTS line.
node_pick   = $(if $(wildcard $(node_root)/package.json),$(shell python3 -c 'import json,re,sys,datetime; r=re.sub(r"([<>=^~]+)\s+",r"\1",re.sub(r"(\S+)\s+-\s+(\S+)",r">=\1 <=\2",str(json.load(open("$(node_root)/package.json")).get("engines",{}).get("node","")).strip())); s=json.load(open(sys.argv[1], encoding="utf-8"))["values"]; t=datetime.date.today().isoformat(); I=(1e9,0,0); P=lambda x:[int(n) for n in re.match(r"[v=]*([0-9.]*)",x).group(1).split(".") if n][:3]; pad=lambda p:tuple((p+[0,0,0])[:3]); up=lambda p:pad(p[:-1]+[p[-1]+1]) if p else I; C=lambda o,p:{"^":(pad(p),up(p[:1])),"~":(pad(p),up(p[:2])),">=":(pad(p),I),">":(up(p),I),"<":((0,0,0),pad(p)),"<=":((0,0,0),up(p))}.get(o,(pad(p),up(p))); ok=lambda M:any(all(max(lo,(M,0,0))<min(hi,(M+1,0,0)) for lo,hi in (C(m.group(1),P(m.group(2))) for m in (re.match(r"([<>]=?|[\^~]?)(.*)",c) for c in a.split()))) for a in r.split("||")); M=sorted((int(k) for k in s if s[k].get("start","")<=t),reverse=True); live=lambda m:s[str(m)].get("end","")>t; lts=lambda m:s[str(m)].get("lts","9")<=t; c=[m for m in M if ok(m) and live(m) and lts(m)] or [m for m in M if ok(m) and live(m)]; x=c[:1] or [m for m in M if ok(m)][:1]; print(" ".join([str(x[0])]+([] if c else ["eol"])) if r and x else "")' "$(call ncmake_data_file,node-schedule)" 2>/dev/null))
node_major  = $(call node_major_of,$(node_pick))
node_major_of = $(if $(filter eol,$(1)),$(warning engines.node in package.json allows only end-of-life Node lines - building on Node $(firstword $(1))))$(firstword $(1))
php_base_image ?= docker.io/library/php:$(php_version)-cli-alpine
# php_image_repo is the repository ncmake-images publishes the PHP images under.
php_image_repo  = ghcr.io/ernolf/ncmake-php
php_image      ?= $(php_image_repo):$(php_version)
analysis_image ?= $(php_image_repo):$(call nc_php_ceiling,$(nc_master))
composer_image ?= docker.io/library/composer:2
# One image runs Node for every line: node_tool_image, Debian slim with git, the CA
# certificates, the compiler node-gyp builds a native module with, the archive and
# download tools an install script finds in the official Node images, and Yarn 1,
# which they carry for a build script that calls yarn without a yarn.lock,
# published by the ncmake-images repository for amd64 and arm64. The
# line itself is the official build from nodejs.org, fetched by node_fetch and
# mounted read-only at /usr/local, where the Node images keep node, npm and
# corepack too. A host so keeps one image and one directory per line instead of an
# image per line. When no source serves node_tool_image, its runs fall back to
# node_tool_fallback, the image the official Node images build on, which carries the
# same tools but Yarn 1. A node_image or lib_node_image set in ncmake.mk runs as it
# is, on its own Node.
node_tool_image    ?= ghcr.io/ernolf/ncmake-node:latest
node_tool_fallback  = docker.io/library/buildpack-deps:trixie
node_image         ?= $(node_tool_image)
node_line           = $(or $(node_major),lts)
# The ncmake analysers run on the newest LTS line, whatever Node the app declares; the
# one that builds the app takes the app's line besides (see ncmake_lib_run).
lib_node_image     ?= $(node_tool_image)
reuse_image    ?= docker.io/fsfe/reuse:latest
# PHP picks the image per task: max (default) runs on analysis_image, the newest tooled
# runtime, right for dev tools and psalm; min runs on php_image, the support floor, for
# package-correct dependency resolution. 'make build' sets PHP=min itself; add PHP=min to
# any command to resolve against the floor instead.
PHP ?= max
active_php_image = $(if $(filter min,$(PHP)),$(php_image),$(analysis_image))

# An app below the top of its git work tree, as apps/<id> of a monorepo, is mounted
# with that top at /app and the container starts in its directory, app_path: the
# .git above the app would lie outside a mount of the app alone, and the analysers
# that read the tracked files or the history need it.
app_top   := $(shell git -C "$(CURDIR)" rev-parse --show-toplevel 2>/dev/null)
app_rel   := $(if $(app_top),$(patsubst $(app_top)/%,%,$(filter $(app_top)/%,$(CURDIR))))
app_path   = /app$(if $(app_rel),/$(app_rel))
app_mount  = -v "$(if $(app_rel),$(app_top),$(CURDIR))":/app -w $(app_path)

# container_try stands in front of each container run, and of the shell of
# RUNTIME=bare. It is empty; the build sets it to retry.sh with --when (see build).
container_try =

# Some GitHub-hosted runners answer api.github.com with 127.0.0.2, a proxy that
# listens on the host (actions/runner-images#15583). Rootless podman and docker
# hand that answer to the container, where the address is the container itself,
# and every connection is refused. Where the host resolves the name to a loopback
# address, container_dns names the first name server of the host that is none, as
# those runners configure for rootful docker. It is empty anywhere else, and asked
# once per make. A container that joins the network of another cannot take the
# option; it has the resolver of the one it joins.
container_dns = $(eval container_dns := $$(container_dns_find))$(container_dns)
container_dns_find = $(shell set -- $$(getent ahostsv4 api.github.com 2>/dev/null); \
	case "$$1" in (127.*) ;; (*) exit 0 ;; esac; \
	dns=$$(cat /etc/resolv.conf /run/systemd/resolve/resolv.conf 2>/dev/null | awk '$$1 == "nameserver" && $$2 ~ /^[0-9.]+$$/ && $$2 !~ /^127[.]/ { print $$2; exit }'); \
	if [ -n "$$dns" ]; then echo "==> api.github.com is $$1 on this host, which no container reaches; containers ask the name server $$dns" >&2; echo "--dns=$$dns"; \
	else echo "WARNING: api.github.com is $$1 on this host, which no container reaches, and the host names no other name server" >&2; fi)

ifeq ($(RUNTIME),bare)
  php_run   = $(container_try) sh -lc
  node_run  = $(container_try) sh -lc
  reuse_run = reuse
else ifeq ($(RUNTIME),none)
  php_run   = $(no_runtime)
  node_run  = $(no_runtime)
  reuse_run = $(no_runtime)
else ifeq ($(RUNTIME),podman)
  container_cli = podman
  container     = $(container_try) podman run --rm --label ncmake $(container_dns) $(app_mount)
else ifeq ($(RUNTIME),docker-rootless)
  container_cli = docker
  container     = $(container_try) docker run --rm --label ncmake $(container_dns) $(app_mount)
else ifeq ($(RUNTIME),docker)
  container_cli  = docker
  container_user = $(shell id -u):$(shell id -g)
  container_root = $(container_try) docker run --rm --label ncmake $(app_mount)
  container      = $(container_root) --user $(container_user)
else
  $(error Unknown RUNTIME '$(RUNTIME)'. Use: podman | docker | docker-rootless | bare)
endif

# == Container images ==
# podman and docker run an image as it lies once it is on the host, so a moving tag
# such as :latest or node:lts would stay at the day of its first pull. Before a
# container starts, image_prep pulls its image again when the last check is older
# than IMAGE_CHECK_MIN minutes, and removes the image that pull superseded at once:
# it has lost its tag and would otherwise stay on the host for good. rmi without -f
# leaves an image that a container still uses or another tag still names.
# The image record keeps one line per image: CLI, reference, image ID, whether ncmake
# pulled it (1) or found it on the host (0), and the last use and the last check in
# epoch seconds. Every message goes to stderr, so a target whose stdout is captured,
# such as an analyser with ARGS=--json, gets nothing but its own output. A failed
# pull is no error here: the container run that follows reports what is missing.
# The reference names the image, not the registry it comes from. image_sources lists
# the registries that serve each image, tried in order, so that a rate limit or an
# outage of one leaves the next; the image is then tagged with its reference and the
# source's name dropped, so the host, the image record and make image-clean see one name
# whatever served it. The list is data in the ncmake repo, fetched into the cache when
# a pull first needs it and refreshed on the same TTL and ETag terms as this file, so
# a new mirror needs no ncmake update. IMAGE_SOURCES names a list of one's own, which
# is used as it is.
# An image ncmake builds itself (localhost/ncmake-*) has no registry to pull from;
# image_prep only records its use, and records it as built (2), which make image-clean
# OWN=1 leaves alone, so the idle clean-up does not throw away a build that takes
# minutes.
# The record is state, not cache: deleting the cache must not turn the images ncmake
# pulled into foreign ones that no clean-up touches again. It lives beside the image
# store it describes, which depends on who runs the CLI, so image_rec_fn asks the CLI
# and recfile names the file per CLI. A rootless store (podman run by a user, rootless
# docker) has one record per user under XDG_STATE_HOME. A store for the whole host
# (podman run by root, rootful docker) has one under /var/lib, which root creates
# itself. A member of the docker group needs sudo once for it: recfile asks where a
# record is written, in image_prep, with a terminal and outside CI, and creates the
# directory group-writable and setgid on yes. On no, or without a terminal, the record
# stays in the user's file and the sudo command is shown; while that file holds a line
# for the CLI, nobody is asked again, until make image-setup asks on request. Once the
# directory is writable, the CLI's lines move there from the user's file. A record in
# the shared directory is written group-writable, so every member keeps it current.
IMAGE_CHECK_MIN ?= 1440
image_state_sys  = /var/lib/ncmake
image_state_user = $(or $(XDG_STATE_HOME),$(HOME)/.local/state)/ncmake
image_rec_fn = sys="$(image_state_sys)" usr="$(image_state_user)"; \
	share() { [ "$${1%/*}" != "$$sys" ] || chmod 664 "$$1"; }; \
	recfile() { \
		if [ "$$1" = podman ]; then r=$$(podman info --format "{{.Host.Security.Rootless}}" 2>/dev/null); \
			[ -n "$$r" ] || { [ "$$(id -u)" = 0 ] && r=false || r=true; }; \
		else case "$$(docker info --format "{{.SecurityOptions}}" 2>/dev/null)" in *rootless*) r=true ;; *) r=false ;; esac; fi; \
		[ "$$r" != true ] || { echo "$$usr/images.txt"; return 0; }; \
		[ -d "$$sys" ] || [ "$$(id -u)" != 0 ] || mkdir -p "$$sys"; \
		if [ ! -w "$$sys" ] && [ "$$1" = docker ] && [ -n "$$2" ] && \
		   { [ "$$2" = again ] || ! grep -q "^$$1 " "$$usr/images.txt" 2>/dev/null; }; then \
			if [ -t 0 ] && [ -z "$(CI)" ]; then \
				printf "==> Keep the record of the images ncmake pulls for docker in %s, shared by the docker group? It needs sudo once. [y/N] " "$$sys" >&2; \
				read -r a || a=; case "$$a" in [yY]*) sudo install -d -m 2775 -g docker "$$sys" >&2 ;; esac; \
			fi; \
			[ -w "$$sys" ] || echo "==> The record of the images ncmake pulls for docker stays in $$usr/images.txt. To share it: sudo install -d -m 2775 -g docker $$sys, or make image-setup" >&2; \
		fi; \
		[ -w "$$sys" ] || { echo "$$usr/images.txt"; return 0; }; \
		if grep -q "^$$1 " "$$usr/images.txt" 2>/dev/null && t=$$(mktemp "$$sys/images.txt.XXXXXX"); then share "$$t"; \
			if { cat "$$sys/images.txt" 2>/dev/null; grep "^$$1 " "$$usr/images.txt"; } >"$$t" && mv -f "$$t" "$$sys/images.txt"; then \
				grep -v "^$$1 " "$$usr/images.txt" >"$$usr/images.txt.new"; \
				if [ -s "$$usr/images.txt.new" ]; then mv -f "$$usr/images.txt.new" "$$usr/images.txt"; else rm -f "$$usr/images.txt.new" "$$usr/images.txt"; fi; \
			else rm -f "$$t"; fi; \
		fi; \
		echo "$$sys/images.txt"; \
	};
image_sources    = $(or $(IMAGE_SOURCES),$(ncmake_cache)/image-sources-$(ncmake_ref))
image_sources_url = $(if $(IMAGE_SOURCES),,$(ncmake_raw)/core/image-sources)
image_prep = sh -c ' \
	cli=$$1 ref=$$2 list=$$3 url=$$4 now=$$(date +%s) own= checked=0; \
	$(image_rec_fn) rec=$$(recfile "$$cli" ask); \
	if [ -f "$$rec" ]; then while read -r c r i o u k; do \
		if [ "$$c" = "$$cli" ] && [ "$$r" = "$$ref" ]; then own=$$o checked=$$k; fi; done <"$$rec"; fi; \
	case "$$checked" in ""|*[!0-9]*) checked=0 ;; esac; \
	sources() { \
		if [ -n "$$url" ]; then mkdir -p "$${list%/*}"; \
			if [ ! -s "$$list" ]; then $(retry_offline) curl -fsL "$$url" -o "$$list"; [ -s "$$list" ] || rm -f "$$list"; \
			elif [ -n "$$(find "$$list" -mmin +$(NCMAKE_TTL_MIN) 2>/dev/null)" ]; then \
				$(retry_offline) curl -fsL --etag-compare "$$list.etag" --etag-save "$$list.etag" "$$url" -o "$$list.new"; \
				if [ -s "$$list.new" ]; then mv "$$list.new" "$$list"; else rm -f "$$list.new"; fi; touch "$$list"; \
			fi; \
		fi; \
		srcs= best=; \
		if [ -f "$$list" ]; then while read -r pre alt; do \
			case "$$ref" in "$$pre"*) ;; *) continue ;; esac; \
			case "$$pre" in "$$best"*) [ "$$pre" != "$$best" ] || continue ;; *) continue ;; esac; \
			best=$$pre srcs= rest=$$(printf "%s\n" "$$ref" | cut -c "$$(($$(printf %s "$$pre" | wc -c) + 1))-"); \
			for a in $$alt; do srcs="$$srcs $$a$$rest"; done; \
		done <"$$list"; fi; \
		case " $$srcs " in *" $$ref "*) ;; *) srcs="$$srcs $$ref" ;; esac; \
	}; \
	pull() { \
		case "$$ref" in localhost/ncmake-*) return 1 ;; esac; \
		sources; err=; t=$$(mktemp) || return 1; \
		for s in $$srcs; do \
			if [ "$$1" = quiet ]; then "$$cli" pull -q "$$s" >"$$t" 2>&1 </dev/null; rc=$$?; \
			else echo "==> Pulling $$s ($$cli)" >&2; \
				{ "$$cli" pull "$$s" 2>&1 </dev/null; echo $$? >"$$t.rc"; } | tee "$$t" >&2; rc=$$(cat "$$t.rc" 2>/dev/null); fi; \
			if [ "$$rc" = 0 ]; then \
				[ "$$s" = "$$ref" ] || { "$$cli" tag "$$s" "$$ref" && \
					if [ "$$cli" = podman ]; then podman untag "$$ref" "$$s"; else docker rmi "$$s"; fi; } >/dev/null 2>&1; \
				rm -f "$$t" "$$t.rc"; return 0; \
			fi; \
			err="$$err$$(printf "\n    %s: %s" "$$s" "$$(grep . "$$t" | tail -n 1)")"; \
		done; \
		rm -f "$$t" "$$t.rc"; return 1; \
	}; \
	old=$$("$$cli" image inspect --format "{{.Id}}" "$$ref" 2>/dev/null); new=$$old; \
	if [ -z "$$old" ]; then \
		own=1; \
		if pull; then checked=$$now; else echo "==> No source could pull $$ref ($$cli):$$err" >&2; fi; \
		new=$$("$$cli" image inspect --format "{{.Id}}" "$$ref" 2>/dev/null); \
	else \
		case "$$ref" in localhost/ncmake-*) own=2 ;; *) own=$${own:-0} ;; esac; \
		if [ $$((now - checked)) -ge $$(($(IMAGE_CHECK_MIN) * 60)) ] && pull quiet; then \
			checked=$$now; new=$$("$$cli" image inspect --format "{{.Id}}" "$$ref" 2>/dev/null); \
			if [ -n "$$new" ] && [ "$$new" != "$$old" ]; then \
				if "$$cli" rmi "$$old" >/dev/null 2>&1; then echo "==> $$ref updated, the superseded image is removed" >&2; \
				else echo "==> $$ref updated, the superseded image stays: a container uses it or another tag names it" >&2; fi; \
			fi; \
		fi; \
	fi; \
	[ -n "$$new" ] || exit 0; \
	mkdir -p "$${rec%/*}" && tmp=$$(mktemp "$$rec.XXXXXX") || exit 0; share "$$tmp"; \
	{ if [ -f "$$rec" ]; then while read -r c r i o u k; do \
		[ "$$c" = "$$cli" ] && [ "$$r" = "$$ref" ] || echo "$$c $$r $$i $$o $$u $$k"; done <"$$rec"; fi; \
	  echo "$$cli $$ref $$new $$own $$now $$checked"; } >"$$tmp" && mv -f "$$tmp" "$$rec" || rm -f "$$tmp"; \
	exit 0' image-prep
# make image-clean covers every container CLI on the host. ENGINE narrows it to one
# when it comes from the command line or the environment; the ENGINE that ncmake.mk
# sets for make cp names the CLI of a Nextcloud instance, not the images to clean.
image_clis = $(if $(filter-out file default undefined,$(origin ENGINE)),$(ENGINE),$(if $(have_podman),podman) $(if $(have_docker),docker))
# Once no ncmake container has run for this many minutes, the images ncmake pulled
# are removed; OLD=1 of make image-clean uses the same span per image.
IMAGE_IDLE_MIN ?= 10
# Removing the images after every target would pull them again for each step of a
# sequence such as build, psalm, reuse. So every container run writes a token to
# image_stamp and starts a detached waiter, which ignores SIGHUP so that closing the
# terminal does not end it. On waking after IMAGE_IDLE_MIN minutes, a waiter that finds
# another token leaves the work to the waiter of that later run. While a container
# labelled ncmake still runs, it checks once a minute and begins a fresh idle span
# once none does; then it runs make image-clean OWN=1 on its own, without the
# MAKEFLAGS of the run that started it. KEEP=1 and CI still write the token, so the
# waiter of an earlier run stands down, but start none.
image_stamp   = $(ncmake_cache)/last-run
image_engines = $(if $(have_podman),podman) $(if $(have_docker),docker)
# Expanded once here, so that a recipe line which starts a waiter is never taken for a
# recursive make call, whose lines make -n runs instead of printing them.
image_make   := $(MAKE)
image_idle = sh -c ' \
	stamp=$$1 idle=$$(($(IMAGE_IDLE_MIN) * 60)) me=$$(date +%s).$$$$; \
	mkdir -p "$${stamp%/*}" && echo "$$me" >"$$stamp" || exit 0; \
	[ -z "$(KEEP)$(CI)" ] || exit 0; \
	( trap "" HUP; \
	  mine() { [ "$$(cat "$$stamp" 2>/dev/null)" = "$$me" ]; }; \
	  running() { for c in $(image_engines); do "$$c" ps -q --filter label=ncmake 2>/dev/null; done | grep -q .; }; \
	  while :; do \
		sleep $$idle; mine || exit 0; running || break; \
		while running; do sleep 60; mine || exit 0; done; \
	  done; \
	  MAKEFLAGS= MAKELEVEL= $(image_make) -s -f "$$2" -C "$${stamp%/*}" image-clean OWN=1 NCMAKE="$$3" \
	) </dev/null >/dev/null 2>&1 & \
	exit 0' image-idle
# $(call container_run,<image>,<run options>) prepares the image, then starts it. The
# preparation never stands in the way of the run, whatever it runs into. container_prep
# is the preparation alone, for a run that starts its container itself.
container_prep = { $(image_prep) $(container_cli) '$(1)' '$(image_sources)' '$(image_sources_url)' || :; $(image_idle) '$(image_stamp)' '$(this_ncmake)' '$(NCMAKE)' || :; }
container_run  = $(call container_prep,$(1)) && $(container) $(2) $(1)

# php_base_image lacks most of the extensions a Nextcloud server loads, so composer
# would refuse a dependency that requires one of them (phpspreadsheet requires gd),
# and the build would not test what the server offers. php/Containerfile of the
# ncmake-images repository therefore adds to it git, unzip and su-exec, Composer from
# composer_image, the memory_limit of the Nextcloud CI images and the extensions of
# its ARG extensions, and fails when one of them does not load. That repository
# publishes the image as php_image, for amd64 and arm64, for every PHP minor from the
# floor of the newest end-of-life Nextcloud major (see nc_eol) to the ceiling of
# master, and builds a minor again when its base image, composer:2 or the
# Containerfile changes. php_floor_pick pulls it like any other image. It builds
# php_local_image from the same Containerfile on the host instead when php_extensions
# names an extension the published image lacks, and when no source serves php_image,
# for a PHP minor that is not published or a registry out of reach. That image
# carries a fingerprint of its inputs, the Containerfile, php_extensions and the IDs
# of its base image and of composer_image, as the label ncmake.inputs, and is built
# again when one of them changes; the image it supersedes is removed. A build that
# fails removes the untagged images it left behind, found by that label. A php_image
# set in ncmake.mk is used as it is, nothing is built.
# Every run then installs what a php_image of one's own may lack: the newest Composer 2
# release, checked against its published SHA-256, git and unzip. apk needs root, so
# this container starts as root on every runtime; RUNTIME=docker, which otherwise maps
# the caller's uid and gid, hands the command to that user through su-exec once the
# tools are in place.
# The Containerfile is cached in the per-machine cache and refreshed on the same TTL
# and ETag terms as this file; offline, the cached copy answers. php_extensions_published, the extensions of
# the published image, is the default of its ARG extensions.
php_containerfile_url    = https://raw.githubusercontent.com/ernolf/ncmake-images/main/php/Containerfile
php_containerfile        = $(ncmake_cache)/php-Containerfile
php_containerfile_fetch  = $(ncmake_fetch_fn) ncmake_fetch "$(php_containerfile)" "$(php_containerfile_url)"
php_containerfile_need   = { $(php_containerfile_fetch); test -s "$(php_containerfile)" || { echo "ERROR: could not fetch $(php_containerfile_url) - network?" >&2; exit 1; }; }
php_extensions_published = $(shell $(php_containerfile_fetch); sed -n 's/^ARG extensions="\(.*\)"$$/\1/p' "$(php_containerfile)" 2>/dev/null)
php_extensions ?= $(php_extensions_published)
php_image_build = sh -c ' \
	cli=$$1 base=$$2 composer=$$3 ref=$$4 exts=$$5; \
	$(php_containerfile_need); \
	id=$$("$$cli" image inspect --format "{{.Id}}" "$$base" 2>/dev/null) && cid=$$("$$cli" image inspect --format "{{.Id}}" "$$composer" 2>/dev/null) || exit 0; \
	file=$$(cat "$(php_containerfile)"); sum=$$(printf "%s\n" "$$file" "$$exts" "$$id" "$$cid" | sha256sum | cut -d " " -f 1); \
	[ "$$("$$cli" image inspect --format "{{index .Config.Labels \"ncmake.inputs\"}}" "$$ref" 2>/dev/null)" != "$$sum" ] || exit 0; \
	old=$$("$$cli" image inspect --format "{{.Id}}" "$$ref" 2>/dev/null); \
	echo "==> Building $$ref from $$base with the PHP extensions of a Nextcloud server ($$cli), once per change of its inputs" >&2; \
	printf "%s\n" "$$file" | "$$cli" build --build-arg "base=$$base" --build-arg "composer=$$composer" --build-arg "extensions=$$exts" --label "ncmake.inputs=$$sum" -t "$$ref" - >&2 || { echo "==> Building $$ref failed" >&2; \
		set -- $$("$$cli" images -q --filter dangling=true --filter "label=ncmake.inputs=$$sum"); \
		[ -z "$$*" ] || ! "$$cli" rmi "$$@" >/dev/null 2>&1 || echo "==> Removed the untagged images the failed build left behind: $$*" >&2; \
		exit 1; }; \
	[ -z "$$old" ] || [ "$$old" = "$$("$$cli" image inspect --format "{{.Id}}" "$$ref" 2>/dev/null)" ] || "$$cli" rmi "$$old" >/dev/null 2>&1 || :' php-image-build
php_env           = -e COMPOSER_HOME=/tmp/composer -e COMPOSER_ALLOW_SUPERUSER=1
composer_phar_url = https://getcomposer.org/download/latest-2.x/composer.phar
php_floor_tools   = git unzip$(if $(container_user), su-exec)
php_floor_setup   = for t in $(php_floor_tools); do command -v $$t >/dev/null || { apk add --no-cache --quiet $(php_floor_tools) >&2 || exit 1; break; }; done; command -v composer >/dev/null || { curl -fsSL -o /usr/local/bin/composer $(composer_phar_url) && echo "$$(curl -fsSL $(composer_phar_url).sha256)  /usr/local/bin/composer" | sha256sum -c >/dev/null && chmod +x /usr/local/bin/composer; } || { echo "composer download failed" >&2; exit 1; };
# php_floor_mode: pull for the published image, local for one built on this host, empty
# for a php_image of one's own. php_floor_pick leaves the image to run in img.
php_local_image   = $(if $(filter localhost/ncmake-php:%,$(php_image)),$(php_image),localhost/ncmake-php:$(php_version))
php_floor_mode    = $(if $(filter localhost/ncmake-php:%,$(php_image)),local,$(if $(filter $(php_image_repo):%,$(php_image)),$(if $(filter-out $(php_extensions_published),$(php_extensions)),local,pull)))
php_floor_build   = { $(image_prep) $(container_cli) '$(php_base_image)' '$(image_sources)' '$(image_sources_url)' || :; } && { $(image_prep) $(container_cli) '$(composer_image)' '$(image_sources)' '$(image_sources_url)' || :; } && $(php_image_build) $(container_cli) '$(php_base_image)' '$(composer_image)' '$(php_local_image)' '$(php_extensions)' && $(call container_prep,$(php_local_image))
php_floor_pick    = { img='$(php_image)'; \
	$(if $(filter pull,$(php_floor_mode)),$(call container_prep,$(php_image)); $(container_cli) image inspect "$$img" >/dev/null 2>&1 || { echo "==> $(php_image) is not available; building $(php_local_image) instead" >&2; img='$(php_local_image)'; $(php_floor_build); }; ) \
	$(if $(filter local,$(php_floor_mode)),img='$(php_local_image)'; $(php_floor_build); ) \
	$(if $(php_floor_mode),,$(call container_prep,$(php_image)); ) }
php_floor_run     = $(php_floor_pick) && $(or $(container_root),$(container)) $(php_env) "$$img" sh -c '$(php_floor_setup) exec $(if $(container_user),su-exec $(container_user) )sh -lc "$$1"' php-floor

# node_fetch prints the directory of a Node line, a major or lts for the newest LTS
# line, below node_dir. The release index of nodejs.org names the newest release of
# the line; it is read again once it is older than IMAGE_CHECK_MIN minutes, as the
# images are checked, and without the network the copy on the host still answers.
# sed takes the first match but reads the index to its end: a grep before it that
# writes into a closed pipe prints an error where SIGPIPE is ignored, as on the
# GitHub runners.
# The tarball is checked against the SHASUMS256.txt of its release and unpacked once,
# without the OpenSSL headers of the other architectures, which the Node images drop
# too. A release that does not arrive leaves the newest one of the line already on
# the host. The release it supersedes is removed once no ncmake container runs, since
# a running one may have it mounted.
node_dist_url = https://nodejs.org/dist
node_dir      = $(ncmake_cache)/node
node_fetch = sh -c ' \
	line=$$1 dir=$$2 url=$(node_dist_url); \
	case "$$(uname -m)" in x86_64|amd64) arch=x64 ossl=linux-x86_64 ;; aarch64|arm64) arch=arm64 ossl=linux-aarch64 ;; \
		*) echo "ERROR: nodejs.org has no Linux build of Node.js for $$(uname -m)" >&2; exit 1 ;; esac; \
	mkdir -p "$$dir" || exit 1; idx=$$dir/index.json; \
	if [ ! -s "$$idx" ] || [ -n "$$(find "$$idx" -mmin +$(IMAGE_CHECK_MIN) 2>/dev/null)" ]; then \
		t=$$(mktemp "$$idx.XXXXXX") && { if [ -s "$$idx" ]; then $(retry_offline) curl -fsL "$$url/index.json" -o "$$t"; else $(retry) curl -fsSL "$$url/index.json" -o "$$t"; fi && [ -s "$$t" ] && mv -f "$$t" "$$idx" || rm -f "$$t"; }; \
	fi; \
	v=$$(grep "^{\"version\":\"v[0-9]" "$$idx" 2>/dev/null | grep "\"linux-$$arch\"" \
		| if [ "$$line" = lts ]; then grep -v "\"lts\":false"; else grep "^{\"version\":\"v$$line\."; fi \
		| sed -n "1s/^{\"version\":\"\([^\"]*\)\".*/\1/p"); \
	rel=$$dir/$$v-linux-$$arch; \
	if [ -n "$$v" ] && [ ! -x "$$rel/bin/node" ] && t=$$(mktemp -d "$$dir/.fetch.XXXXXX"); then \
		echo "==> Fetching Node.js $$v for linux-$$arch from nodejs.org" >&2; f=node-$$v-linux-$$arch.tar.gz; \
		if $(retry) curl -fsSL "$$url/$$v/$$f" -o "$$t/$$f" && $(retry) curl -fsSL "$$url/$$v/SHASUMS256.txt" -o "$$t/SHASUMS256.txt" \
			&& ( cd "$$t" && grep " $$f\$$" SHASUMS256.txt | sha256sum -c - >/dev/null ) \
			&& mkdir "$$t/node" && tar -xzf "$$t/$$f" -C "$$t/node" --strip-components=1 --no-same-owner; then \
			find "$$t/node/include/node/openssl/archs" -mindepth 1 -maxdepth 1 ! -name "$$ossl" -exec rm -rf {} + 2>/dev/null; \
			[ -e "$$rel" ] || mv "$$t/node" "$$rel"; \
		else echo "==> Fetching Node.js $$v failed" >&2; fi; \
		rm -rf "$$t"; \
	fi; \
	if [ ! -x "$$rel/bin/node" ]; then \
		case "$$line" in lts) maj=$${v%%.*} ;; *) maj=v$$line ;; esac; \
		rel=$$([ -z "$$maj" ] || ls -d "$$dir/$$maj".*-linux-$$arch 2>/dev/null | sort -V | tail -n 1); \
	fi; \
	[ -n "$$rel" ] && [ -x "$$rel/bin/node" ] || { echo "ERROR: no Node.js $$line for linux-$$arch on this host, and $$url could not provide it" >&2; exit 1; }; \
	if [ "$$rel" = "$$dir/$$v-linux-$$arch" ] && ! { for c in $(image_engines); do "$$c" ps -q --filter label=ncmake 2>/dev/null; done | grep -q .; }; then \
		for d in "$$dir/$${v%%.*}".*-linux-$$arch; do [ "$$d" = "$$rel" ] || [ ! -d "$$d" ] || rm -rf "$$d"; done; \
	fi; \
	echo "$$rel"' node-fetch
# node_tool_pick prepares node_tool_image and leaves the image to run in ncmake_ti:
# node_tool_fallback when no source serves it.
node_tool_pick = { ncmake_ti='$(node_tool_image)'; $(call container_prep,$(node_tool_image)); \
	$(container_cli) image inspect "$$ncmake_ti" >/dev/null 2>&1 || { echo "==> $(node_tool_image) is not available; running on $(node_tool_fallback) instead, which carries no Yarn 1" >&2; \
	ncmake_ti='$(node_tool_fallback)'; $(call container_prep,$(node_tool_fallback)); }; }
# npm, corepack and yarn keep what they download below the ncmake cache, which every
# Node container mounts read-write: the tarballs of a lockfile and the package
# managers corepack fetches are downloaded once per host instead of once per run,
# and make build, build-verify and the next app share them. The cache holds
# downloads, not node_modules, and npm ci and yarn check every tarball against the
# integrity the lockfile records, from the cache as from the registry. Yarn 1, from
# corepack or the one the image carries for a script that calls yarn, otherwise
# writes its cache into the writable layer of the container, which --rm discards.
# YARN_GLOBAL_FOLDER is read by Yarn 2 and later alone, for their global cache;
# node_pm_setup keeps them from YARN_CACHE_FOLDER. The directories are created
# before the mount, so they belong to the caller and not to a runtime that creates
# a missing one as root. Neither npm nor Yarn 1 prunes its cache; make cache-clean
# removes it.
node_cache_dirs = "$(ncmake_cache)/npm" "$(ncmake_cache)/corepack" "$(ncmake_cache)/yarn"
node_cache_opts = -v "$(ncmake_cache)/npm":/ncmake-cache/npm -v "$(ncmake_cache)/corepack":/ncmake-cache/corepack \
	-v "$(ncmake_cache)/yarn":/ncmake-cache/yarn \
	-e npm_config_cache=/ncmake-cache/npm -e COREPACK_HOME=/ncmake-cache/corepack \
	-e YARN_CACHE_FOLDER=/ncmake-cache/yarn -e YARN_GLOBAL_FOLDER=/ncmake-cache/yarn/berry
# $(call node_in,<image>,<line>,<run options>) starts a container of the image, with
# the npm, corepack and yarn cache mounted; one of node_tool_image with the Node line
# mounted at /usr/local.
node_in = mkdir -p $(node_cache_dirs) && $(if $(filter $(node_tool_image),$(1)),ncmake_nl=$$($(node_fetch) '$(2)' '$(node_dir)') && $(node_tool_pick) && $(container) -v "$$ncmake_nl":/usr/local:ro $(node_cache_opts) $(3) "$$ncmake_ti",$(call container_run,$(1),$(node_cache_opts) $(3)))

ifeq ($(filter $(RUNTIME),bare none),)
  php_run   = $(if $(filter min,$(PHP)),$(php_floor_run),$(call container_run,$(analysis_image),$(php_env)) sh -lc)
  node_run  = $(call node_in,$(node_image),$(node_line)) sh -lc
  reuse_run = $(call container_run,$(reuse_image))
endif

.PHONY: all version changelog tag stable-branch build check-app check-build stage dist integrity-check rsync cp composer npm reuse psalm cs \
        clean dist-clean image-clean cache-clean image-setup php-containerfile self-update skill-install dev-init dev-clean help

# == Changelog configuration (git-cliff) ==
# Keep a Changelog sections from Conventional Commits, user-visible changes only:
# feat -> Added, fix -> Fixed, perf -> Changed; build/ci/test/chore/docs/refactor/
# style and merge commits are left out. The daily Transifex bot commits
# (fix(l10n): Update translations...) are skipped too - they would produce piles
# of identical bullets; describe translation updates by hand where they matter.
# An app can ship its own cliff.toml to override all of this; make changelog takes
# the '### <group>' headings and the entries below them from its output and writes
# the version heading itself.
define cliff_config
[changelog]
header = ""
body = """
{% if version -%}
## [{{ version | trim_start_matches(pat="v") }}] - {{ timestamp | date(format="%Y-%m-%d") }}
{% else -%}
## [Unreleased]
{% endif -%}
{% for group, commits in commits | group_by(attribute="group") %}
### {{ group }}

{% for commit in commits -%}
- {% if commit.breaking %}**BREAKING** {% endif %}{{ commit.message | upper_first }}
{% endfor %}
{%- endfor %}
"""
trim = true

[git]
conventional_commits = true
filter_unconventional = true
protect_breaking_commits = true
tag_pattern = "v[0-9].*"
sort_commits = "oldest"
commit_parsers = [
  { message = "^fix\\(l10n\\): Update translations", skip = true },
  { message = "^feat", group = "Added" },
  { message = "^fix", group = "Fixed" },
  { message = "^perf", group = "Changed" },
  { message = ".*", skip = true },
]
endef
export cliff_config

# Writes what git-cliff generated into CHANGELOG.md, in the Keep a Changelog 1.1.0
# layout with two deviations: a link reference stays directly below its section,
# and a group without entries gets no heading. --mode unreleased adds the new
# entries to '## [Unreleased]' (created at the top when missing); --mode release
# moves what is under it, together with the new entries, into '## [<version>]'
# directly below it and leaves the heading. When '## [<version>]' exists already,
# its version is not tagged yet: the same goes into its groups, its heading takes
# the date of the run, and a line 'No notable changes since <pre-release>.' goes
# once something joins it. Other existing lines are kept word for word,
# so hand-written entries survive and move with the rest. Exit 2 means nothing was
# written, because there was nothing new to write. --entries receives the new
# entries, which become the bullets of the commit. --eol is the line ending of the
# whole file it writes, whatever endings it read. --known names the lines that
# commits in the range added to CHANGELOG.md: a new entry that the file holds or
# one of those lines held, as the same line or with the same pull request number
# '(#N)' at its end, is documented already and left out.
define changelog_tool
import argparse
import datetime
import re
import sys

# A group Keep a Changelog does not name follows in the order it appears.
KAC_ORDER = ['Added', 'Changed', 'Deprecated', 'Removed', 'Fixed', 'Security']
SECTION = re.compile(r'^## ')
UNRELEASED = re.compile(r'^## \[Unreleased\]', re.IGNORECASE)
GROUP = re.compile(r'^### +(.*?) *$$')
LINK_REF = re.compile(r'^\[[^\]]+\]: ')
NO_CHANGES = re.compile(r'^No notable changes since \S+\.$$')
PR_NUMBER = re.compile(r'\(#(\d+)\)$$')


def strip_blank(lines):
    while lines and not lines[0].strip():
        lines = lines[1:]
    while lines and not lines[-1].strip():
        lines = lines[:-1]
    return lines


def parse(lines):
    intro, groups, refs, group = [], {}, [], None
    for line in lines:
        if LINK_REF.match(line):
            refs.append(line)
            continue
        m = GROUP.match(line)
        if m:
            group = m.group(1)
            groups.setdefault(group, [])
        elif group is None:
            intro.append(line)
        else:
            groups[group].append(line)
    return strip_blank(intro), {g: strip_blank(e) for g, e in groups.items()}, refs


def merge(groups, new):
    merged = {g: list(e) for g, e in groups.items()}
    for g, entries in new.items():
        merged[g] = merged.get(g, []) + entries
    return merged


def undocumented(entries, texts, numbers):
    # An entry spans its '- ' line and the lines below it up to the next one.
    out, keep = [], True
    for line in entries:
        if line.startswith('- '):
            m = PR_NUMBER.search(line.strip())
            keep = line.strip() not in texts and not (m and m.group(1) in numbers)
        if keep:
            out.append(line)
    return strip_blank(out)


def render(heading, intro, groups, refs):
    out = [heading, '']
    if intro:
        out += intro + ['']
    order = [g for g in KAC_ORDER if g in groups] + [g for g in groups if g not in KAC_ORDER]
    for g in order:
        if groups[g]:
            out += ['### ' + g, ''] + groups[g] + ['']
    if refs:
        out += refs + ['']
    return out


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--mode', choices=('unreleased', 'release'), required=True)
    p.add_argument('--changelog', required=True)
    p.add_argument('--new', required=True)
    p.add_argument('--entries', required=True)
    p.add_argument('--version', default='')
    p.add_argument('--link', default='')
    p.add_argument('--since', default='', help='the pre-release this release follows, if any')
    p.add_argument('--eol', choices=('lf', 'crlf'), default='lf')
    p.add_argument('--known', default='', help='the lines commits in the range added to the changelog')
    a = p.parse_args()

    with open(a.new, 'r', encoding='utf-8') as f:
        _, new, _ = parse([line for line in f.read().split('\n') if not SECTION.match(line)])
    with open(a.changelog, 'r', encoding='utf-8') as f:
        lines = f.read().split('\n')
    held = [line.strip() for line in lines]
    if a.known:
        with open(a.known, 'r', encoding='utf-8') as f:
            held += [line.strip() for line in f.read().split('\n')]
    texts = {line for line in held if line}
    numbers = {m.group(1) for m in map(PR_NUMBER.search, held) if m}
    new = {g: undocumented(e, texts, numbers) for g, e in new.items()}
    new = {g: e for g, e in new.items() if e}

    starts = [i for i, line in enumerate(lines) if SECTION.match(line)]
    top = next((i for i in starts if UNRELEASED.match(lines[i])), None)
    if top is None:
        at = starts[0] if starts else len(lines)
        head, body, tail = lines[:at], [], lines[at:]
        head = strip_blank(head) + [''] if strip_blank(head) else []
    else:
        end = next((i for i in starts if i > top), len(lines))
        head, body, tail = lines[:top], lines[top + 1:end], lines[end:]
    intro, groups, refs = parse(body)

    if a.mode == 'unreleased':
        if not new and top is not None:
            return 2
        out = head + render('## [Unreleased]', intro, merge(groups, new), refs) + tail
    else:
        moved = merge(groups, new)
        heading = '## [%s] - %s' % (a.version, datetime.date.today().isoformat())
        link = ['[%s]: %s' % (a.version, a.link)] if a.link else []
        own = next((i for i, line in enumerate(tail) if line.startswith('## [%s]' % a.version)), None)
        if own is not None:
            if not intro and not any(moved.values()):
                return 2
            end = next((i for i in range(own + 1, len(tail)) if SECTION.match(tail[i])), len(tail))
            own_intro, own_groups, own_refs = parse(tail[own + 1:end])
            # The line a release without changes got is no longer true once
            # something joins it.
            own_intro = strip_blank([line for line in own_intro if not NO_CHANGES.match(line)])
            if own_intro and intro:
                own_intro += ['']
            if not any(r.startswith('[%s]:' % a.version) for r in own_refs):
                own_refs += link
            section = render(heading, own_intro + intro, merge(own_groups, moved), own_refs)
            out = head + render('## [Unreleased]', [], {}, refs) + tail[:own] + section + tail[end:]
        else:
            if not intro and not any(moved.values()):
                if not a.since:
                    return 2
                intro = ['No notable changes since %s.' % a.since]
            section = render(heading, intro, moved, link)
            out = head + render('## [Unreleased]', [], {}, refs) + section + tail

    with open(a.changelog, 'w', encoding='utf-8', newline='\r\n' if a.eol == 'crlf' else '\n') as f:
        f.write('\n'.join(out))
    with open(a.entries, 'w', encoding='utf-8') as f:
        f.write(''.join(e + '\n' for entries in new.values() for e in entries if e.startswith('- ')))
    return 0


sys.exit(main())
endef
export changelog_tool

changelog_run = mkdir -p "$(cache_dir)" && printf '%s\n' "$$changelog_tool" > "$(cache_dir)/ncmake_changelog.py" && python3 "$(cache_dir)/ncmake_changelog.py"

# Pull-request body of make changelog COMMIT=1 / PR=1 below the bullets, unless
# BODY replaces it. Exported for the same reason as the workflow bodies: the
# backticks have to reach the shell as text.
define changelog_pr_body
`make changelog` added these entries to CHANGELOG.md from the conventional commits since its last update. Review the diff and merge.
endef
export changelog_pr_body

# `make` with no target shows the help instead of building anything.
.DEFAULT_GOAL := help

all: dist

# The targets of an app need its id; help and the targets that read only the
# repository, reuse and the analysers, run in any checkout. An <id> that is there
# but invalid is a finding of make consistency-audit; every other target says it
# was skipped for it, with a line that starts with SKIPPED:, so a consumer counts
# the cause once.
check-app:
	@test -n "$(app_id)" || { id='$(subst ','\'',$(call info_xml,id,,.+))'; echo >&2; \
		if [ -n "$$id" ]; then echo "SKIPPED: <id>$$id</id> in appinfo/info.xml is no valid app id; make consistency-audit reports it." >&2; \
		else echo "ERROR: no valid <id> found in appinfo/info.xml - run make from a Nextcloud app root." >&2; fi; echo >&2; exit 1; }

# == Branch, commit and pull request flow ==

# COMMIT / PR / AMEND: without them a target only writes its files and prints how
# to commit them. COMMIT=1 puts the change on a branch of its own and commits it
# without pushing; PR=1 additionally pushes and opens the pull request via gh, and
# implies COMMIT=1. AMEND=1 (make changelog) folds the change into the current,
# unpushed commit instead; with PR=1 it pushes that branch and opens its pull
# request.
COMMIT ?= 0
PR     ?= 0
AMEND  ?= 0
# BODY=<path>: the text under the bullet list of the pull request, read from a file
# because markdown with backticks does not survive a command line.
BODY   ?=

# Shared branch/commit/PR flow for COMMIT=1 / PR=1, as a shell function library
# the targets source (eval) so the git handling lives in one place. What a target
# writes happens between _start and _finish; the target stages it and passes the
# bullets, so a no-op discards cleanly.
# _start refuses to run when the target branch already exists locally or on
# origin, so a stale or in-flight branch fails fast with instructions instead of
# only surfacing as a rejected push after the work is already committed.
# _start sets $base (the branch it starts from) and $branch: on stableX.Y the
# line is appended, so it never collides with an in-flight branch for main. On any
# other branch it refuses, followed by the hint a target passes as its second
# argument.
# The blank line above the rule in the pull request body is load bearing: '---'
# right after a line of text makes that line a heading instead of drawing a rule.
define branch_flow
$(retry_fn)
$(net_create)
flow_require_no_remote_branch() {
    branch="$$1"
    remote=$$(ncmake_retry git ls-remote --heads origin "$$branch") || {
        echo "Could not ask origin whether '$$branch' exists - not committing or pushing." >&2
        return 1
    }
    if [ -n "$$remote" ]; then
        echo "Remote branch '$$branch' already exists on origin - not committing or pushing." >&2
        echo "It may have an open pull request, or be an already merged branch that was never deleted." >&2
        echo "Inspect it, then merge or close its pull request, or delete the branch:" >&2
        echo "      git push origin --delete $$branch" >&2
        echo "and run this target again." >&2
        return 1
    fi
}
flow_branch_start() {
    base=$$(git rev-parse --abbrev-ref HEAD 2>/dev/null)
    case "$$base" in
        main) branch="$$1" ;;
        stable*) branch="$$1-$$base" ;;
        *) echo "COMMIT=1/PR=1 must run on 'main' or a 'stable*' branch (you are on '$$base')." >&2
           [ -z "$$2" ] || echo "$$2" >&2
           return 1 ;;
    esac
    if git rev-parse --verify --quiet "refs/heads/$$branch" >/dev/null; then
        echo "Branch $$branch already exists - delete it (git branch -D $$branch) or push and merge it first." >&2
        return 1
    fi
    flow_require_no_remote_branch "$$branch" || return 1
    git checkout -b "$$branch"
}
flow_branch_abort() {
    git checkout - >/dev/null 2>&1
    git branch -D "$$1" >/dev/null 2>&1
}
flow_pr() {
    branch="$$1"; base="$$2"; title="$$3"; bullets="$$4"; text="$$5"
    if ! command -v gh >/dev/null 2>&1; then
        echo "PR=1 needs the GitHub CLI (gh), which is not installed." >&2
        echo "Install it with 'make gh-install', or push and open the PR yourself:" >&2
        echo "      git push -u origin $$branch" >&2
        return 1
    fi
    if ! gh auth status >/dev/null 2>&1; then
        echo "PR=1 needs an authenticated gh (run 'gh auth login' first)." >&2
        echo "The commit is on '$$branch'; push and open the PR yourself:" >&2
        echo "      git push -u origin $$branch" >&2
        return 1
    fi
    if [ -n "$(BODY)" ]; then
        text=$$(cat "$(BODY)")
    fi
    if [ -z "$$text" ]; then
        body="$$bullets"
    elif [ -z "$$bullets" ]; then
        body="$$text"
    else
        body=$$(printf '%s\n\n---\n\n%s\n' "$$bullets" "$$text")
    fi
    ncmake_retry git push -u origin "$$branch" || return 1
    net_create 'gh pr list --head "$$branch" --base "$$base" --state open --json url -q ".[].url"' \
        gh pr create --base "$$base" --head "$$branch" --title "$$title" --body "$$body"
}
flow_branch_finish() {
    branch="$$1"; title="$$2"; bullets="$$3"; text="$$4"; pr="$$5"
    if git diff --cached --quiet; then
        echo "==> Nothing to commit - everything is already current. Branch discarded, $$base untouched."
        flow_branch_abort "$$branch"
        return 0
    fi
    if [ -n "$$bullets" ]; then
        printf '%s\n\n%s\n' "$$title" "$$bullets" > "$(cache_dir)/flow_commit_msg"
    else
        printf '%s\n' "$$title" > "$(cache_dir)/flow_commit_msg"
    fi
    git commit -s -F "$(cache_dir)/flow_commit_msg" || { flow_branch_abort "$$branch"; return 1; }
    if [ "$$pr" != "1" ]; then
        echo
        echo "==> Committed on branch $$branch."
        echo "    Amend it if you like (git commit --amend), then push:"
        echo "      git push -u origin $$branch"
        echo "    Then open a pull request and merge it."
        return 0
    fi
    flow_pr "$$branch" "$$base" "$$title" "$$bullets" "$$text"
}
endef
export branch_flow

# == Line endings ==

# EOL=lf|crlf: the line ending a target writes a text file with when .gitattributes
# gives the file none.
EOL ?=

# Line ending of a text file a target rewrites, as a shell function library the
# targets source (eval), so every writer decides it the same way. file_eol <file>
# <EOL> sets $eol to lf or crlf. The eol attribute git gives the file comes first,
# so the file is written the way git checks it out; then EOL=; then LF, unless a
# line of the file ends in CRLF: a line ending is never guessed, so a CRLF without
# either stops the run, as do an EOL= that contradicts the attribute and any other
# value. $eol_change describes the lines that change ending, for the target to
# print once it has written the file; empty when none does. The helper variables
# carry the eol_ prefix, because the function shares the shell of the recipe.
define eol_lib
file_eol() {
    eol_file="$$1"; eol_want="$$2"; eol=""; eol_change=""
    case "$$eol_want" in
        ''|lf|crlf) ;;
        *) echo "EOL=$$eol_want: use EOL=lf or EOL=crlf." >&2; return 1 ;;
    esac
    eol_attr=$$(git check-attr eol -- "$$eol_file" 2>/dev/null | sed -n 's/^.*: eol: //p')
    eol_crlf=$$(( $$(tr -cd '\r' < "$$eol_file" 2>/dev/null | wc -c) ))
    case "$$eol_attr" in
        lf|crlf)
            if [ -n "$$eol_want" ] && [ "$$eol_want" != "$$eol_attr" ]; then
                echo "EOL=$$eol_want contradicts .gitattributes, which gives $$eol_file eol=$$eol_attr - drop EOL= or change .gitattributes." >&2
                return 1
            fi
            eol="$$eol_attr"; eol_by="eol=$$eol_attr in .gitattributes" ;;
        *)
            if [ -n "$$eol_want" ]; then
                eol="$$eol_want"; eol_by="EOL=$$eol_want"
            elif [ "$$eol_crlf" -gt 0 ]; then
                echo "$$eol_file has $$eol_crlf line(s) ending in CRLF (Windows), and .gitattributes gives it no eol." >&2
                echo "Rerun with EOL=lf or EOL=crlf, which writes the whole file with that ending. To settle it" >&2
                echo "for good, give it one in .gitattributes, for example '* text=auto eol=lf'." >&2
                return 1
            else
                eol=lf; return 0
            fi ;;
    esac
    if [ "$$eol" = lf ]; then eol_n=$$eol_crlf; else eol_n=$$(( $$(wc -l < "$$eol_file" 2>/dev/null || echo 0) - eol_crlf )); fi
    [ "$$eol_n" -gt 0 ] || return 0
    if [ "$$eol" = lf ]; then eol_change="$$eol_n line(s) from CRLF to LF, by $$eol_by"; else eol_change="$$eol_n line(s) from LF to CRLF, by $$eol_by"; fi
}
endef
export eol_lib

# == Release versioning (maintainer only) ==

# A pre-release is X.Y.Z with one of the suffixes the Nextcloud release process
# names: X.Y.Z-alpha.N, -beta.N, -rc.N. It is tagged and published like any
# release; the server offers a version with a '-' only to the beta, daily and git
# channels or with --allow-unstable.
prerelease_re = (alpha|beta|rc)\.[0-9]+
# git and sort -V rank 1.2.0-rc.1 above 1.2.0, PHP version_compare (the server
# and the App Store) below it. versionsort.suffix gives git that order, and so
# does a tilde for sort -V, which sorts it before the end of the string.
git_tags     = git -c versionsort.suffix=-alpha -c versionsort.suffix=-beta -c versionsort.suffix=-rc tag
version_sort = sed 's/-/~/' | sort -V | sed 's/~/-/'

# Move the tag of the screenshot URLs in appinfo/info.xml to the new version, for
# make version. The App Store caches each screenshot for good under its source URL,
# so only a URL pinned to a release tag shows the image of that release. A URL is
# moved when it points into the origin repository at a release tag, on
# raw.githubusercontent.com or cdn.jsdelivr.net; one into another repository or on
# a branch stays as it is. Only the <screenshot> elements are touched, their
# small-thumbnail attribute included, and the rest of the file is kept byte for
# byte. The new tag is cut from the working tree, so a path that is not there is
# reported. Arguments: owner/repo of origin, new version.
define screenshot_tool
import os
import re
import sys

slug, new = sys.argv[1], sys.argv[2]
path = 'appinfo/info.xml'
tag = r'v[0-9]+\.[0-9]+\.[0-9]+(?:-(?:alpha|beta|rc)\.[0-9]+)?'
own = re.escape(slug)
url = re.compile(r'(https://raw\.githubusercontent\.com/' + own + r'/|https://cdn\.jsdelivr\.net/gh/' + own + r'@)'
                 + tag + r'/([^"<>\s?#]+)', re.IGNORECASE)
moved, missing = 0, []


def move(m):
    global moved
    moved += 1
    if not os.path.isfile(m.group(2)):
        missing.append(m.group(2))
    return m.group(1) + 'v' + new + '/' + m.group(2)


with open(path, encoding='utf-8', newline='') as f:
    text = f.read()
text = re.sub(r'<screenshot\b.*?</screenshot>', lambda b: url.sub(move, b.group(0)), text, flags=re.DOTALL)
if moved:
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(text)
    print('==> Moved %d screenshot URL%s to the tag v%s.' % (moved, '' if moved == 1 else 's', new))
for p in sorted(set(missing)):
    print('WARNING: screenshot %s is not in the working tree, so the tag v%s will not have it.' % (p, new))
endef
export screenshot_tool

# The versions a branch may release, for make version and make tag. Every branch
# owns a range that no other branch reaches into, whatever its stable* name and
# however the app counts: stable0.4 from v0.4.3 next to main at 0.5, stable0.5 from
# v0.4.3 next to main at 0.6, stable32 from v32.1.3 next to main at 33. main
# releases above the newest tag of the repository. A stable* branch releases above
# the newest tag it contains and below the lowest tag it does not contain that is
# above that one and of another major.minor. The version of info.xml on main
# counts as such a tag while it is not tagged yet, so the range ends there before
# main is tagged. On either, a major.minor that a tag outside the branch already
# has stays with the branch of that tag: stable0.5 from v0.4.3 releases no 0.4.x
# while stable0.4 has v0.4.4. Versions are ordered as PHP version_compare orders
# them. Arguments: version or tag (which target asks), the current branch, and the
# new version; without it the range is printed as a note.
define version_range
import re
import subprocess
import sys
import xml.etree.ElementTree as E

mode, cur = sys.argv[1], sys.argv[2]
new = sys.argv[3] if len(sys.argv) > 3 else ''
form = re.compile(r'^([0-9]+)\.([0-9]+)\.([0-9]+)(?:-(alpha|beta|rc)\.([0-9]+))?$$')
rank = {'alpha': 0, 'beta': 1, 'rc': 2, None: 3}
stable = cur.startswith('stable')


def git(*args):
    r = subprocess.run(('git',) + args, capture_output=True, encoding='utf-8')
    return r.stdout if r.returncode == 0 else ''


def key(v):
    x, y, z, pre, n = form.match(v).groups()
    return int(x), int(y), int(z), rank[pre], int(n or 0)


def line(v):
    return tuple(int(p) for p in v.split('.')[:2])


def dotted(l):
    return '%d.%d' % l


def tags(*args):
    return {t[1:] for t in git('tag', '--list', 'v*', *args).split() if form.match(t[1:])}


def places(t):
    refs = git('for-each-ref', '--format=%(refname:short)', '--contains', 'v' + t, 'refs/heads/main', 'refs/heads/stable*',
               'refs/remotes/origin/main', 'refs/remotes/origin/stable*').split()
    return list(dict.fromkeys(r[len('origin/'):] if r.startswith('origin/') else r for r in refs))


def owner(t):
    if others[t] == 'main':
        return 'main (%s in appinfo/info.xml, not tagged yet)' % t
    where = places(t)
    if cur in where:
        sys.exit('v%s is on origin/%s but not in this checkout: git pull first.' % (t, cur))
    return 'v%s on %s' % (t, ', '.join(where) or 'another branch')


every = tags()
reach = tags('--merged', 'HEAD')
others = {t: 'tag' for t in every - reach}
if stable:
    for ref in ('main', 'origin/main'):
        try:
            v = E.fromstring(git('show', ref + ':appinfo/info.xml')).findtext('version', '').strip()
        except E.ParseError:
            continue
        if form.match(v) and v not in every:
            others[v] = 'main'
newest = {}
for t in others:
    if line(t) not in newest or key(t) > key(newest[line(t)]):
        newest[line(t)] = t
if stable:
    low = max(reach, key=key, default=None)
    above = [t for t in others if low is None or (key(t) > key(low) and line(t) != line(low))]
    high = min(above, key=key, default=None)
else:
    low = max(every, key=key, default=None)
    high = None

if not new:
    if stable:
        lines = sorted(l for l in newest if low is None or (l >= line(low) and (high is None or l < line(high))))
        note = '%s releases versions above %s' % (cur, low or '0.0.0')
        note += ', below %s (%s)' % (high, owner(high)) if high else ''
        note += ''.join(', not %s.x (%s)' % (dotted(l), owner(newest[l])) for l in lines)
        print('==> ' + note + '.')
        if not high:
            print('    Nothing bounds it from above yet: the next version on main has to be above the one released here.')
    elif low and low not in reach:
        print('==> main releases versions above %s, the newest tag of the repository (%s).' % (low, owner(low)))
    sys.exit(0)

what = ('Version %s' if mode == 'version' else 'The info.xml version %s') % new
if not form.match(new):
    sys.exit('%s is not a X.Y.Z or X.Y.Z-alpha.N/-beta.N/-rc.N version.' % what)
if low and key(new) <= key(low):
    if low in reach:
        msg = '%s must be greater than the latest tag %s on %s' % (what, low, cur)
    else:
        msg = '%s must be greater than %s, the newest tag of the repository: %s' % (what, low, owner(low))
    sys.exit(msg + (" - run 'make version' first" if mode == 'tag' else '.'))
if line(new) in newest:
    sys.exit('%s.x belongs to %s, not to %s: pick a version of another major.minor.' % (dotted(line(new)), owner(newest[line(new)]), cur))
if high and key(new) >= key(high):
    sys.exit('%s must stay below %s on %s: %s belongs to a newer line.' % (what, high, cur, owner(high)))
endef
export version_range

# The update type the supported environments call for, for make version. The
# release process of Nextcloud asks for a minor release when an app supports a new
# Nextcloud major or PHP version, or drops one past its end of life, and for a major
# release when it drops one that is still maintained. The supported Nextcloud
# majors are the <nextcloud> range of info.xml; the PHP versions are the <php> range
# of info.xml, the bound the server enforces, or without it the floor of composer.json
# as consistency-audit reads it. Both are compared between the working tree, which
# make version commits, and the newest tag reachable from HEAD that is no
# pre-release, since the App Store offers a pre-release to beta testers only. The
# majors and their maintenance come from data/nextcloud-server.json, the PHP
# versions and their end of security support from data/php-schedule.json; a file
# that cannot be read leaves its comparison out and says so. Arguments: the two data
# files and the new version; without it the changes and the least version they call
# for are printed before the prompt, with it a lower version asks y/N first, and
# anything but y exits 3.
define version_compat
import datetime
import json
import re
import subprocess
import sys
import xml.etree.ElementTree as E

server_file, php_file = sys.argv[1], sys.argv[2]
new = sys.argv[3] if len(sys.argv) > 3 else ''
form = re.compile(r'^([0-9]+)\.([0-9]+)\.([0-9]+)(?:-(alpha|beta|rc)\.([0-9]+))?$$')
doc = 'https://docs.nextcloud.com/server/latest/developer_manual/app_publishing_maintenance/release_process.html'
today = datetime.date.today().isoformat()


def git(*args):
    r = subprocess.run(('git',) + args, capture_output=True, encoding='utf-8')
    return r.stdout if r.returncode == 0 else None


def read(path):
    try:
        with open(path, encoding='utf-8') as f:
            return f.read()
    except OSError:
        return None


def values(path):
    try:
        return json.loads(read(path) or '')['values']
    except (ValueError, KeyError, TypeError):
        return None


def numbers(v, n):
    return tuple(int(x) for x in re.findall(r'[0-9]+', v or '')[:n]) or None


def stated(info, composer):
    """((Nextcloud min, max), (PHP min, max)); a bound not stated is None."""
    try:
        deps = E.fromstring(info).find('dependencies')
    except (E.ParseError, TypeError):
        return None
    if deps is None:
        return None
    nc, php = deps.find('nextcloud'), deps.find('php')
    nc = (numbers(nc.get('min-version'), 1), numbers(nc.get('max-version'), 1)) if nc is not None else (None, None)
    php = (numbers(php.get('min-version'), 2), numbers(php.get('max-version'), 2)) if php is not None else (None, None)
    if php[0] is None:
        try:
            req = json.loads(composer or '{}').get('require', {}).get('php', '')
        except ValueError:
            req = ''
        m = re.search(r'[0-9]+(?:\.[0-9]+)*', req)
        php = (numbers(m.group(0), 2) if m else None, php[1])
    return nc, php


def within(universe, bounds):
    """The members a range allows; like the server, compared to the length of the bound."""
    lo, hi = bounds
    return {u for u in universe if (lo is None or u[:len(lo)] >= lo) and (hi is None or u[:len(hi)] <= hi)}


def named(items, show):
    items = sorted(items)
    return ', '.join(show(i) for i in items) if len(items) <= 3 else '%s to %s' % (show(items[0]), show(items[-1]))


finals = [t[1:] for t in (git('tag', '--list', 'v*', '--merged', 'HEAD') or '').split() if form.match(t[1:]) and '-' not in t]
if not finals:
    sys.exit(0)
base = max(finals, key=lambda v: tuple(int(p) for p in v.split('.')))
old = stated(git('show', 'v%s:appinfo/info.xml' % base), git('show', 'v%s:composer.json' % base))
cur = stated(read('appinfo/info.xml'), read('composer.json'))
if old is None or cur is None:
    sys.exit(0)

changes, skipped = [], []
srv = values(server_file)
if srv:
    first = min([int(m) for m in srv['php']] + [b[0][0] for b in (old[0], cur[0]) if b[0]])
    majors = {(m,) for m in range(first, int(srv['master']) + 1)}
    was, now = within(majors, old[0]), within(majors, cur[0])
    ended = {m for m in was - now if m[0] < min(srv['maintained'])}
    show = lambda m: str(m[0])
    if now - was:
        changes.append((1, 'Nextcloud %s added' % named(now - was, show)))
    if ended:
        changes.append((1, 'Nextcloud %s dropped, past its end of life' % named(ended, show)))
    if was - now - ended:
        changes.append((2, 'Nextcloud %s dropped, still maintained' % named(was - now - ended, show)))
else:
    skipped.append('the Nextcloud majors (data/nextcloud-server.json could not be read)')
php = values(php_file)
if php:
    branches = {numbers(b, 2): s for b, s in php.items()}
    was, now = within(branches, old[1]), within(branches, cur[1])
    ended = {b for b in was - now if branches[b].get('end', '') <= today}
    show = lambda b: '%d.%d' % b
    if now - was:
        changes.append((1, 'PHP %s added' % named(now - was, show)))
    if ended:
        changes.append((1, 'PHP %s dropped, past its end of life' % named(ended, show)))
    if was - now - ended:
        changes.append((2, 'PHP %s dropped, still maintained' % named(was - now - ended, show)))
else:
    skipped.append('the PHP versions (data/php-schedule.json could not be read)')

level = max((c[0] for c in changes), default=0)
x, y, z = (int(p) for p in base.split('.'))
least = (x + 1, 0, 0) if level == 2 else (x, y + 1, 0)
kind = 'major' if level == 2 else 'minor'
if not new:
    for s in skipped:
        print('==> The update type leaves out %s.' % s)
    if level:
        print('==> Since v%s: %s.' % (base, '; '.join(c[1] for c in changes)))
        print('    The release process of Nextcloud calls that a %s release: %d.%d.%d or above.' % ((kind,) + least))
    sys.exit(0)
if not level or tuple(int(p) for p in form.match(new).groups()[:3]) >= least:
    sys.exit(0)
print('Version %s is below %d.%d.%d, the %s release the changes since v%s call for:' % ((new,) + least + (kind, base)))
for c in changes:
    print('  - %s: %s' % (c[1], 'major' if c[0] == 2 else 'minor'))
print('The release process of Nextcloud versions an app semantically, so that an admin')
print('can tell from the number what an update brings: supporting a new Nextcloud major')
print('or PHP version, or dropping one past its end of life, is a minor release; dropping')
print('one that is still maintained is a major release, since the update no longer runs')
print('where the app ran before. %s' % doc)
try:
    answer = input('Release %s anyway? [y/N] ' % new)
except EOFError:
    answer = ''
sys.exit(0 if answer.strip().lower() in ('y', 'yes') else 3)
endef
export version_compat

# Open the next release (maintainer only - needs repo write access). Runs from main or from a
# stable* maintenance branch, explains itself, and warns when a manifest description drifts
# from the info.xml summary (the single source of truth - absent description fields are fine
# and never warned about).
# Prompts + validates the version (empty = abort): X.Y.Z or a pre-release of it, no existing
# tag anywhere, and inside the range the branch owns (version_range, printed before the
# prompt): on main above every tag, on stable* above the newest tag reachable from HEAD and
# below the next tag of a newer line. The Nextcloud majors and PHP versions added or dropped
# since the newest final release (version_compat) are printed before the prompt as well, and
# a version below the minor or major release they call for asks y/N. Then branches off into
# ncmake/release/X.Y.Z (branches created by ncmake carry the ncmake/ prefix), records the
# branch it started from as ncmake-base in the git config of the release branch, and commits
# the bump there: info.xml/composer.json/package.json plus the re-synced lockfiles (via
# RUNTIME), and the screenshot URLs in info.xml that are pinned to a release tag of the
# app's own repository move to the new tag (screenshot_tool). The bump reaches the base branch through that branch and a PR. Fill the CHANGELOG
# on the branch; after the PR is merged, run 'make tag' on the base branch.
# What the base branch requires is stated only as far as GitHub confirms it: a branch that is
# not on origin yet, or a ruleset with a pull_request rule. The rules endpoint lists rulesets
# only; classic branch protection shows as "protected" without saying whether it requires a
# PR, and a private repository answers "Not Found" without a token. Both stay unmentioned.
version: check-app
	@cur=$$(git rev-parse --abbrev-ref HEAD 2>/dev/null); \
	case "$$cur" in main|stable*) ;; *) echo "make version must run on 'main' or a 'stable*' branch (you are on '$$cur')." >&2; exit 1;; esac; \
	echo "Maintainer target: opens a release branch with the version bump for a PR against"; \
	echo "$$cur; after the merge you tag it with 'make tag'."; \
	if echo "$(gh_slug)" | grep -qE '^[^/:]+/[^/]+$$'; then \
		tok="$${GITHUB_TOKEN:-$$GH_TOKEN}"; \
		set -- -s --max-time 10 -H 'User-Agent: ncmake'; \
		test -z "$$tok" || set -- "$$@" -H "Authorization: Bearer $$tok"; \
		api="https://api.github.com/repos/$(gh_slug)"; \
		state=$$($(retry_offline) curl "$$@" "$$api/branches/$$cur" | python3 -c 'import json,sys; d = json.load(sys.stdin); print("missing" if d.get("message") == "Branch not found" else "found" if "name" in d else "")' 2>/dev/null); \
		case "$$state" in \
		missing) echo "$$cur is not on origin yet: push it (git push -u origin $$cur) before a PR against it is possible.";; \
		found) rules=$$($(retry_offline) curl "$$@" "$$api/rules/branches/$$cur" | python3 -c 'import json,sys; print(" ".join(r["type"] for r in json.load(sys.stdin)))' 2>/dev/null); \
			case " $$rules " in *" pull_request "*) echo "A ruleset on $$cur requires a pull request: no direct push.";; esac;; \
		esac; \
	fi; \
	latest=$$($(git_tags) --list 'v*' --merged HEAD --sort=-v:refname | head -1 | sed 's/^v//'); \
	latest=$${latest:-0.0.0}; \
	python3 -c "$$version_range" version "$$cur" || exit 1; \
	server_data="$(call ncmake_data_file,nextcloud-server)"; php_data="$(call ncmake_data_file,php-schedule)"; \
	python3 -c "$$version_compat" "$$server_data" "$$php_data" || exit 1; \
	printf 'New version (latest tag on %s: %s, empty = abort): ' "$$cur" "$$latest"; read new; \
	[ -z "$$new" ] && { echo "Aborted."; exit 0; }; \
	echo "$$new" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-$(prerelease_re))?$$' || { echo "Not a X.Y.Z or X.Y.Z-alpha.N/-beta.N/-rc.N version: $$new" >&2; exit 1; }; \
	git rev-parse --verify --quiet "refs/tags/v$$new" >/dev/null && { echo "Tag v$$new already exists - pick another version." >&2; exit 1; }; \
	python3 -c "$$version_range" version "$$cur" "$$new" || exit 1; \
	python3 -c "$$version_compat" "$$server_data" "$$php_data" "$$new"; \
	case $$? in 0) ;; 3) echo "Aborted."; exit 0;; *) exit 1;; esac; \
	branch="ncmake/release/$$new"; \
	git rev-parse --verify --quiet "refs/heads/$$branch" >/dev/null && { echo "Branch $$branch already exists - delete it or pick another version." >&2; exit 1; }; \
	git checkout -b "$$branch" || exit 1; \
	git config "branch.$$branch.ncmake-base" "$$cur"; \
	sed -i -E "s|<version>[0-9A-Za-z.+-]+</version>|<version>$$new</version>|" appinfo/info.xml; \
	if [ -n "$(gh_slug)" ]; then python3 -c "$$screenshot_tool" "$(gh_slug)" "$$new" || exit 1; fi; \
	[ -f composer.json ] && sed -i -E "s|(\"version\"[[:space:]]*:[[:space:]]*)\"[0-9A-Za-z.+-]+\"|\1\"$$new\"|" composer.json || true; \
	[ -f package.json ] && sed -i -E "s|(\"version\"[[:space:]]*:[[:space:]]*)\"[0-9A-Za-z.+-]+\"|\1\"$$new\"|" package.json || true; \
	if [ -f composer.json ] && [ -f composer.lock ]; then \
		bin_dir=$$(python3 -c 'import json;print(json.load(open("composer.json")).get("extra",{}).get("bamarni-bin",{}).get("target-directory","vendor-bin"))' 2>/dev/null); \
		for lock in "$${bin_dir:-vendor-bin}"/*/composer.lock; do \
			[ -f "$$lock" ] && git check-ignore -q "$$lock" || continue; \
			ns="$${lock%/composer.lock}"; \
			echo "==> Removing the git-ignored $$lock and $$ns/vendor/: the sync resolves $$ns from its composer.json."; \
			rm -rf "$$lock" "$$ns/vendor"; \
		done; \
		echo "==> Syncing composer.lock ($(RUNTIME))..."; $(php_run) 'composer update --lock' || { echo "composer.lock sync failed" >&2; exit 1; }; \
	fi; \
	if [ -f package.json ] && [ -f package-lock.json ]; then echo "==> Syncing package-lock.json ($(RUNTIME))..."; $(node_run) 'npm install --package-lock-only' || { echo "package-lock.json sync failed" >&2; exit 1; }; fi; \
	git add appinfo/info.xml; \
	[ -f composer.json ] && git add composer.json; [ -f composer.lock ] && git add composer.lock; \
	[ -f package.json ] && git add package.json; [ -f package-lock.json ] && git add package-lock.json; \
	git commit -sm "build(release): bump version to $$new"; \
	echo; \
	summary="$$(xmllint --xpath 'string(/info/summary)' appinfo/info.xml 2>/dev/null)"; \
	for f in composer.json package.json; do \
		[ -f "$$f" ] || continue; \
		d="$$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("description",""))' "$$f" 2>/dev/null)"; \
		if [ -n "$$d" ] && [ "$$d" != "$$summary" ]; then \
			echo "WARNING: the description in $$f differs from the info.xml summary - sync it or drop the field."; \
		fi; \
	done; \
	echo "==> Bumped to $$new on branch $$branch and committed."; \
	echo "==> Next: run 'make changelog' - it generates the '## [$$new]' section and prints"; \
	echo "    the exact commit command (folded into this bump commit while it is unpushed)."; \
	echo "    Then:"; \
	echo "      git push -u origin $$branch"; \
	echo "    Open a PR against $$cur and merge it; afterwards on $$cur: git pull && make tag"; \
	echo "    In one go: 'make changelog AMEND=1' folds the section into the bump commit, and"; \
	echo "    'make changelog AMEND=1 PR=1' also pushes the branch and opens the PR against $$cur."

# Fill CHANGELOG.md from the conventional commits (git-cliff via npx, in the node
# container). Without a pending bump - the info.xml version is the newest tag
# reachable from HEAD - or with UNRELEASED=1, the new entries go under
# '## [Unreleased]'. After make version they go, together with everything under
# '## [Unreleased]', into the '## [X.Y.Z]' section of the info.xml version, followed
# by its '[X.Y.Z]:' link reference to the GitHub release tag; '## [Unreleased]'
# keeps only its heading. A pre-release gets a section of its own, and the release
# after it lists what came since that pre-release; when nothing came, the line
# 'No notable changes since X.Y.Z-rc.N.'.
# Each run takes the commits since the newest version tag reachable from HEAD, or
# all of them when there is none, so a commit that a tag already holds is never
# listed. A commit whose entry CHANGELOG.md holds, or a commit since that tag added
# to it, is documented already and left out (see changelog_tool), so what an
# earlier run wrote, and what was written or edited by hand, is kept word for word
# and not written twice. The range does not start at the last change to
# CHANGELOG.md: a change that documents nothing, such as one to the layout of the
# older sections, would hide every commit before it. A CHANGELOG.md with
# uncommitted changes means the previous run is not committed yet: the run stops.
# git-cliff runs without --unreleased, which would replace the range
# by everything since the newest tag. --use-branch-tags keeps the tags of other
# release lines out. The rest of the file - header, preamble and older sections -
# is never touched. A '## [X.Y.Z]' section that exists while vX.Y.Z is not tagged
# takes the new entries and what is under '## [Unreleased]' into its groups and the
# date of the run, so a fix merged between make version and make tag reaches the
# release it ships in; once the tag exists, the run writes under '## [Unreleased]'.
# Reports when there is nothing to document. An app-provided cliff.toml overrides
# the built-in configuration. file_eol picks the one line ending the whole file is
# written with; it runs first, so a CRLF file without an answer stops the run
# before a branch is opened. COMMIT=1/PR=1 off main and stable*
# names the AMEND=1 way, which is the one that works on such a branch.
changelog: check-app
	@$(if $(BODY),test -r "$(BODY)" || { echo "BODY=$(BODY) is not a readable file" >&2; exit 1; };) \
	ver="$(version)"; amend="$(AMEND)"; commit="$(COMMIT)"; pr="$(PR)"; \
	if [ "$$amend" = 1 ] && [ "$$commit" = 1 ]; then echo "AMEND=1 folds the changelog into the current commit, COMMIT=1 makes a new one - pick one." >&2; exit 1; fi; \
	if [ "$$pr" = 1 ] && [ "$$amend" != 1 ]; then commit=1; fi; \
	test -f CHANGELOG.md || { echo "ERROR: no CHANGELOG.md - create it once (Keep a Changelog header), then rerun." >&2; exit 1; }; \
	git diff --quiet HEAD -- CHANGELOG.md 2>/dev/null || { echo "ERROR: CHANGELOG.md has uncommitted changes - the previous run is not committed yet. Commit or amend it, or discard it (git checkout -- CHANGELOG.md), then rerun." >&2; exit 1; }; \
	eval "$$eol_lib"; file_eol CHANGELOG.md "$(EOL)" || exit 1; \
	latest=$$($(git_tags) --list 'v*' --merged HEAD --sort=-v:refname | head -1 | sed 's/^v//'); \
	if [ "$(UNRELEASED)" = 1 ] || [ "$$ver" = "$$latest" ]; then mode=unreleased; what=Unreleased; else mode=release; what="$$ver"; fi; \
	update=""; \
	if [ "$$mode" = release ] && grep -q "^## \[$$ver\]" CHANGELOG.md; then \
		if [ -n "$$($(git_tags) --list "v$$ver")" ]; then echo "CHANGELOG.md already has a '## [$$ver]' section and v$$ver is tagged - nothing to do."; exit 0; fi; \
		update=1; \
	fi; \
	pushed=$$(git branch -r --contains HEAD 2>/dev/null); \
	if [ "$$amend" = 1 ] && [ -n "$$pushed" ]; then \
		echo "AMEND=1: $$(git log -1 --format='%h %s') is already pushed - amending it would need a force push. Use COMMIT=1, or commit it yourself." >&2; exit 1; \
	fi; \
	mkdir -p "$(cache_dir)"; \
	eval "$$branch_flow"; \
	base=$$(git config "branch.$$(git rev-parse --abbrev-ref HEAD).ncmake-base" 2>/dev/null || echo main); \
	if [ "$$commit" = 1 ]; then \
		if [ -n "$$pushed" ]; then hint="Here, run it without COMMIT=1/PR=1: it writes the entries and prints the commit command."; \
		else hint="Here, 'make changelog AMEND=1' folds the changelog into the unpushed $$(git log -1 --format='%h %s'), and 'make changelog AMEND=1 PR=1' also pushes the branch and opens its pull request."; fi; \
		flow_branch_start ncmake/docs/changelog "$$hint" || exit 1; \
	fi; \
	if [ -f cliff.toml ]; then cfg="cliff.toml"; else cfg="build/cache/cliff.toml"; printf '%s\n' "$$cliff_config" > "$$cfg"; fi; \
	if [ "$$mode" = release ]; then tagopt="--tag v$$ver"; else tagopt=""; fi; \
	if [ -n "$$latest" ]; then from="v$$latest"; since="v$$latest"; else from=""; since="the first commit"; fi; \
	git log -p --no-color --no-ext-diff --no-renames --format= $${from:+$$from..HEAD} -- CHANGELOG.md \
		| sed -n -e '/^+++ /d' -e 's/^+//p' > "$(cache_dir)/changelog_known"; \
	echo "==> Generating '## [$$what]' from the untagged commits since $$since ($(RUNTIME))..."; \
	$(node_run) "git config --global --add safe.directory /app 2>/dev/null; npx --yes git-cliff@2 --config $$cfg --use-branch-tags $$tagopt --strip all $${from:+$$from..HEAD}" > "$(cache_dir)/changelog_new.md" \
		|| { echo "git-cliff failed" >&2; [ "$$commit" = 1 ] && flow_branch_abort "$$branch"; exit 1; }; \
	pre=""; link=""; \
	if [ "$$mode" = release ]; then \
		echo "$$latest" | grep -qE -- '-$(prerelease_re)$$' && pre="$$latest"; \
		[ -n "$(gh_slug)" ] && link="https://github.com/$(gh_slug)/releases/tag/v$$ver"; \
	fi; \
	$(changelog_run) --mode "$$mode" --changelog CHANGELOG.md --new "$(cache_dir)/changelog_new.md" --entries "$(cache_dir)/changelog_entries" \
		--version "$$ver" --link "$$link" --since "$$pre" --eol "$$eol" --known "$(cache_dir)/changelog_known"; rc=$$?; \
	if [ "$$rc" = 2 ]; then \
		[ "$$commit" = 1 ] && flow_branch_abort "$$branch"; \
		if [ "$$mode" = unreleased ]; then \
			echo "No undocumented user-visible changes since $$since (only skipped commit types and documented ones)."; \
		elif [ -n "$$update" ]; then \
			echo "Nothing under '## [Unreleased]' and no undocumented user-visible changes since $$since (only skipped commit types and documented ones) - '## [$$ver]' stays as it is."; \
		else \
			echo "Nothing under '## [Unreleased]' and no undocumented user-visible changes since $$since (only skipped commit types and documented ones)."; \
			echo "Add a hand-written '## [$$ver]' section if this release still warrants an entry (e.g. translation updates)."; \
		fi; \
		exit 0; \
	fi; \
	[ "$$rc" = 0 ] || { echo "Writing CHANGELOG.md failed" >&2; [ "$$commit" = 1 ] && flow_branch_abort "$$branch"; exit 1; }; \
	if [ "$$mode" = release ]; then \
		if [ -n "$$update" ]; then echo "==> Added the new entries, with what was under '## [Unreleased]', to '## [$$ver]' in CHANGELOG.md and dated it today."; \
		else echo "==> Inserted '## [$$ver]', with what was under '## [Unreleased]', and its link reference into CHANGELOG.md."; fi; \
		title="build(release): update changelog for $$ver"; \
	else \
		if [ -s "$(cache_dir)/changelog_entries" ]; then echo "==> Added the new entries to '## [Unreleased]' in CHANGELOG.md."; \
		else echo "==> Added the '## [Unreleased]' heading to CHANGELOG.md, which had none."; fi; \
		title="docs(changelog): update the unreleased section"; \
	fi; \
	[ -z "$$eol_change" ] || echo "==> Line endings: $$eol_change."; \
	bullets=$$(cat "$(cache_dir)/changelog_entries"); \
	if [ "$$commit" = 1 ]; then \
		git add CHANGELOG.md; \
		flow_branch_finish "$$branch" "$$title" "$$bullets" "$$changelog_pr_body" "$$pr"; exit $$?; \
	fi; \
	cur=$$(git rev-parse --abbrev-ref HEAD); \
	if [ "$$amend" = 1 ]; then \
		git add CHANGELOG.md && git commit --amend --no-edit || exit 1; \
		echo "==> Folded into $$(git log -1 --format='%h %s')."; \
		if [ "$$pr" = 1 ]; then \
			flow_pr "$$cur" "$$base" "$$(git log -1 --format=%s)" "$$(git log -1 --format=%b | sed '/^Signed-off-by:/d')" ""; exit $$?; \
		fi; \
		echo "    Then:"; \
		echo "      git push -u origin $$cur"; \
		if [ "$$mode" = release ]; then \
			echo "    Open a PR against $$base and merge it; afterwards on $$base: git pull && make tag"; \
		else \
			echo "    Open a PR against $$base and merge it."; \
		fi; \
		exit 0; \
	fi; \
	echo "==> Review and extend it, then commit:"; \
	if [ "$$mode" = release ]; then \
		if [ "$$(git log -1 --pretty=%s 2>/dev/null)" = "build(release): bump version to $$ver" ] \
			&& [ "$$(git rev-parse HEAD 2>/dev/null)" != "$$(git rev-parse @{u} 2>/dev/null)" ]; then \
			echo "      git add CHANGELOG.md && git commit --amend --no-edit"; \
			echo "    which folds the changelog into the unpushed bump commit - one commit per release."; \
			echo "    Then:"; \
			echo "      git push -u origin $$cur"; \
			echo "    Open a PR against $$base and merge it; afterwards on $$base: git pull && make tag"; \
		else \
			echo "      git add CHANGELOG.md && git commit -sm '$$title'"; \
		fi; \
	else \
		if [ -z "$$(git branch -r --contains HEAD 2>/dev/null)" ]; then \
			echo "      git add CHANGELOG.md && git commit --amend --no-edit"; \
			echo "    which folds it into the commit it describes ($$(git log -1 --format='%h %s')), or on its own:"; \
		fi; \
		echo "      git add CHANGELOG.md && git commit -sm '$$title'"; \
	fi

# Freeze the current HEAD as a signed release tag. Everything that belongs in the
# release must already be committed (CHANGELOG and all content). Refuses to re-tag,
# and refuses a version outside the range of the branch (version_range): another branch
# may have tagged into it since make version.
# The tag message: the release subject, plus whatever tag_hook appends below it.
# It is written to the build cache because the hook runs between the confirmation
# and the tag, and has to be able to add to it.
tag_message = $(cache_dir)/tag-message

# Runs after the confirmation and before the tag is created, and may append lines
# to $(tag_message). Empty unless a module installs a step here; only one module
# can hold it.
tag_hook ?= :

# Checks the changelog before the confirmation and fails the tag when it is not
# ready. The audit module puts changelog-lint here; without it, make tag only
# looks for the heading of this version in CHANGELOG.md, spelled as the App Store
# accepts it. NO_CHANGELOG_LINT=1 skips either, for a release that is meant to go
# out regardless.
tag_check ?= re=$$(printf '%s' '$(version)' | sed 's/[.]/\\./g'); \
	[ ! -f CHANGELOG.md ] || grep -qE "^\#\# \[?v?$$re(\]|[[:space:]]|$$)" CHANGELOG.md || \
	{ echo "ERROR: no '\#\# [$(version)]' section in CHANGELOG.md - run 'make changelog' (and merge it) first." >&2; exit 1; }

# Checks what a release ships, and fails the tag or the tarball when it carries
# what must not ship. make tag calls it before the confirmation with no argument,
# for the files make stage takes from the checkout; make dist calls it with the
# staged tree before it packs it. The audit module puts secrets-audit here;
# without it, nothing is checked.
ship_check ?= :

tag: check-app
	@ver="$(version)"; \
	git rev-parse --verify --quiet "refs/tags/v$$ver" >/dev/null && { echo "Tag v$$ver already exists - run 'make version' first" >&2; exit 1; }; \
	python3 -c "$$version_range" tag "$$(git rev-parse --abbrev-ref HEAD)" "$$ver" || exit 1; \
	if [ -n "$$(git status --porcelain)" ]; then \
		echo "ERROR: the working tree is not clean, untracked files included - the release is packed from the checkout, so anything only this machine has would reach the tarball and nothing else." >&2; \
		git status --short >&2; exit 1; \
	fi; \
	if [ "$(NO_CHANGELOG_LINT)" = 1 ]; then \
		echo "==> NO_CHANGELOG_LINT=1: the changelog is not checked."; \
	else \
		$(tag_check) || exit 1; \
	fi; \
	$(call ship_check,) || exit 1; \
	echo "############################################################################"; \
	echo "##  About to create the signed tag v$$ver at the CURRENT commit."; \
	echo "##  EVERYTHING that belongs in this release MUST be committed NOW:"; \
	echo "##  CHANGELOG.md (## [$$ver]) and all release content. A tag is frozen."; \
	echo "############################################################################"; \
	printf 'Create and push the signed tag v%s now? [y/N] ' "$$ver"; read yn; \
	if [ "$$yn" = y ] || [ "$$yn" = Y ]; then \
		mkdir -p "$(cache_dir)"; printf 'Release %s\n' "$$ver" > "$(tag_message)"; \
		$(tag_hook) || exit 1; \
		git tag -s "v$$ver" -F "$(tag_message)" || exit 1; \
		$(retry) git push origin "v$$ver" || { echo "The tag v$$ver exists here but not on origin: git push origin v$$ver" >&2; exit 1; }; \
		case "$$(git rev-parse --abbrev-ref HEAD)" in stable*) \
			echo "==> v$$ver belongs to a maintenance line: when you publish its GitHub release,"; \
			echo "    untick 'Set as the latest release', or GitHub shows it above the newer line on main.";; \
		esac; \
		case "$$ver" in *-*) \
			echo "==> v$$ver is a pre-release: tick 'Set as a pre-release' when you publish its GitHub"; \
			echo "    release. It goes to the App Store as a regular release, not as a nightly; servers"; \
			echo "    get it only on the beta, daily or git channel or with --allow-unstable.";; \
		esac; \
	else \
		echo "Aborted. To do it manually:"; \
		echo "  git tag -s v$$ver -m \"Release $$ver\" && git push origin v$$ver"; \
	fi

# The entries of .github/dependabot.yml for a maintenance branch, for make stable-branch.
# Without target-branch an entry checks the manifests of the default branch only, so add
# copies each entry that has none right after it, and after the copies it already has, with
# target-branch: <branch> and an ignore rule: patch updates only for composer, no major
# updates for every other ecosystem, as on the stable branches of nextcloud/server and the
# apps of the nextcloud organisation. github-actions is not copied, the workflows of a
# maintenance branch stay as they were at its tag. An entry that already has a copy for the
# branch, same ecosystem and directories, is skipped. remove drops every entry that targets
# the branch. The file is edited as text, so its comments and line endings stay. Arguments:
# add or remove, the branch, the file, and write to change it; without write it only
# reports. Prints a bullet per entry; exit 0 on a change, 2 when the branch is already
# covered or no entry targets it, 3 when no entry is to be copied.
define dependabot_tool
import re
import sys

action, branch, path = sys.argv[1:4]
write = sys.argv[4:] == ['write']

with open(path, encoding='utf-8', newline='') as f:
    lines = f.read().splitlines(keepends=True)
nl = '\r\n' if lines and lines[0].endswith('\r\n') else '\n'
if lines and not lines[-1].endswith('\n'):
    lines[-1] += nl


def fail(msg):
    print('%s: %s' % (path, msg), file=sys.stderr)
    sys.exit(1)


def indent(s):
    return len(s) - len(s.lstrip(' '))


def empty(s):
    return not s.strip() or s.lstrip().startswith('#')


start = next((i for i, s in enumerate(lines) if re.match(r'updates:\s*(#.*)?$$', s.rstrip())), None)
if start is None:
    fail('no block list under updates:')
# Each entry spans from its "- " line to its last line that is neither blank nor only a
# comment; what follows belongs to the gap before the next entry.
entries, col = [], None
for i in range(start + 1, len(lines)):
    s = lines[i]
    if empty(s):
        continue
    item = re.match(r'( *)-( |$$)', s.rstrip('\r\n'))
    if col is None:
        if not item:
            fail('no block list under updates:')
        col = len(item.group(1))
    if indent(s) < col or (indent(s) == col and not item):
        break
    if indent(s) == col:
        entries.append([i, i + 1])
    else:
        entries[-1][1] = i + 1


def keys(block):
    head = re.match(r' *- +', block[0])
    kcol = len(head.group(0)) if head and block[0].strip() != '-' else indent(block[1])
    found = {}
    for n, s in enumerate(block):
        t = ' ' * kcol + s[kcol:] if n == 0 else s
        m = re.match(r' {%d}([A-Za-z][\w-]*):(.*)' % kcol, t.rstrip('\r\n'))
        if m:
            end = n + 1
            while end < len(block) and (empty(block[end]) or indent(block[end]) > kcol):
                end += 1
            while end > n + 1 and empty(block[end - 1]):
                end -= 1
            value = re.sub(r'\s+#.*', '', m.group(2)).strip().strip('\'"')
            found[m.group(1)] = (n, end, value)
    return kcol, found


def describe(block):
    kcol, k = keys(block)
    eco = k.get('package-ecosystem', (0, 0, ''))[2]
    target = k.get('target-branch', (0, 0, ''))[2]
    d = k.get('directory') or k.get('directories')
    dirs = ''
    if d:
        dirs = ' '.join(re.sub(r'\s+#.*', '', s).strip().lstrip('-').strip().strip('\'"') for s in block[d[0] + 1:d[1]] if not empty(s))
        dirs = (d[2] + ' ' + dirs).strip()
    return kcol, k, eco, target, dirs


info = [describe(lines[a:b]) for a, b in entries]
blank_gap = any(not lines[i].strip() for (_, a), (b, _) in zip(entries, entries[1:]) for i in range(a, b))
bullets, out = [], list(lines)

if action == 'add':
    todo = [n for n, e in enumerate(info) if not e[3] and e[2] != 'github-actions']
    if not todo:
        print('%s: no entry to copy for %s' % (path, branch), file=sys.stderr)
        sys.exit(3)
    # Insert from the bottom up, so the line numbers above stay valid.
    for n in reversed(todo):
        kcol, k, eco, target, dirs = info[n]
        if any(e[3] == branch and e[2] == eco and e[4] == dirs for e in info):
            continue
        at = n
        while at + 1 < len(info) and info[at + 1][3] and info[at + 1][2] == eco and info[at + 1][4] == dirs:
            at += 1
        block = lines[entries[n][0]:entries[n][1]]
        copy = block[:1] + [' ' * kcol + 'target-branch: ' + branch + nl] + block[1:]
        kcol, k = keys(copy)
        types = '"version-update:semver-major", "version-update:semver-minor"' if eco == 'composer' else '"version-update:semver-major"'
        if 'ignore' in k and k['ignore'][2]:
            print('%s: the ignore list of the %s entry is written inline - the copy for %s takes it as it is.' % (path, eco, branch), file=sys.stderr)
        elif 'ignore' in k:
            a, b, _ = k['ignore']
            first = next(s for s in copy[a + 1:b] if not empty(s))
            ii = ' ' * indent(first)
            copy[b:b] = [ii + '- dependency-name: "*"' + nl, ii + '  update-types: [' + types + ']' + nl]
        else:
            ii = ' ' * (kcol + 2)
            copy += [' ' * kcol + 'ignore:' + nl, ii + '- dependency-name: "*"' + nl, ii + '  update-types: [' + types + ']' + nl]
        end = entries[at][1]
        out[end:end] = ([nl] if blank_gap else []) + copy
        bullets.insert(0, '- Copy the %s entry for %s with target-branch: %s, %s' % (eco, dirs or 'its directory', branch,
                       'patch updates only' if eco == 'composer' else 'no major updates'))
elif action == 'remove':
    for n in reversed(range(len(info))):
        kcol, k, eco, target, dirs = info[n]
        if target != branch:
            continue
        a, b = entries[n]
        if a > 0 and not out[a - 1].strip():
            a -= 1
        del out[a:b]
        bullets.insert(0, '- Remove the %s entry for %s that targets %s' % (eco, dirs or 'its directory', branch))
else:
    fail('unknown action %s' % action)

if not bullets:
    sys.exit(2)
if write:
    with open(path, 'w', encoding='utf-8', newline='') as f:
        f.write(''.join(out))
print('\n'.join(bullets))
endef
export dependabot_tool

# Open a stable* maintenance branch from an older release line (maintainer only). Runs on main
# with no uncommitted changes. Lists the release lines that exist as tags, each with the
# stable* branches on origin whose newest tag is in it, prompts for one (empty = abort) and
# validates it: it has a tag and it is older than the current line of main, which is the line
# of the info.xml version on main once that is above the newest tag. Then it prompts for the
# branch name, stableX.Y of the line by default; any name with the stable prefix that exists
# neither locally nor on origin is accepted, since the other targets recognise a maintenance
# branch by that prefix alone and version_range keeps the versions of the branches apart:
# stable0.5 from v0.4.3 for a new minor next to main, stable32 for one Nextcloud major. The
# branch starts at the newest tag of the line, never at main. Before it is created, the
# Nextcloud and PHP ranges at that tag are shown next to those of main, with a note when the
# line still reaches into the Nextcloud versions main covers. After confirmation it creates and
# pushes the branch and prints what comes next. A branch that is on origin already is not
# created again: only the steps on main are offered, and main stays checked out. For an app
# with .tx/config that includes the Transifex sync, which reaches app release lines only
# through .tx/backport on main: after a prompt of its own the new branch goes into that file,
# and .tx/backport into the REUSE.toml annotation of .tx/config. For an app with
# .github/dependabot.yml the same holds for Dependabot, which checks the default branch only
# unless an entry names a target-branch: after a prompt of its own dependabot_tool adds the
# entries for the branch. The steps answered with yes go into one commit on
# ncmake/chore/add-<branch> and one pull request against main, so a rule that requires an
# up-to-date branch does not hold back a second one; the new branch is checked out again
# afterwards. Once the pull request is open, its local branch is deleted, since origin keeps it
# and git switch fetches it again for a change. The name of the new branch is kept in stable
# and the tag it starts from in from_tag, because the flow functions overwrite branch and base.
# Stale remote branches are pruned in a fetch of their own: --prune together with --tags would
# also delete local tags that origin does not have.
# RETIRE=1 undoes the steps on main for a branch that is no longer maintained, through one pull
# request: the branch leaves .tx/backport, which stays even when it is empty, because the bot
# falls back to the server's stable* names only when the file is absent, and its entries leave
# .github/dependabot.yml. Then it offers to delete the branch on origin, unless it has commits
# after its newest tag; the tags and releases stay, and the branch can be opened again from
# that tag. The local branch of its pull request is deleted like the others.
stable-branch: check-app
	@cur=$$(git rev-parse --abbrev-ref HEAD 2>/dev/null); \
	[ "$$cur" = main ] || { echo "make stable-branch must run on 'main' (you are on '$$cur')." >&2; exit 1; }; \
	if [ -n "$$(git status --porcelain --untracked-files=no)" ]; then \
		echo "ERROR: uncommitted changes would move to the new branch - commit or stash them first." >&2; \
		git status --short --untracked-files=no >&2; exit 1; \
	fi; \
	mkdir -p "$(cache_dir)"; \
	dep_tool() { python3 -c "$$dependabot_tool" "$$@"; }; \
	dep_main() { git show main:.github/dependabot.yml > "$(cache_dir)/dependabot.yml" && dep_tool "$$1" "$$2" "$(cache_dir)/dependabot.yml"; }; \
	pr_drop() { git branch -D "$$1" >/dev/null 2>&1 && { echo "==> Deleted the local branch $$1;"; echo "    origin keeps it for the pull request. To change the pull request:"; echo "      git switch $$1"; }; }; \
	if [ -n "$(RETIRE)" ]; then \
		echo "Maintainer target: retires a stable* branch that is no longer maintained."; \
		echo "It takes the branch off .tx/backport and .github/dependabot.yml on main and,"; \
		echo "on request, off origin."; \
		{ $(retry) git fetch --quiet --prune origin && $(retry) git fetch --quiet --tags origin; } || { echo "ERROR: git fetch from origin failed (network?)" >&2; exit 1; }; \
		echo "Maintenance branches on origin (newest tag):"; \
		for b in $$(git for-each-ref --format='%(refname:lstrip=3)' 'refs/remotes/origin/stable*'); do \
			printf '  %-12s %s\n' "$$b" "$$($(git_tags) --list 'v*' --merged "origin/$$b" --sort=-v:refname | head -1)"; \
		done; \
		printf 'Branch to retire (stable*, empty = abort): '; read stable; \
		[ -z "$$stable" ] && { echo "Aborted."; exit 0; }; \
		case "$$stable" in stable?*) ;; *) echo "$$stable does not start with stable: it is no maintenance branch." >&2; exit 1;; esac; \
		todo=; bullets=; retired=; \
		if git show main:.tx/backport 2>/dev/null | tr -s ' \t\r' '\n' | grep -qxF "$$stable"; then todo=.tx/backport; bullets="- Remove $$stable from .tx/backport"; fi; \
		if git cat-file -e main:.github/dependabot.yml 2>/dev/null && dep_main remove "$$stable" >/dev/null; then todo="$${todo:+$$todo and }.github/dependabot.yml"; fi; \
		if [ -z "$$todo" ]; then \
			echo "main names $$stable neither in .tx/backport nor in .github/dependabot.yml."; \
		else \
			printf 'Remove %s from %s on main through a pull request? [y/N] ' "$$stable" "$$todo"; read yn; \
			if [ "$$yn" = y ] || [ "$$yn" = Y ]; then \
				eval "$$branch_flow"; \
				if flow_branch_start "ncmake/chore/retire-$$stable"; then \
					if [ -n "$$bullets" ]; then \
						tr -s ' \t\r' '\n' < .tx/backport | grep -vxF "$$stable" | grep -v '^$$' > "$(cache_dir)/backport"; \
						cat "$(cache_dir)/backport" > .tx/backport; git add .tx/backport; \
					fi; \
					if git cat-file -e main:.github/dependabot.yml 2>/dev/null && b=$$(dep_tool remove "$$stable" .github/dependabot.yml write); then \
						git add .github/dependabot.yml; bullets=$$(printf '%s\n%s' "$$bullets" "$$b" | sed '/^$$/d'); \
					fi; \
					flow_branch_finish "$$branch" "chore: retire $$stable" "$$bullets" "$$stable is no longer maintained. Without it in .tx/backport the Nextcloud Transifex bot stops syncing it, and without its entries in .github/dependabot.yml Dependabot stops opening version updates against it." 1 && retired=1; \
				fi; \
				git switch --quiet main || exit 1; \
				[ -z "$$retired" ] || pr_drop "ncmake/chore/retire-$$stable"; \
			fi; \
		fi; \
		if git rev-parse --verify --quiet "refs/remotes/origin/$$stable" >/dev/null; then \
			t=$$($(git_tags) --list 'v*' --merged "origin/$$stable" --sort=-v:refname | head -1); \
			if [ -z "$$t" ]; then \
				echo "$$stable holds no release tag, so it is not offered for deletion."; \
			elif [ -n "$$(git rev-list "$$t..origin/$$stable")" ]; then \
				echo "$$stable has commits after $$t that no tag holds, so it is not offered for deletion:"; \
				git log --oneline "$$t..origin/$$stable" | sed 's/^/    /'; \
			else \
				printf 'Delete %s on origin? Its tags and releases stay, and make stable-branch opens it again from %s. [y/N] ' "$$stable" "$$t"; read yn; \
				if [ "$$yn" = y ] || [ "$$yn" = Y ]; then \
					$(retry) git push origin --delete "$$stable" || exit 1; \
					if git rev-parse --verify --quiet "refs/heads/$$stable" >/dev/null; then \
						if [ -z "$$(git rev-list "$$t..refs/heads/$$stable")" ]; then git branch -D "$$stable" >/dev/null; \
						else echo "Your local $$stable has commits after $$t and stays: git log $$t..$$stable"; fi; \
					fi; \
				fi; \
			fi; \
		else \
			echo "$$stable is not on origin."; \
		fi; \
		exit 0; \
	fi; \
	echo "Maintainer target: opens a stable* branch for an older release line, which then"; \
	echo "gets its own releases through make version, make changelog and make tag."; \
	{ $(retry) git fetch --quiet --prune origin && $(retry) git fetch --quiet --tags origin; } || { echo "ERROR: git fetch from origin failed (network?)" >&2; exit 1; }; \
	current=$$($(git_tags) --list 'v*' --merged HEAD --sort=-v:refname | head -1 | sed 's/^v//'); \
	[ -n "$$current" ] || { echo "No release tag on main yet - there is no older line to maintain." >&2; exit 1; }; \
	top=$$(printf '%s\n%s\n' "$$current" "$(version)" | $(version_sort) | tail -1); \
	cline=$$(echo "$$top" | cut -d. -f1,2); \
	[ "$$top" = "$$current" ] || echo "main is at $$top in appinfo/info.xml, not tagged yet: its line is $$cline."; \
	held=$$(for b in $$(git for-each-ref --format='%(refname:lstrip=3)' 'refs/remotes/origin/stable*'); do \
		t=$$($(git_tags) --list 'v*' --merged "origin/$$b" --sort=-v:refname | head -1 | sed 's/^v//'); \
		[ -z "$$t" ] || echo "$$(echo "$$t" | cut -d. -f1,2) $$b"; \
	done); \
	newest=$$(git tag --list 'v[0-9]*' --sort=-v:refname | sed 's/^v//' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$$' | awk -F. '!seen[$$1 "." $$2]++'); \
	echo "Release lines (newest tag):"; \
	for t in $$newest; do \
		l=$${t%.*}; note=""; \
		[ "$$l" = "$$cline" ] && note="current line on main"; \
		on=$$(echo "$$held" | awk -v l="$$l" '$$1 == l { printf "%s%s", sep, $$2; sep = ", " }'); \
		[ -z "$$on" ] || note="$${note:+$$note, }newest tag of $$on"; \
		printf '  %-8s v%-10s %s\n' "$$l" "$$t" "$$note"; \
	done; \
	suggest=$$(for t in $$newest; do echo "$${t%.*}"; done | grep -vxF "$$cline" | head -1); \
	printf 'Release line to branch from (X.Y%s, empty = abort): ' "$${suggest:+, e.g. $$suggest}"; read line; \
	[ -z "$$line" ] && { echo "Aborted."; exit 0; }; \
	echo "$$line" | grep -qE '^[0-9]+\.[0-9]+$$' || { echo "Not a X.Y release line: $$line" >&2; exit 1; }; \
	from_tag=$$(git tag --list "v$$line.*" --sort=-v:refname | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$$' | head -1); \
	[ -n "$$from_tag" ] || { echo "There is no tag v$$line.x - no release line $$line to maintain." >&2; exit 1; }; \
	[ "$$line" = "$$cline" ] && { echo "$$line is the current line on main and is released from there." >&2; exit 1; }; \
	older=$$(printf '%s\n%s\n' "$$line" "$$cline" | sort -V | head -1); \
	[ "$$older" = "$$line" ] || { echo "$$line is newer than the current line $$cline on main." >&2; exit 1; }; \
	printf 'Branch name (stable*, empty = stable%s): ' "$$line"; read branch; \
	branch=$${branch:-stable$$line}; \
	case "$$branch" in stable?*) ;; *) echo "$$branch does not start with stable: every target recognises a maintenance branch by that prefix." >&2; exit 1;; esac; \
	git check-ref-format --branch "$$branch" >/dev/null 2>&1 || { echo "Not a valid branch name: $$branch" >&2; exit 1; }; \
	remote=$$($(retry) git ls-remote --heads origin "$$branch") || { echo "ERROR: could not query origin for $$branch (network?)" >&2; exit 1; }; \
	exists=; \
	if [ -n "$$remote" ]; then \
		exists=1; \
		echo "==> $$branch is on origin already: only the steps on main are offered, main stays checked out."; \
	else \
		git rev-parse --verify --quiet "refs/heads/$$branch" >/dev/null && { echo "Branch $$branch already exists locally: git switch $$branch" >&2; exit 1; }; \
		deps='import sys, xml.etree.ElementTree as E; d = E.parse(sys.stdin).getroot().find("dependencies"); g = lambda t, a: (d.find(t).get(a) if d is not None and d.find(t) is not None else None) or "-"; print(g("nextcloud", "min-version"), g("nextcloud", "max-version"), g("php", "min-version"), g("php", "max-version"))'; \
		set -- $$(git show "$$from_tag:appinfo/info.xml" | python3 -c "$$deps" 2>/dev/null); lnmin=$${1:--}; lnmax=$${2:--}; lpmin=$${3:--}; lpmax=$${4:--}; \
		set -- $$(git show "HEAD:appinfo/info.xml" | python3 -c "$$deps" 2>/dev/null); mnmin=$${1:--}; mnmax=$${2:--}; mpmin=$${3:--}; mpmax=$${4:--}; \
		echo "==> $$branch starts at $$from_tag, the newest tag of the line (not at main)."; \
		printf '    %-10s %-14s %s\n' "" "Nextcloud" "PHP" "$$from_tag" "$$lnmin - $$lnmax" "$$lpmin - $$lpmax" "main" "$$mnmin - $$mnmax" "$$mpmin - $$mpmax"; \
		case "$$mnmin" in [0-9]*) \
			cap=$$(( $${mnmin%%.*} - 1 )); \
			case "$$lnmax" in [0-9]*) over=$$([ "$${lnmax%%.*}" -gt "$$cap" ] && echo 1);; *) over=1;; esac; \
			if [ -n "$$over" ]; then \
				echo "Note: main requires Nextcloud $${mnmin%%.*}, so $$branch usually ends at $$cap. Set max-version=\"$$cap\""; \
				echo "      on <nextcloud> in appinfo/info.xml with the first PR against $$branch."; \
			fi;; \
		esac; \
		printf 'Create %s from %s and push it to origin? [y/N] ' "$$branch" "$$from_tag"; read yn; \
		if [ "$$yn" != y ] && [ "$$yn" != Y ]; then \
			echo "Aborted. To do it manually:"; \
			echo "  git switch -c $$branch $$from_tag && git push -u origin $$branch"; exit 0; \
		fi; \
		git switch -c "$$branch" "$$from_tag" || exit 1; \
		$(retry) git push -u origin "$$branch" || exit 1; \
	fi; \
	home=$$([ -n "$$exists" ] && echo main || echo "$$branch"); \
	stable=$$branch; tx=; dep=; reuse_note=; \
	if git cat-file -e main:.tx/config 2>/dev/null; then \
		if git show main:.tx/backport 2>/dev/null | tr -s ' \t\r' '\n' | grep -qxF "$$stable"; then \
			tx=listed; \
		else \
			printf 'Add %s to .tx/backport on main through a pull request? [y/N] ' "$$stable"; read yn; \
			tx=declined; if [ "$$yn" = y ] || [ "$$yn" = Y ]; then tx=failed; fi; \
		fi; \
	fi; \
	if git cat-file -e main:.github/dependabot.yml 2>/dev/null; then \
		dep_main add "$$stable" >/dev/null; \
		case $$? in \
		1) dep=unreadable;; \
		2) dep=listed;; \
		3) dep=none;; \
		*) printf 'Add %s to .github/dependabot.yml on main through a pull request? [y/N] ' "$$stable"; read yn; \
			dep=declined; if [ "$$yn" = y ] || [ "$$yn" = Y ]; then dep=failed; fi;; \
		esac; \
	fi; \
	if [ "$$tx" = failed ] || [ "$$dep" = failed ]; then \
		git switch --quiet main || exit 1; \
		eval "$$branch_flow"; \
		opened=; \
		if flow_branch_start "ncmake/chore/add-$$stable"; then \
			todo=; bullets=; tx_in=; dep_in=; text="make stable-branch opened $$stable."; \
			if [ "$$tx" = failed ]; then \
				mkdir -p .tx "$(cache_dir)"; \
				if [ -s .tx/backport ] && [ -n "$$(tail -c 1 .tx/backport)" ]; then echo >> .tx/backport; fi; \
				echo "$$stable" >> .tx/backport; \
				git add .tx/backport; \
				bullets="- Add $$stable to .tx/backport"; \
				if [ -f REUSE.toml ] && ! grep -qF '.tx/backport' REUSE.toml; then \
					if grep -qF '".tx/config"' REUSE.toml; then \
						awk 'done || /^[ \t]*#/ || !/"\.tx\/config"/ { print; next } /^[ \t]*path[ \t]*=[ \t]*"\.tx\/config"/ { sub(/"\.tx\/config"/, "[\".tx/backport\", \".tx/config\"]"); print; done = 1; next } { sub(/"\.tx\/config"/, "\".tx/backport\", \".tx/config\""); print; done = 1 }' \
							REUSE.toml > "$(cache_dir)/REUSE.toml" && mv "$(cache_dir)/REUSE.toml" REUSE.toml && git add REUSE.toml; \
						bullets=$$(printf '%s\n%s' "$$bullets" "- Cover .tx/backport in REUSE.toml together with .tx/config"); \
					else \
						reuse_note=1; \
					fi; \
				fi; \
				todo=.tx/backport; tx_in=1; \
				text="$$text The Nextcloud Transifex bot syncs only the branches .tx/backport lists."; \
			fi; \
			if [ "$$dep" = failed ] && b=$$(dep_tool add "$$stable" .github/dependabot.yml write); then \
				git add .github/dependabot.yml; bullets=$$(printf '%s\n%s' "$$bullets" "$$b" | sed '/^$$/d'); \
				todo="$${todo:+$$todo and }.github/dependabot.yml"; dep_in=1; \
				text="$$text Dependabot checks the default branch only, unless an entry names a target-branch: these copies of the entries check the manifests of $$stable and open their pull requests against it, with patch updates only for composer and no major updates otherwise, as on the stable branches of Nextcloud. Security updates always run on the default branch."; \
			fi; \
			if [ -z "$$todo" ]; then \
				flow_branch_abort "$$branch"; \
			elif flow_branch_finish "$$branch" "chore: add $$stable to $$todo" "$$bullets" "$$text" 1; then \
				opened=1; [ -z "$$tx_in" ] || tx=opened; [ -z "$$dep_in" ] || dep=opened; \
			fi; \
		fi; \
		branch=$$stable; \
		git switch --quiet "$$home" || exit 1; \
		[ -z "$$opened" ] || pr_drop "ncmake/chore/add-$$stable"; \
	fi; \
	if [ -z "$$exists" ]; then \
		echo "==> $$branch is on origin and checked out. Next:"; \
		echo "    - Protect it like main: $(if $(gh_slug),https://github.com/$(gh_slug)/settings/rules,in the repository settings)"; \
		echo "    - Changes reach $$branch through PRs against it. A backport:"; \
		echo "        git switch -c <branch> $$branch && git cherry-pick -x <commit>"; \
		echo "      -x records the original commit in the message."; \
		echo "    - Release from it: on $$branch, make version, make changelog, make tag. Its"; \
		echo "      versions lie above $$from_tag and below the next tag of a newer line, and make"; \
		echo "      version shows that range. When you publish the GitHub release, untick"; \
		echo "      'Set as the latest release'."; \
		echo "    - The workflows on $$branch stay as they were at $$from_tag; comment and scheduled"; \
		echo "      events run the workflows of the default branch. A workflow main gained later,"; \
		echo "      for example one whose check your rules require, comes over on $$branch with:"; \
		echo "        make workflows-install W=<name> PR=1"; \
	else \
		echo "==> $$branch on main:"; \
	fi; \
	if git cat-file -e main:.tx/config 2>/dev/null; then \
		echo "    - Transifex: the Nextcloud sync bot only reaches $$branch when .tx/backport on"; \
		echo "      main lists it, and that list replaces the server's stable* names."; \
		case "$$tx" in \
		listed) echo "      .tx/backport on main already lists $$branch.";; \
		opened) echo "      The pull request above adds it; merge it."; \
			[ -z "$$reuse_note" ] || echo "      REUSE.toml has no annotation for .tx/config: cover .tx/backport in that PR.";; \
		failed) echo "      The pull request that adds it was not opened, see the messages above.";; \
		*) echo "      Add it through a PR against main, one branch per line:"; \
			echo "        git switch -c <branch> main && echo $$branch >> .tx/backport"; \
			if git cat-file -e main:REUSE.toml 2>/dev/null && ! git show main:REUSE.toml 2>/dev/null | grep -qF '.tx/backport'; then \
				echo "      and add .tx/backport next to .tx/config in REUSE.toml."; \
			fi;; \
		esac; \
		echo "    - The bot pushes its commits directly: add nextcloud-bot to the bypass list of"; \
		echo "      the rule that protects $$branch, as on main. It needs write access as a"; \
		echo "      collaborator first: $(if $(gh_slug),https://github.com/$(gh_slug)/settings/access,the repository settings)"; \
	fi; \
	if git cat-file -e main:.github/dependabot.yml 2>/dev/null; then \
		echo "    - Dependabot checks the manifests of $$branch only through entries in"; \
		echo "      .github/dependabot.yml on main that name it as target-branch."; \
		case "$$dep" in \
		listed) echo "      It has them for $$branch already.";; \
		none) echo "      It has no entry to copy for $$branch.";; \
		opened) echo "      The pull request above adds them; merge it.";; \
		unreadable|failed) echo "      They were not added, see the messages above.";; \
		*) echo "      To add them later, run make stable-branch again and name $$branch.";; \
		esac; \
		echo "      Security updates always run on main: they reach $$branch as backports."; \
	fi

# == Build ==

# A failed build ends with the line that names the cause. Composer, npm, pnpm,
# yarn and the bundlers print their summary last (the path of the npm debug log,
# the usage of a composer command, a stack trace), and the cause above it.
# build_logged runs a command with its output on the terminal and in a file of
# the temporary directory d, and when it fails, prints the first line of that
# output that has the form of an error, prefixed with the tool, as its last line.
# A line that only announces the message (it ends in a colon, or it is the
# "Problem 1" or "[...Exception]" heading of composer, or the "ERROR in <module>"
# of webpack) is quoted with the next line that is not empty; under a composer
# problem, the line that only says a package is locked gives way to the
# requirement after it. The fields npm puts before its message (code, path,
# command, ...) and the warnings of a nested npm are passed over, and quoted only
# when no other line has the form of an error. Where no line has that form,
# nothing is added. Where retry.sh tried the step again after a lost connection,
# only the output after its last WARNING counts.
define build_error_awk
function trim(s) { gsub(/[ \t]+/, " ", s); sub(/^ /, "", s); sub(/ $$/, "", s); return s }
{ gsub(/\033\[[0-9;]*[A-Za-z]/, ""); sub(/\r$$/, "") }
/^WARNING: .* failed \(exit [0-9]+\); try [0-9]+ of [0-9]+ in [0-9]+ seconds\.$$/ { head = ""; meta = ""; res = ""; next }
res != "" { next }
head != "" && / is locked to version .* an update of this package was not requested\.$$/ { next }
head != "" { if (NF) res = substr(head " " trim($$0), 1, 300); next }
/^npm (error|ERR!) / || /^ERROR/ || /^error / || /\[ERROR\]/ || /ERR_PNPM_/ || /error TS[0-9]+:/ ||
	/^(\[[^ ]+\] )?[A-Za-z]*Error: / || /: (command )?not found$$/ || /^ *Problem [0-9]+ *$$/ || /^- Required package / ||
	/^ *\[[^ ]*(Exception|Error)\] *$$/ || /^In [^ ]+ line [0-9]+:$$/ || /^Script .* returned with error code [0-9]+$$/ {
	line = trim($$0)
	if (line ~ /^npm (error|ERR!) ((code|errno|syscall|path|cwd|signal|command)( |$$)|npm (warn|WARN) )/) { if (meta == "") meta = line; next }
	if (line ~ /:$$/ || line ~ /^Problem [0-9]+$$/ || line ~ /^\[.*\]$$/ || line ~ /^ERROR in /) { head = line; next }
	res = substr(line, 1, 300); next
}
END { if (res != "") print res; else if (head != "") print substr(head, 1, 300); else if (meta != "") print substr(meta, 1, 300) }
endef
export build_error_awk
build_logged = { $(2); echo $$? >"$$d/rc"; } 2>&1 | tee "$$d/log"; \
	rc=$$(cat "$$d/rc" 2>/dev/null || echo 1); \
	if [ "$$rc" != 0 ]; then line=$$(awk "$$build_error_awk" "$$d/log"); [ -z "$$line" ] || echo "$(1) stopped at: $$line" >&2; fi; \
	[ "$$rc" = 0 ]

# The scripts of composer.json that move dependencies into a prefixed namespace
# but run on no install event: a script that pre-install-cmd, post-install-cmd,
# pre-autoload-dump and post-autoload-dump do not reach, through @<name> or
# composer [run-script] <name>, that itself or through the scripts it calls
# regenerates the autoloader (dump-autoload), and whose own commands name a path
# below a shipped directory which is missing and which .gitignore ignores, so
# only a build writes it. Of those, a script that another of them calls is left
# out. One line per script, its name and that path. Arguments: the shipped
# directories besides vendor/ and composer/, which the install itself writes.
define composer_scope_tool
import json
import os
import re
import subprocess
import sys

try:
    with open('composer.json', encoding='utf-8') as f:
        scripts = json.load(f).get('scripts')
except (OSError, ValueError, AttributeError):
    sys.exit(0)
if not isinstance(scripts, dict) or not sys.argv[1:]:
    sys.exit(0)

CALL = re.compile(r'(?:^|[\s;&|(])(?:@|composer(?:\.phar)?\s+(?:run(?:-script)?\s+)?)([\w:.-]+)')
DUMP = re.compile(r'\bdump-?autoload\b')
PATH = re.compile(r'(?<![\w./-])(?:\./)?((?:' + '|'.join(map(re.escape, sys.argv[1:])) + r')/[\w.-]+)')
INSTALL = ('pre-install-cmd', 'post-install-cmd', 'pre-autoload-dump', 'post-autoload-dump')


def commands(name):
    v = scripts.get(name)
    v = [v] if isinstance(v, str) else v if isinstance(v, list) else []
    return [c for c in v if isinstance(c, str)]


def reach(names):
    seen, todo = set(), list(names)
    while todo:
        n = todo.pop()
        if n in seen:
            continue
        seen.add(n)
        todo.extend(m.group(1) for c in commands(n) for m in CALL.finditer(c) if m.group(1) in scripts)
    return seen


def ignored(path):
    return subprocess.run(['git', 'check-ignore', '-q', '--', path + '/'], stdout=subprocess.DEVNULL,
                          stderr=subprocess.DEVNULL).returncode == 0


installed = reach([n for n in INSTALL if n in scripts])
found = {}
for name in scripts:
    if name in installed or re.match(r'(pre|post)-', name):
        continue
    if not any(DUMP.search(c) for n in reach([name]) for c in commands(n)):
        continue
    paths = [p for p in dict.fromkeys(PATH.findall('\n'.join(commands(name)))) if not os.path.exists(p) and ignored(p)]
    if paths:
        found[name] = paths[0]
for name, path in found.items():
    if not any(name in reach([o]) for o in found if o != name):
        print(name, path)
endef
export composer_scope_tool

# Build the app's dependencies and frontend. What runs is auto-detected (see the
# build heuristics at the top) and routed to its container via RUNTIME. PHP=min so
# packaging resolves dependencies against the support floor (php_min).
# A script that composer_scope_tool names runs after the install; where it names
# more than one, the build stops and names them, because which one an app's
# release runs is not in its files.
# A step that fails on a lost connection, while composer or the package manager
# fetches, runs again through retry.sh on its terms; build_net_errors are the
# messages of such a failure, and any other failure ends the build at once. A
# cached retry.sh from before --when lacks the option, and the step runs once.
build_net_errors = curl error (7|35|52|56) while downloading|ECONNRESET
build: container_try = $(if $(ncmake_retry_sh),$(if $(shell grep -lF 'when=$$2' "$(ncmake_retry_path)" 2>/dev/null),sh "$(ncmake_retry_path)" --when '$(build_net_errors)'))
build: PHP := min
build: check-app
	@echo "==> Building via RUNTIME=$(RUNTIME)"
	@if [ -n "$(php_build_cmd)" ]; then \
		d=$$(mktemp -d) && trap 'rm -rf "$$d"' EXIT || exit 1; \
		$(if $(composer_vendor_require),echo "composer: $(composer_vendor_require) requires vendor/autoload.php";) \
		app="$(php_app)"; min="$(php_min)"; \
		if [ "$$app" != "$$min" ]; then echo "composer: building on PHP $$min, the floor of Nextcloud $(nc_eol), the newest end-of-life major; the app's own floor is $${app:+PHP }$${app:-unknown}"; fi; \
		echo "+ $(php_build_cmd)"; \
		$(call build_logged,composer,$(php_run) 'export COMPOSER_IGNORE_PLATFORM_REQ="$$($(php_ignored_ext))"; $(php_build_cmd)') || exit 1; \
		if [ -n "$(php_build_scope)" ]; then \
			scope=$$(python3 -c "$$composer_scope_tool" $(scope_dirs)); \
			if [ $$(printf '%s' "$$scope" | grep -c .) -gt 1 ]; then \
				echo "ERROR: composer: these scripts write a path the install leaves missing, and no install event runs them:" >&2; \
				printf '%s\n' "$$scope" | sed 's/^/         /' >&2; \
				echo "       Set php_build_cmd in ncmake.mk to the install and the script the release runs." >&2; \
				exit 1; \
			fi; \
			if [ -n "$$scope" ]; then \
				set -- $$scope; \
				echo "composer: $$2 is missing after the install; script $$1 writes it, and no install event runs it"; \
				echo "+ composer run-script --no-dev $$1"; \
				$(call build_logged,composer,$(php_run) 'export COMPOSER_IGNORE_PLATFORM_REQ="$$($(php_ignored_ext))"; composer run-script --no-dev '"$$1") || exit 1; \
			fi; \
		fi; \
	else echo "(composer: nothing to build)"; fi
	@if [ -n "$(node_build_cmd)" ]; then \
		d=$$(mktemp -d) && trap 'rm -rf "$$d"' EXIT || exit 1; \
		$(if $(node_cd),echo "npm: the frontend is in js/ (js/package.json) and builds there";) \
		if [ -z "$(node_lock)" ]; then echo "npm: no lock file, so the dependencies are resolved anew and this build is not reproducible" >&2; fi; \
		echo "+ $(node_build_cmd)"; $(call build_logged,$(node_pm),$(node_run) '$(if $(filter npm,$(node_pm)),$(node_npm_setup))$(node_pm_setup)$(node_build_cmd)') || exit 1; \
	else echo "(npm: nothing to build)"; fi

# Generic pass-through into the throwaway containers: run any composer or npm
# command inside the same containers 'make build' uses, so the host needs no
# toolchain even for the dev setup, e.g.:
#   make composer ARGS=install         install dependencies INCLUDING dev tools
#   make composer ARGS="test:unit"     run a composer script
#   make npm ARGS="run test"           run the frontend tests
composer: check-app
	@test -n "$(ARGS)" || { echo >&2; echo "Usage: make composer ARGS=\"<composer arguments>\"" >&2; echo >&2; exit 1; }
	@echo "==> composer $(ARGS) (RUNTIME=$(RUNTIME))"
	@$(php_run) 'composer $(ARGS)'

# Static analysis. Runs 'composer psalm' on analysis_image (the ceiling of Nextcloud master)
# because psalm needs a recent runtime, while the analysed PHP level stays pinned through
# psalm.xml. PHP=max is the default, but pin it here so the target is independent of it.
# ARGS is forwarded to psalm past composer's own options (composer psalm -- ...), so
# flags like --show-info=true reach psalm instead of being eaten by composer.
# Install the dev tools first: make composer ARGS=install - the recipe guards this
# and aborts with that hint when psalm is not present yet.
psalm: PHP := max
psalm: check-app
	@test -e vendor/bin/psalm || { echo >&2; echo "ERROR: dev tools not installed - run 'make composer ARGS=install' first." >&2; echo >&2; exit 1; }
	@echo "==> psalm ($(active_php_image), RUNTIME=$(RUNTIME))"
	@$(php_run) 'composer psalm $(if $(strip $(ARGS)),-- $(ARGS))'

# Coding style. Runs 'composer cs:check', with FIX=1 'composer cs:fix', on php_image (the
# PHP floor), not on analysis_image: PHP CS Fixer refuses a PHP minor newer than the
# syntax it knows, and the ceiling of Nextcloud master can be one. The floor is also
# where the lint-php-cs workflow of Nextcloud runs it. ARGS is forwarded past
# composer's own options, as for psalm. The dev tools come from make composer
# ARGS=install; the recipe aborts with that hint when php-cs-fixer is not present.
cs: PHP := min
cs: check-app
	@test -e vendor/bin/php-cs-fixer || { echo >&2; echo "ERROR: dev tools not installed - run 'make composer ARGS=install' first." >&2; echo >&2; exit 1; }
	@echo "==> composer $(if $(FIX),cs:fix,cs:check) ($(active_php_image), RUNTIME=$(RUNTIME))"
	@$(php_run) 'composer $(if $(FIX),cs:fix,cs:check) $(if $(strip $(ARGS)),-- $(ARGS))'

npm: check-app
	@test -n "$(ARGS)" || { echo >&2; echo "Usage: make npm ARGS=\"<npm arguments>\"" >&2; echo >&2; exit 1; }
	@echo "==> npm $(ARGS)$(if $(node_cd), in js/) (RUNTIME=$(RUNTIME))"
	@$(node_run) '$(node_cd)$(node_npm_setup)npm $(ARGS)'

# REUSE compliance check (https://reuse.software) with the official fsfe/reuse
# container image; RUNTIME=bare expects the reuse tool on the host. ARGS is
# forwarded to reuse lint, e.g. --json for a machine-readable report.
# The REUSE Specification requires LICENSES/ of every compliant project, and
# REUSE.toml or the deprecated .reuse/dep5 are the other ways to state licensing.
# A repository with none of them never claimed compliance, so linting it would only
# list every file; FORCE=1 lints it anyway. It reads nothing of appinfo/info.xml
# and runs in any repository.
# A file can name a license whose text LICENSES/ lacks, as the ncmake stub brings
# MIT into an app under another license. FIX=1 downloads the text of every such
# SPDX license before the lint. reuse download --all is not used: for a missing
# LicenseRef- it creates an empty file, which the lint takes for the text, so
# a LicenseRef- is named for its text to be written by hand.
reuse:
	@echo "==> reuse lint (RUNTIME=$(RUNTIME))"
	@if [ -z "$(FORCE)" ] && [ ! -d LICENSES ] && [ ! -e REUSE.toml ] && [ ! -e .reuse/dep5 ]; then \
		echo "Not set up for REUSE: no LICENSES/, REUSE.toml or .reuse/dep5. FORCE=1 lints it anyway."; \
		exit 1; \
	fi
ifneq ($(FIX),)
	@missing=$$($(reuse_run) lint --json | python3 -c 'import json, sys; print(" ".join(json.load(sys.stdin)["non_compliant"]["missing_licenses"]))') \
		|| { echo "ERROR: reuse lint --json gave no report to read the missing licenses from." >&2; exit 1; }; \
	spdx=; refs=; \
	for l in $$missing; do case $$l in LicenseRef-*) refs="$$refs $$l" ;; *) spdx="$$spdx $$l" ;; esac; done; \
	if [ -n "$$spdx" ]; then $(reuse_run) download $$spdx || exit 1; else echo "No SPDX license text is missing."; fi; \
	for l in $$refs; do echo "$$l is no SPDX license: write its text into LICENSES/$$l.txt by hand."; done
endif
	@out=$$($(reuse_run) lint $(ARGS)); rc=$$?; printf '%s\n' "$$out"; \
	if [ "$$rc" != 0 ] && [ -z "$(FIX)" ] && printf '%s\n' "$$out" | grep '^\* Missing licenses: ' | grep -qvx '\* Missing licenses: 0'; then \
		echo "FIX=1 downloads the missing license texts into LICENSES/." >&2; \
	fi; \
	exit $$rc

# Abort (do not ship a broken file set) when a build output is missing. Only
# gitignored outputs are demanded: a committed js/ or vendor/ ships as-is. A
# target that stages only to install the app, install-test and runtime-audit,
# sets build_skip to its name: without the build there is nothing to install, so
# it says it was skipped, with a line that starts with SKIPPED:, and the cause
# is the build.
build_skip  =
build_error = $(if $(build_skip),SKIPPED: $(build_skip) needs the build:,ERROR:)
check-build:
	@if [ -n "$(need_npm)" ] && [ -n "$(js_ignored)" ] && { [ ! -d js ] || [ -z "$$(ls -A js 2>/dev/null)" ]; }; then \
		echo >&2; echo "$(build_error) js/ is missing or empty - run 'make build' first." >&2; echo >&2; exit 1; \
	fi
	@if [ -n "$(need_npm)" ] && [ -n "$(js_out_ignored)" ] && ! git ls-files -o -i --exclude-standard --directory -- js 2>/dev/null | grep -qv '^js/node_modules/'; then \
		echo >&2; echo "$(build_error) the build output of the frontend in js/ is missing - run 'make build' first." >&2; echo >&2; exit 1; \
	fi
	@if [ -n "$(need_composer)" ] && [ -n "$(vendor_ignored)" ] && [ ! -f vendor/autoload.php ]; then \
		echo >&2; echo "$(build_error) vendor/autoload.php is missing - run 'make build' first." >&2; echo >&2; exit 1; \
	fi

# Materialize the shipped runtime file set once, under the APP ID (the checkout
# directory name may differ). dist tars this staging tree, rsync deploys it - one
# mechanism, one source of truth.
# --prune-empty-dirs: git tracks no empty directory and krankerl packs files
# only, so no store tarball carries one. An empty directory here is the submodule
# placeholder of a vendor package or one whose files .nextcloudignore removed.
stage: check-app check-build
	@rm -rf "$(stage_dir)"
	@mkdir -p "$(stage_dir)/$(app_id)"
	rsync -a --relative --prune-empty-dirs $(stage_excludes) $(addprefix ./,$(keep_existing)) "$(stage_dir)/$(app_id)/"

# Build the distribution tarball from the staged file set, once ship_check passed
# on it.
dist: stage
	@$(call ship_check,$(patsubst $(CURDIR)/%,%,$(stage_dir))/$(app_id))
	@rm -rf "$(dist_dir)"
	@mkdir -p "$(dist_dir)"
	tar czf "$(tarball)" -C "$(stage_dir)" "$(app_id)"
	@echo "Built: $(tarball)"

# == Integrity check ==
# Holds a tree against the appinfo/signature.json inside it. It needs no key, so
# it is core and not part of mk/integrity.mk: the release runner has no developer
# modules and runs it as the gate in front of dist for every app marked as signed.
# The signing steps stay in the module and use the tool defined here.

# The public certificate, committed to the repository. It is what marks an app as
# signed - neither the server nor the App Store keeps that record - and it pins the
# certificate the release runner holds the signature against, so a file signed with
# any other key is caught there. It lies outside the keep model and never ships.
integrity_certificate ?= .ncmake/certificate.crt

# What to sign or check: the staged tree by default, DIR=<path> for a tree that
# already exists elsewhere - a deployed app, an unpacked release. TARBALL=<file>
# is checked from an extraction under the build cache.
integrity_dir   = $(if $(DIR),$(DIR),$(stage_dir)/$(app_id))
integrity_untar = $(cache_dir)/integrity-tarball

# The tool: plain python3 (a core requirement anyway), written to the build cache
# at run time - the same pattern the workflow manager uses for its own tool.
define integrity_tool
import base64
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile

# The names ExcludeFileByNameFilterIterator drops: what a desktop or an admin can
# leave in an app directory without the app knowing about it.
EXCLUDED_NAMES = (
    '.DS_Store',
    '.directory',
    '.rnd',
    '.webapp',
    'Thumbs.db',
    'nextcloud-init-sync.lock',
)
EXCLUDED_PATTERNS = (re.compile(r'^\.webapp-nextcloud-(\d+\.){2}(\d+)(-r\d+)?$$'),)
SIGNATURE_PATH = 'appinfo/signature.json'
PSS = ['-pkeyopt', 'rsa_padding_mode:pss', '-pkeyopt', 'rsa_pss_saltlen:0', '-pkeyopt', 'rsa_mgf1_md:sha512']


def fail(message):
    sys.exit('ERROR: %s' % message)


def write_json(path, report):
    # Beside the target first and renamed over it, as the analysers write theirs,
    # so a run that stops on the way leaves an existing file whole.
    scratch = os.path.join(os.path.dirname(os.path.abspath(path)), '.%s.%d.tmp' % (os.path.basename(path), os.getpid()))
    try:
        with open(scratch, 'w', encoding='utf-8', newline='\n') as handle:
            handle.write(json.dumps(report, indent=2) + '\n')
        os.replace(scratch, path)
    except OSError as error:
        if os.path.exists(scratch):
            os.remove(scratch)
        fail('could not write the JSON file: %s' % error)


def is_excluded(name):
    return name in EXCLUDED_NAMES or any(p.match(name) for p in EXCLUDED_PATTERNS)


def collect(root):
    hashes = {}
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames.sort()
        for name in sorted(filenames):
            if is_excluded(name):
                continue
            path = os.path.join(dirpath, name)
            relative = os.path.relpath(path, root).replace(os.sep, '/')
            if relative == SIGNATURE_PATH:
                continue
            digest = hashlib.sha512()
            with open(path, 'rb') as handle:
                for chunk in iter(lambda: handle.read(1 << 20), b''):
                    digest.update(chunk)
            hashes[relative] = digest.hexdigest()
    return dict(sorted(hashes.items()))


def payload(hashes):
    # What the signature covers: PHP json_encode over the ksorted map - compact,
    # non-ASCII as \uXXXX, and the slash escaped. The verifier re-sorts and
    # re-encodes, so the order in the file is free but the escaping is not.
    text = json.dumps(hashes, separators=(',', ':'), sort_keys=True, ensure_ascii=True)
    return text.replace('/', '\\/').encode('ascii')


def openssl(arguments, stdin=None):
    result = subprocess.run(['openssl'] + arguments, input=stdin,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if result.returncode != 0:
        fail('openssl %s: %s' % (arguments[0], result.stderr.decode('utf-8', 'replace').strip()))
    return result.stdout


def fingerprint(certificate):
    text = openssl(['x509', '-in', certificate, '-noout', '-fingerprint', '-sha256'])
    return text.decode('ascii', 'replace').strip().split('=', 1)[-1].upper()


def common_name(certificate):
    subject = openssl(['x509', '-in', certificate, '-noout', '-subject', '-nameopt', 'RFC2253'])
    found = re.search(r'CN=([^,]+)', subject.decode('utf-8', 'replace'))
    return found.group(1).strip() if found else ''


def sign(root, app_id, key, certificate):
    name = common_name(certificate)
    if name != app_id:
        fail('certificate CN is "%s" but the app id is "%s" - the server rejects that pairing' % (name, app_id))
    hashes = collect(root)
    signature = openssl(['pkeyutl', '-sign', '-inkey', key, '-rawin', '-digest', 'sha1'] + PSS,
                        payload(hashes))
    with open(certificate, 'r', encoding='utf-8') as handle:
        pem = handle.read().strip()
    # phpseclib writes the PEM with CRLF and no trailing newline; an occ-signed app
    # carries it that way, so a file written here stays comparable to one of those.
    pem = pem.replace('\r\n', '\n').replace('\n', '\r\n')
    document = {
        'hashes': hashes,
        'signature': base64.b64encode(signature).decode('ascii'),
        'certificate': pem,
    }
    target = os.path.join(root, 'appinfo', 'signature.json')
    os.makedirs(os.path.dirname(target), exist_ok=True)
    with open(target, 'w', encoding='utf-8', newline='\n') as handle:
        handle.write(json.dumps(document, indent=4).replace('/', '\\/'))
    print('Signed %d files -> %s' % (len(hashes), target))


# Paths shown per group on the console; the JSON lists them all.
GROUP_SHOWN = 10
# What a group of paths of one file class has in common.
GROUP_TEXT = {
    'EXTRA_FILE': 'are not in signature.json',
    'FILE_MISSING': 'are in signature.json but not in the tree',
    'INVALID_HASH': 'differ from their hash in signature.json',
}


def shipped(path, keep):
    # Whether a path lies inside the keep model: below a kept directory or a kept file.
    head = path.split('/', 1)[0]
    return any(fnmatch.fnmatchcase(head, pattern) for pattern in keep)


def group(problems, keep):
    # The problems of one file class below one top-level directory, or at the root,
    # are one cause seen many times: a signature made over another tree than the one
    # checked lists thousands of files that are not there. Each group becomes one
    # finding with its paths as the lines after the text, a single path stays one of
    # its own.
    groups, order = {}, []
    for kind, detail in problems:
        if kind not in GROUP_TEXT:
            order.append((kind, None, [detail]))
            continue
        key = (kind, detail.split('/', 1)[0] + '/' if '/' in detail else '')
        if key not in groups:
            groups[key] = []
            order.append((kind, key[1], groups[key]))
        groups[key].append(detail)
    findings = []
    for kind, where, details in order:
        if where is None:
            findings.append({'level': 'warn', 'id': kind, 'file': None,
                             'lines': ['no location  %s' % kind, details[0]]})
        elif len(details) == 1:
            findings.append({'level': 'warn', 'id': kind, 'file': details[0],
                             'lines': ['%s  %s' % (details[0], kind)]})
        else:
            text = ['%d files %s %s.' % (len(details), 'below %s' % where if where else 'in the app root',
                                         GROUP_TEXT[kind])]
            # Signed paths outside the keep model say how the signature was made: over
            # a tree that held them, such as a checkout with its build dependencies.
            outside = sum(not shipped(d, keep) for d in details) if kind == 'FILE_MISSING' and keep else 0
            if outside:
                text.append('%s outside what ncmake ships, so the signature was made over another'
                            ' tree than the one a release ships, such as a checkout with its build'
                            ' dependencies; make integrity-sign signs the staged tree.' % (
                                'All of them lie' if outside == len(details) else '%d of them lie' % outside))
            findings.append({'level': 'warn', 'id': kind, 'file': where or None, 'count': len(details),
                             'lines': ['%s  %s' % (where or './', kind)] + text + details})
    return findings


def check(root, app_id, pinned=None, trusted=None, report=None, keep=None):
    outcome = {'root': root, 'app': app_id, 'state': 'unsigned', 'certificate': None, 'pinned': pinned,
              'rootCert': trusted, 'files': None, 'findings': []}
    if trusted and not os.path.isfile(trusted):
        fail('ROOT_CERT not found: %s' % trusted)
    path = os.path.join(root, 'appinfo', 'signature.json')
    if not os.path.isfile(path):
        if report:
            write_json(report, outcome)
        fail('%s not found - the app would not be integrity-checked at all' % path)
    with open(path, 'r', encoding='utf-8') as handle:
        document = json.load(handle)
    expected = document['hashes']
    actual = collect(root)

    # The three classes Checker::verify reports, in its order.
    problems = [('EXTRA_FILE', name) for name in sorted(set(actual) - set(expected))]
    problems += [('FILE_MISSING', name) for name in sorted(set(expected) - set(actual))]
    problems += [('INVALID_HASH', name) for name in sorted(set(expected) & set(actual))
                 if expected[name] != actual[name]]

    with tempfile.TemporaryDirectory() as scratch:
        certificate = os.path.join(scratch, 'certificate.crt')
        with open(certificate, 'w', encoding='utf-8', newline='') as handle:
            handle.write(document['certificate'])
        name = common_name(certificate)
        # The server takes core besides the app id, the CN of the server's own files.
        if name not in (app_id, 'core'):
            problems.append(('CERTIFICATE_CN', '%s, expected %s' % (name, app_id)))
        # Against the committed certificate: the hashes and the signature agree with
        # each other in any self-signed file, so only the pin says the key was the
        # app's own. It is the check the release runner is there for.
        if pinned and fingerprint(certificate) != fingerprint(pinned):
            problems.append(('CERTIFICATE_MISMATCH', 'not the certificate in %s' % pinned))
        # Every certificate in the file is a trust anchor, as loadCA makes it on the
        # server, and the dates are not checked, as Checker::verify does not.
        if trusted:
            verified = subprocess.run(['openssl', 'verify', '-partial_chain', '-no_check_time',
                                       '-CAfile', trusted, certificate],
                                      stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            if verified.returncode != 0:
                problems.append(('CERTIFICATE_UNTRUSTED', 'not issued by a certificate in %s' % trusted))
        public_key = os.path.join(scratch, 'certificate.pub')
        with open(public_key, 'wb') as handle:
            handle.write(openssl(['x509', '-in', certificate, '-pubkey', '-noout']))
        data = os.path.join(scratch, 'payload')
        with open(data, 'wb') as handle:
            handle.write(payload(expected))
        raw = os.path.join(scratch, 'signature')
        with open(raw, 'wb') as handle:
            handle.write(base64.b64decode(document['signature']))
        result = subprocess.run(['openssl', 'pkeyutl', '-verify', '-pubin', '-inkey', public_key,
                                 '-rawin', '-digest', 'sha1', '-sigfile', raw, '-in', data] + PSS,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if result.returncode != 0:
            problems.append(('INVALID_SIGNATURE', result.stderr.decode('utf-8', 'replace').strip()
                             or 'the signature does not match the hashes in the file'))

    outcome['state'] = 'invalid' if problems else 'valid'
    outcome['certificate'] = name
    outcome['files'] = {'signed': len(expected), 'found': len(actual)}
    # One [!] finding per cause, shaped as the analysers shape theirs: a file class
    # names the path or the directory of its group, the others a detail.
    findings = group(problems, keep)
    outcome['findings'] = findings
    if report:
        write_json(report, outcome)

    print('%s: %d files in signature.json, %d in %s' % (app_id, len(expected), len(actual), root))
    for f in findings:
        if 'count' not in f:
            print('  %-21s %s' % (f['id'], f['file'] or f['lines'][1]))
            continue
        print('  %-21s %s' % (f['id'], ' '.join(f['lines'][1:-f['count']])))
        for path in f['lines'][-f['count']:][:GROUP_SHOWN]:
            print('  %-21s   %s' % ('', path))
        if f['count'] > GROUP_SHOWN:
            print('  %-21s   and %d more%s' % ('', f['count'] - GROUP_SHOWN, '' if report else '; JSON=<file> lists them all'))
    if not problems:
        print('  no errors found, signature valid for CN=%s' % name)
    # The root is the server's resources/codesigning/root.crt, which ncmake does not
    # carry: without one given, who issued the certificate stays open.
    if trusted:
        print('  issuer checked against %s' % trusted)
    else:
        print('  issuer not checked: ROOT_CERT=<file> holds the certificate against a root')
    if problems:
        sys.exit(1)


if len(sys.argv) < 4:
    sys.exit('usage: ncmake_integrity.py sign <root> <app id> <key> <certificate>\n'
             '       ncmake_integrity.py check [--root-cert=<file>] [--json-file=<file>] [--keep=<names>] <root> <app id> [<pinned certificate>]')
if sys.argv[1] == 'sign':
    sign(sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5])
elif sys.argv[1] == 'check':
    options = dict(a[2:].split('=', 1) for a in sys.argv[2:] if a.startswith('--') and '=' in a)
    positional = [a for a in sys.argv[2:] if not a.startswith('--')]
    check(positional[0], positional[1], positional[2] if len(positional) > 2 else None,
          options.get('root-cert') or None, options.get('json-file') or None,
          options.get('keep', '').split() or None)
else:
    sys.exit('unknown command: %s' % sys.argv[1])
endef
export integrity_tool

integrity_run = mkdir -p "$(cache_dir)" && printf '%s\n' "$$integrity_tool" > "$(cache_dir)/ncmake_integrity.py" && python3 "$(cache_dir)/ncmake_integrity.py"

integrity-check: check-app $(if $(or $(DIR),$(TARBALL)),,stage)
	@if [ -n "$(TARBALL)" ]; then \
		test -f "$(TARBALL)" || { echo "ERROR: tarball not found: $(TARBALL)" >&2; exit 1; }; \
		rm -rf "$(integrity_untar)"; mkdir -p "$(integrity_untar)"; \
		tar xzf "$(TARBALL)" -C "$(integrity_untar)"; \
		root="$(integrity_untar)/$(app_id)"; \
	else \
		root="$(integrity_dir)"; \
	fi; \
	$(integrity_run) check $(if $(ROOT_CERT),--root-cert="$(ROOT_CERT)") $(if $(JSON),--json-file="$(JSON)") \
		--keep="$(keep_dirs) $(keep_files) $(keep_extra) $(addsuffix .license,$(keep_files) $(keep_extra))" \
		"$$root" "$(app_id)" $(wildcard $(integrity_certificate))

# == Local deploy ==

# The web server user of the target instance: owns the deployed files, and occ
# runs as it. Override in ncmake.mk when your instance differs.
web_user ?= www-data

# Deploy the staged runtime file set straight into an apps/ directory via rsync -
# the same files as the dist tarball, without packing and unpacking. Works locally
# and over SSH. TARGET is the apps/ PARENT directory; the app subdir is appended
# automatically. Run 'make build' first so vendor/ (no dev) and js/ are
# production-ready.
# OCC=1 runs the full refresh cycle around the sync: occ app:disable, rsync,
# chown to $(web_user), occ app:enable. occ is expected at <apps-dir>/../occ and
# runs as $(web_user) (via sudo unless you already are that user); on a remote
# TARGET every step goes through ssh, so the ssh user needs the rights for sudo
# and chown. Without OCC=1 only the rsync happens and the finishing commands are
# printed ready for copy and paste.
rsync: stage
	@test -n "$(TARGET)" || { echo >&2; echo "Usage: make rsync TARGET=<apps-dir | user@host:apps-dir> [OCC=1]" >&2; echo >&2; exit 1; }
	@t="$(TARGET)"; t="$${t%/}"; \
	case "$$t" in \
	  *:*) host="$${t%%:*}"; dir="$${t#*:}";; \
	  *)   host="";          dir="$$t";; \
	esac; \
	app_dir="$$dir/$(app_id)"; \
	if [ -z "$$host" ] && [ "$$(id -un)" = "$(web_user)" ]; then occ_run="php $${dir%/*}/occ"; \
	else occ_run="sudo -u $(web_user) php $${dir%/*}/occ"; fi; \
	run() { if [ -n "$$host" ]; then ssh "$$host" "$$1"; else eval "$$1"; fi; }; \
	if [ -n "$(OCC)" ]; then \
		echo "+ $$occ_run app:disable $(app_id)"; \
		run "$$occ_run app:disable $(app_id)" || echo "(app:disable failed - continuing; first deploy?)"; \
	fi; \
	echo "rsync -> $$t/$(app_id)/"; \
	rsync -a --delete "$(stage_dir)/$(app_id)/" "$$t/$(app_id)/" || exit 1; \
	if [ -n "$(OCC)" ]; then \
		echo "+ chown -R $(web_user): $$app_dir"; run "chown -R $(web_user): $$app_dir" || exit 1; \
		echo "+ $$occ_run app:enable $(app_id)"; run "$$occ_run app:enable $(app_id)" || exit 1; \
	else \
		echo; \
		echo "Deployed without the occ cycle. Finish$${host:+ on $$host} (copy & paste):"; \
		echo "  chown -R $(web_user): $$app_dir && $$occ_run app:enable $(app_id)"; \
		echo "Next time 'make rsync TARGET=$(TARGET) OCC=1' runs app:disable, rsync, chown and app:enable in one go."; \
	fi

# The container CLI used by 'make cp'. Deliberately independent of RUNTIME:
# builds may prefer podman while the Nextcloud instance runs under docker
# (e.g. All-in-One), so docker is preferred here.
ENGINE ?= $(if $(have_docker),docker,$(if $(have_podman),podman,))

# Deploy the staged runtime file set into a RUNNING container's apps/ directory -
# for instances whose filesystem rsync cannot reach from outside, e.g. Nextcloud
# All-in-One. TARGET uses docker-cp syntax (<container>:<apps-dir>); the app
# subdir is appended automatically and replaced as a whole, so removed files
# disappear too.
# OCC=1 runs the full refresh cycle inside the container: occ app:disable, copy,
# chown to $(web_user), occ app:enable. occ is invoked in the form the All-in-One
# documentation uses ('exec --user www-data ... php occ'), with occ resolved at
# <apps-dir>/../occ. The printed copy-and-paste lines carry -it because they are
# meant for an interactive terminal; the automated calls run without a TTY and
# therefore without -it.
cp: stage
	@test -n "$(ENGINE)" || { echo >&2; echo "ERROR: no container CLI found (docker/podman)." >&2; echo >&2; exit 1; }
	@t="$(TARGET)"; c="$${t%%:*}"; d="$${t#*:}"; \
	if [ -z "$$t" ] || [ "$$c" = "$$t" ] || [ -z "$$c" ] || [ -z "$$d" ]; then \
		echo >&2; echo "Usage: make cp TARGET=<container>:<apps-dir> [OCC=1]" >&2; echo >&2; exit 1; \
	fi; \
	d="$${d%/}"; app_dir="$$d/$(app_id)"; occ="$${d%/*}/occ"; \
	occ_run="$(ENGINE) exec --user $(web_user) $$c php $$occ"; \
	if [ -n "$(OCC)" ]; then \
		echo "+ $$occ_run app:disable $(app_id)"; \
		$$occ_run app:disable $(app_id) || echo "(app:disable failed - continuing; first deploy?)"; \
	fi; \
	echo "$(ENGINE) cp -> $$c:$$app_dir/"; \
	{ $(ENGINE) exec "$$c" rm -rf "$$app_dir" && \
	  $(ENGINE) cp "$(stage_dir)/$(app_id)" "$$c:$$d/"; } || exit 1; \
	if [ -n "$(OCC)" ]; then \
		echo "+ $(ENGINE) exec $$c chown -R $(web_user): $$app_dir"; \
		$(ENGINE) exec "$$c" chown -R "$(web_user):" "$$app_dir" || exit 1; \
		echo "+ $$occ_run app:enable $(app_id)"; \
		$$occ_run app:enable $(app_id) || exit 1; \
	else \
		echo; \
		echo "Deployed without the occ cycle. Finish (copy & paste):"; \
		echo "  $(ENGINE) exec $$c chown -R $(web_user): $$app_dir && $(ENGINE) exec --user $(web_user) -it $$c php $$occ app:enable $(app_id)"; \
		echo "Next time 'make cp TARGET=$(TARGET) OCC=1' runs app:disable, copy, chown and app:enable in one go."; \
	fi

# == Utility ==

# Remove all build artifacts (including stage and cache)
clean:
	rm -rf build

# Remove every git-ignored build output for a true from-scratch rebuild: runs 'clean' first
# (build/), then vendor/, node_modules/, js/, caches and the nested dependency repos composer
# leaves behind, via 'git clean -dffX' (-X = ignored files only, so untracked source stays;
# the second -f also clears those nested git repos). git clean lists each removed path.
dist-clean: clean
	git clean -dffX

# List the images of every container CLI on the host with their size, when ncmake last
# used them and where they come from, and remove the ones picked: by number at the
# prompt, or by OWN=1 and OLD=1 for scripts. The flags never pick a foreign image or
# one a container uses. rmi runs without -f, so an image that a container uses or
# another tag names stays, whoever picked it. An image is matched to the record of its
# CLI by reference, with docker.io/ and library/ dropped, because podman lists the
# full name where docker lists the short one. A removed image leaves the record, so
# the next run that needs it pulls it as ncmake's own again. The space freed is the
# difference in the CLI's own accounting, which counts a shared layer once.
image-clean:
	@clis="$(image_clis)"; now=$$(date +%s); idle=$$(($(IMAGE_IDLE_MIN) * 60)); $(image_rec_fn) \
	test -n "$$clis" || { echo "No container CLI found (podman/docker), no image to list."; exit 0; }; \
	for cli in $$clis; do command -v "$$cli" >/dev/null || { echo "ERROR: $$cli not found." >&2; exit 1; }; done; \
	norm() { n=$${1#docker.io/}; echo "$${n#library/}"; }; \
	bytes() { "$$1" system df --format "{{.Type}}|{{.Size}}" 2>/dev/null | awk -F"|" '$$1 == "Images" { v = $$2; gsub(/ /, "", v); u = v; sub(/^[0-9.]+/, "", u); m = 1; if (u == "kB" || u == "KB") m = 1e3; else if (u == "MB") m = 1e6; else if (u == "GB") m = 1e9; else if (u == "TB") m = 1e12; printf "%.0f\n", v * m }'; }; \
	age() { [ -n "$$1" ] || return 0; a=$$((now - $$1)); \
		if [ $$a -lt 3600 ]; then echo "$$((a / 60)) min ago"; elif [ $$a -lt 172800 ]; then echo "$$((a / 3600)) h ago"; else echo "$$((a / 86400)) d ago"; fi; }; \
	list=$$(mktemp) || exit 1; trap 'rm -f "$$list"' EXIT; \
	for cli in $$clis; do \
		ids=$$("$$cli" ps -aq 2>/dev/null); used=; rec=$$(recfile "$$cli"); \
		[ -z "$$ids" ] || used=$$("$$cli" container inspect --format "{{.Image}}" $$ids 2>/dev/null | sed "s/^sha256://"); \
		used=" $$(echo $$used) "; \
		"$$cli" images --no-trunc --format "{{.ID}}|{{.Repository}}|{{.Tag}}|{{.Size}}" 2>/dev/null \
		| while IFS="|" read -r id repo tag size; do \
			id=$${id#sha256:}; ref=; own=; last=; \
			[ "$$repo" = "<none>" ] || [ "$$tag" = "<none>" ] || ref=$$repo:$$tag; \
			if [ -n "$$ref" ] && [ -f "$$rec" ]; then key=$$(norm "$$ref"); \
				while read -r c r i o u k; do [ "$$c" = "$$cli" ] && [ "$$(norm "$$r")" = "$$key" ] && own=$$o last=$$u; done <"$$rec"; fi; \
			case "$$used" in *" $$id "*) st="in use" ;; \
			*) if [ "$$own" = 1 ]; then st=ncmake; elif [ "$$own" = 2 ]; then st=built; elif [ -n "$$own" ]; then st=ncmake-used; \
			   elif [ -z "$$ref" ]; then st=dangling; else st=foreign; fi ;; esac; \
			echo "$$cli|$${ref:-$$id}|$${ref:-$$(printf %.12s "$$id")}|$$size|$$last|$$st|$$rec"; \
		done; \
	done >"$$list"; \
	n=$$(wc -l <"$$list"); [ "$$n" -gt 0 ] || { echo "No container images on this host."; exit 0; }; \
	pick=; i=0; \
	printf "%5s  %-6s  %9s  %-11s  %-11s  %s\n" "" CLI size "last used" status image; \
	while IFS="|" read -r cli target name size last st rec; do i=$$((i + 1)); mark=" "; \
		if { [ -n "$(OWN)" ] && [ "$$st" = ncmake ]; } || \
		   { [ -n "$(OLD)" ] && { [ "$$st" = dangling ] || { { [ "$$st" = ncmake ] || [ "$$st" = built ]; } && [ $$((now - $${last:-0})) -ge $$idle ]; }; }; }; then \
			mark="*"; pick="$$pick $$i"; fi; \
		printf "%s%4d  %-6s  %9s  %-11s  %-11s  %s\n" "$$mark" "$$i" "$$cli" "$$size" "$$(age "$$last")" "$$st" "$$name"; \
	done <"$$list"; \
	if [ -z "$(OWN)$(OLD)" ]; then \
		[ -z "$(DRY)" ] && [ -t 0 ] || exit 0; \
		printf "Images to remove (numbers or ranges, e.g. 1 3-5; empty removes nothing): "; read -r ans || ans=; \
		for t in $$(echo "$$ans" | tr "," " "); do \
			case "$$t" in *[!0-9-]*|-*|*-|*-*-*) echo "ERROR: not a number or a range: $$t" >&2; exit 1 ;; esac; \
			a=$${t%-*}; b=$${t#*-}; \
			[ "$$a" -ge 1 ] && [ "$$a" -le "$$b" ] && [ "$$b" -le "$$n" ] || { echo "ERROR: outside 1-$$n: $$t" >&2; exit 1; }; \
			while [ "$$a" -le "$$b" ]; do pick="$$pick $$a"; a=$$((a + 1)); done; \
		done; \
	fi; \
	test -n "$$pick" || { echo "Nothing to remove."; exit 0; }; \
	if [ -n "$(DRY)" ]; then echo "DRY=1: the images marked * would be removed."; exit 0; fi; \
	before=0; for cli in $$clis; do x=$$(bytes "$$cli"); before=$$((before + $${x:-0})); done; \
	i=0; while IFS="|" read -r cli target name size last st rec; do i=$$((i + 1)); \
		case " $$pick " in *" $$i "*) ;; *) continue ;; esac; \
		if err=$$("$$cli" rmi "$$target" 2>&1 >/dev/null </dev/null); then \
			echo "removed  $$cli $$name"; \
			if [ -f "$$rec" ] && tmp=$$(mktemp "$$rec.XXXXXX"); then share "$$tmp"; key=$$(norm "$$target"); \
				while read -r c r i2 o u k; do [ "$$c" = "$$cli" ] && [ "$$(norm "$$r")" = "$$key" ] || echo "$$c $$r $$i2 $$o $$u $$k"; done <"$$rec" >"$$tmp" \
				&& mv -f "$$tmp" "$$rec" || rm -f "$$tmp"; fi; \
		else echo "stays    $$cli $$name: $$(echo "$$err" | head -n 1)"; fi; \
	done <"$$list"; \
	after=0; for cli in $$clis; do x=$$(bytes "$$cli"); after=$$((after + $${x:-0})); done; \
	[ "$$before" -gt 0 ] || exit 0; d=$$((before - after)); [ $$d -ge 0 ] || d=0; \
	echo "Freed: $$(awk -v b=$$d 'BEGIN { if (b >= 1e9) printf "%.2f GB", b / 1e9; else printf "%.0f MB", b / 1e6 }')"

# List what the per-machine cache holds, entry by entry, with its size, last change
# and status, and remove the entries picked: by number at the prompt, or every one
# with all or ALL=1. The cache directory follows NCMAKE_DIR, XDG_CACHE_HOME or the
# directory of NCMAKE and may hold files of the user, so a file ncmake does not know
# is foreign and never removed, and the directory goes only once it is empty. An
# entry a running ncmake container mounts is in use and stays, and so does last-run
# while one runs, since the idle removal of the images reads it.
cache-clean:
	@dir="$(ncmake_cache)"; now=$$(date +%s); \
	[ -d "$$dir" ] && cd "$$dir" || { echo "No ncmake cache at $$dir."; exit 0; }; pdir=$$(pwd -P); \
	age() { [ -n "$$1" ] && [ "$$1" -gt 0 ] || return 0; a=$$((now - $$1)); \
		if [ $$a -lt 3600 ]; then echo "$$((a / 60)) min ago"; elif [ $$a -lt 172800 ]; then echo "$$((a / 3600)) h ago"; else echo "$$((a / 86400)) d ago"; fi; }; \
	mtime() { m=0; for p in "$$@"; do t=$$(stat -c %Y "$$p" 2>/dev/null || stat -f %m "$$p" 2>/dev/null); [ "$${t:-0}" -le "$$m" ] || m=$$t; done; echo "$$m"; }; \
	human() { awk -v k="$$1" 'BEGIN { if (k >= 1048576) printf "%.1f GB", k / 1048576; else if (k >= 1024) printf "%.0f MB", k / 1024; else printf "%d kB", k }'; }; \
	list=$$(mktemp) && mf=$$(mktemp) || exit 1; trap 'rm -f "$$list" "$$mf"' EXIT; \
	ids=; for c in $(image_engines); do i=$$("$$c" ps -q --filter label=ncmake 2>/dev/null); [ -z "$$i" ] || { ids="$$ids $$i"; \
		"$$c" inspect --format '{{range .Mounts}}{{println .Source}}{{end}}' $$i >>"$$mf" 2>/dev/null; }; done; \
	used() { for p in "$$@"; do awk -v a="$$dir/$$p" -v b="$$pdir/$$p" '$$0 == a || $$0 == b || index($$0, a "/") == 1 || index($$0, b "/") == 1 { f = 1 } END { exit !f }' "$$mf" && return 0; done; return 1; }; \
	add() { st=$$1 name=$$2 note=$$3; shift 3; [ "$$st" = foreign ] || ! used "$$@" || st="in use"; \
		echo "$$st|$$name|$$note|$$(du -sk "$$@" 2>/dev/null | awk '{ s += $$1 } END { print s + 0 }')|$$(mtime "$$@")|$$*" >>"$$list"; }; \
	etag() { [ ! -e "$$1.etag" ] || echo "$$1.etag"; }; \
	mrefs=; for f in * .[!.]* ..?*; do [ -e "$$f" ] || continue; case "$$f" in \
		*.new) add leftover "$$f" "left by an interrupted download" "$$f" ;; \
		*.etag) [ -e "$${f%.etag}" ] || add leftover "$$f" "the ETag of a file no longer here" "$$f" ;; \
		Makefile-*) add ncmake "$$f" "the core of ref $${f#Makefile-}" "$$f" $$(etag "$$f") ;; \
		*.mk-*) r=$${f#*.mk-}; case " $$mrefs " in *" $$r "*) ;; *) mrefs="$$mrefs $$r" ;; esac ;; \
		image-sources-*) add ncmake "$$f" "the registry list of ref $${f#image-sources-}" "$$f" $$(etag "$$f") ;; \
		php-Containerfile) add ncmake "$$f" "the Containerfile of the PHP build image, from ncmake-images" "$$f" $$(etag "$$f") ;; \
		retry.sh-*) add ncmake "$$f" "the retry of every network call, of ref $${f#retry.sh-}" "$$f" $$(etag "$$f") ;; \
		lib-*) add ncmake "$$f/" "the analyser libraries of ref $${f#lib-}" "$$f" ;; \
		*.mjs) add leftover "$$f" "an analyser library where an older ncmake kept it" "$$f" $$(etag "$$f") ;; \
		npm|corepack|yarn) add ncmake "$$f/" "the download cache of $$f" "$$f" ;; \
		last-run) if [ -n "$$ids" ]; then st="in use"; else st=ncmake; fi; add "$$st" "$$f" "the last container run, read by the idle removal of the images" "$$f" ;; \
		node|tools) [ -d "$$f" ] || add foreign "$$f" "" "$$f" ;; \
		*) add foreign "$$f" "" "$$f" ;; \
	esac; done; \
	for r in $$mrefs; do set --; for m in *.mk-"$$r" *.mk-"$$r".etag; do [ ! -e "$$m" ] || set -- "$$@" "$$m"; done; \
		add ncmake "*.mk-$$r" "the developer modules of ref $$r; only make dev-init brings them back" "$$@"; done; \
	if [ -d node ]; then for f in node/* node/.[!.]* node/..?*; do [ -e "$$f" ] || continue; case "$${f#node/}" in \
		v*-linux-*) add ncmake "$$f/" "Node.js $${f#node/}" "$$f" ;; \
		index.json) add ncmake "$$f" "the release index of nodejs.org" "$$f" ;; \
		.fetch.*|index.json.*) add leftover "$$f" "left by an interrupted download" "$$f" ;; \
		*) add foreign "$$f" "" "$$f" ;; \
	esac; done; fi; \
	if [ -d tools ]; then for f in tools/* tools/.[!.]* tools/..?*; do [ -e "$$f" ] || continue; case "$${f#tools/}" in \
		zizmor-*|actionlint-*|shellcheck-*|hadolint-*|yamllint-*) t=$${f#tools/}; add ncmake "$$f/" "$${t%%-*} $${t#*-}, fetched by the lint module" "$$f" ;; \
		gitleaks-*) t=$${f#tools/}; add ncmake "$$f/" "gitleaks $${t#*-}, fetched for secrets-audit" "$$f" ;; \
		php-parser-*) t=$${f#tools/}; add ncmake "$$f/" "nikic/php-parser $${t##*-}, fetched for php-audit" "$$f" ;; \
		markdown-*|web-*) t=$${f#tools/}; add ncmake "$$f/" "the npm packages of lint-$${t%%-*}, fetched by the lint module" "$$f" ;; \
		.fetch.*) add leftover "$$f" "left by an interrupted download" "$$f" ;; \
		*) add foreign "$$f" "" "$$f" ;; \
	esac; done; fi; \
	n=$$(wc -l <"$$list"); [ "$$n" -gt 0 ] || { echo "The ncmake cache at $$dir is empty."; exit 0; }; \
	if [ -n "$(ALL)" ] && [ -n "$$ids" ]; then echo "ERROR: an ncmake container is running; ALL=1 waits until none does." >&2; exit 1; fi; \
	echo "ncmake cache: $$dir"; pick=; i=0; \
	printf "%5s  %9s  %-11s  %-8s  %s\n" "" size changed status entry; \
	while IFS="|" read -r st name note size last paths; do i=$$((i + 1)); mark=" "; \
		if [ -n "$(ALL)" ] && [ "$$st" != foreign ]; then mark="*"; pick="$$pick $$i"; fi; \
		printf "%s%4d  %9s  %-11s  %-8s  %s%s\n" "$$mark" "$$i" "$$(human "$$size")" "$$(age "$$last")" "$$st" "$$name" "$${note:+  $$note}"; \
	done <"$$list"; \
	if [ -z "$(ALL)" ]; then \
		[ -z "$(DRY)" ] && [ -t 0 ] || exit 0; \
		printf "Entries to remove (numbers or ranges, e.g. 1 3-5, or all; empty removes nothing): "; read -r ans || ans=; \
		ans=$$(echo "$$ans" | tr "," " "); \
		case " $$ans " in *" all "*) \
			[ -z "$$ids" ] || { echo "ERROR: an ncmake container is running; all waits until none does." >&2; exit 1; }; \
			pick=$$(awk -F"|" '$$1 != "foreign" { printf " %d", NR }' "$$list"); ans= ;; esac; \
		for t in $$ans; do \
			case "$$t" in *[!0-9-]*|-*|*-|*-*-*) echo "ERROR: not a number or a range: $$t" >&2; exit 1 ;; esac; \
			a=$${t%-*}; b=$${t#*-}; \
			[ "$$a" -ge 1 ] && [ "$$a" -le "$$b" ] && [ "$$b" -le "$$n" ] || { echo "ERROR: outside 1-$$n: $$t" >&2; exit 1; }; \
			while [ "$$a" -le "$$b" ]; do pick="$$pick $$a"; a=$$((a + 1)); done; \
		done; \
	fi; \
	test -n "$$pick" || { echo "Nothing to remove."; exit 0; }; \
	if [ -n "$(DRY)" ]; then echo "DRY=1: the entries marked * would be removed."; exit 0; fi; \
	freed=0; i=0; while IFS="|" read -r st name note size last paths; do i=$$((i + 1)); \
		case " $$pick " in *" $$i "*) ;; *) continue ;; esac; \
		case "$$st" in foreign|"in use") echo "stays    $$name: $$st"; continue ;; esac; \
		if rm -rf $$paths; then echo "removed  $$name"; freed=$$((freed + size)); else echo "stays    $$name: could not be removed"; fi; \
	done <"$$list"; \
	rmdir node tools 2>/dev/null; cd / && rmdir "$$dir" 2>/dev/null && echo "removed  $$dir, empty now"; \
	echo "Freed: $$(human "$$freed")"

# The Containerfile of the PHP floor image, from which the ncmake-images repository
# publishes php_image. It needs no app.
php-containerfile:
	@$(php_containerfile_need) && cat "$(php_containerfile)"

# Show where the image record of each container CLI lives, and for rootful docker
# ask again whether to share it in /var/lib/ncmake, which an earlier no declined.
image-setup:
	@clis="$(image_clis)"; $(image_rec_fn) \
	test -n "$$clis" || { echo "No container CLI found (podman/docker), no image record to set up."; exit 0; }; \
	for cli in $$clis; do echo "$$cli: image record $$(recfile "$$cli" again)"; done

# Fetch the newest ncmake Makefile over this one (the per-machine cache in stub
# mode, the committed copy otherwise).
self-update:
	@$(retry) curl -fsSL "$(ncmake_url)" -o "$(this_ncmake)" && rm -f "$(this_ncmake).etag" && echo "ncmake updated: $(this_ncmake)"

# Install the skills of the ncmake repository for AI coding assistants, or bring
# existing copies up to date: every directory below skills/ with all its files, which
# the assistant reads only when the skill sends it there. Everything comes from the
# same NCMAKE_REF as this Makefile, so a pinned app gets the skills that describe its
# own ncmake. One call to the trees API lists every file, so a new skill or reference
# needs no change here; a file the ref no longer has is removed, or the assistant
# would go on reading a description of something that is gone. The stub for Claude
# Code copies the frontmatter of the fetched SKILL.md byte for byte, since lint-agents
# fails a stub that differs from its skill. Inside this repository the stub names the
# skill relative to its root, so the committed stub holds on every checkout; in any
# other place it names the absolute path. The references/ of a copy that an older
# ncmake installed into .claude/skills/<name>/ go, as the stub replaces that copy.
# Unlike the cached Makefile the copies never refresh themselves, which is why this
# target says whether each changed.
skill-install:
	@$(if $(filter-out undefined,$(origin skill_dir)),echo "ERROR: skill_dir ($(origin skill_dir)) is no longer read; set skill_root instead: the directory that receives .agents/skills/ and .claude/skills/ (default \$$HOME; . for this repository alone)" >&2; exit 1;) \
	root="$(abspath $(skill_root))"; \
	tok="$${GITHUB_TOKEN:-$$GH_TOKEN}"; \
	set -- -fsSL -H 'User-Agent: ncmake'; \
	test -z "$$tok" || set -- "$$@" -H "Authorization: Bearer $$tok"; \
	files=$$($(retry) curl "$$@" "https://api.github.com/repos/ernolf/ncmake/git/trees/$(ncmake_ref)?recursive=1" \
		| python3 -c 'import json,sys; d=json.load(sys.stdin); d.get("truncated") and sys.exit(2); [print(e["mode"], e["path"][7:]) for e in d["tree"] if e["type"] == "blob" and e["path"].startswith("skills/") and e["path"].count("/") >= 2]' 2>/dev/null) \
		&& test -n "$$files" \
		|| { echo "ERROR: could not list the skills (network? ref '$(ncmake_ref)'?)" >&2; exit 1; }; \
	execs=$$(printf '%s\n' "$$files" | awk '$$1 == "100755" { print $$2 }'); \
	for n in $$(printf '%s\n' "$$files" | sed 's#^[^ ]* ##; s#/.*##' | sort -u); do \
		d="$$root/.agents/skills/$$n"; s="$$root/.claude/skills/$$n"; \
		list=$$(printf '%s\n' "$$files" | awk -v n="$$n/" 'index($$2, n) == 1 { print substr($$2, length(n) + 1) }'); \
		fresh=1; test -f "$$d/SKILL.md" && fresh=0; changed=0; \
		for p in $$list; do \
			f="$$d/$$p"; mkdir -p "$${f%/*}" || exit 1; \
			$(retry) curl -fsSL "$(ncmake_raw)/skills/$$n/$$p" -o "$$f.new" \
				|| { rm -f "$$f.new"; echo "ERROR: could not fetch $(ncmake_raw)/skills/$$n/$$p (network? ref '$(ncmake_ref)'?)" >&2; exit 1; }; \
			if cmp -s "$$f.new" "$$f"; then rm -f "$$f.new"; else mv "$$f.new" "$$f" && changed=1; fi; \
			case " $$(echo $$execs) " in *" $$n/$$p "*) chmod +x "$$f";; esac; \
		done; \
		for f in $$(find "$$d" -type f); do \
			case " $$(echo $$list) " in *" $${f#$$d/} "*) ;; *) rm -f "$$f" && changed=1 && echo "  removed: $$f";; esac; \
		done; \
		find "$$d" -mindepth 1 -type d -empty -delete; \
		for f in "$$s"/references/*.md; do \
			test -f "$$f" || continue; \
			rm -f "$$f" && changed=1 && echo "  removed: $$f (the skill is now in $$d)"; \
		done; \
		test ! -d "$$s/references" || rmdir "$$s/references" 2>/dev/null || true; \
		if [ "$$root" = "$(CURDIR)" ]; then at=".agents/skills/$$n/SKILL.md"; where=" in the root of this repository"; \
		else at="$$d/SKILL.md"; where=""; fi; \
		mkdir -p "$$s" || exit 1; \
		awk 'NR == 1 { if ($$0 != "---") exit 1; print; next } !fm { print; if ($$0 == "---") fm = 1; next } !c && /^<!--/ { c = 1; print "" } c { print; if (/-->/) exit; next } NF { exit }' "$$d/SKILL.md" > "$$s/SKILL.md.new" \
			|| { rm -f "$$s/SKILL.md.new"; echo "ERROR: $$d/SKILL.md does not begin with a frontmatter" >&2; exit 1; }; \
		printf '\n# %s\n\nRead `%s`%s and follow it; the files it names lie beside it.\n' "$$n" "$$at" "$$where" >> "$$s/SKILL.md.new"; \
		if cmp -s "$$s/SKILL.md.new" "$$s/SKILL.md"; then rm -f "$$s/SKILL.md.new"; else mv "$$s/SKILL.md.new" "$$s/SKILL.md" && changed=1; fi; \
		if [ $$fresh = 1 ]; then echo "Skill $$n installed ($(ncmake_ref)): $$d, stub $$s/SKILL.md"; \
		elif [ $$changed = 0 ]; then echo "Skill $$n is up to date ($(ncmake_ref)): $$d"; \
		else echo "Skill $$n updated ($(ncmake_ref)): $$d, stub $$s/SKILL.md"; fi; \
	done

# Fetch the optional developer modules (mk/*.mk in the ncmake repo) into the
# per-machine cache. Discovery is dynamic: whatever modules the repo ships for
# the selected NCMAKE_REF is what lands here, so new modules appear without
# touching this file. The modules load on every subsequent make run, in every
# app on this machine; 'make dev-clean' removes them again (the plain user view).
# Listing them is the one call that goes to the API rather than to raw: anonymous
# it allows 60 requests per hour and counts them per source IP, which on a hosted
# CI runner is shared with every other job on that machine and answers 403 every
# so often. GITHUB_TOKEN or GH_TOKEN, where the environment offers one, raises
# that to 5000; a workstation usually has neither and does not need one.
# The analyser libraries the modules fetched beside themselves go afterwards, as
# with dev-clean: the TTL would otherwise keep a library older than the module
# that runs it, and the next target that needs one fetches its current version.
dev-init:
	@mkdir -p "$(ncmake_cache)"
	@echo "==> Fetching ncmake developer modules ($(ncmake_ref))..."
	@tok="$${GITHUB_TOKEN:-$$GH_TOKEN}"; \
	set -- -fsSL -H 'User-Agent: ncmake'; \
	test -z "$$tok" || set -- "$$@" -H "Authorization: Bearer $$tok"; \
	names=$$($(retry) curl "$$@" "https://api.github.com/repos/ernolf/ncmake/contents/mk?ref=$(ncmake_ref)" \
		| python3 -c 'import json,sys; [print(e["name"]) for e in json.load(sys.stdin) if e["name"].endswith(".mk")]' 2>/dev/null) \
		|| { echo "ERROR: could not list the ncmake modules (network? ref '$(ncmake_ref)'?)" >&2; exit 1; }; \
	test -n "$$names" || { echo "(no modules published for $(ncmake_ref))"; exit 0; }; \
	for m in $$names; do \
		$(retry) curl -fsSL "$(ncmake_raw)/mk/$$m" -o "$(ncmake_cache)/$$m-$(ncmake_ref)" \
			|| { echo "ERROR: could not fetch module $$m" >&2; exit 1; }; \
		echo "  module: $$m"; \
	done; \
	rm -rf "$(ncmake_lib_dir)"; rm -f $(ncmake_cache)/*-$(ncmake_ref).mjs $(ncmake_cache)/*-$(ncmake_ref).mjs.etag; \
	echo "==> Done. 'make help' now includes the module targets (all apps on this machine)."

# Remove the developer modules from the cache - back to the plain user target set.
# The analyser libraries the modules fetched beside themselves go too, in lib-<ref>
# and loose in the cache root: nothing mounts them once the targets are gone.
dev-clean:
	@rm -f $(ncmake_cache)/*.mk-$(ncmake_ref) $(ncmake_cache)/*.mk-$(ncmake_ref).etag
	@rm -rf "$(ncmake_lib_dir)"
	@rm -f $(ncmake_cache)/*-$(ncmake_ref).mjs $(ncmake_cache)/*-$(ncmake_ref).mjs.etag
	@echo "Developer modules removed ($(ncmake_cache), ref $(ncmake_ref))."

# == Per-target help ==
# `make help-<target>` prints the extended help below (examples, options); a
# target without one falls back to a pointer to `make help`. Printed via $(info)
# so multi-line text needs no shell quoting.
define help_build
make build

Builds the PHP dependencies and the frontend, each in a throwaway container, so
the host needs neither PHP nor Node. What runs is detected from your files:
  composer install --no-dev    when composer.json declares runtime requirements
                               or the app has composer/autoload.php
                               next to a composer.json, or a shipped PHP
                               file requires vendor/autoload.php
  npm ci && npm run build      when package.json has a build script; with
                               pnpm-lock.yaml or yarn.lock that package manager,
                               through corepack; without a lock file npm install,
                               and the build is not reproducible
An app that moves its dependencies into a prefixed namespace in a composer script
that no install event runs gets that script run after the install: one that
regenerates the autoloader and writes a git-ignored path below a shipped
directory, lib/Vendor for example, that the install left missing. Where several
scripts qualify, the build stops and names them.
Without a package.json at the root, a frontend in js/ (js/package.json) builds
in js/, from its own lock file; js/node_modules never ships.
npm is the one the Node line ships, unless engines.npm in package.json does not
allow it: then the newest npm release in that range that runs on the Node line.
Composer ignores the PHP extensions the build image loads but neither
composer.json nor a locked package requires, so the build fails only on what the
app requires. A side that does not apply is skipped; override in ncmake.mk (php_build_cmd,
node_build_cmd). When a step fails, the last line quotes the first line of its
output that has the form of an error, "composer stopped at: ..." or
"npm stopped at: ...", since the tools print their cause above their closing
lines. RUNTIME= selects the container (podman, docker, docker-rootless,
bare). Each image is pulled again once its last check is older than
IMAGE_CHECK_MIN minutes (default 1440), and the image that pull superseded is
removed right away. A pull tries the registries that ncmake's image-sources list
names for the image in turn, so a rate limit on one falls through to the next;
IMAGE_SOURCES=<file> uses a list of one's own. The images ncmake pulled are
removed once no ncmake container has run for IMAGE_IDLE_MIN minutes (default 10);
KEEP=1 keeps them.

  make build
  make build KEEP=1                 keep the images for a series of runs
  make dist-clean && make build     reproducible from-scratch build
endef

define help_composer
make composer ARGS="<composer arguments>"

Runs any composer command in a throwaway container, so no composer or PHP is
needed on the host. It uses analysis_image by default (ncmake-php at the newest
PHP minor Nextcloud master runs on, with composer, git, unzip and the extensions
of a Nextcloud server), which is what dev tools such as psalm need. Add PHP=min to run on php_image instead, the PHP floor build image,
to resolve dependencies against the support floor.

Examples:
  make composer ARGS=install               all deps including dev tools
  make composer ARGS="install --no-dev"    runtime deps only
  make composer ARGS="test:unit"           run a composer script
  make composer ARGS="require --dev vimeo/psalm"
  make composer ARGS=update                refresh composer.lock
  make composer ARGS="install --no-dev" PHP=min   resolve against the floor
endef

define help_psalm
make psalm [ARGS="<psalm arguments>"]

Runs static analysis (composer psalm) in a throwaway container on analysis_image
(ncmake-php at the newest PHP minor Nextcloud master runs on), so no PHP is
needed on the host. The runtime is modern enough for current psalm, while the
analysed PHP level stays pinned via psalm.xml. Install the dev tools first with
make composer ARGS=install.

ARGS is forwarded to psalm past composer's own options (composer psalm -- <args>),
so flags like --show-info=true reach psalm instead of being eaten by composer.

  make composer ARGS=install             install the dev tools (incl. psalm), then:
  make psalm                             analyse
  make psalm ARGS="--show-info=true"     also list info-level findings
  make psalm ARGS=--stats                print analysis statistics
endef

define help_cs
make cs [FIX=1] [ARGS="<php-cs-fixer arguments>"]

Checks the coding style (composer cs:check) in a throwaway container on
php_image, the PHP floor build image, so no PHP is needed on the host. Not on
analysis_image: PHP CS Fixer refuses a PHP minor newer than the syntax it
knows, and the newest minor Nextcloud master runs on can be one. On the floor
it runs as the lint-php-cs workflow of Nextcloud runs it. FIX=1 runs
composer cs:fix instead, which rewrites the files. Install the dev tools first
with make composer ARGS=install.

ARGS is forwarded past composer's own options (composer cs:check -- <args>).

  make composer ARGS=install     install the dev tools (incl. php-cs-fixer), then:
  make cs                        check
  make cs FIX=1                  fix the files in place
  make cs ARGS=lib/Foo.php       check one file
endef

define help_npm
make npm ARGS="<npm arguments>"

Runs any npm command in the throwaway Node container; no Node on the host. Node
is the newest LTS line that engines.node in package.json allows and that is not
end of life, the official build from nodejs.org. npm is the one that line ships,
unless engines.npm does not allow it: then the newest npm release in that range
that runs on the line. A frontend in js/ (js/package.json, none at the root)
runs it in js/.

Examples:
  make npm ARGS=ci                   install from package-lock.json
  make npm ARGS="run build"          build the frontend
  make npm ARGS="run dev"            watch and rebuild during development
  make npm ARGS="run test"           run the frontend tests
  make npm ARGS="install -D vitest"  add a dev dependency
endef

define help_reuse
make reuse [ARGS="<reuse lint arguments>"] [FORCE=1] [FIX=1]

Runs the REUSE compliance check (reuse.software) in the fsfe/reuse container:
every file must carry a license, via an SPDX header or a REUSE.toml annotation.
RUNTIME=bare expects the reuse tool on the host. ARGS is forwarded to reuse lint.
A repository without LICENSES/, REUSE.toml and .reuse/dep5 is reported as not
set up for REUSE in one line, without a lint; FORCE=1 lints it anyway. It needs
no appinfo/info.xml and runs in any repository, also one that is no Nextcloud
app; in an app below the top of its repository it lints the whole repository.

A license a file names but whose text LICENSES/ lacks is a missing license, as
MIT is once the ncmake stub (MIT) is committed to an app under another license.
FIX=1 downloads the text of every missing SPDX license into LICENSES/ before
the lint; commit those files with the change that brought the license in. A
missing LicenseRef- has no text to download: it is named, and its text goes into
LICENSES/<id>.txt by hand. Without FIX=1 a lint that reports missing licenses
ends with a hint at FIX=1.

  make reuse                 check
  make reuse ARGS=--json     the report as JSON
  make reuse FORCE=1         lint a repository that is not set up for REUSE
  make reuse FIX=1           download the missing license texts, then check
endef

define help_dist
make dist

Materializes the shipped file set (keep model + .nextcloudignore) into
build/stage/<app_id>/ and packs build/artifacts/dist/<app_id>-<version>.tar.gz.
The same staged tree is what make rsync and make cp deploy, so a test deploy is
byte-for-byte what a release ships. Run make build first if the app has build
outputs (vendor/, js/). An empty directory is left out, as the App Store
tarballs of krankerl leave it out.

With the audit module (make dev-init), the staged tree is checked for secrets
before it is packed, by make secrets-audit SCOPE=shipped, and a key or a token
in it stops make dist. NO_SECRETS_AUDIT=1 packs regardless.
endef

define help_integrity-check
make integrity-check [DIR=<path>|TARBALL=<file>] [ROOT_CERT=<file>] [JSON=<file>]

Holds a tree against the appinfo/signature.json inside it: the hashes are
recomputed and compared, and the signature is verified against the certificate
the file carries. Differences are reported in the classes Checker::verify uses -
EXTRA_FILE, FILE_MISSING, INVALID_HASH - plus a CN that is neither the app id
nor core and a signature that does not match. Any of them exits non-zero.

The files of one class below one top-level directory, or in the app root, are
one finding: it names the class, the directory and what the files have in
common, and the console lists the first 10 paths. FILE_MISSING says when the
signed paths lie outside what ncmake ships: the signature was then made over
another tree, such as a checkout with its build dependencies. A class with a
single file below a directory names that file.

While $(integrity_certificate) is committed, the certificate in the file is
also held against it (CERTIFICATE_MISMATCH): hashes and signature agree with each
other in any self-signed file, so only that pin says the key was the app's own.

It needs no private key, only openssl and python3, so it runs wherever the
tarball goes - on a release runner as a gate in front of dist, or against an app
already installed on a server.

  make integrity-check             the staged tree, after stage
  make integrity-check TARBALL=build/artifacts/dist/$(app_id)-$(version).tar.gz
  make integrity-check DIR=/var/www/nextcloud/apps/$(app_id)

Who issued the certificate is checked only with ROOT_CERT=<file>. The server
holds it against resources/codesigning/root.crt, which ncmake does not carry;
ROOT_CERT gives that file or any other, and every certificate in it counts as a
root, as on the server. A certificate none of them issued is CERTIFICATE_UNTRUSTED;
the dates are not checked, as the server does not check them. Without ROOT_CERT
the last line says that the issuer was not checked.

  make integrity-check DIR=/var/www/nextcloud/apps/$(app_id) ROOT_CERT=/var/www/nextcloud/resources/codesigning/root.crt

JSON=<file> writes the result to <file> as well: the state - valid, invalid, or
unsigned for a tree without signature.json - and one [!] finding per problem or
group, with its class and its path, directory or detail; a group lists every
path. The exit code is the same as without it.
endef

define help_rsync
make rsync TARGET=<apps-dir> [OCC=1]

Deploys the shipped file set into a Nextcloud apps/ directory with rsync
(--delete, so removed files disappear too). Run make build first. TARGET is the
apps/ PARENT directory; the app subdir is appended automatically. It may be local
or remote:
  make rsync TARGET=/var/www/nextcloud/apps
  make rsync TARGET=deploy@host:/var/www/nextcloud/apps

OCC=1 wraps the sync into occ app:disable, chown to web_user, occ app:enable, so
info.xml is re-read and migrations run:
  make build && make rsync TARGET=/var/www/nextcloud/apps OCC=1

web_user defaults to www-data. Without OCC=1 only the rsync happens and the
finishing commands are printed for copy and paste.
endef

define help_cp
make cp TARGET=<container>:<apps-dir> [OCC=1]

Deploys the shipped file set into a RUNNING container whose filesystem rsync
cannot reach from outside, e.g. Nextcloud All-in-One (docker cp syntax; the app
subdir is appended and replaced as a whole).

  make build && make cp TARGET=nextcloud-aio-nextcloud:/var/www/html/custom_apps OCC=1

ENGINE=docker|podman picks the container CLI, independent of RUNTIME (the build
may use podman while the instance runs under docker). OCC=1 runs the full
disable/chown/enable cycle inside the container.
endef

define help_version
make version    (maintainer, on main or a stable* branch)

Prompts for the new version and validates it: X.Y.Z or a pre-release
X.Y.Z-alpha.N, -beta.N or -rc.N, no tag of that name anywhere, and inside the
range the branch owns, which it prints before the prompt. Versions are ordered
as PHP version_compare orders them, so 1.2.0-rc.1 comes before 1.2.0. On main
the version is greater than every tag of the repository. On a stable* branch it
is greater than the newest tag reachable from the branch and lower than the
lowest tag above that one which the branch does not contain and which has
another major.minor, or than the info.xml version on main while that is not
tagged yet. So stable0.4 from v0.4.3 releases 0.4.x below main's 0.5.0, and
stable0.5 from v0.4.3 releases 0.5.x below main's 0.6.0. A major.minor that a
tag outside the branch has stays with that branch, on main as on stable*.

The release process of Nextcloud asks for a minor release when an app supports
a new Nextcloud major or PHP version, or drops one past its end of life, and for
a major release when it drops one that is still maintained. Before the prompt,
make version compares the <nextcloud> and <php> ranges of info.xml (without
<php min-version>, the PHP floor of composer.json) between the working tree and
the newest tag reachable from HEAD that is no pre-release, and prints what was
added or dropped and the least version that calls for. A version below it, a
pre-release counted by its X.Y.Z, asks y/N with the reason and the link to the
release process; anything but y aborts. The Nextcloud majors and their end of
life come from data/nextcloud-server.json, the PHP versions and their end of
security support from data/php-schedule.json (php.net); a data file that cannot
be fetched leaves its comparison out, and make version says so.

Branches off into ncmake/release/X.Y.Z and commits the bump there (info.xml,
composer.json/package.json and the re-synced lockfiles). Screenshot URLs in
info.xml that point into the app's own repository at a release tag, on
raw.githubusercontent.com or cdn.jsdelivr.net, move to the new tag in the same
commit, since the App Store caches a screenshot for good under its URL; a path
that is not in the working tree is reported. Then run make changelog, push the
branch and open a PR against the branch you started from. RUNTIME= selects the
container for the lockfile sync. Before it, the composer.lock of a namespace of
bamarni/composer-bin-plugin (vendor-bin/<name>/, or the target-directory the app
sets) is removed together with its vendor/ when git ignores it: a lock file left
from an earlier install no longer matches a changed composer.json, and the app's
own scripts install the namespaces again during the sync. A tracked lock file
stays.
endef

define help_changelog
make changelog [UNRELEASED=1] [AMEND=1|COMMIT=1] [PR=1 [BODY=<path>]] [EOL=lf|crlf]

Fills CHANGELOG.md from the conventional commits since the newest version tag
(feat to Added, fix to Fixed, perf to Changed;
build/ci/test/chore/docs/refactor/style, merges and Transifex bot commits are
skipped). A commit is left out when CHANGELOG.md holds its entry, or a commit
since that tag added it, as the same line or with the same pull request number
"(#N)" at its end. What was written before, by an earlier run or by hand, is
kept word for word.

Without a pending version bump (or with UNRELEASED=1) the new entries go under
"## [Unreleased]", on any branch, for example right after the commit they
describe. After make version, on the release branch, everything under
"## [Unreleased]" moves together with the new entries into the "## [X.Y.Z]"
section with its link reference, and "## [Unreleased]" keeps its heading. A
pre-release gets a section of its own, and the release after it lists what came
since that pre-release ("No notable changes since X.Y.Z-rc.N." when nothing
came). While "## [X.Y.Z]" exists and vX.Y.Z is not tagged yet, for a fix merged
between make version and make tag, the new entries and what is under
"## [Unreleased]" go into the groups of that section, and its heading takes the
date of the run; COMMIT=1 or PR=1 on main commits that as
"build(release): update changelog for X.Y.Z". Once vX.Y.Z is tagged, the run
writes under "## [Unreleased]" again. Groups follow Keep a Changelog (Added,
Changed, Deprecated, Removed, Fixed, Security); a group without entries gets no
heading. A CHANGELOG.md with uncommitted changes stops the run: commit the
previous one first.

Without flags it prints the exact commit command: git commit --amend --no-edit
while the commit it belongs to is unpushed (after make version the bump commit,
so a release stays one commit). Which flag commits for you depends on where you
are:

  On the release branch after make version, or on a branch of your own with an
  unpushed commit: AMEND=1 runs that amend itself, and refuses on a pushed
  commit; with PR=1 it also pushes the branch and opens the pull request against
  the branch it started from.

  On main or a stable* branch, between releases: COMMIT=1 opens
  ncmake/docs/changelog (on stableX.Y: ncmake/docs/changelog-stableX.Y), commits
  with one bullet per new entry and prints the push command; PR=1 implies it,
  pushes and opens the pull request. On any other branch COMMIT=1 and PR=1
  refuse and name the AMEND=1 way. BODY=<path> replaces the text below the
  bullets of the pull request.

The whole file is written with one line ending: the eol .gitattributes gives
CHANGELOG.md (for example "* text=auto eol=lf"), else EOL=lf or EOL=crlf, else
LF. A file with even one CRLF line and no eol in .gitattributes stops the run
until EOL= names the ending; an EOL= that contradicts .gitattributes stops it
too. The run reports the lines whose ending it changed. An app-provided
cliff.toml overrides the built-in config.

Examples:
  make changelog
  make changelog AMEND=1
  make changelog AMEND=1 PR=1
  make changelog PR=1
  make changelog EOL=lf
endef

define help_tag
make tag    (maintainer, on main or the stable* branch after the merge)

Refuses to re-tag, refuses a version outside the range the branch owns (see
make help-version), refuses a working tree that is not clean (untracked files
included - the release is packed from the checkout), checks the changelog, then
creates and pushes the signed vX.Y.Z tag after confirmation. Publishing the release triggers the release workflow, which
attaches the tarball asset. A release from a stable* branch must not be marked
as the latest release on GitHub, and a pre-release (X.Y.Z-rc.N) must be marked as
a pre-release; make tag reminds of both.

The changelog check runs before the confirmation. With the audit module
(make dev-init) it is make changelog-lint, which refuses on a [!] finding, such
as a changelog the App Store would not show this release from, or a pre-release
without a section of its own. Without the module, make tag refuses when
CHANGELOG.md has no "## [X.Y.Z]" section.

  make tag NO_CHANGELOG_LINT=1    skip the check and tag regardless

With the audit module, what the release ships is checked for secrets before the
confirmation as well, by make secrets-audit SCOPE=shipped over the files make
stage takes from the checkout; a key or a token there stops the tag.

  make tag NO_SECRETS_AUDIT=1     skip the secrets check and tag regardless

Between the confirmation and the tag, $$(tag_hook) may add lines to the tag
message; the integrity module installs its signature step there.
endef

define help_stable-branch
make stable-branch [RETIRE=1]    (maintainer, on main)

Opens a stable* maintenance branch from an older release line, e.g. stable0.7
while main is at 0.8. Lists the release lines from the tags, with the stable*
branches whose newest tag is in each, and prompts for one (X.Y). Refuses a line
without a tag, the current line of main, and a newer one. Then it prompts for
the branch name, stableX.Y by default. Any name with the stable prefix fits:
stable0.8 from v0.7.3 for a new minor next to main at 0.9, or stable32 for the
servers of Nextcloud 32. make version keeps the versions of the branches apart
(see make help-version). A name that exists only locally is refused; for one on
origin nothing is created, only the steps on main below are offered. The
branch starts at the newest tag of the line, not at main. Before it is created,
the Nextcloud and PHP ranges at that tag are shown next to those of main, with a
note when the line still reaches into the Nextcloud versions main covers. After
confirmation it creates and pushes the branch and prints the next steps:
protection, backports through PRs against the branch, releases with make
version, make changelog, make tag, and workflows main gained later (make
workflows-install on the branch).

For an app with .tx/config it then offers the Transifex sync: the Nextcloud
bot syncs only the branches .tx/backport on main lists (one per line, replacing
the server's stable* names). On yes it adds the branch to that file, and
.tx/backport to the REUSE.toml annotation of .tx/config. The bot also needs
write access plus a bypass on the rule that protects the branch, because it
pushes its commits directly; the next steps name both.

For an app with .github/dependabot.yml it then offers the same for Dependabot,
which checks the default branch only unless an entry names a target-branch. On
yes every entry without one gets a copy for the branch: same schedule, groups
and options, plus an ignore rule for patch updates only for composer and no
major updates for the other ecosystems, as on the stable branches of Nextcloud.
github-actions is not copied, and an entry that has a copy for the branch
already is skipped. Security updates always run on main and reach the branch
as backports.

The steps answered with yes go into one commit on ncmake/chore/add-<branch> off
main and one pull request against main, opened through gh, so a rule that
requires an up-to-date branch does not hold back a second one. The new branch
is checked out again afterwards.

RETIRE=1 retires a branch that is no longer maintained. It prompts for the
branch and removes it from .tx/backport and its entries from
.github/dependabot.yml on main, through one pull request from
ncmake/chore/retire-<branch>. .tx/backport stays even when it is empty: only an
absent file makes the bot sync the server's stable* names. Then it offers to
delete the branch on origin, unless the branch has commits after its newest
tag. Its tags and releases stay, and make stable-branch opens it again from that
tag.

Once one of the pull requests above is open, its local branch is deleted:
origin keeps it, and git switch <its name> fetches it again for a change. After
the merge, git pull on main is all that is left.

Examples:
  make stable-branch              open a branch, or the steps on main for one
  make stable-branch RETIRE=1     retire one
endef

define help_dev-init
make dev-init    (maintainer, once per machine)

Fetches the optional ncmake developer modules (mk/*.mk in the ncmake repo: the
App Store management, the CI workflow manager, ...) into the per-machine cache.
Their targets appear in every ncmake app on this machine from the next make run
on; the module list is discovered from the repo, so new modules arrive without
a core update. The cache refreshes with the same TTL mechanism as the core
Makefile. The analyser libraries of the modules are dropped, and the next
target that needs one fetches the version that belongs to them. make dev-clean
removes the modules again.
endef

define help_dev-clean
make dev-clean

Removes the fetched developer modules from the per-machine cache, and with them
the analyser libraries those modules fetched - make help shows the plain user
target set again. make dev-init brings them back.
endef

define help_clean
make clean

Removes build/: the staged tree, the tarballs and the per-checkout cache in
build/cache/. The next target creates what it needs again.
endef

define help_dist-clean
make dist-clean

Runs make clean, then git clean -dffX: removes every git-ignored file and
directory of the checkout, so vendor/, node_modules/, a git-ignored js/, caches
and the nested repositories composer leaves behind. Untracked files that are not
ignored stay. git lists each removed path. A file the app ignores on purpose,
such as a local configuration, goes too. make dist-clean && make build is a
build from scratch.
endef

define help_image-clean
make image-clean [OWN=1] [OLD=1] [DRY=1] [ENGINE=podman|docker]

Lists the images of every container CLI on the host, numbered, with their size,
when ncmake last used them and their status:
  ncmake       pulled by ncmake
  built        built by ncmake (the PHP floor image)
  ncmake-used  on the host before, used by ncmake
  dangling     without a tag
  foreign      neither from ncmake nor dangling
  in use       a container uses it
Without a flag it asks which images to remove, by number or range (1 3-5), and
reports the space that freed. Without a terminal it only lists.

  OWN=1     remove every image ncmake pulled itself; an image ncmake built stays
  OLD=1     remove every image without a tag, and every image ncmake pulled or
            built and has not used for IMAGE_IDLE_MIN minutes (now: $(IMAGE_IDLE_MIN))
  DRY=1     list and mark what OWN=1 or OLD=1 would remove, remove nothing
  ENGINE=   on the command line, limit the target to podman or docker

The flags never pick a foreign image or one a container uses. Nothing is removed
with -f: an image that a container uses or another tag names stays and says why.
endef

define help_cache-clean
make cache-clean [ALL=1] [DRY=1]

Lists what the per-machine ncmake cache holds ($(ncmake_cache)),
numbered, with the size, the last change and the status of each entry:
  ncmake    the core, the developer modules, the analyser libraries, the
            retry script and the registry list of a ref, a Node.js line, the
            release index of nodejs.org, the download caches npm/, corepack/
            and yarn/, a tool the lint module, secrets-audit or php-audit
            fetched into tools/, last-run
  leftover  what an interrupted download left, or a file where an older
            ncmake kept it
  in use    mounted by a running ncmake container; last-run while one runs
  foreign   a file ncmake does not know
It asks which entries to remove, by number or range (1 3-5) or all, and reports
the space that freed. Without a terminal it only lists.

  ALL=1     remove every entry but a foreign one: the whole cache
  DRY=1     list and mark what ALL=1 would remove, remove nothing

An entry in use and a foreign one always stay, and all and ALL=1 are refused
while an ncmake container runs. The cache directory goes only once it is empty.
The next run that needs a removed entry fetches it again, as on a new machine;
the developer modules come back only with make dev-init. The container images
are make image-clean's, and the image record is not part of the cache.
endef

define help_image-setup
make image-setup [ENGINE=podman|docker]

Shows for each container CLI on the host where ncmake keeps the record of the
images it uses, pulled or found:
  $(image_state_user)/images.txt
               a rootless store: podman run by a user, rootless docker
  $(image_state_sys)/images.txt
               a store for the whole host: podman run by root, rootful docker

For rootful docker run by a member of the docker group, $(image_state_sys) needs
sudo once. ncmake asks the first time it records an image; on no, or without a
terminal, the record stays in the user's file. make image-setup asks again and on
yes runs: sudo install -d -m 2775 -g docker $(image_state_sys)
The entries from the user's file move there the next time ncmake reads them.
endef

define help_php-containerfile
make php-containerfile

Prints the Containerfile of the PHP build image, php/Containerfile of the
ncmake-images repository, as cached on this host: php_base_image with the PHP
extensions of a Nextcloud server, Composer 2, git, unzip and su-exec. That
repository publishes it as ghcr.io/ernolf/ncmake-php:<minor>; ncmake builds it
on the host as localhost/ncmake-php:<minor> when that image cannot be pulled or
php_extensions adds an extension it lacks. For every PHP minor above the ceiling
of Nextcloud master it publishes it as ghcr.io/ernolf/ncmake-php:<minor>-next,
built from the release of that minor or from its newest alpha, beta or RC, for
make php-compat. It takes the build arguments base, composer and extensions.
The cached copy is refreshed once per NCMAKE_TTL_MIN minutes; without any copy
and without the network, the target names the URL it could not fetch.
endef

define help_self-update
make self-update

Fetches the newest ncmake Makefile over the current one (the per-machine cache in
stub mode, the committed copy otherwise) and drops the ETag so the next run
revalidates.
endef

define help_skill-install
make skill-install [skill_root=<dir>]

Installs every skill of the ncmake repository for AI coding assistants:
ncmake, which teaches how ncmake works, and agent-skill-creator, which builds,
tests and tunes skills of one's own and moves AGENTS.md, CLAUDE.md and the
documents they link into skills. Each skill goes with all its files into
skill_root/.agents/skills/<name>/, where Codex, GitHub Copilot and Gemini CLI
read it. Claude Code reads only .claude/skills/, so skill_root/.claude/skills/
<name>/SKILL.md gets a stub: the frontmatter of the skill, unchanged, and one
sentence that sends Claude Code to the skill.

A file that differs is replaced, a file the ref no longer has is removed, and
the target says for each skill whether it was installed, updated or already
current. The installed directories belong to the target: a change made there
is lost at the next run. The references/ that an older ncmake put into
.claude/skills/<name>/ are removed, as the stub takes the place of that copy.
Everything comes from the same NCMAKE_REF as this Makefile; the files are
listed through the GitHub API, which GITHUB_TOKEN or GH_TOKEN raises from 60
to 5000 requests an hour.

skill_root defaults to the home directory, which serves every repository of
the user. skill_root=. installs into this repository, to be committed for
everyone who works on it; the stub then names the skill relative to the
root of the repository. skill_dir, which an older ncmake read, stops the
target with a message naming skill_root.

The copies do not refresh themselves: run the target again after a
self-update. make help shows whether the ncmake skill exists in skill_root.
endef

help-%:
	@:$(info $(or $(help_$*),No extended help for "$*". Run "make help" for the target list and "make help-<target>" for another target.))

# Show available targets and required files. Double-colon so the developer
# modules can append their own sections; the footer is a second help:: rule
# after the module include, keeping it last.
help::
	@echo "$(cd)Usage: make <target>    (no target = this help)$(c0)"
	@echo ""
	@echo "$(ch)Release versioning (maintainer only):$(c0)"
	@echo "  $(ct)version$(c0)              Open a release branch with the version bump for a PR (prompts)  $(cm)[m]$(c0)"
	@echo "  $(ct)changelog$(c0)            Fill '## [Unreleased]' or '## [version]' from the commits       $(cm)[m]$(c0)"
	@echo "  $(ct)tag$(c0)                  Tag the release commit on main or stable*, signed, and push it  $(cm)[m]$(c0)"
	@echo "  $(ct)stable-branch$(c0)        Open a stable* maintenance branch for an older release line     $(cm)[m]$(c0)"
	@echo ""
	@echo "  $(cd)Container runtime for 'version' (lockfile sync) and 'build': $(c0)$(cv)RUNTIME=...$(c0)$(cd) (now: $(RUNTIME))$(c0)"
	@echo "    $(cd)podman | docker | docker-rootless | bare   (auto-detected, podman preferred)$(c0)"
	@echo "    $(cd)Images are checked upstream once per $(cv)IMAGE_CHECK_MIN$(c0)$(cd) minutes (now: $(IMAGE_CHECK_MIN)); a superseded one is removed.$(c0)"
	@echo "    $(cd)A pull tries the registries in image-sources in turn; $(cv)IMAGE_SOURCES=<file>$(c0)$(cd) uses a list of your own.$(c0)"
	@echo "    $(cd)The images ncmake pulled go after $(cv)IMAGE_IDLE_MIN$(c0)$(cd) idle minutes (now: $(IMAGE_IDLE_MIN)); $(cv)KEEP=1$(c0)$(cd) keeps them.$(c0)"
	@echo ""
	@echo "$(ch)Build:$(c0)"
	@echo "  $(ct)build$(c0)                Build PHP deps + frontend (auto-detected from composer.json/package.json)"
	@echo "  $(ct)composer$(c0) $(cv)ARGS=...$(c0)    Run any composer command in the throwaway PHP container"
	@echo "  $(ct)npm$(c0) $(cv)ARGS=...$(c0)         Run any npm command in the throwaway Node container"
	@echo "  $(ct)psalm$(c0) $(cv)[ARGS=...]$(c0)     Run static analysis (composer psalm) on the PHP ceiling of Nextcloud master"
	@echo "  $(ct)cs$(c0) $(cv)[FIX=1]$(c0)           Check the coding style (composer cs:check) on the PHP floor; $(cv)FIX=1$(c0) fixes"
	@echo "  $(ct)reuse$(c0)                Run the REUSE compliance check in the fsfe/reuse container"
	@echo "  $(ct)dist$(c0)                 Build the distribution tarball from the shipped file set"
	@echo "                       $(cd)→ $(tarball)$(c0)"
	@echo "  $(ct)integrity-check$(c0)      Hold a tree against its signature.json - hashes and signature"
	@echo "                       $(cv)DIR=<path>$(c0) or $(cv)TARBALL=<file>$(c0); needs no key, runs in CI."
	@echo ""
	@echo "  $(cd)PHP image per task: build/cs on the PHP floor, composer/psalm on the ceiling of Nextcloud master ($(cv)PHP=min|max$(c0)$(cd)).$(c0)"
	@echo ""
	@echo "$(ch)Local deploy:$(c0)"
	@echo "  $(ct)rsync$(c0)                Deploy the shipped file set into an apps/ dir via rsync (no tarball)."
	@echo "                       Needs $(cv)TARGET=<apps-dir|user@host:apps-dir>$(c0); run 'make build' first."
	@echo "                       $(cv)OCC=1$(c0) adds occ app:disable -> chown -> occ app:enable around it."
	@echo "  $(ct)cp$(c0)                   Deploy the shipped file set into a RUNNING container's apps/ dir"
	@echo "                       (e.g. Nextcloud All-in-One). Needs $(cv)TARGET=<container>:<apps-dir>$(c0);"
	@echo "                       $(cv)OCC=1$(c0) as above, inside the container; $(cv)ENGINE=docker|podman$(c0) (now: $(ENGINE))."
	@echo ""
	@echo "  $(cd)Shipped file set: allowlist of standard app paths, existence-filtered.$(c0)"
	@echo "  $(cd)Optional per-app tuning: .nextcloudignore (excludes), ncmake.mk (variable overrides).$(c0)"
	@echo ""
	@echo "$(ch)Utility:$(c0)"
	@echo "  $(ct)clean$(c0)                Remove build/ directory (incl. stage and cache)"
	@echo "  $(ct)dist-clean$(c0)           Remove ALL git-ignored build outputs (vendor, node_modules, js, …)"
	@echo "  $(ct)image-clean$(c0)          List the container images on the host and remove the picked ones"
	@echo "                       $(cv)OWN=1$(c0) ncmake's own, $(cv)OLD=1$(c0) dangling and unused, $(cv)DRY=1$(c0) only show"
	@echo "  $(ct)cache-clean$(c0)          List the ncmake cache and remove the picked entries"
	@echo "                       $(cv)ALL=1$(c0) the whole cache, $(cv)DRY=1$(c0) only show"
	@echo "  $(ct)image-setup$(c0)          Show where the image record lives; share it for rootful docker"
	@echo "  $(ct)php-containerfile$(c0)    Print the Containerfile of the PHP build image"
	@echo "  $(ct)self-update$(c0)          Fetch the newest ncmake Makefile"
	@echo "  $(ct)skill-install$(c0)        Install or refresh the skills for AI coding assistants"
	@echo "                       $(cd)→ $(skill_root)/.agents/skills/ncmake/SKILL.md ($(if $(wildcard $(skill_root)/.agents/skills/ncmake/SKILL.md),present,not installed))$(c0)"
	@echo "  $(ct)dev-init$(c0)             Fetch the ncmake developer modules (App Store, CI workflows, ...)  $(cm)[m]$(c0)"
	@echo "  $(ct)dev-clean$(c0)            Remove the developer modules again"
	@echo "  $(ct)help$(c0)                 Show this help"
	@echo ""
	@echo "  $(cm)[m]$(c0) $(cd)= maintainer only (needs repo write access and/or the signing key/cert)$(c0)"

# == Module include ==
# Fetched by 'make dev-init', absent for plain users. Included here, after all
# core rules, so module help:: sections print between the core help and the
# footer below, and modules may extend core variables.
-include $(ncmake_modules)

# == Analyser libraries ==
# A module whose target runs a Node analyser fetches it from lib/ in the ncmake
# repo, and everything around that is the same for all of them: one per-reference
# directory in the per-machine cache - one, because a shared module is imported by
# the file next to it - fetched and refreshed exactly like the modules themselves,
# and mounted read-only into the throwaway Node container. So it lives here and a
# module only states which files the goals on this command line need, by appending
# them to ncmake_libs. That declaration is what this section works on, which is why
# it stands after the module include.
ncmake_lib_dir = $(ncmake_cache)/lib-$(ncmake_ref)
# An entry data/<name>.json is a file of the generated data, which the repo keeps
# beside lib/ and the cache in data/ beside the analysers; ncmake_lib_src sets s to
# the repo path of entry f.
ncmake_lib_src = case "$$f" in data/*) s="$$f" ;; *) s="lib/$$f" ;; esac

# Fetched on first use, then refreshed on the same TTL and ETag terms as this file
# and the modules: unchanged or offline keeps the cached copy. The list is empty
# unless an analyser is among the goals, so no other target in any app ever pays
# for a network round trip.
ifneq ($(strip $(ncmake_libs)),)
  $(shell $(ncmake_fetch_fn) for f in $(sort $(ncmake_libs)); do $(ncmake_lib_src); ncmake_fetch "$(ncmake_lib_dir)/$$f" "$(ncmake_raw)/$$s"; done)
endif

# The first fetch fails silently on a machine that is offline, so a target states
# what is missing instead of letting node report a path: $(call ncmake_lib_need,
# <files>) as its first recipe line.
ncmake_lib_need = for f in $(1); do $(ncmake_lib_src); test -s "$(ncmake_lib_dir)/$$f" || { echo "ERROR: could not fetch $(ncmake_raw)/$$s - network?" >&2; exit 1; }; done

# The library directory is mounted at /ncmake, read-only, alongside the app at
# /app, and gets the npm, corepack and yarn cache every other npm call here gets: an
# analyser that builds runs npm, and the container user has no home of its own.
# Every analyser runs on lib_node_image with the newest LTS line, so an old
# engines.node cannot keep it from loading. One that builds the app (ncmake_lib_run)
# builds with the app's line all the same: its directory from node_fetch is mounted
# at /ncmake-node, NCMAKE_APP_NODE names it, and the analyser puts its bin first on
# PATH for the build steps alone. For a node_image of one's own, its /usr/local,
# where the Node images keep node, npm and corepack, is copied into a temporary
# directory out of a container that is created from node_image and never started,
# and mounted there instead; the directory is removed when the run ends.
# With RUNTIME=bare there is no container and the host path is used as it is; with
# no runtime at all $(node_run) carries the "install podman" abort.
#
# JSON=<file> has an analyser write the JSON of --json to <file> as well, from the
# run that prints the text report. The container sees only /app and /ncmake, so the
# directory of the file is mounted writable at /ncmake-json and the analyser gets
# the path in there as --json-file; a module puts $(ncmake_json_arg) after ARGS.
# The directory is created before the mount, so it belongs to the caller.
ncmake_json_file  = $(abspath $(JSON))
ncmake_json_mkdir = $(if $(JSON),mkdir -p "$(dir $(ncmake_json_file))" && )
ifeq ($(filter $(RUNTIME),bare none),)
  ncmake_json_arg     = $(if $(JSON),--json-file="/ncmake-json/$(notdir $(ncmake_json_file))")
  ncmake_lib_in       = $(ncmake_json_mkdir)$(call node_in,$(1),lts,-v "$(ncmake_lib_dir)":/ncmake:ro $(if $(JSON),-v "$(dir $(ncmake_json_file))":/ncmake-json) $(2)) sh -lc
  ncmake_lib_copy     = $(call container_prep,$(node_image)) && ncmake_node=$$(mktemp -d) && trap 'rm -rf "$$ncmake_node"' EXIT \
	&& { cid=$$($(container_cli) create --label ncmake $(node_image)) && { $(container_cli) cp "$$cid":/usr/local "$$ncmake_node/"; ok=$$?; $(container_cli) rm "$$cid" >/dev/null; [ $$ok -eq 0 ]; } \
		|| { echo "ERROR: could not copy the Node of $(node_image) out of its image" >&2; exit 1; }; } \
	&& $(call ncmake_lib_in,$(lib_node_image),-v "$$ncmake_node/local":/ncmake-node:ro -e NCMAKE_APP_NODE=/ncmake-node)
  ncmake_lib_run      = $(if $(filter $(node_tool_image),$(node_image)),ncmake_nd=$$($(node_fetch) '$(node_line)' '$(node_dir)') \
	&& $(call ncmake_lib_in,$(lib_node_image),-v "$$ncmake_nd":/ncmake-node:ro -e NCMAKE_APP_NODE=/ncmake-node),$(ncmake_lib_copy))
  ncmake_lib_read_run = $(call ncmake_lib_in,$(lib_node_image))
  ncmake_lib_path     = /ncmake
else
  ncmake_json_arg     = $(if $(JSON),--json-file="$(ncmake_json_file)")
  ncmake_lib_run      = $(ncmake_json_mkdir)$(node_run)
  ncmake_lib_read_run = $(ncmake_json_mkdir)$(node_run)
  ncmake_lib_path     = $(ncmake_lib_dir)
endif

# The analysers are written for Node 18 or newer. $(call ncmake_lib_guard,<target>),
# the first command of an analyser script, stops below that with the reason instead
# of letting node fail on syntax it does not know.
ncmake_lib_node_min = 18
ncmake_lib_guard = v=$$(node -p process.versions.node); [ "$${v%%.*}" -ge $(ncmake_lib_node_min) ] || { echo "ERROR: $(1) needs Node $(ncmake_lib_node_min) or newer and found Node $$v" >&2; exit 1; };

help::
	@echo ""
	@echo "  $(cd)Details on one target:$(c0) $(ct)make help-<target>$(c0)   $(cd)(e.g. make help-rsync)$(c0)"
	@echo ""
	@echo "$(cd)Current:$(c0) $(if $(app_id),$(cv)$(app_id) v$(version)$(c0),$(cd)(not inside a Nextcloud app)$(c0))"
	@echo "$(cd)ncmake:  $(this_ncmake)$(c0)"
	@echo "$(cd)modules: $(if $(ncmake_modules),$(notdir $(ncmake_modules)),(none - 'make dev-init' fetches the developer targets))$(c0)"
