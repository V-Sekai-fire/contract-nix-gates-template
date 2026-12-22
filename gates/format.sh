#!/usr/bin/env bash
# format -- the hooks of .pre-commit-config.yaml over every file
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "prek" <<'STEP'
nix develop .#format --command prek run --all-files --show-diff-on-failure
STEP
