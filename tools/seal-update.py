#!/usr/bin/env python3
"""Seals a tested setup file as an update: writes update.json next to it.
build-update.py <setup.exe> <version> <private-key.pem> <output folder>. The private key is never kept in this repository."""
import base64, hashlib, json, os, shutil, subprocess, sys, tempfile
exe, version, key, out = sys.argv[1:5]
data = open(exe, 'rb').read(); sha = hashlib.sha256(data).hexdigest(); name = 'HomeFilter-Setup.exe'
text = f'HomeFilter update\n{version}\n{len(data)}\n{sha}\n{name}\n'.encode()
with tempfile.TemporaryDirectory() as d:
    note = os.path.join(d, 'note')
    with open(note, 'wb') as f: f.write(text)
    sig = subprocess.check_output(['openssl', 'dgst', '-sha256', '-sign', key, note])
os.makedirs(out, exist_ok=True); shutil.copyfile(exe, os.path.join(out, name))
json.dump({'version': version, 'size': len(data), 'sha256': sha, 'file': name, 'signature': base64.b64encode(sig).decode()}, open(os.path.join(out, 'update.json'), 'w'), indent=1)
print(version, len(data), sha)
