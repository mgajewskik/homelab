# Documentation

Navigation index for repository documentation. Authoring and durability rules live in [AGENTS.md](../AGENTS.md#documentation).

## Directories

- [tutorials/](tutorials/) — guided hands-on walkthroughs
- [how-to/](how-to/) — step-by-step guides and hand-runnable runbooks ([template](how-to/TEMPLATE.md))
- [reference/](reference/) — factual specs, inventories, and cheat sheets
- [explanation/](explanation/) — concepts, trade-offs, and learning deep-dives
- [adr/](adr/) — Architecture Decision Records ([template](adr/0000-template.md))
- [plans/](plans/) — living plans for multi-step or architectural changes ([template](plans/TEMPLATE.md))

## Existing NixOS docs

NixOS-specific guides live alongside the flake in `nixos/docs/`:

- [x1 NixOS Handbook](../nixos/docs/x1-nixos-handbook.md) — system overview, day-to-day operation, and recovery for `x1`.
- [How this flake works](../nixos/docs/dendritic-flake-guide.md) — `flake-parts` and the dendritic module layout.
- [Nix Language Guide](../nixos/docs/nix-language-guide.md) — hands-on Nix language walkthrough using this flake.
- [Managing flake inputs with tack](../nixos/docs/tack-guide.md) — pinning and updating inputs via `tack`.
