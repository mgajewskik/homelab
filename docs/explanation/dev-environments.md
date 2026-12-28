# Development Environments

A development environment is the set of compilers, CLI tools, native libraries, services, and environment variables a project needs while you work on it. On `x1`, global tools, project-local environments, and isolated agent containers are intentionally layered so each mechanism solves the problem it is actually good at rather than forcing one tool to do everything.

For the concrete `nixos/devenv/` setup, commands, and live-verification checklist, see [`nixos/devenv/README.md`](../../nixos/devenv/README.md). For host flake details, see [the NixOS flake reference](../reference/nixos-flake.md) and [Dendritic Flake Architecture](./dendritic-flake-architecture.md).

## How global tools work on `x1` today

Global developer and agent CLI tools on `x1` come from **Nix**, not from global `mise`. That split is implemented on `x1`:

- **`nixos/modules/tools.nix` (`nixpkgs-unstable` + `inputs.devenv`)** builds a single `buildEnv` package (`packages.tools`, with `allowUnfree = true`) containing fast-moving CLI tools such as `neovim`, `ripgrep`, `fd`, `fzf`, `starship`, `tmux`, `uv`, `ty`, `go`, `python3`, `nodejs`, `gh`, `awscli2`, `kubectl`, `k9s`, `herdr`, `claude-code`, `antigravity-cli`, `pi-coding-agent`, `agent-browser`, `rtk`, `mise`, and `chezmoi`, plus `devenv` pinned directly from `github:cachix/devenv` (without `nixpkgs` `follows`, so it hits `devenv.cachix.org` instead of rebuilding its bundled Nix against `nixpkgs-unstable`).
- **`nixos/modules/pkgs/crib.nix`** packages `crib` (`v0.10.0`, discontinued upstream) from its release tarball; `tools.nix`'s NixOS module installs both `packages.tools` and `packages.crib` into `environment.systemPackages` on `x1`.
- **Stable vs unstable split.** The rest of `x1` runs on `nixpkgs` (`nixos-26.05`) for OS stability, while `tools.nix` pulls from `nixpkgs-unstable` so rapidly moving CLIs and coding agents do not fall months behind. A tool is never listed in both branches, because NixOS merges `systemPackages` by ignoring collisions silently (which is why `neovim` moved from the stable list into `tools.nix`, while `jq` stays on stable).
- **Packaging workarounds live in one place.** For example, `modules/tools.nix` wraps `agent-browser` to unset `LD_LIBRARY_PATH` so `claude-code`'s `alsa-lib` library path does not cause `agent-browser`'s bundled Chrome to fail with a `glibc` version error. Handling that once in Nix fixes both `x1` and every agent container that consumes `packages.tools`.

### Why `mise` stays installed (without global `[tools]`)

Moving global tools to Nix removes `nix-ld` fragility for everyday CLIs, avoids global `mise` directories shadowing Nix devShells on `PATH`, and lets global tools roll back atomically with NixOS generations. At the same time, `mise` is **not** removed:

- On NixOS hosts (`nixos = true` in `chezmoi`, which covers `x1` and NixOS agent containers), dotfiles omit `[tools]` from `~/.config/mise/config.toml` and stop managing `~/.config/mise/mise.lock`. Only `[settings]` (such as `all_compile = false`, preventing `mise` from attempting source builds that expect FHS headers) and host-specific tasks remain.
- `mise` itself comes from `tools.nix` and still activates per directory for **project-local `mise.toml`** files — useful when a project needs an upstream release newer than `nixpkgs-unstable` or shares a `mise.toml` with teammates on macOS or non-NixOS Linux.
- On non-NixOS machines and inside Debian devcontainers (`nixos = false`), nothing changes: `chezmoi` still installs global tools through `mise`.

The trade-off is conscious: on NixOS, `chezmoi` and `mise` no longer self-update (`chezmoi upgrade` / `mise self-update`); they advance with `tack update nixpkgs-unstable` and a rebuild, and adding a global tool means keeping `tools.nix` and the non-NixOS `mise` template aligned.

