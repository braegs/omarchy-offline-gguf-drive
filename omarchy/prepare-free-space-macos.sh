#!/bin/bash
# macOS alternative to `build-omarchy-partition.sh free-space`: turn the OMARCHY
# placeholder partition into free space (GGUF partition untouched). Run right before
# installing Omarchy with "Free space install".
set -e
ID=$(diskutil info OMARCHY 2>/dev/null | awk -F': *' '/Device Identifier/{print $2}')
[ -n "$ID" ] || { echo "No volume named OMARCHY found."; exit 1; }
DISK=$(diskutil info "$ID" | awk -F': *' '/Part of Whole/{print $2}')
diskutil info "$DISK" | grep -q "Device Location:.*External" || { echo "OMARCHY is not on an external disk - refusing."; exit 1; }
diskutil list "$DISK"
read -r -p "Delete $ID (OMARCHY) on external $DISK and leave free space? Type YES: " a; [ "$a" = YES ] || exit 1
diskutil eraseVolume free none "$ID"
diskutil list "$DISK"
