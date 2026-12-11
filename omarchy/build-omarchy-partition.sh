#!/usr/bin/env bash
# Build the bootable Omarchy side of the GGUF drive from an x86_64 Linux host
# WITHOUT touching the GGUF (models) partition. Fully offline: the official
# Omarchy x86_64 ISO bundles its whole package mirror, and a copy of the ISO
# is kept on the GGUF partition in omarchy/iso/.
#
# Steps (run as root on any x86_64 Linux, e.g. the Omarchy Mac mini):
#   1) sudo ./build-omarchy-partition.sh flash-usb  --usb /dev/sdY       # write the ISO to a SEPARATE >=8 GB USB stick
#   2) sudo ./build-omarchy-partition.sh free-space --device /dev/sdX    # delete the OMARCHY placeholder -> free space
#   3) Boot the stick on an x86_64 PC/Intel Mac with the GGUF drive attached (Secure Boot off),
#      pick the GGUF drive and choose "Free space install". Omarchy installs into the ~120 GB gap.
#   4) Boot the new Omarchy (from the GGUF drive), then run:
#        sudo /mnt/.../GGUF/omarchy/build-omarchy-partition.sh make-portable
#        bash /mnt/.../GGUF/omarchy/install-gguf-integration.sh
#
#   Other: status --device /dev/sdX     shows the layout and checks it
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISO_DIR="$HERE/iso"
die() { echo "ERROR: $*" >&2; exit 1; }
need_root() { [ "$(id -u)" = 0 ] || die "run with sudo"; }
confirm() { read -r -p "$1 Type YES to continue: " a; [ "$a" = YES ] || die "aborted"; }
part_of() { lsblk -nrpo NAME,LABEL,FSTYPE "$1" | awk -v l="$2" '$2==l{print $1}' | head -1; }

check_drive() {
  local dev="$1"
  [ -b "$dev" ] || die "$dev is not a block device"
  [ "$(lsblk -ndo TYPE "$dev")" = disk ] || die "$dev must be a whole disk (e.g. /dev/sdb), not a partition"
  local g; g=$(part_of "$dev" GGUF)
  [ -n "$g" ] || die "$dev has no partition labelled GGUF - refusing (wrong disk?)"
  [ "$(lsblk -ndo FSTYPE "$g")" = exfat ] || die "GGUF partition on $dev is not exFAT"
  local root; root=$(findmnt -nvo SOURCE / | sed 's/\[.*//'); 
  lsblk -nrpo NAME "$dev" | grep -qx "$root" && die "$dev holds the running root filesystem"
  return 0
}

cmd_status() {
  local dev="$1"; check_drive "$dev"
  lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,MOUNTPOINTS "$dev"
  command -v sgdisk >/dev/null && sgdisk -p "$dev" | tail -n +1 || parted -s "$dev" unit GB print free
}

cmd_free_space() {
  need_root; local dev="$1"; check_drive "$dev"
  local p; p=$(part_of "$dev" OMARCHY)
  [ -n "$p" ] || { echo "No OMARCHY placeholder partition on $dev (already free?)"; parted -s "$dev" unit GB print free; exit 0; }
  local num; num=$(cat "/sys/class/block/$(basename "$p")/partition")
  echo "About to DELETE partition $p (#$num, label OMARCHY, $(lsblk -ndo SIZE "$p")) on $dev."
  echo "The GGUF partition $(part_of "$dev" GGUF) is NOT touched."
  confirm "This frees space for Omarchy's 'Free space install'."
  umount "$p" 2>/dev/null || true
  if command -v sgdisk >/dev/null; then sgdisk -d "$num" "$dev"; else parted -s "$dev" rm "$num"; fi
  partprobe "$dev" 2>/dev/null || true; sleep 1
  parted -s "$dev" unit GB print free
  echo "Done. Now boot the Omarchy USB stick and choose 'Free space install' on this drive."
}

cmd_flash_usb() {
  need_root; local usb="$1"
  local iso; iso=$(ls "$ISO_DIR"/omarchy-*-x86.iso 2>/dev/null | head -1)
  [ -n "$iso" ] || die "no omarchy-*-x86.iso in $ISO_DIR (run download-omarchy-iso.sh on a connected machine)"
  [ -b "$usb" ] && [ "$(lsblk -ndo TYPE "$usb")" = disk ] || die "$usb must be a whole disk"
  [ -n "$(part_of "$usb" GGUF)" ] && die "$usb is the GGUF drive itself - use a separate USB stick"
  local isomnt; isomnt=$(findmnt -nvo SOURCE --target "$iso" | sed 's/\[.*//')
  lsblk -nrpo NAME "$usb" | grep -qx "$isomnt" && die "$usb holds the ISO file"
  echo "Verifying $(basename "$iso") (sha256, offline)..."
  (cd "$ISO_DIR" && sha256sum -c "$(basename "$iso").sha256") || die "ISO checksum mismatch"
  lsblk -o NAME,SIZE,MODEL,TRAN "$usb"
  confirm "ALL data on $usb will be erased."
  for p in $(lsblk -nrpo NAME "$usb" | tail -n +2); do umount "$p" 2>/dev/null || true; done
  dd if="$iso" of="$usb" bs=4M status=progress oflag=sync conv=fsync
  sync; echo "USB stick ready."
}

cmd_make_portable() {
  # Run inside the freshly installed Omarchy on the GGUF drive. Adds the UEFI fallback
  # loader (EFI/BOOT/BOOTX64.EFI) so the drive boots on other x86_64 machines that have
  # no NVRAM boot entry for it (pick it from the firmware boot menu / hold Option on Intel Macs).
  need_root
  local esp=""
  for d in /boot /efi /boot/efi; do [ -d "$d/EFI" ] && { esp=$d; break; }; done
  [ -n "$esp" ] || die "could not find the mounted EFI system partition"
  mkdir -p "$esp/EFI/BOOT"
  local src=""
  for c in "$esp/EFI/systemd/systemd-bootx64.efi" "$esp/EFI/limine/BOOTX64.EFI" "$esp/EFI/Linux/omarchy.efi"; do
    [ -f "$c" ] && { src=$c; break; }; done
  if [ -f "$esp/EFI/BOOT/BOOTX64.EFI" ]; then echo "Fallback loader already present: $esp/EFI/BOOT/BOOTX64.EFI"
  elif [ -n "$src" ]; then cp "$src" "$esp/EFI/BOOT/BOOTX64.EFI"; echo "Installed fallback loader from $src"
  else die "no known boot loader found under $esp/EFI (run: omarchy-boot-backend)"; fi
  echo "Tip: on another machine, LUKS will ask for your disk password (TPM auto-unlock is bound to the install machine)."
}

case "${1:-}" in
  status) shift; [ "${1:-}" = --device ] || die "usage: status --device /dev/sdX"; cmd_status "$2";;
  free-space) shift; [ "${1:-}" = --device ] || die "usage: free-space --device /dev/sdX"; cmd_free_space "$2";;
  flash-usb) shift; [ "${1:-}" = --usb ] || die "usage: flash-usb --usb /dev/sdY"; cmd_flash_usb "$2";;
  make-portable) cmd_make_portable;;
  *) sed -n '2,20p' "$0"; exit 1;;
esac
