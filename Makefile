# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# ncmake's own Makefile. This repository IS ncmake, not a Nextcloud app, so it
# needs none of the app targets (build, psalm, dist, rsync, cp, the App Store
# block, version/changelog/tag - those all assume an app with an info.xml). It
# manages its own CI workflows through the very workflow module it ships,
# installs the GitHub CLI through the gh module, and runs the same REUSE lint the
# apps use. It reproduces the handful of core values the workflow module reads
# and takes the retry and the branch flow of COMMIT=1/PR=1 from core/Makefile of
# this checkout. Consuming apps use the full core Makefile via the bootstrap stub
# instead.

# == Config ==
# The values mk/workflows.mk reads from the core Makefile.
ncmake_ref = $(or $(NCMAKE_REF),main)
ncmake_raw = https://raw.githubusercontent.com/ernolf/ncmake/$(ncmake_ref)
gh_slug    = $(shell git remote get-url origin 2>/dev/null | sed -E 's#^git@github.com:##; s#^https://github.com/##; s#\.git$$##')
cache_dir  = $(CURDIR)/build/cache
# The data of this checkout, read as the core reads its fetched copy.
ncmake_data = $(shell python3 -c 'import functools,json,sys; v=functools.reduce(lambda v,k: v.get(k) if isinstance(v,dict) else None, sys.argv[2:], json.load(open(sys.argv[1], encoding="utf-8"))["values"]); print(" ".join(map(str,v)) if isinstance(v,list) else "" if v is None or isinstance(v,dict) else v)' "$(CURDIR)/data/$(1).json" $(2) 2>/dev/null)

# == Retry and branch flow ==
# mk/workflows.mk runs its downloads through the retry of the core and COMMIT=1/
# PR=1 through its branch flow. Both are read from core/Makefile of this checkout
# by name on every run, as a copy would fall behind. When the core renames one,
# every target here stops at once, make data-check of the smoke workflow too,
# instead of only COMMIT=1/PR=1 when someone runs it.
core_flow = $(cache_dir)/core-flow.mk
$(shell mkdir -p "$(cache_dir)" && sed -n -E -e '/^(NCMAKE_TTL_MIN|ncmake_cache|RETRY_MAX|RETRY_PAUSE|ncmake_retry_path|ncmake_curl_fn|ncmake_fetch_fn|ncmake_retry_sh|retry_fn|net_create|COMMIT|PR|BODY) *[:?]?=/p' -e '/^export (RETRY_MAX RETRY_PAUSE|branch_flow)$$/p' -e '/^define branch_flow$$/,/^endef$$/p' "$(CURDIR)/core/Makefile" > "$(core_flow)")
include $(core_flow)
$(foreach v,ncmake_retry_sh retry_fn net_create branch_flow,$(if $(value $(v)),,$(error core/Makefile defines no $(v) for this Makefile to read)))

# == Container runtime (for 'make reuse') ==
# reuse runs in the official fsfe/reuse container, so the host needs no reuse
# tool. Auto-detected (podman preferred, then docker); RUNTIME=bare expects the
# reuse tool on PATH. Override on the command line, e.g. 'make reuse RUNTIME=docker'.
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
reuse_image ?= docker.io/fsfe/reuse:latest
no_runtime   = sh -c 'echo >&2; echo "ERROR: no container runtime found (podman/docker). Install podman: apt-get install podman, or use RUNTIME=bare to run reuse on the host." >&2; echo >&2; exit 1'
ifeq ($(RUNTIME),bare)
  reuse_run = reuse
else ifeq ($(RUNTIME),none)
  reuse_run = $(no_runtime)
else ifeq ($(RUNTIME),podman)
  container = podman run --rm -v "$(CURDIR)":/app -w /app
else ifeq ($(RUNTIME),docker-rootless)
  container = docker run --rm -v "$(CURDIR)":/app -w /app
else ifeq ($(RUNTIME),docker)
  container = docker run --rm --user $(shell id -u):$(shell id -g) -v "$(CURDIR)":/app -w /app
else
  $(error Unknown RUNTIME '$(RUNTIME)'. Use: podman | docker | docker-rootless | bare)
endif
ifeq ($(filter $(RUNTIME),bare none),)
  reuse_run = $(container) $(reuse_image)
endif

# == Help palette ==
# Colors on a terminal, off when piped/redirected or NO_COLOR is set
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
  endif
endif

