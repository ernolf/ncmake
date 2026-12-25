#!/bin/sh
# SPDX-FileCopyrightText: 2026 [ernolf] Raphael Gradenwitz <raphael.gradenwitz@googlemail.com>
# SPDX-License-Identifier: MIT
#
# retry.sh - the one retry of every network call of ncmake.
#
#   retry.sh [--fail-offline] [--missing-ok] [--when <ERE>] <command> [<argument> ...]
#
# Runs the command until it succeeds, at most RETRY_MAX times (default 30), and
# ends with the exit code of the last try. The pauses between the tries are 1, 2
# and 5 seconds, then RETRY_PAUSE (default 10) up to the last try, none longer
# than RETRY_PAUSE: most disruptions are over within the first two retries. Each failed try is named on stderr with its exit code, the last one as an
# ERROR, so a caller never stops without saying why.
#
# curl reports why it failed, so for curl only a failure that is not a final answer
# is tried again: a name that could not be looked up, a connection that failed, was
# reset or timed out, an empty reply, and HTTP 408, 429 and 5xx. curl names the
# HTTP status only with -f; without it any answer is a success. gh and git do not
# tell a lost connection from a final answer, so every failure of theirs, and of
# any other command, is tried again, except a command that cannot be run at all.
#
#   --fail-offline  a failed name lookup or a refused connection of curl ends at
#                   once and quietly, for a fetch whose caller goes on without it:
#                   the refresh of a cached copy, or a fetch while make reads its
#                   makefiles, which must not keep an offline host waiting
#   --missing-ok    an HTTP 404 of curl is no error: retry.sh ends with 0 and
#                   prints nothing
#   --when <ERE>    for a command other than curl that does far more than the
#                   network, a build: a failure is tried again only where the
#                   output of the try has a line the extended regular expression
#                   matches, the message of a lost connection; any other failure
#                   ends at once, with its exit code and nothing added, since the
#                   command has said why. stderr is joined to stdout, and each try
#                   is shown as it runs.
#
# The output of a try reaches stdout only when the try succeeded or was the last,
# so a caller that reads it never gets part of a failed try in front of the
# answer; with --when, each try reaches it, and the WARNING of the next try follows
# the failed one. A command that reads stdin cannot be repeated; none must run here.

set -u

usage() { echo "usage: retry.sh [--fail-offline] [--missing-ok] [--when <ERE>] <command> [<argument> ...]" >&2; exit 2; }

offline=
missing=
when=
while [ $# -gt 0 ]; do
	case $1 in
		--fail-offline) offline=1 ;;
		--missing-ok) missing=1 ;;
		# make build finds the option by the text when=$2 of this line.
		--when) [ $# -gt 1 ] && [ -n "$2" ] || usage; when=$2; shift ;;
		*) break ;;
	esac
	shift
done
[ $# -gt 0 ] || usage

max=${RETRY_MAX:-30}
pause=${RETRY_PAUSE:-10}
case $max in ''|*[!0-9]*|0) echo "ERROR: RETRY_MAX must be a whole number from 1 up, not '$max'." >&2; exit 2 ;; esac
case $pause in ''|*[!0-9]*) echo "ERROR: RETRY_PAUSE must be a whole number of seconds, not '$pause'." >&2; exit 2 ;; esac

# The command is named by its first three words, curl by its URL: the other
# arguments of a curl call can carry a token in a header.
case ${1##*/} in
	curl)
		curl=1
		name=curl
		for a in "$@"; do
			case $a in http://*|https://*) name="curl $a"; break ;; esac
		done
		# -S keeps the error message under -s, the only place curl names the HTTP status.
		c=$1
		shift
		set -- "$c" -S "$@"
		;;
	*)
		curl=
		name=$1
		[ $# -lt 2 ] || name="$name $2"
		[ $# -lt 3 ] || name="$name $3"
		;;
esac

[ -z "$curl" ] || [ -z "$when" ] || usage

out=
err=
trap 'rm -f ${out:+"$out"} ${err:+"$err"}' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
out=$(mktemp) || exit 1
err=$(mktemp) || exit 1

n=1
while :; do
	if [ -n "$curl" ]; then
		"$@" >"$out" 2>"$err"
		rc=$?
	elif [ -n "$when" ]; then
		# tee shows the try as it runs; the exit code of the command, which the
		# pipe would lose, goes through the file of stderr, unused in this mode.
		{ "$@" 2>&1; echo $? >"$err"; } | tee "$out"
		rc=$(cat "$err")
		[ -n "$rc" ] || rc=1
	else
		"$@" >"$out"
		rc=$?
	fi
	[ $rc -ne 0 ] || { [ -n "$when" ] || cat "$out"; [ -z "$curl" ] || cat "$err" >&2; exit 0; }
	again=
	status=
	if [ -n "$curl" ]; then
		case $rc in
			6|7)
				if [ -n "$offline" ]; then cat "$out"; exit $rc; fi
				again=1
				;;
			5|16|18|28|35|52|55|56|92|95) again=1 ;;
			22)
				status=$(sed -n 's/.*returned error: \([0-9][0-9][0-9]\).*/\1/p' "$err" | tail -n 1)
				case $status in
					404) if [ -n "$missing" ]; then exit 0; fi ;;
					408|429|5??) again=1 ;;
				esac
				;;
		esac
		cat "$err" >&2
	elif [ -n "$when" ]; then
		grep -Eq -- "$when" "$out" || exit $rc
		again=1
	else
		case $rc in 126|127) ;; *) again=1 ;; esac
	fi
	why="exit $rc${status:+, HTTP $status}"
	if [ -z "$again" ] || [ $n -ge $max ]; then
		[ -n "$when" ] || cat "$out"
		if [ $n -gt 1 ]; then
			echo "ERROR: $name failed $n times ($why)." >&2
		else
			echo "ERROR: $name failed ($why)." >&2
		fi
		exit $rc
	fi
	case $n in 1) delay=1 ;; 2) delay=2 ;; 3) delay=5 ;; *) delay=$pause ;; esac
	[ "$delay" -le "$pause" ] || delay=$pause
	n=$((n + 1))
	unit=seconds; [ "$delay" -ne 1 ] || unit=second
	echo "WARNING: $name failed ($why); try $n of $max in $delay $unit." >&2
	sleep "$delay"
done
