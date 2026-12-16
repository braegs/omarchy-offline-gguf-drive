#!/usr/bin/env bash
# Pull the Tier 3 heavy models (Qwen2.5-Coder-32B ~19.9 GB, Qwen3-30B-A3B ~18.6 GB, Llama-3.3-70B ~42.5 GB) onto the drive.
exec "$(cd "$(dirname "$0")" && pwd)/download-models.sh" --heavy-only "$@"
