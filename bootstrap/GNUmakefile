# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# ncmake bootstrap - fetches and includes the shared Nextcloud app Makefile.
# https://github.com/ernolf/ncmake
#
# Commit this file as the GNUmakefile of your app; it never needs to change again.
# GNU make reads GNUmakefile before makefile and Makefile, so the stub is read
# whatever other build file the app keeps; such a file runs with make -f <name>.
# The real Makefile is cached once per machine under ~/.cache/ncmake/ (shared by
# all apps) and keeps itself up to date. Pin a fixed version by setting NCMAKE_REF
# to a tag instead of main. The first fetch is tried again like every network call
# of ncmake, RETRY_MAX times RETRY_PAUSE seconds apart (30 and 10 unless set in the
# environment or on the command line), with curl's own retry: lib/retry.sh of
# ncmake is not there yet.
NCMAKE_REF ?= main
NCMAKE_DIR ?= $(if $(XDG_CACHE_HOME),$(XDG_CACHE_HOME),$(HOME)/.cache)/ncmake
NCMAKE     ?= $(NCMAKE_DIR)/Makefile-$(NCMAKE_REF)
$(if $(wildcard $(NCMAKE)),,$(shell mkdir -p "$(NCMAKE_DIR)" && curl -fsSL --retry $$(($(or $(RETRY_MAX),30) - 1)) --retry-delay $(or $(RETRY_PAUSE),10) --retry-all-errors "https://raw.githubusercontent.com/ernolf/ncmake/$(NCMAKE_REF)/core/Makefile" -o "$(NCMAKE)"))
ifeq ($(wildcard $(NCMAKE)),)
$(error ncmake: could not fetch the shared Makefile (check your network), see https://github.com/ernolf/ncmake)
endif
include $(NCMAKE)