## The spectrum of Nix development environments

Beyond global tools, Nix offers a progression of per-project environment layers. Each layer solves one additional problem, and you only pay for the complexity you actually need.

```text
  1. nix shell / nix run
     ad hoc, temporary PATH; nothing written to the project
       |
       v
  2. Project flake.nix (devShells.default + flake.lock)
     declarative tools, native C libraries/headers, env vars, shellHook
       |
       v
  3. + direnv & nix-direnv (or devenv hook)
     automatic load on cd into the project, unload on cd out, cached & GC-safe
       |
       v
  4. devenv (devenv.nix + devenv.yaml)
     higher-level Nix module layer: language presets, services (Postgres),
     supervised processes (devenv up), tasks, git hooks
       |
       v
  5. NixOS agent container ("box") or traditional devcontainer
     process, filesystem, credential, and network isolation
```

### 1. Ephemeral tools (`nix shell` and `nix run`)

For a one-off tool you do not want permanently installed, `nix shell` opens a subshell with extra store paths on `PATH` and `nix run` executes a package's main binary directly. Because `nixosSystem` wires `x1`'s flake registry to the host's pinned `nixpkgs`, `nix shell nixpkgs#<pkg>` resolves against the same revision as the host — usually a fast binary-cache hit with no extra `nixpkgs` download. Exiting the shell drops the tool from `PATH` (its store path remains cached until garbage collection).

### 2. Project `flake.nix` `devShells`

A project `flake.nix` with `devShells.default` and a committed `flake.lock` pins an entire project toolchain. Unlike `mise`, which only manages prebuilt binaries, a Nix `devShell` provides **native libraries, headers, and build tools** (`openssl`, `pkg-config`, `postgresql` client libraries) as ordinary dependencies. That is where Nix pulls clearly ahead of version managers.

The limitation is ergonomics: `nix develop` drops you into a shell manually and does not manage background databases or multi-process dev stacks.

### 3. Per-directory activation: `mise [env]` vs `direnv`

Both `mise` and `direnv` (paired with `nix-direnv`) watch your working directory on every prompt, load environment variables and tool paths on `cd` in, and restore the shell on `cd` out. Their trade-offs differ:

- **Consent model.** `direnv` requires explicit `direnv allow` per `.envrc` and after every edit, preventing a freshly cloned repository from running arbitrary shell code automatically. `mise` trusts directories similarly via `mise trust`.
- **Caching.** `nix-direnv` caches the evaluated `devShell` inside `.direnv/` and registers a GC root so entering a project stays fast and survives store garbage collection.
- **Host vs dotfiles ownership.** Enabling NixOS's `programs.direnv` installs the hook in `/etc/zshrc` and sets `DIRENV_CONFIG=/etc/direnv` (which overrides `~/.config/direnv/direnv.toml` and duplicates a hook if dotfiles also run `direnv hook zsh`). Keeping hooks in dotfiles is more portable across non-NixOS hosts; enabling `programs.direnv` is cleaner on NixOS-only setups.
- **PATH interaction.** Because `x1` no longer installs global `go` or `node` via `mise`, global `mise` tools no longer fight with Nix `devShells` on `PATH`. A project that carries *both* a `mise.toml` and a `flake.nix` still needs care about which tool owns which runtime.

### 4. `devenv`

