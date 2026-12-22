# shellcheck shell=bash
# Sourced by every gate: runs named steps, stops at the first failure, and exits non-zero if any failed.
#
#   step [-a] [-n] [-t seconds] "name" <<'STEP' ... STEP
#     -a  run even when an earlier step failed, so one run reports every such step
#     -n  report a failure without failing the gate
#     -t  time limit in seconds
#
# A step's body runs in its own `bash -eo pipefail`, from $ROOT, with $WORK as its scratch directory.
# $GATE_SHELL names a flake dev shell to run the bodies in.
set -uo pipefail
ROOT="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)" || exit 1
WORK="$(mktemp -d "${TMPDIR:-/tmp}/gate-$(basename "$0" .sh).XXXXXX")" || exit 1
export ROOT WORK
export NIX_CONFIG="experimental-features = nix-command flakes
${NIX_CONFIG:-}"
GATE_CHECKOUT="$ROOT"
GATE_FAILED=()
GATE_STEPS=0

# Run the steps that follow in a worktree of HEAD, for a gate that writes over tracked files. Uncommitted
# changes are not in it.
use_scratch_tree() {
	git -C "$GATE_CHECKOUT" worktree add --quiet --detach "$WORK/tree" HEAD || exit 1
	ROOT="$WORK/tree"
}

step() {
	local always=0 advisory=0 limit=0 option body status=0 OPTIND=1
	while getopts "ant:" option; do
		case "$option" in
		a) always=1 ;;
		n) advisory=1 ;;
		t) limit="$OPTARG" ;;
		*) exit 2 ;;
		esac
	done
	shift $((OPTIND - 1))
	body="$(cat)"
	if [ "${#GATE_FAILED[@]}" -gt 0 ] && [ "$always" = 0 ]; then
		echo "-- skipped: $1"
		return
	fi
	echo "== $1"
	GATE_STEPS=$((GATE_STEPS + 1))
	local command=(bash -eo pipefail -c "$body")
	if [ -n "${GATE_SHELL:-}" ]; then
		command=(nix develop "$GATE_SHELL" --command "${command[@]}")
	fi
	(cd "$ROOT" && exec timeout "$limit" "${command[@]}") </dev/null || status=$?
	if [ "$status" = 0 ]; then
		return
	fi
	if [ "$advisory" = 1 ]; then
		echo "-- exit $status, not counted: $1"
	else
		echo "-- FAILED, exit $status: $1"
		GATE_FAILED+=("$1")
	fi
}

finish() {
	local status=$?
	if [ -f "$WORK/background.pid" ]; then
		kill "$(cat "$WORK/background.pid")" 2>/dev/null
	fi
	if [ "$ROOT" != "$GATE_CHECKOUT" ]; then
		git -C "$GATE_CHECKOUT" worktree remove --force "$ROOT"
	fi
	if [ "$status" = 0 ] && [ "$GATE_STEPS" -gt 0 ] && [ "${#GATE_FAILED[@]}" = 0 ]; then
		rm -rf "$WORK"
		echo "PASS $(basename "$0" .sh) ($GATE_STEPS steps)"
		exit 0
	fi
	printf 'failed step: %s\n' "${GATE_FAILED[@]}"
	echo "FAIL $(basename "$0" .sh), its files are in $WORK"
	exit 1
}
trap finish EXIT
# Without this a stopped gate reaches finish with status 0 and no failed step, and prints PASS.
trap 'GATE_FAILED+=("stopped by a signal"); exit 143' HUP INT TERM
