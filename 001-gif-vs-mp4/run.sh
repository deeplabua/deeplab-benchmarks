#!/bin/bash
# GIF vs WebP vs MP4 (H.264, HEVC, AV1): the same 10 s of a Mac screen recording in every format,
# file size and SSIM against the source as you would watch it: 30 fps, full size (1.0 = identical).
# A 15 fps GIF shows each frame twice, so the frames it dropped count against it; that is the point.
#
#   ./run.sh                      the two clips from the video (clips/*.mkv, lossless, 1728 px, 30 fps)
#   ./run.sh my-recording.mov     your own: 10 s from the start, scaled to 1728 px wide, 30 fps
#
# Needs: ffmpeg with libx264, libx265, libsvtav1; img2webp (brew install webp); python3 with Pillow
# (ffmpeg can't decode animated WebP, so Pillow unpacks it for the SSIM pass).
# Writes out/<clip>/* and results.tsv.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
TSV=results.tsv
printf "clip\tformat\tsettings\tbytes\tssim\n" > "$TSV"

ssim() {  # ref, file → SSIM against the 30 fps source, each format scaled back to the source size
  local ref=$1 f=$2 in=(-i "$2")
  if [[ $f == *.webp ]]; then
    local fr; fr=$(mktemp -d)
    python3 -c 'import sys; from PIL import Image, ImageSequence as S
[f.convert("RGB").save(f"{sys.argv[2]}/{i:04d}.png") for i, f in enumerate(S.Iterator(Image.open(sys.argv[1])))]' "$f" "$fr"
    in=(-framerate 15 -i "$fr/%04d.png")  # WebP frames are 67 ms each
  fi
  ffmpeg -nostats -i "$ref" "${in[@]}" -lavfi \
    "[0:v]format=yuv444p[r];[1:v]fps=30,format=yuv444p[d];[d][r]scale2ref=flags=lanczos[d2][r2];[d2][r2]ssim" \
    -f null - 2>&1 | grep -o "All:[0-9.]*" | tail -1 | cut -d: -f2
  [[ $f == *.webp ]] && rm -rf "$fr"
  return 0
}

clip() {  # name, source
  local name=$1 d="out/$1" src="out/$1/source.mkv"
  mkdir -p "$d"
  ffmpeg -v error -y -t 10 -i "$2" -vf "scale=1728:-2:flags=lanczos,fps=30" -c:v libx264 -crf 0 -preset veryfast \
    -pix_fmt yuv444p -an "$src"
  row() { printf "%s\t%s\t%s\t%s\t%s\n" "$name" "$1" "$2" "$(wc -c < "$3" | tr -d ' ')" "$(ssim "$src" "$3")" >> "$TSV"; }

  # GIF as most tools make it: 15 fps, full width, one palette for the clip.
  ffmpeg -v error -y -i "$src" -vf "fps=15,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5" "$d/gif-15fps.gif"
  row GIF "15 fps, 1728 px" "$d/gif-15fps.gif"
  # A "small" GIF: 10 fps, 960 px.
  ffmpeg -v error -y -i "$src" -vf "fps=10,scale=960:-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5" "$d/gif-10fps-960.gif"
  row GIF "10 fps, 960 px" "$d/gif-10fps-960.gif"
  # Animated WebP: 15 fps, lossy q75.
  local fr; fr=$(mktemp -d)
  ffmpeg -v error -y -i "$src" -vf fps=15 "$fr/%04d.png"
  img2webp -loop 0 -lossy -q 75 -d 67 "$fr"/*.png -o "$d/webp-15fps.webp" >/dev/null 2>&1
  rm -rf "$fr"
  row WebP "15 fps, 1728 px, q75" "$d/webp-15fps.webp"
  # Video: 30 fps, full width, everyday settings.
  ffmpeg -v error -y -i "$src" -c:v libx264 -crf 23 -preset slow -pix_fmt yuv420p -movflags +faststart "$d/h264.mp4"
  row "MP4 H.264" "30 fps, 1728 px, crf 23" "$d/h264.mp4"
  ffmpeg -v error -y -i "$src" -c:v libx265 -crf 28 -preset slow -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error "$d/hevc.mp4"
  row "MP4 HEVC" "30 fps, 1728 px, crf 28" "$d/hevc.mp4"
  ffmpeg -v error -y -i "$src" -c:v libsvtav1 -crf 35 -preset 6 -pix_fmt yuv420p "$d/av1.mp4"
  row "MP4 AV1" "30 fps, 1728 px, crf 35" "$d/av1.mp4"
}

if [ $# -gt 0 ]; then
  clip "$(basename "${1%.*}")" "$1"
else
  clip scroll clips/scroll.mkv
  clip text clips/text.mkv
fi
column -t -s $'\t' "$TSV"
