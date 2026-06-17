#!/usr/bin/env bash
#
# patch-firmware.sh — turn a STOCK StoreJet Cloud firmware image into a patched
# image that adds an SMB Time Machine share.
#
# The unpack/repack runs inside a Debian container AS ROOT so that Linux file
# ownership, setuid bits and xattrs are preserved. Do NOT attempt this on macOS
# (or as a non-root user) directly — you will silently corrupt the rootfs.
#
# Usage:
#   ./scripts/patch-firmware.sh <stock-install.img> [output.img]
#
# Env:
#   NEWVER=3.9.5       version written into config.txt (MUST be > the version
#                      currently installed on the NAS, or the web UI rejects it)
#   PART_LIMIT=...     rootfs ('/') mtd partition size in bytes. Default is the
#                      210N/110N value (160 MiB = 167772160). Verify on your
#                      device with: cat /proc/mtd   (the line named "/")
#   RECOVERY=1         build a pristine recovery image instead (no TM wrapper),
#                      just version-bumped + re-tarred for re-flashing.
#
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
STOCK="${1:?usage: patch-firmware.sh <stock-install.img> [output.img]}"
OUT="${2:-install_TM.img}"
NEWVER="${NEWVER:-3.9.5}"
PART_LIMIT="${PART_LIMIT:-167772160}"
RECOVERY="${RECOVERY:-0}"

command -v docker >/dev/null || { echo "ERROR: docker is required"; exit 1; }

STOCK_ABS="$(cd "$(dirname "$STOCK")" && pwd)/$(basename "$STOCK")"
[ -f "$STOCK_ABS" ] || { echo "ERROR: stock image not found: $STOCK_ABS"; exit 1; }
OUTDIR="$(pwd)"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
cp "$STOCK_ABS" "$WORK/stock.img"
cp "$HERE/smbd-wrapper.sh" "$WORK/smbd-wrapper.sh"

docker run --rm \
  -e NEWVER="$NEWVER" -e PART_LIMIT="$PART_LIMIT" -e OUT="$OUT" -e RECOVERY="$RECOVERY" \
  -v "$WORK":/work -v "$OUTDIR":/out debian:bookworm bash -c '
set -e
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq && apt-get install -y -qq squashfs-tools xz-utils >/dev/null
cd /work

# Preserve the exact member order of the stock tar (firmware-version agnostic).
# tar ignores the trailing RtSSL signature, so this is safe on a signed image.
tar -tf stock.img > order.txt
rm -rf ex && mkdir ex && tar -xf stock.img -C ex

if [ "$RECOVERY" != "1" ]; then
  echo ">> Unpacking rootfs squashfs as root (preserving metadata) ..."
  tar -xf stock.img -O omv/squashfs1.img > orig_squashfs.img
  rm -rf rootfs && unsquashfs -d rootfs orig_squashfs.img >/dev/null
  echo "   inodes: $(find rootfs | wc -l)"

  echo ">> Wrapping /usr/sbin/smbd with the Time Machine wrapper ..."
  mv rootfs/usr/sbin/smbd rootfs/usr/sbin/smbd.real
  cp smbd-wrapper.sh rootfs/usr/sbin/smbd
  chown 0:0 rootfs/usr/sbin/smbd rootfs/usr/sbin/smbd.real
  chmod 0755 rootfs/usr/sbin/smbd

  echo ">> Rebuilding squashfs (plain xz, 128K block — MUST match stock, no bcj) ..."
  mksquashfs rootfs squashfs1.img.new -comp xz -b 131072 -noappend -no-progress >/dev/null
  SZ=$(stat -c%s squashfs1.img.new)
  echo "   new rootfs: $SZ bytes (partition limit: $PART_LIMIT)"
  if [ "$SZ" -gt "$PART_LIMIT" ]; then
    echo "ERROR: rebuilt rootfs ($SZ) exceeds partition ($PART_LIMIT)."
    echo "       Trim the rootfs or check PART_LIMIT for your model."
    exit 1
  fi
  cp -f squashfs1.img.new ex/omv/squashfs1.img
fi

echo ">> Bumping config.txt version to $NEWVER (upload version gate) ..."
sed -i "s/^version=\"[^\"]*\"/version=\"$NEWVER\"/" ex/config.txt
grep "^version" ex/config.txt

echo ">> Re-taring (GNU format, root owner, original member order) ..."
cd ex
tar --format=gnu --owner=0 --group=0 --numeric-owner --no-recursion -T /work/order.txt -cf "/out/$OUT"
echo ">> Wrote /out/$OUT ($(stat -c%s "/out/$OUT") bytes, UNSIGNED)"
'

echo
if [ "$RECOVERY" = "1" ]; then
  echo "UNSIGNED recovery image: $OUT"
else
  echo "UNSIGNED patched image:  $OUT"
fi
echo "Next: sign it on the device with RtSSL, then flash. See docs/sign-and-flash.md"
