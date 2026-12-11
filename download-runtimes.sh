#!/usr/bin/env bash
# Download the prebuilt llama.cpp runtimes listed in models-manifest.json from the
# official ggml-org/llama.cpp GitHub release and unpack them into runtimes/<platform>/.
# Needs internet on the prep machine only. Requires python3 (macOS/Linux, or Git Bash/WSL on Windows).
# Usage: ./download-runtimes.sh [platform ...]   (default: all; platforms: macos-arm64 macos-x64
#        linux-x64 linux-x64-vulkan windows-x64 windows-x64-vulkan)
set -euo pipefail
DRIVE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; cd "$DRIVE"
mkdir -p runtimes/_archives
python3 - "$@" <<'PY'
import json, os, sys, shutil, tarfile, zipfile, urllib.request
rt = json.load(open('models-manifest.json'))['runtimes']
want = sys.argv[1:] or list(rt['files'])
for plat in want:
    name = rt['files'][plat]; url = rt['base_url'] + name
    arc = os.path.join('runtimes/_archives', name)
    if not os.path.exists(arc):
        print(f'Downloading {url}'); tmp = arc + '.part'
        with urllib.request.urlopen(url) as r, open(tmp, 'wb') as f: shutil.copyfileobj(r, f)
        os.replace(tmp, arc)
    dest = os.path.join('runtimes', plat); shutil.rmtree(dest, ignore_errors=True); os.makedirs(dest)
    if name.endswith('.zip'):
        zipfile.ZipFile(arc).extractall(dest)
    else:
        # exFAT has no symlinks: unpack regular files, then copy link targets in place of links
        t = tarfile.open(arc); links = []
        for m in t.getmembers():
            rel = m.name.split('/', 1)[1] if '/' in m.name else ''
            if not rel: continue
            out = os.path.join(dest, rel)
            if m.isdir(): os.makedirs(out, exist_ok=True)
            elif m.issym(): links.append((out, os.path.join(os.path.dirname(out), m.linkname)))
            elif m.isfile():
                os.makedirs(os.path.dirname(out), exist_ok=True)
                with t.extractfile(m) as s, open(out, 'wb') as d: shutil.copyfileobj(s, d)
                os.chmod(out, 0o755)
        for _ in range(5):
            for out, tgt in links:
                if not os.path.exists(out) and os.path.isfile(tgt): shutil.copyfile(tgt, out)
    print(f'OK  runtimes/{plat} ({len(os.listdir(dest))} files)')
PY
echo "Done. You can delete runtimes/_archives to save ~150 MB."
