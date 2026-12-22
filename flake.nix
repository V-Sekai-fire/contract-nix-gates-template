{
  description = "A project whose dev shells, build and checks all come from Nix";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      lib = nixpkgs.lib;
      eachSystem =
        make:
        lib.genAttrs [ "x86_64-linux" "aarch64-linux" "aarch64-darwin" ] (
          system: make nixpkgs.legacyPackages.${system}
        );

      # What the hooks of .pre-commit-config.yaml call. The format gate and every dev shell use this one list.
      formatTools = pkgs: [
        pkgs.git
        pkgs.nixfmt
        pkgs.prek
        pkgs.ruff
        pkgs.shellcheck
      ];

      # What a gate may call without entering a dev shell. Nix itself comes from the caller's PATH.
      gateTools = pkgs: [
        pkgs.bash
        pkgs.coreutils
        pkgs.findutils
        pkgs.git
        pkgs.gnugrep
        pkgs.gnused
        pkgs.ps
        pkgs.python3
      ];
    in
    {
      # nix develop
      devShells = eachSystem (pkgs: {
        default = pkgs.mkShell {
          # Add the project's compilers and libraries here.
          packages = formatTools pkgs;
        };
        # Only the hooks' tools, so the format gate does not wait for the project's.
        format = pkgs.mkShell { packages = formatTools pkgs; };
      });

      # nix run .#gates — it runs the checkout's gates/, not a store copy, so a gate can enter a dev shell, use the
      # network or read git history, which the sandboxed `checks` below cannot.
      packages = eachSystem (pkgs: {
        gates = pkgs.writers.writePython3Bin "gates" {
          flakeIgnore = [ "E501" ]; # ruff keeps the line length
          makeWrapperArgs = [
            "--prefix"
            "PATH"
            ":"
            (lib.makeBinPath (gateTools pkgs))
          ];
        } (builtins.readFile ./gates/run.py);
      });

      apps = eachSystem (pkgs: {
        gates = {
          type = "app";
          program = lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.gates;
          meta.description = "Run this repository's gates and print a table of the results";
        };
      });

      # nix flake check — what can be checked in the sandbox belongs here; the flake gate runs it.
      checks = eachSystem (pkgs: {
        gates-runner = pkgs.runCommand "gates-runner" { nativeBuildInputs = gateTools pkgs; } ''
          cp -r ${./gates} gates
          python3 gates/test_run.py
          touch "$out"
        '';
      });

      formatter = eachSystem (pkgs: pkgs.nixfmt-tree);

      # This repository is itself the template. Delete this in a project made from it.
      templates.default = {
        path = ./.;
        description = "Dev shells, prek hooks and `nix run .#gates`";
        welcomeText = "Run `git add --all`, then `nix run .#gates`. docs/guide.md says what to change first.";
      };
    };
}
