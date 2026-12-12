#!/bin/bash
# GIF vs WebP vs MP4 (H.264, HEVC, AV1): the same 10 s of a Mac screen recording in every format,
# file size and SSIM against the source as you would watch it: 30 fps, full size (1.0 = identical).
# A 15 fps GIF shows each frame twice, so the frames it dropped count against it; that is the point.
#
#   ./run.sh                      the two clips from the video (clips/*.mkv, lossless, 1728 px, 30 fps)
#   ./run.sh my-recording.mov     your own: 10 s from the start, scaled to 1728 px wide, 30 fps
#
# Needs: ffmpeg with libx264, libx265, libsvtav1; img2webp (brew install webp); python3 with Pillow,
# or uv, which fetches Pillow by itself (ffmpeg can't decode animated WebP, so Pillow unpacks it for the SSIM pass).
# Writes out/<clip>/* and results.tsv.
set -euo pipefail
cd "$(dirname "$0")"
export SVT_LOG=1  # errors only

# Check everything first: a missing tool must not leave a half-filled results.tsv.
if [ -t 2 ] && [ -z "${NO_COLOR:-}" ]; then  # errors go to stderr, so they have their own colours
  eRED=$'\033[1;31m' eCMD=$'\033[1;32m' eURL=$'\033[4;36m' eB=$'\033[1m' eR=$'\033[0m'
