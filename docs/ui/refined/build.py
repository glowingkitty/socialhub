#!/usr/bin/env python3
"""Draw every screen of the refined design: python3 build.py REPO WORKDIR
Needs: Python 3.12, node, pip install segno==1.6.6. The icons are frozen in icons/, so changes in the app don't change the design.
Result: WORKDIR/refined/<board>.dc.html and canvas.json. Then preview.py makes pages for a browser."""
import json, os, shutil, subprocess, sys, hashlib
here = os.path.dirname(os.path.abspath(__file__)); repo, work = map(os.path.abspath, sys.argv[1:3])
for d in ('out/project', 'out2/project', 'prev', 'prev2'): os.makedirs(f'{work}/{d}', exist_ok=True)
env = {**os.environ, 'DS_HERE': here, 'DS_REPO': repo, 'DS_WORK': work, 'DS_LUCIDE': here + '/icons/lucide', 'DS_SIMPLE': here + '/icons/simple'}
for s in ('gen3.py', 'canvas2.py'): subprocess.run([sys.executable, f'{here}/{s}'], cwd=work, env=env, check=True)
c = json.load(open(f'{work}/out2/project/canvas.json')); out = f'{work}/refined'; shutil.rmtree(out, ignore_errors=True); os.makedirs(out)
h = hashlib.sha256()
for k in sorted(c['boards']): shutil.copy(f'{work}/out2/project/{k}', out); h.update(k.encode() + open(f'{out}/{k}', 'rb').read())
shutil.copy(f'{work}/out2/project/canvas.json', out); print(len(c['boards']), 'boards', h.hexdigest())
