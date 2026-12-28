#!/bin/bash
set -e
cd "$(dirname "$0")/.."
root=/tmp/petal-tour
work=build/demo
out=docs/petalfile-demo.mp4
rm -rf "$work"
mkdir -p "$work" docs

bash scripts/demo_folder.sh "$work/fresh" > /dev/null
(cd "$work/fresh" && ls -1) > "$work/before.txt"

if [ "${1:-}" != "--reuse" ]; then
  rm -rf /tmp/petal-snap
  bash scripts/demo_folder.sh "$root" > /dev/null
  defaults write xyz.youval.petalfile root "$root"
  defaults write xyz.youval.petalfile NSAppSleepDisabled -bool YES
  open -g -n build/Petalfile.app --args --tour --record
  sleep 5
  while pgrep -x Petalfile > /dev/null; do sleep 2; done
fi

(cd "$root" && find . -type f ! -name ".*" | sed 's|^\./||' | sort | awk -F/ '{
  dir = ""; for (i = 1; i < NF; i++) dir = dir $i "/"
  if (dir != last) { print dir; last = dir }
  print (dir == "" ? "" : "  ") $NF
}') > "$work/after.txt"

swift scripts/demo_cards.swift "$PWD/$work" 1292 "$work/before.txt" "$work/after.txt"

enc=(-c:v libx264 -crf 20 -pix_fmt yuv420p -r 30)
ffmpeg -loglevel error -y -framerate 6 -i /tmp/petal-snap/frames/%05d.png -t 48 \
  -vf "crop=1424:1304:376:0,scale=1280:1172,pad=1280:1292:0:0:color=0x17171a,fps=30" "${enc[@]}" "$work/app48.mp4"
ffmpeg -loglevel error -y -loop 1 -t 6 -i /tmp/petal-snap/step8-0.png \
  -vf "crop=1800:1290:0:14,scale=1310:-2,crop=1280:ih:15:0,pad=1280:1292:0:(1172-ih)/2:color=0x17171a,fps=30" "${enc[@]}" "$work/cmdk.mp4"
printf "file 'app48.mp4'\nfile 'cmdk.mp4'\n" > "$work/app.txt"
ffmpeg -loglevel error -y -f concat -safe 0 -i "$work/app.txt" "${enc[@]}" "$work/app.mp4"

inputs=()
chain="[0:v]"
for i in 0 1 2 3 4 5 6 7 8; do
  inputs+=(-i "$work/cap$i.png")
  s=$((i * 6)); e=$((i * 6 + 6)); n=$((i + 1))
  if [ "$i" -lt 8 ]; then
    chain+="[${n}:v]overlay=0:1172:enable='between(t,${s},${e})'[v${n}];[v${n}]"
  else
    chain+="[${n}:v]overlay=0:1172:enable='between(t,${s},${e})'[vout]"
  fi
done
ffmpeg -loglevel error -y -i "$work/app.mp4" "${inputs[@]}" -filter_complex "$chain" -map "[vout]" "${enc[@]}" "$work/captioned.mp4"

for card in title:3 before:4 after:5 end:3; do
  name=${card%%:*}; secs=${card##*:}
  ffmpeg -loglevel error -y -loop 1 -t "$secs" -i "$work/$name.png" -vf "fps=30" "${enc[@]}" "$work/$name.mp4"
done
printf "file 'title.mp4'\nfile 'before.mp4'\nfile 'captioned.mp4'\nfile 'after.mp4'\nfile 'end.mp4'\n" > "$work/parts.txt"
ffmpeg -loglevel error -y -f concat -safe 0 -i "$work/parts.txt" -c copy "$out"
ffmpeg -loglevel error -y -ss 11 -i "$out" -frames:v 1 -vf scale=1280:-2 docs/screenshot.png
echo "$out"
