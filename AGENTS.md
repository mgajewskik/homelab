# Homelab

Personal homelab repository — see [README.md](README.md) for architecture, hosts, status, and repo layout.

Design for a single operator running services they depend on: automated, self-healing, monitored and alerted, minimal, and hand-recoverable. Keep changes small, readable, and low-verbosity.

## Human control and execution boundaries

The owner makes every architectural and operational decision and must understand every change well enough to operate and recover by hand. Before non-trivial changes or hand-runnable steps, explain *why*, trade-offs, and how to verify or roll back.

- **Allowed without extra confirmation:** local repo edits, offline checks (`mise run checks`), and strictly read-only live inspections.
- **Require explicit owner confirmation (or `/work` `Guided` mode where the owner executes):** every live state-modifying command (host rebuilds, disk/storage mutations, IaC apply/destroy, cluster mutations, service restarts/reboots) and Git writes (`git commit`, `git push`).
- **Public repository hygiene:** secrets, `.env*`, plaintext state, private keys, and sensitive outputs stay out of Git, logs, and docs. Non-secret LAN topology, hostnames, and RFC 1918 addresses are allowed.
- **Preserve working tree:** keep pre-existing untracked or unstaged files untouched.

## Workflow

Use the global `work` skill (and `Guided` mode when the owner runs steps by hand), plus global `grilling`, `adr`, `diataxis`, and `commit` skills when their scope applies. Do not vendor skills into this repository.

1. Keep code and configs clean with no unnecessary comments: code explains itself; comment only when asked or for a non-obvious external quirk or workaround (why, what breaks, when it can change).
2. Update affected documentation in the same change (see Documentation).
3. Run `mise run checks` before reporting code or config changes ready. Use pinned tools via `mise`; do not install dependencies or mutate external systems without authorization.

## Documentation

Follow [Diátaxis](https://diataxis.fr/) plus immutable decision history ([docs/README.md](docs/README.md)). Create or update the matching doc in the same change:

| Change | Doc |
|---|---|
| Overview, architecture, hosts, ownership, or setup | [README.md](README.md) |
| Durable decision with real alternatives | `docs/adr/NNNN-<slug>.md` ([template](docs/adr/0000-template.md)) |
| Multi-step or architectural change | `docs/plans/YYYY-MM-DD-<slug>.md` ([template](docs/plans/TEMPLATE.md)); small tasks use `.work/` logs |
| Hand-runnable procedure or runbook (action + work) | `docs/how-to/<slug>.md` ([template](docs/how-to/TEMPLATE.md)) |
| Guided hands-on walkthrough (action + study) | `docs/tutorials/<slug>.md` |
| Factual spec, inventory, or cheat sheet (cognition + work) | `docs/reference/<slug>.md` |
| Concept, trade-off, or learning deep-dive (cognition + study) | `docs/explanation/<slug>.md` |

Durability rules:

- Match status wording to reality: *implemented*, *designed*, or *not started*. Never imply unbuilt hosts or services exist.
- Accepted ADRs and finished plans are immutable history; supersede ADRs instead of rewriting them.
- Keep Diátaxis quadrants distinct: link across quadrants instead of mixing procedures, reference facts, and explanation on one page.
- Keep each fact in one authoritative place and link to it instead of duplicating it across files.
- `docs/research/` is local scratch and gitignored.
