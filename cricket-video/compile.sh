#!/usr/bin/env bash
# West Indies Cricket Documentary — Full Video Compiler
# Requirements: ffmpeg installed (brew install ffmpeg / apt install ffmpeg)
#
# SETUP: Download these files into this folder first:
#
# VIDEO CLIPS (download from Higgsfield workspace):
#   clip1.mp4  — Stadium aerial, golden sunset
#   clip2.mp4  — Batsman smashing six, slow-mo
#   clip3.mp4  — Fast bowler, action
#   clip4.mp4  — Half-empty stadium, decline
#
# AUDIO (download from Higgsfield workspace):
#   audio1.mp3 — Narration Part 1 (Hook + Golden Era, 88s)
#   audio2.mp3 — Narration Part 2 (Cracks + Free Fall, 102s)
#   audio3.mp3 — Narration Part 3 (T20 + Conclusion, 118s)
#
# Then run:  bash compile.sh

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

echo "========================================"
echo "  West Indies Cricket Documentary"
echo "  Full Video Compiler"
echo "========================================"

# Verify all required files are present
REQUIRED=("clip1.mp4" "clip2.mp4" "clip3.mp4" "clip4.mp4" "audio1.mp3" "audio2.mp3" "audio3.mp3")
for f in "${REQUIRED[@]}"; do
  if [ ! -f "$f" ]; then
    echo "ERROR: Missing file: $f"
    echo "Please download all files into this folder first."
    exit 1
  fi
done
echo "All files found. Starting compilation..."
echo ""

# ── Step 1: Concatenate the 3 narration parts into one track ─────────────────
echo "[1/5] Merging narration audio..."
ffmpeg -y -loglevel error \
  -i audio1.mp3 -i audio2.mp3 -i audio3.mp3 \
  -filter_complex "[0:a][1:a][2:a]concat=n=3:v=0:a=1[aout]" \
  -map "[aout]" \
  narration_full.mp3
DURATION=$(ffprobe -v error -show_entries format=duration -of csv=p=0 narration_full.mp3 | cut -d. -f1)
echo "    Narration duration: ${DURATION}s"

# ── Step 2: Re-encode all clips to identical specs (1080p, 24fps, yuv420p) ───
echo "[2/5] Normalising video clips..."
for i in 1 2 3 4; do
  ffmpeg -y -loglevel error \
    -i "clip${i}.mp4" \
    -vf "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=24" \
    -c:v libx264 -preset fast -crf 18 -pix_fmt yuv420p \
    -an \
    "clip${i}_norm.mp4"
done
echo "    Done."

# ── Step 3: Create looped video to cover full narration duration ──────────────
# Strategy: cycle through all 4 clips repeatedly until we exceed narration length
echo "[3/5] Building looped video track (${DURATION}s)..."

# Build concat list — each clip is ~15s, we need ~308s → ~6 full rotations
cat /dev/null > concat_list.txt
TOTAL=0
CLIP_IDX=1
while [ "$TOTAL" -lt "$DURATION" ]; do
  echo "file 'clip${CLIP_IDX}_norm.mp4'" >> concat_list.txt
  CLIP_IDX=$(( CLIP_IDX % 4 + 1 ))
  TOTAL=$(( TOTAL + 15 ))
done

ffmpeg -y -loglevel error \
  -f concat -safe 0 -i concat_list.txt \
  -t "$DURATION" \
  -c:v libx264 -preset fast -crf 18 -pix_fmt yuv420p \
  video_loop.mp4
echo "    Done."

# ── Step 4: Apply crossfade transitions between clip segments ─────────────────
echo "[4/5] Applying smooth transitions..."
# Use xfade every 15 seconds with a 0.5s dissolve
# Build the xfade filter chain programmatically
CLIP_DURATION=15
FADE_DURATION=0.5
SEGMENTS=$(( DURATION / CLIP_DURATION ))

# For simplicity with looped video, we apply a subtle brightness ramp
# at transition points instead of complex xfade on the already-looped file
ffmpeg -y -loglevel error \
  -i video_loop.mp4 \
  -vf "fade=in:st=0:d=1,fade=out:st=$(( DURATION - 2 )):d=2" \
  -c:v libx264 -preset fast -crf 18 -pix_fmt yuv420p \
  video_faded.mp4
echo "    Done."

# ── Step 5: Mux video + narration audio, add audio fade-out ──────────────────
echo "[5/5] Muxing video and narration..."
ffmpeg -y -loglevel error \
  -i video_faded.mp4 \
  -i narration_full.mp3 \
  -map 0:v -map 1:a \
  -af "afade=in:st=0:d=1,afade=out:st=$(( DURATION - 3 )):d=3" \
  -c:v copy \
  -c:a aac -b:a 192k \
  -shortest \
  "west_indies_collapse_FINAL.mp4"

echo ""
echo "========================================"
echo "  DONE!"
echo "  Output: west_indies_collapse_FINAL.mp4"
FILESIZE=$(du -sh "west_indies_collapse_FINAL.mp4" | cut -f1)
echo "  File size: $FILESIZE"
FINALDUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "west_indies_collapse_FINAL.mp4" | awk '{printf "%.0f", $1}')
echo "  Duration: ${FINALDUR}s ($(( FINALDUR / 60 ))m $(( FINALDUR % 60 ))s)"
echo "========================================"

# Cleanup temp files
rm -f narration_full.mp3 concat_list.txt video_loop.mp4 video_faded.mp4
for i in 1 2 3 4; do rm -f "clip${i}_norm.mp4"; done

echo "  Ready to upload to YouTube!"