.DEFAULT_GOAL := help
.PHONY: help reuse clean dist-clean dev-init data-update data-check

# REUSE compliance check (https://reuse.software) in the official fsfe/reuse
# container; RUNTIME=bare expects the reuse tool on the host. Licensing is a
# property of the whole tree, so this needs no app - it runs right here.
reuse:
	@echo "==> reuse lint (RUNTIME=$(RUNTIME))"
	@$(reuse_run) lint

# Regenerates every file of data/ from the sources it names, one extraction script
# per file in data/update/. A script that fails leaves its file as it was and the
# others still run, so one unreachable source holds back no other file; the target
# fails at the end. -B writes no bytecode beside the scripts, which the workflow
# would otherwise commit with data/. tools.py runs first: github-runners.py,
# gitleaks-rules.py, tool-configs.py and zizmor-audits.py read the releases it
# writes.
data_update_first = data/update/tools.py
data_update_order = $(data_update_first) $(filter-out $(data_update_first) data/update/common.py,$(sort $(wildcard data/update/*.py)))
data-update:
	@rc=0; for f in $(data_update_order); do echo "==> $$f"; python3 -B "$$f" || { echo "ERROR: $$f failed" >&2; rc=1; }; done; exit $$rc

# Fails when a value of data/ is written out in lib/, mk/ or core/ instead of
# being read from data/; data/check.py says what counts as a copy.
data-check:
	@python3 -B data/check.py

clean:
	rm -rf build

# Remove every git-ignored file for a true from-scratch state (build/ and any
# other ignored output); mirrors the core target so the habit carries over.
dist-clean: clean
	git clean -dffX

# ncmake ships the workflow module in mk/, so it is always present here. This
# target exists only so the shared updater command 'make dev-init &&
# make workflows-update' - where a consuming app fetches the module first - runs
# unchanged on ncmake too. Intentionally not listed in help.
dev-init:
	@:

# == Help header ==
# Double-colon so the workflow module (included below) prints its section in the
# middle and the footer rule prints last.
help::
	@echo "$(cd)Usage: make <target>    (no target = this help)$(c0)"
	@echo ""
	@echo "$(ch)Lint:$(c0)"
	@echo "  $(ct)reuse$(c0)                Run the REUSE compliance check in the fsfe/reuse container"
	@echo ""
	@echo "$(ch)Data:$(c0)"
	@echo "  $(ct)data-update$(c0)          Regenerate the files of data/ from their sources"
	@echo "  $(ct)data-check$(c0)           Fail when a value of data/ is written out in lib/, mk/ or core/"

# == Developer module: CI workflow manager ==
include mk/workflows.mk

# == Developer module: GitHub CLI ==
include mk/gh.mk

# == Developer module: git aliases ==
include mk/git.mk

# == Help footer ==
help::
	@echo ""
	@echo "$(ch)Utility:$(c0)"
	@echo "  $(ct)clean$(c0)                Remove the build/ directory"
	@echo "  $(ct)dist-clean$(c0)           Remove all git-ignored files (build outputs)"
	@echo "  $(ct)help$(c0)                 Show this help"
	@echo ""
	@echo "  $(cd)Details on one target:$(c0) $(ct)make help-<target>$(c0)   $(cd)(e.g. make help-workflows-list)$(c0)"

# == Per-target help ==
# `make help-<target>` prints the extended help_<target> the module defines.
define help_reuse
make reuse

Runs the REUSE compliance check (https://reuse.software) over the whole tree in
the official fsfe/reuse container. RUNTIME=bare runs a reuse tool installed on
the host instead.
endef
define help_data-update
make data-update

Regenerates every file of data/, the facts of the world outside that ncmake goes
by, each with its extraction script in data/update/ from the sources the file
names. A file is rewritten only when one of its values changes. A script that
fails leaves its file alone, the others still run, and the target exits 1. The
workflow ncmake-data-update runs it on a schedule and opens a pull request with
what changed.
endef
define help_data-check
make data-check

Fails when a value of data/ is written out in lib/, mk/ or core/ instead of being
read from data/: a sha256 digest, a URL or a version of three numbers, or more
than half of the values of one list of a data file in one file. Such a copy goes
stale while data/ moves on. A table ncmake keeps by hand and keys by such values
is named in ALLOWED of data/check.py with its reason. The smoke workflow runs it
on every change.
endef
help-%:
	@:$(info $(or $(help_$*),No extended help for "$*". Run "make help" for the target list.))
