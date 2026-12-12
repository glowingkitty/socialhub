#!/usr/bin/env bash
# Generates the synthetic sticker fixtures used by tests (docs/specs/stickers.md "Tests").
# Everything is drawn by this script (ffmpeg test patterns and a hand-written Lottie file):
# no third-party stickers. Output: frontend/tests/fixtures/stickers/ (also used by the Rust
# server tests). The video is generated when needed and stays out of Git.
set -euo pipefail
cd "$(dirname "$0")/../.."
out=frontend/tests/fixtures/stickers
mkdir -p "$out"
ff() { ffmpeg -hide_banner -loglevel error -y "$@"; }

# A filled disc with alpha, colour from the hue argument, radius pulsing with time.
disc() { # $1 = r,g,b  $2 = radius expression
  echo "format=rgba,geq=r='$(cut -d, -f1 <<<"$1")':g='$(cut -d, -f2 <<<"$1")':b='$(cut -d, -f3 <<<"$1")':a='if(lte(hypot(X-W/2,Y-H/2),$2),255,0)'"
}

# Video sticker: WEBM VP9 with alpha, 512 px, 2 s at 30 fps, no audio, the disc pulsing.
ff -f lavfi -i "color=c=black@0:s=512x512:r=30:d=2,$(disc 230,120,40 '120+80*sin(2*PI*T)')" \
  -c:v libvpx-vp9 -pix_fmt yuva420p -auto-alt-ref 0 -b:v 200k -an "$out/video.webm"
[[ "${1:-}" != --video-only ]] || exit 0

# Static WebP (Telegram's static sticker format): 512 px, transparent outside the disc.
ff -f lavfi -i "color=c=black@0:s=512x512:d=1,$(disc 40,170,120 200)" -frames:v 1 -c:v libwebp -lossless 1 "$out/static.webp"
# Its 128 px thumbnail.
ff -i "$out/static.webp" -vf scale=128:128 -c:v libwebp "$out/static-thumb.webp"
ff -f lavfi -i "color=c=black@0:s=128x128:d=1,$(disc 230,120,40 50)" -frames:v 1 -c:v libwebp "$out/video-thumb.webp"

# Animated TGS: gzipped Lottie JSON (512 px, 60 frames at 30 fps), a purple disc scaling.
cat > "$out/animated.json" <<'JSON'
{"v":"5.5.2","fr":30,"ip":0,"op":60,"w":512,"h":512,"nm":"fixture","ddd":0,"assets":[],"tgs":1,
 "layers":[{"ddd":0,"ind":1,"ty":4,"nm":"disc","sr":1,"ip":0,"op":60,"st":0,"bm":0,
  "ks":{"o":{"a":0,"k":100},"r":{"a":0,"k":0},"p":{"a":0,"k":[256,256,0]},"a":{"a":0,"k":[0,0,0]},
   "s":{"a":1,"k":[{"t":0,"s":[60,60,100],"i":{"x":[0.5],"y":[1]},"o":{"x":[0.5],"y":[0]}},
                   {"t":30,"s":[100,100,100],"i":{"x":[0.5],"y":[1]},"o":{"x":[0.5],"y":[0]}},
                   {"t":60,"s":[60,60,100]}]}},
  "shapes":[{"ty":"gr","nm":"g","it":[
    {"ty":"el","nm":"e","d":1,"p":{"a":0,"k":[0,0]},"s":{"a":0,"k":[400,400]}},
    {"ty":"fl","nm":"f","c":{"a":0,"k":[0.55,0.3,0.9,1]},"o":{"a":0,"k":100},"r":1},
    {"ty":"tr","p":{"a":0,"k":[0,0]},"a":{"a":0,"k":[0,0]},"s":{"a":0,"k":[100,100]},"r":{"a":0,"k":0},"o":{"a":0,"k":100}}]}]}]}
JSON
gzip -9 -n -c "$out/animated.json" > "$out/animated.tgs"
rm "$out/animated.json"
ff -f lavfi -i "color=c=black@0:s=128x128:d=1,$(disc 140,76,230 50)" -frames:v 1 -c:v libwebp "$out/animated-thumb.webp"

# Inputs for "create a pack from images": a transparent PNG cut-out (not square), a photo-like
# JPEG and a small animated GIF.
ff -f lavfi -i "color=c=black@0:s=600x400:d=1,format=rgba,geq=r='250':g='200':b='60':a='if(lte(hypot((X-300)/1.4,Y-200),170),255,0)'" -frames:v 1 "$out/cutout.png"
ff -f lavfi -i "gradients=s=800x600:c0=0x3355aa:c1=0xffcc66:d=1" -frames:v 1 -q:v 4 "$out/photo.jpg"
ff -f lavfi -i "color=c=white:s=160x160:r=6:d=1,$(disc 30,140,220 '35+25*sin(2*PI*T)')" -loop 0 "$out/animated.gif"
ls -la "$out"
