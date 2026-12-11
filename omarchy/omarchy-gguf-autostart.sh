#!/usr/bin/env bash
# Started by the gguf-llama.service user unit on Omarchy. Waits for the GGUF
# exFAT partition, then runs the drive's launcher (fully offline).
set -u
for i in $(seq 1 30); do
  for d in /mnt/gguf /run/media/"$USER"/GGUF /media/"$USER"/GGUF; do
    if [ -x "$d/launch.sh" ] || [ -f "$d/launch.sh" ]; then
      exec bash "$d/launch.sh" ${GGUF_LAUNCH_ARGS:-}
    fi
  done
  sleep 2
done
echo "GGUF drive not found (looked for /mnt/gguf/launch.sh)." >&2
exit 1
