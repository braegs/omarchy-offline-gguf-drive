#!/usr/bin/env bash
# Download the official Omarchy x86_64 ISO (offline installer, bundles its package mirror) into omarchy/iso/.
# Usage: ./download-omarchy-iso.sh [version]   (default: latest release of omacom/omarchy)
set -euo pipefail
DRIVE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; mkdir -p "$DRIVE/omarchy/iso"; cd "$DRIVE/omarchy/iso"
v="${1:-$(curl -fsSL https://api.github.com/repos/omacom/omarchy/releases/latest | python3 -c 'import json,sys;print(json.load(sys.stdin)["tag_name"].lstrip("v"))')}"
iso="omarchy-$v-x86.iso"
curl -fL --retry 5 -C - -o "$iso" "https://iso.omarchy.org/$iso"
curl -fsSL -o "$iso.sha256" "https://iso.omarchy.org/$iso.sha256"
(shasum -a 256 -c "$iso.sha256" 2>/dev/null || sha256sum -c "$iso.sha256")
