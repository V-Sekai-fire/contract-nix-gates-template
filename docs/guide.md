# Guide

## Start a project

In an empty or existing Git repository:

```bash
nix flake init -t "git+https://github.com/V-Sekai-fire/contract-nix-gates-template"
git add --all          # a flake sees only the files Git tracks
nix run .#gates
```

`git+https` uses your Git credentials. `nix flake init` does not overwrite a file that exists; it stops and names it.
On GitHub, "Use this template" copies the same files.

Then change these:

1. `flake.nix`: the description, the packages in `devShells.default`, and delete `templates`.
2. `README.md`, `CITATION.cff` and, if yours differs, `LICENSE`.
3. `.pre-commit-config.yaml`: a hook for each language, with its tool added to `formatTools`.

## Commands

| Command | Result |
| --- | --- |
| `nix develop` | The dev shell. With direnv, `direnv allow` enters it by itself. |
| `nix run .#gates` | Every gate, then a table to paste in the pull request |
| `nix run .#gates -- list` | The gates and what each one checks |
| `nix run .#gates -- format` | Only the gates you name |
| `nix run .#gates -- -b` | The same in a systemd user unit, which outlives the terminal (Linux) |
| `nix run .#gates -- status` | The table of the last run |
| `nix fmt` | Format the Nix files |

The logs and the table are in `~/.local/state/gates/<repository>/`.

## Add a check

If it can run in the Nix sandbox (no network, no Git history), add it to `checks` in `flake.nix`. The `flake` gate runs
it, and Nix does not build it again until an input changes.

If it cannot, add `gates/<name>.sh`:

```bash
#!/usr/bin/env bash
# <name> -- what is true when this passes
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

step "build" <<'STEP'
nix build .#default -o result
STEP

step "a planted defect is caught" <<'STEP'
if result/bin/check --planted; then echo "the control passed"; exit 1; fi
STEP
```

The second line is its description. End it with `(slow)` to run the gate after the others. No list names the gates, so a
new file is in the next full run.

- `$ROOT` is the checkout and `$WORK` a scratch directory. A failed gate keeps `$WORK`; a passed one deletes it.
- `step -a` runs even after an earlier step failed, `-n` reports a failure without counting it, `-t 600` sets a limit.
- `use_scratch_tree`, before the steps, runs them in a worktree of `HEAD`. Use it when a step writes over tracked files.
  The table then says that uncommitted changes were not seen.
- `GATE_SHELL=.#default` runs the steps after it in that dev shell.

## What counts as a pass

A gate passes when it exits 0 and prints its own `PASS` line, so a script that ends early does not pass.
`gates/test_run.py` plants a failed step, a failure inside a pipe, a gate with no verdict and a stopped run, and the
runner must report each one.

Nothing runs by itself on a push. Run the gates and put the table in the pull request.
