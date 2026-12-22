#!/usr/bin/env bash
# flake -- the flake evaluates for every system, and its checks build on this one
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "every output evaluates on every system" <<'STEP'
nix flake check --no-build --all-systems
STEP

step "nix flake check" <<'STEP'
nix flake check --print-build-logs
STEP
