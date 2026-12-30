#!/bin/sh
# record-clip.sh <pid> <out-dir> [seconds]: records only that app's largest window, then writes clip.mov, sheet.png
# (2 fps overview), consecutive.png (8 frames in a row, full size) and motion.txt (per 60 Hz refresh: time and mean
# change from the refresh before; a smooth ride changes on every one, 0s are repeated frames).
set -e
pid=$1; out=$2; secs=${3:-10}; here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$out"
id=$(swift "$here/record-clip-window.swift" "$pid")
[ -n "$id" ] || { echo "no on-screen window for pid $pid" >&2; exit 1; }
screencapture -x -v -V"$secs" -o -l"$id" "$out/clip.mov"
ffmpeg -v error -y -i "$out/clip.mov" -vf "fps=2,scale=640:-1,tile=5x4" -frames:v 1 -update 1 "$out/sheet.png"
# screencapture writes a frame only when the window changed: resampled to 60 Hz, a repeat shows as a 0.
ffmpeg -v error -y -ss $((secs / 2)) -i "$out/clip.mov" -vf "fps=60,scale=845:-1,tile=2x4" -frames:v 1 -update 1 "$out/consecutive.png"
ffmpeg -v error -i "$out/clip.mov" -vf "fps=60,scale=320:-1,format=gray,tblend=all_mode=difference,signalstats,metadata=print:key=lavfi.signalstats.YAVG:file=-" -f null - 2>/dev/null \
  | paste - - | sed -E 's/.*pts_time:([0-9.]+).*YAVG=([0-9.]+).*/\1 \2/' > "$out/motion.txt"
awk '{ n++; if ($2 < 0.05) r++ } END { printf "%d refreshes, %d repeated (%.0f%%)\n", n, r, 100 * r / n }' "$out/motion.txt"
echo "$out"
