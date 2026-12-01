#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

echo "== trivy secret scan =="
trivy fs --scanners secret --exit-code 1 .

echo "== nix flake check =="
nix --extra-experimental-features 'nix-command flakes' flake check --no-build ./nixos
