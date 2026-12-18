#!/usr/bin/env bash
# Patch a Redmi 9 (lancelot) boot image with Magisk v24.3 using the official
# Magisk boot_patch.sh flow.
#
# Usage:
#   ./scripts/patch-boot.sh <boot_backup.img> <Magisk-v24.3.apk> [output.img]
#
# Requirements:
#   - unzip
#   - docker (able to run linux/amd64 containers, e.g. Docker Desktop / OrbStack)
#   - the original boot backup and the official Magisk v24.3 APK
#
# The Magisk APK only ships Android ELF binaries, so magiskboot / magiskinit are
# run inside a Linux x86_64 container. The arm64 binaries are embedded into the
# final boot image for the phone.

set -euo pipefail

if [ "$#" -lt 2 ]; then
    echo "Usage: $0 <boot_backup.img> <Magisk-v24.3.apk> [output.img]" >&2
    exit 1
fi

BOOT_IMG="$1"
MAGISK_APK="$2"
OUT_IMG="${3:-magisk_patched_v243.img}"

if [ ! -f "$BOOT_IMG" ]; then
    echo "boot image not found: $BOOT_IMG" >&2
    exit 1
fi
if [ ! -f "$MAGISK_APK" ]; then
    echo "Magisk APK not found: $MAGISK_APK" >&2
    exit 1
fi
if ! command -v docker >/dev/null 2>&1; then
    echo "docker is required to run the Linux magiskboot binaries" >&2
    exit 1
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/redmi9-magisk.XXXXXX")"
cleanup() {
    rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK/apk"
unzip -oq "$MAGISK_APK" -d "$WORK/apk"

# Official Magisk patch scripts
cp "$WORK/apk/assets/boot_patch.sh" "$WORK/boot_patch.sh"
cp "$WORK/apk/assets/util_functions.sh" "$WORK/util_functions.sh"

# arm64 binaries embedded into the phone's ramdisk
cp "$WORK/apk/lib/arm64-v8a/libmagiskinit.so" "$WORK/magiskinit"
cp "$WORK/apk/lib/arm64-v8a/libmagisk64.so" "$WORK/magisk64"
cp "$WORK/apk/lib/arm64-v8a/libbusybox.so" "$WORK/busybox"

# x86_64 magiskboot for the Linux container used on the host
cp "$WORK/apk/lib/x86_64/libmagiskboot.so" "$WORK/magiskboot"

cp "$BOOT_IMG" "$WORK/boot.img"

# Make the work directory writable by the container user
chmod -R u+rwX "$WORK"

docker run --rm --platform linux/amd64 \
    -v "$WORK:/work" -w /work alpine:3.19 \
    sh -c '
        set -e
        chmod +x magiskboot magiskinit magisk64 busybox boot_patch.sh util_functions.sh
        KEEPVERITY=false \
        KEEPFORCEENCRYPT=false \
        PATCHVBMETAFLAG=false \
        RECOVERYMODE=false \
        sh boot_patch.sh boot.img
    '

if [ ! -f "$WORK/new-boot.img" ]; then
    echo "magiskboot did not produce new-boot.img" >&2
    exit 1
fi

cp "$WORK/new-boot.img" "$OUT_IMG"

echo "Output: $OUT_IMG"
shasum -a 256 "$OUT_IMG" 2>/dev/null || sha256sum "$OUT_IMG"
