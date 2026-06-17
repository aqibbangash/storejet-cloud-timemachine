#!/usr/bin/env bash
#
# fetch-firmware.sh — download the STOCK Transcend StoreJet Cloud firmware for
# your model from Transcend's own AWS S3 bucket.
#
# This project does NOT redistribute Transcend firmware. You download the stock
# image yourself, here, directly from the vendor. It is then patched locally.
#
# Usage:
#   MODEL=210N ./scripts/fetch-firmware.sh [output-dir]
#
# MODEL: 210N or 110N (default 210N). Models ending in "10N" use the "_N" image.
#
set -euo pipefail

S3="https://s3-ap-northeast-1.amazonaws.com/fw.storejetcloud.com"
OUT="${1:-firmware}"
MODEL="${MODEL:-210N}"

mkdir -p "$OUT"

echo ">> Fetching configuration.xml from Transcend S3 ..."
curl -fsSL "$S3/configuration.xml" -o "$OUT/configuration.xml"

VER=$(grep -oE '<version>[^<]+' "$OUT/configuration.xml" | head -1 | sed 's/<version>//')
VERDOTS=$(grep -oE '<version_dots>[^<]+' "$OUT/configuration.xml" | head -1 | sed 's/<version_dots>//')
DATE=$(grep -oE '<releaseDate>[^<]+' "$OUT/configuration.xml" | head -1 | sed 's/<releaseDate>//')
echo "   Latest firmware: ${VERDOTS:-?}  (major ${VER:-?}, released ${DATE:-?})"

# Models ending in 10N (110N / 210N) take the "_N" suffix; older 110/210 do not.
case "$MODEL" in
  *10N) SUFFIX="_N" ;;
  *)    SUFFIX=""   ;;
esac
IMG="install_v${VER}${SUFFIX}.img"

echo ">> Downloading $IMG for model $MODEL ..."
curl -fL "$S3/$IMG" -o "$OUT/$IMG"

echo ">> Saved:"
ls -l "$OUT/$IMG"
echo
echo "Next: ./scripts/patch-firmware.sh $OUT/$IMG install_TM.img"
