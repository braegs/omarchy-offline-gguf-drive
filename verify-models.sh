#!/usr/bin/env bash
# Offline integrity check: every .gguf must start with the GGUF magic and match the manifest size (and sha256 with --sha).
DRIVE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"; cd "$DRIVE"
python3 - "$@" <<'PY'
import json, os, sys, hashlib
man = {m['file']: m for m in json.load(open('models-manifest.json'))['models']}
bad = 0
for root, _, files in [w for top in ('models', 'other-models/whisper') for w in os.walk(top)]:
    for f in sorted(files):
        if not (f.endswith('.gguf') or (f.endswith('.bin') and 'whisper' in root)) or f.startswith('._'): continue
        p = os.path.join(root, f); s = os.path.getsize(p)
        magic = open(p, 'rb').read(4); m = man.get(f)
        ok = (magic == b'GGUF' or f.endswith('.bin')) and (m is None or m['size'] == s)
        msg = ''
        if ok and m and '--sha' in sys.argv:
            h = hashlib.sha256()
            with open(p, 'rb') as fh:
                for chunk in iter(lambda: fh.read(8 << 20), b''): h.update(chunk)
            ok = h.hexdigest() == m['sha256']; msg = ' sha256 ' + ('ok' if ok else 'MISMATCH')
        bad += not ok
        print(f"{'OK ' if ok else 'BAD'} {s/1e9:7.2f} GB  {p}{msg}")
print('All good.' if not bad else f'{bad} problem file(s).'); sys.exit(1 if bad else 0)
PY
