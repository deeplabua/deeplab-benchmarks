# 001 · GIF vs MP4: the same 10 seconds, six files

The same 10 s of a Mac screen recording saved as GIF, animated WebP and MP4 (H.264, HEVC, AV1), with everyday
settings. File size, and SSIM against the original as you would watch it: 30 fps, full size (1.0 = identical).

| Clip | Format | Settings | Size | SSIM |
|---|---|---|---:|---:|
| scroll | GIF | 15 fps, 1728 px | 10.3 MB | 0.975 |
| scroll | GIF | 10 fps, 960 px | 3.5 MB | 0.970 |
| scroll | WebP | 15 fps, 1728 px, q75 | 4.6 MB | 0.933 |
| scroll | MP4 H.264 | 30 fps, 1728 px, crf 23 | 1.4 MB | 0.983 |
| scroll | MP4 HEVC | 30 fps, 1728 px, crf 28 | 0.98 MB | 0.982 |
| scroll | MP4 AV1 | 30 fps, 1728 px, crf 35 | 0.83 MB | 0.985 |
| text | GIF | 15 fps, 1728 px | 3.7 MB | 0.989 |
| text | GIF | 10 fps, 960 px | 1.3 MB | 0.980 |
| text | WebP | 15 fps, 1728 px, q75 | 1.1 MB | 0.981 |
| text | MP4 H.264 | 30 fps, 1728 px, crf 23 | 0.40 MB | 0.995 |
| text | MP4 HEVC | 30 fps, 1728 px, crf 28 | 0.26 MB | 0.993 |
| text | MP4 AV1 | 30 fps, 1728 px, crf 35 | 0.42 MB | 0.996 |

MB = 10⁶ bytes. Exact bytes in [`results.tsv`](results.tsv).

## What it shows

- The MP4 is 7× smaller than the GIF (H.264, scroll), and closer to the original.
- The win is mostly smoothness. Compared only on the frames the GIF keeps (15 fps), a GIF frame on the scroll clip
  is slightly closer to the source than an H.264 frame (0.988 vs 0.983). Video wins because it keeps all 30 frames.
- Animated WebP at q75 is smaller than the GIF but the furthest from the original.
- The best codec depends on the picture: AV1 is smallest on the scroll, HEVC on the text clip.

## Run it

```bash
./run.sh                    # the two clips in clips/ (10 s, lossless H.264, 1728×1118, 30 fps)
./run.sh my-recording.mov   # your own: the first 10 s, scaled to 1728 px wide
```

Needs ffmpeg with libx264, libx265 and libsvtav1, `img2webp` (`brew install webp`) and python3 with Pillow (ffmpeg
can't decode animated WebP). Measured on macOS with ffmpeg 8 and SVT-AV1 4.2; other encoder versions give slightly
different bytes.

The clips: a scroll through deeplab.tools and selecting text on its blog, recorded on a Mac with DeepSnap.
