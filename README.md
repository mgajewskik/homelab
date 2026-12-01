# Homelab

Personal homelab repository for a small NixOS-based home data center running self-hosted services I depend on.

## Goals

- **Single-operator reliability:** mostly automatic and self-healing day-to-day, with monitoring and alerting so failures surface early.
- **Production-grade & learnable:** secure defaults, declarative host configuration, immutable decision history, and clear lifecycle ownership.
- **Hand-recoverable:** simple enough to understand end-to-end and diagnose or rebuild by hand when automation fails.
- **Public by default:** built in the open with strict secret hygiene; non-secret LAN topology and decisions stay transparent.

## Architecture and status

Currently implemented: the `x1` NixOS testing laptop ([nixos/](nixos/)) and the local check harness ([AGENTS.md](AGENTS.md), [scripts/checks.sh](scripts/checks.sh)). Everything else below is designed or not started.

| Role | Count | OS | Status | Notes |
|---|---|---|---|---|
| Testing laptop (`x1`) | 1 | NixOS | Implemented | Dendritic `flake-parts` + `tack` testbed and operator workstation |
| NAS (`nas`) | 1 | NixOS | Designed | Encrypted ZFS storage, SMB/NFS shares, cluster storage backing |
| Kubernetes nodes (RKE2) | 3 | NixOS | Not started | Combined control-plane + worker nodes using the NixOS RKE2 module |
| GitOps, monitoring & workloads | — | — | Not started | Self-healing cluster services, observability, alerts, and backups |

```mermaid
flowchart LR
    X1["x1 (NixOS testing laptop)"]
    NAS["nas (NixOS + ZFS)"]
    subgraph RKE2["3-node RKE2 cluster (NixOS)"]
        K1["k8s-1 (CP + worker)"]
        K2["k8s-2 (CP + worker)"]
        K3["k8s-3 (CP + worker)"]
    end
    X1 -->|SSH / rebuild / kubectl| RKE2
    X1 -->|SSH / SMB / NFS| NAS
    RKE2 -->|Persistent storage / backups| NAS
```

### Lifecycle ownership

Each layer has one owner so declarative config and manual operations do not fight each other:

| Owner | Scope |
|---|---|
| NixOS flake (`nixos/`) | Host OS packages, services, networking, kernel/ZFS/RKE2 config, `disko` boot layouts |
| One-time manual bootstrap (`docs/how-to/`) | Irreplaceable data-pool creation (e.g., NAS ZFS data pools never managed by `disko`) |
| Cluster GitOps (not started) | Kubernetes add-ons, ingress, storage classes, policies, monitoring/alerting, and workloads |
| Owner (manual or `/work` Guided mode) | All live rollouts, rebuilds, storage operations, and recovery drills |

### Open design areas

Tracked through ADRs and plans as each piece is built:

- Host naming, LAN/VLAN addressing, and local DNS.
- Secrets management for NixOS hosts and Kubernetes workloads.
- NAS ZFS layout, encryption unlock path, replication, and bare-metal restore drills.
- RKE2 HA API endpoint, CNI, CSI integration with `nas`, ingress/TLS, and GitOps controller.
- Monitoring, alerting, and automated backup/recovery verification.

## Quickstart

Requires [mise](https://mise.jdx.dev/) and [Nix](https://nixos.org/). Pinned tools and tasks live in [.mise.toml](.mise.toml).

```bash
mise install          # install pinned tools
mise run checks       # credential-free static gate (secret scan + Nix flake eval)
pre-commit install    # once per clone: fast hygiene + secret checks before every commit
```

## Layout

| Path | Contents |
|---|---|
| [nixos/](nixos/) | NixOS host configurations (`flake-parts` + `tack`) and `devenv/` agent container template |
| [docs/](docs/README.md) | Diátaxis documentation, ADRs, and living plans |
| [scripts/](scripts/) | Local check and helper scripts |
| [AGENTS.md](AGENTS.md) | Agent guardrails, execution boundaries, and documentation rules |