[devenv](https://devenv.sh/) adds a Nix module layer specifically for project environments: language options (`languages.python.uv.enable`, `languages.javascript`), local services (`services.postgres`), supervised background processes (`devenv up`), tasks, and git hooks — all using the host's existing Nix daemon and store.

On `x1`, `devenv` is installed via `modules/tools.nix`, its `zsh` hook (`devenv hook zsh`) automatically enters trusted projects (`devenv allow`), and `nixos/modules/agentbox.nix` adds `devenv.cachix.org` to `nix.settings.extra-substituters` so both `x1` and agent containers fetch prebuilt `devenv` artifacts from cache instead of compiling locally.

Compared with a plain `flake.nix` + `direnv`:
- **Better at:** low-boilerplate multi-service projects (Postgres, Redis, background workers) with `devenv up`.
- **Worse at:** adding another abstraction layer and requiring `devenv` on every machine that enters the shell (anyone with Nix can run `nix develop`).
- **Same limitation as `direnv`:** running `devenv` directly on the host gives project code and agents full access to your user account, `~`, and SSH agent — it provides reproducibility, **not** isolation. For that reason, `devenv` is intentionally not run on the host inside a boxed agent project where an agent can edit `devenv.nix` or `devenv.lock`.

## Isolation: traditional devcontainers vs NixOS agent containers

When running untrusted code or autonomous coding agents, reproducibility alone is not enough — you need an isolation boundary so a runaway tool or prompt injection cannot read `~/.ssh`, touch other repositories, or talk to LAN services. Two container models exist in this setup.

### Traditional devcontainers (Podman + Debian + `mise`)

The existing devcontainer workflow runs rootless Podman (configured in `nixos/modules/podman.nix`) with a Debian base image, initialized by `chezmoi` and `mise` using the same dotfiles as non-NixOS hosts.

- **Strengths:** portable across teammates and non-NixOS laptops (no Nix required by collaborators); clean Debian environment where standard Linux assumptions hold; isolated from host home and SSH keys unless explicitly forwarded.
- **Why Nix inside Debian devcontainers is usually avoided:** installing Nix inside a Debian devcontainer adds a second toolchain manager and a per-container store download on every rebuild, while bind-mounting the host's `/nix` and Nix daemon socket would punch a hole in the isolation the container exists to provide and break portability on non-NixOS hosts.
- **Maintenance note:** `crib` (the lightweight devcontainer CLI pinned at `v0.10.0` in `nixos/modules/pkgs/crib.nix`) is discontinued upstream. It continues to work today, but long-term devcontainer use needs a successor (such as the official `devcontainer` CLI with Podman, plain Podman, or NixOS agent containers for personal projects).

### NixOS agent containers ("boxes")

For NixOS hosts, `nixos/modules/agentbox.nix` and the template in `nixos/devenv/` explore a native alternative: running each project's coding agents inside a `systemd-nspawn` NixOS container managed via `nixos-container` and `devenv`.

```text
  Host (x1)                                  Agent container (systemd-nspawn)
  ----------------------------------------   ----------------------------------------
  /nix/store (read-only shared)  ----------> same packages.tools & nixos-26.05 paths
  project dir (idmapped mount)   <---------> project files & Claude sessions as uid 1000
  .box.env / .aws/ (host-written) ---------> explicit env vars & short-lived AWS role creds
  ve-* veth + nftables (NAT only) <--------> internet access; host, LAN & peers blocked
  nixbld nftables output rules               download builds also blocked from host & LAN
  container@.service caps                    12G RAM, 600% CPU, 4096 tasks; no sudo/setuid
```

Why this architecture is attractive on NixOS:

- **Zero per-container tool duplication.** `.box/flake.nix` imports `tools.packages.x86_64-linux.tools` and `tools.nixpkgs` (exported via `flake.nixpkgs` in `nixos/modules/flake-parts.nix`), so every box shares the exact store paths already on `x1`.
- **Full `devenv` stack inside the sandbox.** Because the container is itself a NixOS system talking to the host Nix daemon as an untrusted user, `devenv` and its services (`postgres`, web servers) run inside the isolation boundary rather than as your host user.
- **Tighter default guardrails.** `agentbox.nix` isolates both container `ve-*` traffic and `nixbld` fixed-output download builds from the host, other containers, and RFC 1918 LAN ranges; `PRIVATE_USERS=pick` remaps container UIDs; setuid wrappers and `sudo` are disabled (because root inside a NixOS container with host-managed mounts and profiles would be a host-escape path); and secrets live beside `.box/` (`.box.env`, `.aws/`) so `path:.box` never copies them into the world-readable Nix store.
- **Honest security boundaries.** A container still shares the host kernel, `systemd-nspawn`, and the Nix daemon — tasks requiring root inside the sandbox or strict kernel isolation belong in a microVM. Likewise, anything you later execute *on the host* from the project tree (`.git` hooks, `devenv.nix`, `.box/flake.nix`) runs with your host privileges.

### Current implementation status

- **Implemented on `x1`:** Nix-managed global CLI tools (`nixos/modules/tools.nix`), `devenv` on the host, rootless Podman (`nixos/modules/podman.nix`), and the host-side container networking, firewall, resource caps, and `devenv` cache (`nixos/modules/agentbox.nix`).
- **Designed and documented, pending live verification from `main`:** the `nixos/devenv/` agent container ("box") workflow. An earlier prototype passed core live checks on the `devenv` branch, and both `x1` and the `.box` flake evaluate cleanly on `main`, but later additions (`.box.env`, `#aws`, non-setuid hardening, per-container caps, `herdr` service, desktop VNC resize, `.box/setup.sh`) have not yet been live-verified from `main`. See the *Before trusting it* checklist in [`nixos/devenv/README.md`](../../nixos/devenv/README.md) for current verification state.

## Which tool fits which job

| Situation | Best fit | Why |
| --- | --- | --- |
| Try a CLI tool once | `nix shell nixpkgs#<pkg>` (or `nix run`) | Instant cache hit against `x1`'s pinned `nixpkgs`; nothing installed or left to clean up. |
| Add a per-user CLI or standalone GUI app without rebuilding | `nix profile add` ([Nix profiles](./nix-profiles.md)) | Persists across reboots with independent rollback and no `sudo`; imperative host-local state, best as a staging area or escape hatch. |
| Everyday personal CLI tools on `x1` | `nixos/modules/tools.nix` (`nixpkgs-unstable`) | Atomic upgrades/rollbacks with the host, shared directly with NixOS agent containers, no `nix-ld` workarounds. |
| Brand-new upstream release ahead of `nixpkgs-unstable`, or non-NixOS team repo | Project-local `mise.toml` | Upstream binaries the day they ship; identical workflow across NixOS, other Linux distros, macOS, and Debian containers. |
| Project needing native libraries, headers, or `pkg-config` | Project `flake.nix` `devShell` (+ `direnv`) | Libraries and compilers are first-class pinned dependencies; `mise` cannot supply C headers. |
| Project needing Postgres, Redis, or multi-process dev stack | `devenv` (on host for trusted code, or inside a container) | Declarative services and `devenv up` without hand-rolling process scripts. |
| Team project requiring container isolation | Traditional devcontainer (Podman + Debian + `mise`) | Teammates do not need Nix; portable across host OSes. |
| Personal project with autonomous coding agents on NixOS | NixOS agent container (`nixos/devenv/` + `agentbox.nix`, once live-verified) | Shares `x1`'s Nix store and `tools` bundle, runs `devenv` inside isolation, blocks LAN/host access. |
| Host-level tool or daemon | Feature module in `nixos/modules/` | Part of the OS generation and rolled back with it. |

## Related documentation

- [`nixos/devenv/README.md`](../../nixos/devenv/README.md) — setup, daily commands, security model, and live-verification checklist for Nix tools, `devenv`, and agent containers
- [NixOS Mental Model](./nixos-mental-model.md) — store paths, `nix-ld`, `envfs`, and how `PATH` resolves on `x1`
- [Nix Profiles](./nix-profiles.md) — imperative per-user profiles, `XDG_DATA_DIRS` integration, and declarative vs imperative trade-offs
- [Dendritic Flake Architecture](./dendritic-flake-architecture.md) — how `modules/tools.nix` and `flake.nixpkgs` expose outputs to downstream flakes
- [NixOS Flake Reference](../reference/nixos-flake.md) — complete module inventory
- [Manage Flake Inputs](../how-to/manage-flake-inputs.md) — updating `nixpkgs-unstable` and other pins with `tack`
- [Operate a NixOS Host](../how-to/operate-nixos-host.md) — rebuilding `x1` after tool or module changes
