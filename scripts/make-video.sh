#!/bin/zsh
# Renders marketing/EdgePad.mp4 (1080p, 60 fps) with ffmpeg, in four parts at the same time.
set -e
cd "${0:A:h}/.."
T=$(mktemp -d)
swiftc -O marketing/video.swift -o $T/video
$T/video audio $T/music.wav &
for part in 0 1 2 3; do
  $T/video frames $((part * 450)) $((part * 450 + 450)) | ffmpeg -y -loglevel error -f rawvideo -pix_fmt bgra -s 1920x1080 -r 60 -i - \
    -vf "scale=out_color_matrix=bt709:out_range=tv,format=yuv420p" -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
    -c:v libx264 -preset medium -crf 17 -threads 2 $T/part$part.mp4 &
  echo "file 'part$part.mp4'" >> $T/parts.txt
done
wait
ffmpeg -y -loglevel error -f concat -i $T/parts.txt -i $T/music.wav -c:v copy -af "volume=7dB,alimiter=limit=0.89" -ar 48000 -c:a aac -b:a 192k -movflags +faststart -shortest marketing/EdgePad.mp4
echo "Built marketing/EdgePad.mp4"
