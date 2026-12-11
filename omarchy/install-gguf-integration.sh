#!/usr/bin/env bash
# Run ON an installed Omarchy (or any Arch/systemd) system, as your normal user.
# 100% offline: everything is copied from this folder. Uses sudo for the system parts.
#   bash /path/to/GGUF/omarchy/install-gguf-integration.sh [--no-autostart]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
U=$(id -u); G=$(id -g)
modinfo exfat >/dev/null 2>&1 || grep -qw exfat /proc/filesystems || echo "WARN: kernel exfat module not found (Omarchy kernels include it)."
sudo mkdir -p /mnt/gguf
sed "s/uid=1000,gid=1000/uid=$U,gid=$G/" "$HERE/mnt-gguf.mount" | sudo tee /etc/systemd/system/mnt-gguf.mount >/dev/null
sudo install -m 644 "$HERE/99-gguf-automount.rules" /etc/udev/rules.d/99-gguf-automount.rules
sudo systemctl daemon-reload
sudo udevadm control --reload-rules || true
sudo systemctl enable mnt-gguf.mount
[ -e /dev/disk/by-label/GGUF ] && sudo systemctl start mnt-gguf.mount || true

mkdir -p ~/.local/bin ~/.config/systemd/user ~/.local/share/applications
install -m 755 "$HERE/omarchy-gguf-autostart.sh" ~/.local/bin/omarchy-gguf-autostart.sh
install -m 644 "$HERE/gguf-llama.service" ~/.config/systemd/user/gguf-llama.service
install -m 644 "$HERE/gguf-chat.desktop" ~/.local/share/applications/gguf-chat.desktop
systemctl --user daemon-reload
if [ "${1:-}" != "--no-autostart" ]; then
  systemctl --user enable --now gguf-llama.service || true
  echo "Autostart enabled. Logs: journalctl --user -u gguf-llama -f"
fi
echo "Done. Drive mounts at /mnt/gguf; chat UI at http://127.0.0.1:8080 (app launcher: 'Local AI')."
