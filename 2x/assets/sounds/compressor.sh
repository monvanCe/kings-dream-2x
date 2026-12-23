#!/bin/bash

INPUT_DIR="."
OUTPUT_DIR="./compressed"

echo "==============================="
echo "Select Audio Quality:"
echo
echo "1 = 192 kbps"
echo "2 = 160 kbps (Recommended)"
echo "3 = 128 kbps"
echo "4 = 96  kbps (Small / UI)"
echo
read -p "Enter your choice (1-4): " choice

case $choice in
  1) BITRATE="192k"; OGGQ="6" ;;
  2) BITRATE="160k"; OGGQ="5" ;;
  3) BITRATE="128k"; OGGQ="4" ;;
  4) BITRATE="96k";  OGGQ="3" ;;
  *) echo "Invalid selection"; exit 1 ;;
esac

echo
echo "Converting from $INPUT_DIR ..."
echo

find "$INPUT_DIR" -path "$OUTPUT_DIR" -prune -o -type f \( -name "*.wav" -o -name "*.mp3" \) -print | while IFS= read -r file; do

  rel_path="${file#$INPUT_DIR/}"
  out_dir="$OUTPUT_DIR/$(dirname "$rel_path")"

  mkdir -p "$out_dir"

  ext="${file##*.}"
  filename="${rel_path%.$ext}"

  echo "Processing $rel_path"

  if [ "$ext" != "mp3" ]; then
    ffmpeg -nostdin -y -i "$file" -b:a $BITRATE "$out_dir/$(basename "$filename").mp3"
  fi
  ffmpeg -nostdin -y -i "$file" -c:a libvorbis -q:a $OGGQ "$out_dir/$(basename "$filename").ogg"

done

echo
echo "Done."