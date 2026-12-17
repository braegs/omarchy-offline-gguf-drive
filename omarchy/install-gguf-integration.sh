#!/usr/bin/env bash
# Run ON an installed Omarchy (or any Arch/systemd) system, as your normal user.
# 100% offline: everything is copied from this folder. Uses sudo for the system parts.
#   bash /path/to/GGUF/omarchy/install-gguf-integration.sh [--no-autostart] [--no-mount]
# Run it from wherever the drive is mounted right now. On an existing Omarchy install the file
# manager / udisks usually mounts it at /run/media/$USER/GGUF (not /mnt/gguf).
#   --no-mount      skip the /mnt/gguf mount unit and udev rule (no sudo needed). The service then
#                   finds the drive at /run/media/$USER/GGUF, where the desktop auto-mounts it.
#   --no-autostart  install the files but do not enable the service.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NO_AUTOSTART=0; NO_MOUNT=0
for a in "$@"; do case "$a" in --no-autostart) NO_AUTOSTART=1;; --no-mount) NO_MOUNT=1;; -h|--help) sed -n '2,10p' "$0"; exit 0;; *) echo "Unknown option: $a"; exit 1;; esac; done
U=$(id -u); G=$(id -g)
if [ "$NO_MOUNT" = 0 ]; then
  modinfo exfat >/dev/null 2>&1 || grep -qw exfat /proc/filesystems || echo "WARN: kernel exfat module not found (Omarchy kernels include it)."
  sudo mkdir -p /mnt/gguf
  sed "s/uid=1000,gid=1000/uid=$U,gid=$G/" "$HERE/mnt-gguf.mount" | sudo tee /etc/systemd/system/mnt-gguf.mount >/dev/null
  sudo install -m 644 "$HERE/99-gguf-automount.rules" /etc/udev/rules.d/99-gguf-automount.rules
  sudo systemctl daemon-reload
  sudo udevadm control --reload-rules || true
  sudo systemctl enable mnt-gguf.mount
  # Only mount at /mnt/gguf if the drive is not already mounted elsewhere (e.g. /run/media/$USER/GGUF).
  if [ -e /dev/disk/by-label/GGUF ] && ! findmnt -rn -S LABEL=GGUF >/dev/null 2>&1; then sudo systemctl start mnt-gguf.mount || true; fi
fi

mkdir -p ~/.local/bin ~/.config/systemd/user ~/.local/share/applications
install -m 755 "$HERE/omarchy-gguf-autostart.sh" ~/.local/bin/omarchy-gguf-autostart.sh
install -m 644 "$HERE/gguf-llama.service" ~/.config/systemd/user/gguf-llama.service
install -m 644 "$HERE/gguf-chat.desktop" ~/.local/share/applications/gguf-chat.desktop
systemctl --user daemon-reload
if [ "$NO_AUTOSTART" = 0 ]; then
  systemctl --user enable --now gguf-llama.service || true
  echo "Autostart enabled. Logs: journalctl --user -u gguf-llama -f"
fi
if [ "$NO_MOUNT" = 1 ]; then echo "Done. The service looks for the drive at /run/media/$USER/GGUF; chat UI at http://127.0.0.1:8080 (app launcher: 'Local AI')."
else echo "Done. Drive mounts at /mnt/gguf; chat UI at http://127.0.0.1:8080 (app launcher: 'Local AI')."; fi
