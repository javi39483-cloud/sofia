#!/usr/bin/env bash
# Space-proof: live-build refuses to build from a directory containing
# spaces ("E: Cannot build live image from a directory containing spaces").
# When this script's directory has a space (e.g. the Windows path
# /mnt/c/Users/Compras Publicas/genesis/build), copy the whole tree --
# including config/ (package-lists, includes.chroot, ... added by later
# tasks) -- to a space-free work dir, build there, and copy the ISO back.
# Usage: run as root/sudo in WSL Debian. Typical invocation from the
# spaced Windows path:
#   wsl -d Debian -u root -- bash -lc "cd '/mnt/c/Users/Compras Publicas/genesis/build' && ./build-iso.sh 2>&1 | tee build.log"
# build.log is produced by the caller's redirection/tee, not by this script.
set -euo pipefail
cd "$(dirname "$0")"
ORIG="$PWD"

build_here() {
  # Remove stale images first so a failed build cannot mask itself with
  # a leftover ISO from a previous successful build.
  rm -f genesis.iso binary.iso live-image-*.hybrid.iso
  sudo lb clean || echo "W: lb clean failed; build may reuse stale stages" >&2
  ./auto/config "$@"
  sudo lb build
  if [ -f binary.iso ]; then
    cp binary.iso .genesis.iso.tmp && mv -f .genesis.iso.tmp genesis.iso
  else
    # live-build >= 20250505 names the image live-image-<arch>.hybrid.iso
    set -- live-image-*.hybrid.iso
    if [ ! -f "$1" ]; then
      echo "E: neither binary.iso nor live-image-*.hybrid.iso was produced" >&2
      ls -la >&2
      exit 1
    fi
    cp "$1" .genesis.iso.tmp && mv -f .genesis.iso.tmp genesis.iso
  fi
}

if [[ "$ORIG" == *" "* ]] || [[ "${GENESIS_BUILD_IN_EXT4:-0}" == "1" ]]; then
  # A failed rebuild must leave NO genesis.iso in ORIG (no stale masking).
  rm -f "$ORIG/genesis.iso"
  rm -f "$ORIG/binary.iso" "$ORIG"/live-image-*.hybrid.iso
  # Default base is $HOME (ext4 rootfs), not /tmp: in WSL Debian /tmp is a
  # size-capped tmpfs mounted nodev, so debootstrap cannot create device
  # nodes there and the build fails in chroot apt. TMPDIR is still honored
  # when the caller points it at a device-capable filesystem.
  # GENESIS_BUILD_IN_EXT4=1 forces this path even without spaces (e.g. when
  # ORIG is on drvfs under /mnt/e): drvfs (9p) cannot create device nodes or
  # preserve ownership, so debootstrap's tar extraction fails there.
  WORK="$(mktemp -d "${TMPDIR:-$HOME}/genesis-build.XXXXXX")"
  echo "P: building in ext4 work dir $WORK (ORIG=$ORIG)"
  # Copy the tree with tar excludes: plain `cp -a` aborts on drvfs phantom
  # dirents (files just rm'ed above, e.g. genesis.iso, stat-fail mid-copy).
  # ISO images and stale generated trees are outputs, never build inputs.
  tar --exclude='./genesis*.iso' --exclude='./.genesis.iso.*' --exclude='./binary.iso' \
      --exclude='./live-image-*.hybrid.iso' --exclude='./chroot' --exclude='./binary' \
      --exclude='./cache' --exclude='./local' --exclude='./.build' \
      --exclude='./build-qualityfix.log' --ignore-failed-read --warning=no-file-changed \
      -cf - . | (cd "$WORK" && tar -xpf -)
  # ISOs are build outputs only: never copy stale images into WORK
  # (GENESIS_BUILD_IN_EXT4 path runs on drvfs-copied trees).
  rm -f "$WORK"/genesis*.iso "$WORK"/.genesis.iso.new "$WORK"/.genesis.iso.tmp
  # Remove generated artifacts from the copy (never the config/ tree).
  rm -rf "$WORK/.build" "$WORK/local" "$WORK/binary" "$WORK/chroot" "$WORK/cache"
  rm -f "$WORK/binary.iso" "$WORK/genesis.iso" "$WORK"/live-image-*.hybrid.iso "$WORK/build.log" "$WORK/qemu-boot.log" "$WORK"/live-image-*.contents "$WORK"/live-image-*.files "$WORK"/live-image-*.packages "$WORK/chroot.files" "$WORK"/chroot.packages.* "$WORK/binary.modified_timestamps"
  cd "$WORK"
  build_here "$@"
  # Publish: copy to a unique temp name on ORIG, then rename into place.
  # On drvfs (9p) the rename can fail with a phantom-dirent error
  # ("cannot create regular file ... No such file or directory"); if so,
  # print the Windows-side rename procedure instead of dying silently.
  # Keep cwd in $WORK until the binary.iso copy-back below is done.
  cp -a genesis.iso "$ORIG/.genesis.iso.new"
  if ! mv -f "$ORIG/.genesis.iso.new" "$ORIG/genesis.iso"; then
    ORIG_WIN="$(printf '%s' "$ORIG" | sed -e 's|^/mnt/c/|C:\\|' -e 's|^/mnt/d/|D:\\|' -e 's|^/mnt/e/|E:\\|' -e 's|/|\\|g')"
    echo "E: mv failed publishing $ORIG/genesis.iso (drvfs phantom dirent?)" >&2
    echo "E: the finished ISO is ready at: $ORIG/.genesis.iso.new" >&2
    echo "E: rename it from Windows PowerShell:" >&2
    echo "    Rename-Item -LiteralPath '$ORIG_WIN\\.genesis.iso.new' -NewName 'genesis.iso' -Force" >&2
    echo "E: work dir kept at $WORK for inspection" >&2
    exit 1
  fi
  if [ -f binary.iso ]; then
    cp -a binary.iso "$ORIG/binary.iso"
  fi
  # Remove the ext4 work dir so repeated builds do not accumulate ~5 GB each.
  rm -rf "$WORK"
  ls -lh "$ORIG/genesis.iso"
  sha256sum "$ORIG/genesis.iso"
else
  build_here "$@"
  ls -lh genesis.iso
  sha256sum genesis.iso
fi
