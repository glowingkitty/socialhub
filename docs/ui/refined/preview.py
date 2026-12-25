#!/usr/bin/env python3
"""Turn a design board (<name>.dc.html) into a plain page that any browser can open and photograph.
usage: python3 preview.py OUTDIR FONTDIR [name ...]   FONTDIR: frontend/node_modules/@fontsource/lexend-deca/files
Tap, swipe and scroll work in the page, so motion can be checked too. The size is in the board's JSON ("width", "height")."""
import glob, os, re, sys
here = os.path.dirname(os.path.abspath(__file__)); out, fonts = sys.argv[1], os.path.abspath(sys.argv[2])
os.makedirs(out, exist_ok=True)
for f in ([f'{here}/{n}.dc.html' for n in sys.argv[3:]] or sorted(glob.glob(here + '/*.dc.html'))):
    h = open(f).read(); n = os.path.basename(f)[:-8]
    st = re.sub('<link[^>]*>', '', re.search(r'<helmet>(.*?)</helmet>', h, re.S)[1]); b = re.search(r'</helmet>(.*)</x-dc>', h, re.S)[1]
    js = re.search(r'data-dc-script[^>]*>(.*?)</script>', h, re.S)[1]
    ev = re.sub(r'\bon(Click|PointerDown|PointerMove|PointerUp|PointerCancel|Wheel|Scroll)="\{\{(\w+)\}\}"', r'data-e-\1="\2"', b)
    ev = re.sub(r'(?<=>)([^<>]*)\{\{(\w+)\}\}', r'\1<tt data-t="{{\2}}" style="font:inherit"></tt>', ev)
    ev = re.sub(r'href="(\w+)\.dc\.html"', r'href="\1.html"', ev)
    fc = ''.join(f"@font-face{{font-family:Lexend;font-weight:{w};src:url(file://{fonts}/lexend-deca-latin-{w}-normal.woff2)}}" for w in (400, 500, 600))
    open(f'{out}/{n}.html', 'w').write('<!doctype html><meta charset=utf-8><style>' + fc + '</style>' + st + '<div id=r></div><script>class DCLogic{constructor(p){this.props=p}setState(s){Object.assign(this.state,s);up()}}\n' + js + '\nconst T=' + repr(ev).replace('</script', '<\\/script') + ''';
let c=new Component({}),V;const r=document.getElementById('r');r.innerHTML=T;const N=[];
for(const e of r.querySelectorAll('*'))for(const a of [...e.attributes]){if(a.value.includes('{{'))N.push([e,a.name,a.value]);const m=/^data-e-(.*)$/.exec(a.name);if(m)e.addEventListener(m[1],x=>V[a.value](x))}
function up(){V=c.renderVals();for(const [e,n,v] of N){const x=v.replace(/\\{\\{(\\w+)\\}\\}/g,(_,k)=>V[k]);e.setAttribute(n,x);if(n==='data-t')e.textContent=x}}up();</script>''')
