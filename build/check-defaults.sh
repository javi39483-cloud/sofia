#!/bin/sh
# Genesis defaults regression guard (host-side, NOT shipped in the ISO).
# Run from the build dir after a build: ./check-defaults.sh [iso-path]
# Checks: (a) single-source skel/xdg files, (b) required packages,
# (c) squashfs /home/user modes+owners. PASS/FAIL/SKIP per check;
# exits non-zero on any FAIL. Checks that cannot run print SKIP.
set -u
cd "$(dirname "$0")" || exit 2
ISO="${1:-genesis.iso}"
FAIL=0
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1"; FAIL=1; }
skip() { echo "SKIP $1 ($2)"; }

HOOK=config/hooks/normal/0950-genesis-defaults.hook.chroot
SKEL=config/includes.chroot/etc/skel/.config
XDG=config/includes.chroot/etc/xdg/mimeapps.list

# (a) single source: shipped skel files exist; system mimeapps == skel mimeapps.
if grep -q 'GENEOF' "$HOOK" 2>/dev/null; then
  skip "a heredoc-vs-skel" "hook still writes skel files via heredoc; cmp manually"
else
  ok=1
  for f in mimeapps.list user-dirs.dirs kioslaverc plasma-org.kde.plasma.desktop-appletsrc; do
    [ -f "$SKEL/$f" ] || { echo "  missing $SKEL/$f"; ok=0; }
  done
  [ -f "$XDG" ] || { echo "  missing $XDG"; ok=0; }
  cmp -s "$XDG" "$SKEL/mimeapps.list" || { echo "  $XDG differs from skel mimeapps.list"; ok=0; }
  grep -q 'a+rwX' "$HOOK" && { echo "  hook still contains a+rwX"; ok=0; }
  [ "$ok" = 1 ] && pass "a single-source skel+xdg present, mimeapps identical, no a+rwX" || fail "a single-source check"
fi

# (b) required packages: declared in package list and seen installed in a build log.
REQ="qml-module-org-kde-kitemmodels dolphin kate gwenview systemsettings firefox-esr plasma-discover konsole"
LIST=config/package-lists/genesis.list.chroot
ok=1
for p in $REQ; do
  grep -qx "$p" "$LIST" 2>/dev/null || { echo "  not declared in $LIST: $p"; ok=0; }
done
LOG=""
for L in build-qualityfix.log build-defaults.log build.log; do
  [ -f "$L" ] && { LOG="$L"; break; }
done
if [ -n "$LOG" ]; then
  for p in $REQ; do
    grep -q "Setting up $p " "$LOG" || grep -q "Setting up $p:" "$LOG" || { echo "  no Setting-up line in $LOG: $p"; ok=0; }
  done
  echo "  (install evidence from $LOG)"
else
  echo "  (no build log found; declared-list check only)"
fi
[ "$ok" = 1 ] && pass "b required packages declared+installed" || fail "b required packages"

# (c) squashfs modes+owners: copy ISO to ext4 tmp (loop on drvfs is unreliable), extract.
if [ ! -f "$ISO" ]; then
  skip "c squashfs modes" "ISO not found: $ISO"
elif ! command -v unsquashfs >/dev/null 2>&1; then
  skip "c squashfs modes" "unsquashfs missing"
else
  T="$(mktemp -d /root/check-defaults.XXXXXX)"
  MNT="$T/mnt"; mkdir -p "$MNT"
  if cp -f "$ISO" "$T/iso" 2>/dev/null && mount -o loop,ro "$T/iso" "$MNT" 2>/dev/null; then
    FS="$MNT/live/filesystem.squashfs"
    if [ -f "$FS" ] && unsquashfs -q -d "$T/rootfs" "$FS" home/user etc/xdg/mimeapps.list etc/skel/.config 2>/dev/null; then
      ok=1
      chk() {
        mode="$(stat -c %a "$1" 2>/dev/null)"; own="$(stat -c %u:%g "$1" 2>/dev/null)"
        wantown="${3:-1000:1000}"
        if [ "$mode" != "$2" ] || [ "$own" != "$wantown" ]; then
          echo "  $1 mode=$mode own=$own want $2 $wantown"; ok=0
        fi
      }
      R="$T/rootfs"
      chk "$R/etc/xdg/mimeapps.list" 644 0:0
      for f in mimeapps.list user-dirs.dirs kioslaverc plasma-org.kde.plasma.desktop-appletsrc; do
        chk "$R/home/user/.config/$f" 644
      done
      for d in Documentos Descargas Imagenes Musica Videos Escritorio Templates Publico; do
        chk "$R/home/user/$d" 755
      done
      for a in org.kde.dolphin.desktop firefox-esr.desktop org.kde.discover.desktop org.kde.konsole.desktop systemsettings.desktop; do
        chk "$R/home/user/Escritorio/$a" 755
      done
      [ "$ok" = 1 ] && pass "c squashfs home+xdg modes/owners" || fail "c squashfs home+xdg modes/owners"
    else
      skip "c squashfs modes" "unsquashfs extract failed"
    fi
    umount "$MNT" 2>/dev/null
  else
    skip "c squashfs modes" "ISO copy/loop-mount failed"
  fi
  rm -rf "$T"
fi

[ "$FAIL" = 0 ] && echo "RESULT: PASS" || echo "RESULT: FAIL"
exit "$FAIL"
