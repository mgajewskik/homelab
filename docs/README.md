# Documentation

Navigation index for repository documentation. Authoring and durability rules live in [AGENTS.md](../AGENTS.md#documentation).

## Directories

- [tutorials/](tutorials/) — guided hands-on walkthroughs
  - [Learn the Nix language](tutorials/nix-language.md) — hands-on REPL and flake walkthrough using `nixos/`.
- [how-to/](how-to/) — step-by-step guides and hand-runnable runbooks ([template](how-to/TEMPLATE.md))
  - [Operate a NixOS host](how-to/operate-nixos-host.md) — validate, preview, switch, roll back, and clean generations.
  - [Manage flake inputs with tack](how-to/manage-flake-inputs.md) — inspect, update, freeze, add, and upgrade `.tack/` pins.
  - [Extend the NixOS flake](how-to/extend-nixos-flake.md) — change options, add packages, modules, hosts, and custom derivations.
  - [Manage packages with nix profile](how-to/manage-nix-profile.md) — add, upgrade, remove, roll back, and prune imperative per-user packages.
  - [Debug NixOS evaluation, builds, and boot](how-to/debug-nixos.md) — diagnose eval/build/service/binary/boot/disk and `tack` failures.
- [reference/](reference/) — factual specs, inventories, and cheat sheets
  - [NixOS flake inventory](reference/nixos-flake.md) — flake outputs, `.tack/` pins, modules, packages, filesystem map, and rules.
  - [NixOS command reference](reference/nixos-commands.md) — compact cheat sheet for `mise`, `nh`, `nixos-rebuild`, `tack`, and `nix`.
  - [Nix language reference](reference/nix-language.md) — glossary, syntax, operator precedence, `builtins`/`lib`, REPL, and errors.
- [explanation/](explanation/) — concepts, trade-offs, and learning deep-dives
  - [NixOS mental model](explanation/nixos-mental-model.md) — Arch vs NixOS, the 4-stage pipeline, modules, derivations, and `nix-ld`.
  - [Dendritic flake architecture](explanation/dendritic-flake-architecture.md) — `flake-parts`, `import-tree`, module roles, and `tack` wiring.
  - [Development environments on NixOS](explanation/dev-environments.md) — `modules/tools.nix`, `mise`, `nix shell`, `devenv`, and agent containers.
  - [Nix profiles](explanation/nix-profiles.md) — how `nix profile` works, `x1` integration, and declarative vs imperative trade-offs.
- [adr/](adr/) — Architecture Decision Records ([template](adr/0000-template.md))
- [plans/](plans/) — living plans for multi-step or architectural changes ([template](plans/TEMPLATE.md))
