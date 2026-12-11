#!/usr/bin/env bash
# Re-download / top up models into the drive (needs internet ON THE PREP MACHINE only).
# Downloads go to <file>.part and are renamed only when complete, so the launcher never picks a partial file.
# Usage: ./download-models.sh [--heavy|--heavy-only|--all] [--sha]
#   default: core models (tiers 1-2 + embeddings); --heavy adds tier 3 (32B, 70B); --sha also checks sha256 (slow).
set -u
DRIVE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; cd "$DRIVE"
WANT="core"; SHA=0
for a in "$@"; do case "$a" in --heavy|--all) WANT="core heavy";; --heavy-only) WANT="heavy";; --sha) SHA=1;; esac; done
command -v python3 >/dev/null || { echo "python3 is required to read models-manifest.json"; exit 1; }
fsize() { stat -f%z "$1" 2>/dev/null || stat -c%s "$1"; }
python3 -c "
import json,sys
for m in json.load(open('models-manifest.json'))['models']:
  if m['group'] in sys.argv[1].split(): print(m['dir'],m['file'],m['url'],m['size'],m['sha256'])" "$WANT" |
while read -r dir file url size sha; do
  mkdir -p "$dir"; final="$dir/$file"; out="$final.part"
  if [ -f "$final" ] && [ "$(fsize "$final")" = "$size" ]; then echo "OK  $final (already present)"; continue; fi
  free=$(df -Pk "$dir" | awk 'NR==2{print $4*1024}'); have=$(fsize "$out" 2>/dev/null || echo 0)
  if [ "$have" != "$size" ] && [ $(( size - have )) -gt "$free" ]; then echo "SKIP $file: not enough free space"; continue; fi
  for i in 1 2 3 4 5; do
    have=$(fsize "$out" 2>/dev/null || echo 0); [ "$have" = "$size" ] && break
    echo "Downloading $file ($(( size / 1048576 )) MB, have $(( have / 1048576 )) MB)"
    curl -fL --retry 5 -C - -o "$out" "$url"
  done
  have=$(fsize "$out" 2>/dev/null || echo 0)
  magic=$(head -c 4 "$out" 2>/dev/null)
  if [ "$have" = "$size" ] && [ "$magic" = "GGUF" ]; then
    mv -f "$out" "$final"; out="$final"
    if [ "$SHA" = 1 ]; then got=$( (shasum -a 256 "$out" 2>/dev/null || sha256sum "$out") | cut -d' ' -f1)
      [ "$got" = "$sha" ] && echo "OK  $out (sha256 ok)" || echo "BAD $out sha256 mismatch"
    else echo "OK  $out"; fi
  else echo "FAIL $out (size $have/$size, magic '$magic')"; fi
done