else eRED='' eCMD='' eURL='' eB='' eR=''; fi
die() { echo "${eRED}run.sh:${eR} $*" >&2; exit 1; }
install_hint() {  # the install command for this system
  if [ "$(uname)" = Darwin ]; then
    command -v brew >/dev/null || echo "  Homebrew first: ${eURL}https://brew.sh${eR}"
    echo "  ${eCMD}brew install ffmpeg webp uv${eR}"
  elif command -v apt-get >/dev/null; then echo "  ${eCMD}sudo apt install ffmpeg webp python3-pil${eR}"
  elif command -v pacman >/dev/null; then echo "  ${eCMD}sudo pacman -S ffmpeg libwebp-utils python-pillow${eR}"
  elif command -v dnf >/dev/null; then
    echo "  ${eCMD}sudo dnf install libwebp-tools python3-pillow${eR}"
    echo "  then the full ffmpeg, from RPM Fusion: ${eURL}https://rpmfusion.org/Configuration${eR}"
    echo "  ${eCMD}sudo dnf install ffmpeg --allowerasing${eR}"
  else echo "  ffmpeg, the WebP tools (img2webp) and python3 with Pillow, from your package manager"; fi
}
need=()
command -v ffmpeg >/dev/null || need+=(ffmpeg)
command -v img2webp >/dev/null || need+=(img2webp)
if python3 -c 'import PIL' 2>/dev/null; then PY=(python3)
else PY=(uv run --no-project --quiet --with pillow python3); command -v uv >/dev/null || need+=("Pillow (or uv)"); fi
if [ ${#need[@]} -gt 0 ]; then
  missing=$(printf ', %s' "${need[@]}")
  die "missing ${eB}${missing:2}${eR}"$'\n\n'"To install everything:"$'\n'"$(install_hint)"
fi
encoders=$(ffmpeg -hide_banner -encoders 2>/dev/null)
for e in libx264 libx265 libsvtav1; do
  [[ $encoders == *" $e "* ]] || die "this ffmpeg has no $e. One that does:"$'\n'"$(install_hint)"
done
"${PY[@]}" -c 'import PIL' || die "could not load Pillow (uv downloads it on the first run: are you online?)"

mkdir -p out
TSV=results.tsv
printf "clip\tformat\tsettings\tbytes\tssim\n" > "$TSV"

# The table, printed row by row as files get ready. Colours and the progress line only in a terminal.
if [ -t 1 ]; then LIVE=1; else LIVE=; fi
if [ -n "$LIVE" ] && [ -z "${NO_COLOR:-}" ]; then
  B=$'\033[1m' DIM=$'\033[2m' RED=$'\033[31m' YEL=$'\033[33m' GRN=$'\033[32m' R=$'\033[0m'
else B='' DIM='' RED='' YEL='' GRN='' R=''; fi
WIDTH=24  # of the bar, in characters; a full bar is the first GIF

bar() {  # bytes, bytes of a full bar → a bar with 1/8-character steps, padded to WIDTH
  local parts=("" ▏ ▎ ▍ ▌ ▋ ▊ ▉) n=$(($1 * WIDTH * 8 / $2)) out='' i
  [ "$n" -gt $((WIDTH * 8)) ] && n=$((WIDTH * 8))
  [ "$n" -lt 1 ] && n=1
  for ((i = 0; i < n / 8; i++)); do out+=█; done
  [ $((n % 8)) -gt 0 ] && { out+=${parts[n % 8]}; i=$((i + 1)); }
  for ((; i < WIDTH; i++)); do out+=' '; done
  printf %s "$out"
}

times() { LC_ALL=C awk -v a="$1" -v b="$2" 'BEGIN { r = a / b; printf(r < 9.95 ? "%.1f" : "%.0f", r) }'; }

ssim() {  # ref, file → SSIM against the 30 fps source, each format scaled back to the source size
  local ref=$1 f=$2 in=(-i "$2")
  if [[ $f == *.webp ]]; then
    local fr; fr=$(mktemp -d)
    "${PY[@]}" -c 'import sys; from PIL import Image, ImageSequence as S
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
  local format settings full=0 best=0 best_format
  printf '\n  %s%s%s  %s10 s of screen recording%s\n\n' "$B" "$name" "$R" "$DIM" "$R"
  printf '  %s%-9s  %-23s  %-*s  %8s  %7s  %s%s\n' "$DIM" format settings "$WIDTH" size "" smaller ssim "$R"
  step() {  # format, settings: what is being made now
    format=$1 settings=$2
    [ -z "$LIVE" ] || printf '  %s%-9s  %-23s  working…%s' "$DIM" "$format" "$settings" "$R"
  }
  row() {  # file: measure it, add it to the table and to results.tsv
    local bytes quality color=$GRN mb ratio
    bytes=$(wc -c < "$1" | tr -d ' ')
    quality=$(ssim "$src" "$1")
    [ -z "$LIVE" ] || printf '\r\033[K'
    [ -n "$quality" ] || die "no SSIM for $1"
    printf "%s\t%s\t%s\t%s\t%s\n" "$name" "$format" "$settings" "$bytes" "$quality" >> "$TSV"
    [ "$full" -gt 0 ] || full=$bytes
    if [ "$best" -eq 0 ] || [ "$bytes" -lt "$best" ]; then best=$bytes best_format=$format; fi
    case $format in GIF) color=$RED ;; WebP) color=$YEL ;; esac
    mb=$(LC_ALL=C awk -v b="$bytes" 'BEGIN { printf "%.2f MB", b / 1e6 }')
    ratio=$(times "$full" "$bytes")
    printf '  %-9s  %s%-23s%s  %s%s%s  %s%8s%s  %6s×  %s\n' "$format" "$DIM" "$settings" "$R" \
      "$color" "$(bar "$bytes" "$full")" "$R" "$B" "$mb" "$R" "$ratio" \
      "$(LC_ALL=C awk -v q="$quality" 'BEGIN { printf "%.3f", q }')"
  }

  # GIF as most tools make it: 15 fps, full width, one palette for the clip.
  step GIF "15 fps, 1728 px"
  ffmpeg -v error -y -i "$src" -vf "fps=15,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5" "$d/gif-15fps.gif"
  row "$d/gif-15fps.gif"
  # A "small" GIF: 10 fps, 960 px.
  step GIF "10 fps, 960 px"
  ffmpeg -v error -y -i "$src" -vf "fps=10,scale=960:-2:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5" "$d/gif-10fps-960.gif"
  row "$d/gif-10fps-960.gif"
  # Animated WebP: 15 fps, lossy q75.
  step WebP "15 fps, 1728 px, q75"
  local fr; fr=$(mktemp -d)
  ffmpeg -v error -y -i "$src" -vf fps=15 "$fr/%04d.png"
  img2webp -loop 0 -lossy -q 75 -d 67 "$fr"/*.png -o "$d/webp-15fps.webp" >/dev/null 2>&1
  rm -rf "$fr"
  row "$d/webp-15fps.webp"
  # Video: 30 fps, full width, everyday settings.
  step "MP4 H.264" "30 fps, 1728 px, crf 23"
  ffmpeg -v error -y -i "$src" -c:v libx264 -crf 23 -preset slow -pix_fmt yuv420p -movflags +faststart "$d/h264.mp4"
  row "$d/h264.mp4"
  step "MP4 HEVC" "30 fps, 1728 px, crf 28"
  ffmpeg -v error -y -i "$src" -c:v libx265 -crf 28 -preset slow -pix_fmt yuv420p -tag:v hvc1 -x265-params log-level=error "$d/hevc.mp4"
  row "$d/hevc.mp4"
  step "MP4 AV1" "30 fps, 1728 px, crf 35"
  ffmpeg -v error -y -i "$src" -c:v libsvtav1 -crf 35 -preset 6 -pix_fmt yuv420p "$d/av1.mp4"
  row "$d/av1.mp4"
  printf '\n  %sSmallest: %s%s, %s× smaller than the GIF\n' "$GRN$B" "$best_format" "$R" "$(times "$full" "$best")"
}

if [ $# -gt 0 ]; then
  clip "$(basename "${1%.*}")" "$1"
else
  clip scroll clips/scroll.mkv
  clip text clips/text.mkv
fi
printf '\n  %sSSIM: 1 = identical to the source. Exact bytes: %s%s\n\n' "$DIM" "$TSV" "$R"
