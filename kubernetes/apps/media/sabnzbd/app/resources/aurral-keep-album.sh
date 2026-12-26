#!/bin/sh
# SABnzbd post-processing script for category "aurral".
#
# Aurral grabs a whole Usenet release for one requested track, imports only the requested tracks
# and then deletes the download. This script keeps the full release first: it hardlinks the audio
# files and cover images into /media/music/albums/<job name>/, which Aurral reads as a read-only
# folder. Hardlinks need no extra space while the download exists and keep the files after Aurral
# deletes it (same CephFS mount /media).
#
# SABnzbd 5.2 passes no arguments. It sets SAB_COMPLETE_DIR (final directory), SAB_FINAL_NAME
# (clean job name) and SAB_PP_STATUS (post-processing status, 0 = OK).
# The script always exits 0: a problem here must never fail the download for Aurral.

src=$SAB_COMPLETE_DIR
name=$SAB_FINAL_NAME
status=$SAB_PP_STATUS
dest_root=/media/music/albums

if [ "$status" != 0 ]; then
  echo "Post-processing status $status: nothing kept"
  exit 0
fi
if [ ! -d "$src" ] || [ -z "$name" ]; then
  echo "No job directory: nothing kept"
  exit 0
fi

dest="$dest_root/$name"
kept=0
failed=0
tmp_list=$(mktemp)
find "$src" -type f \( -iname '*.flac' -o -iname '*.mp3' -o -iname '*.m4a' -o -iname '*.alac' \
  -o -iname '*.ogg' -o -iname '*.opus' -o -iname '*.wav' -o -iname '*.aif' -o -iname '*.aiff' \
  -o -iname '*.wv' -o -iname '*.ape' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' \) >"$tmp_list"

while IFS= read -r file; do
  rel=${file#"$src"/}
  target="$dest/$rel"
  if mkdir -p "$(dirname "$target")" && { ln -f "$file" "$target" 2>/dev/null || cp -p "$file" "$target"; }; then
    kept=$((kept + 1))
  else
    failed=$((failed + 1))
  fi
done <"$tmp_list"
rm -f "$tmp_list"

echo "Kept $kept files in $dest ($failed failed)"
exit 0
