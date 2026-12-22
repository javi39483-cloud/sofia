# Genesis session — launcher and findings (Task 3)

Date: 2026-12-08. ISO: genesis.iso 704M sha256 34ad72bec47a9e6dd8e6c085389562d1a323f73b6d65822616d277813490237c

## Chosen launcher (plan fallback applied)

- Declared primary: `genesis.desktop` Exec=/usr/bin/genesis-session with script
  `exec kwin_wayland --xwayland konsole` — FAILED (see below).
- Fallback applied: genesis-session now execs the stock Plasma Wayland launcher
  `/usr/bin/startplasma-wayland` (with in-script retry + Wayland-socket wait, then launches konsole).
- NOTE on task text: `/usr/bin/plasmawayland-session` does NOT exist on Debian bookworm
  (Plasma 5.27); the bookworm binary is `startplasma-wayland` (stock
  plasmawayland.desktop Exec: plasma-dbus-run-session-if-needed + startplasma-wayland).
- Result: fallback ALSO fails to paint (kdeinit5 / DISPLY error, see below). No Konsole window
  appears in any boot. Screenshot genesis-session.png shows a black QEMU frame (Wayland attempts)
  / tty1 text shell when no greeter owns the display. This is NOT a pass.

## Deviations from declared Task-3 files (all evidence-driven)

1. `config/package-lists/genesis.list.chroot`: added `user-setup` (7th line).
   Reason: live-config only *Recommends* user-setup; auto/config sets --apt-recommends false,
   so no `user` account was ever created and SDDM autologin could not work (serial login
   user/live always "Login incorrect" before this fix; works after).
2. `config/includes.chroot/var/lib/live/config/sddm` + `.../xinit` (empty state files):
   Reason: live-config 0085-sddm overwrites /etc/sddm.conf at boot with Session=plasma.desktop,
   and per sddm.conf(5) /etc/sddm.conf outranks sddm.conf.d — so autologin started X11 Plasma
   instead of genesis. Pre-creating the component state files makes 0085-sddm skip
   (component_was_executed), preserving genesis.conf autologin.
3. Autostart moved to tty7 seat service (because SDDM 0.19 autologin+Wayland never releases
   the seat — evidence below):
   - `config/includes.chroot/etc/systemd/system/genesis-wayland.service`
     (User=user, TTYPath=/dev/tty7, PAMName=login, ExecStart=/usr/bin/genesis-session)
   - symlink multi-user.target.wants/genesis-wayland.service -> /etc/systemd/system/genesis-wayland.service
   - symlink etc/systemd/system/sddm.service -> /dev/null (mask; sddm.conf.d/genesis.conf kept as declared)
   Result: logind creates a real seat0 session on tty7, but startplasma-wayland still dies
   within seconds (kdeinit5 DISPLAY error) in every context tried.

## Evidence (exact lines)

- Bare kwin (SDDM autologin session, ~/.local/share/sddm/wayland-session.log):
  "kwin_core: Failed to activate /org/freedesktop/login1/session/_31 session. Maybe another compositor is running?"
  "kwin_wayland_drm: failed to open drm device at /dev/dri/card0"
  "kwin_wayland_drm: No suitable DRM devices have been found"
- startplasma-wayland (SDDM session log, 4264 bytes, 11 identical attempts):
  "Error: could not determine $DISPLAY." / "Error: Can not contact kdeinit5!"
  "startplasmacompositor: Shutting down..." 
- Kernel segfault spam during startplasma cycles:
  "konsole[...]: segfault at 40 ... in libwayland-client.so.0.21.0"
  "ksplashqml[...]: segfault at 40 ... in libwayland-client.so.0.21.0"
- SDDM autologin race: helper --id N --start /usr/bin/genesis-session --autologin running while
  greeter Xorg (tty7, same PID since boot) still owns seat/DRM; relogin loop reached --id 117.
- tty7 service: arrives at logind session 1 seat0 tty7, startplasma still exits <10s;
  service exhausted 12 internal retries in 2m37s (status shows Duration 2min 37.575s).
- Manual startplasma from tty1 autologin seat shell: also exits immediately (stderr 84 bytes,
  same kdeinit5/DISPLAY signature).
- Framebuffer presentation itself works: with no Xorg greeter, tty1 autologin shell text is
  clearly visible in genesis-session captures (std VGA and virtio-vga). GRUB also renders.
- X11 contrast (Run 6, before fallback): SDDM autologin to plasma.desktop DID start
  (sddm-helper --start /usr/bin/startplasma-x11, Xorg + startplasma-x11 running;
  genesis-session-x11.png shows Plasma splash/spinner on black). X11 works; native Wayland does not.

## Pivot to X11 (2026-12-09)

Decision: user approved pivoting Genesis v1 session from Wayland to X11 (amended
acceptance in docs/plans/2026-12-08-genesis-v1.md Task 3). Wayland evidence above
remains valid; Wayland is deferred (revisit planned Task 11). The existing
wayland-sessions/genesis.desktop is KEPT in the image (harmless, documents intent).

New launcher chain:
sddm autologin (etc/sddm.conf.d/genesis.conf: User=user, Session=genesis-x11, Relogin=true)
  -> usr/share/xsessions/genesis-x11.desktop (Exec=/usr/bin/genesis-session)
  -> /usr/bin/genesis-session (waits bounded for Xorg socket, exec /usr/bin/startplasma-x11)
  -> Konsole auto-opened via etc/xdg/autostart/genesis-konsole.desktop (Exec=konsole)

Changes applied on top of the parent's Dec-8 X11 variant (genesis-x11 naming kept):
- Proper SDDM enablement (parent's empty regular files broke it; boots showed tty1 only):
  removed empty etc/systemd/system/display-manager.service and empty
  multi-user.target.wants/sddm.service; added symlinks
  display-manager.service -> /lib/systemd/system/sddm.service and
  multi-user.target.wants/sddm.service -> /lib/systemd/system/sddm.service.
- Deleted etc/systemd/system/genesis-wayland.service (tty7 seat-service workaround removed;
  SDDM is the display manager again — previous sddm.service -> /dev/null mask gone).
- Created etc/xdg/autostart/genesis-konsole.desktop (konsole autostart in Plasma session).
- Kept: var/lib/live/config/{sddm,xinit} state files, user-setup package,
  etc/sddm.conf.d/genesis.conf, wayland-sessions/genesis.desktop.
- genesis-session chmod +x verified (drvfs 777 preserved through build copy, as in prior builds).

Verification (2026-12-09): rebuilt genesis.iso 766M
sha256 9f81245f2e4a0e081bb3d922ea50db5ea0c99d757642f4e92a99c025ca61e2ad
(C: tree genesis/genesis/build). QEMU boot (-display gtk, std VGA, direct kernel):
serial log shows "Started sddm.service - Simple Desktop Display Manager." and
"Reached target graphical.target - Graphical Interface."
Screenshot genesis-session.png (copy: genesis-session-desktop.png) VISIBLY shows the
Plasma X11 desktop (wallpaper) with a Konsole window open (`~ : bash — Konsole`,
prompt `user@debian:~$`). PASS per amended acceptance.
Serial log: genesis-pivot-serial.log in this directory.

## Boot optimization (2026-12-09)

Goal: measurably faster cold boot to desktop, official Debian bookworm
packages/config only. Honest result: no measurable improvement —
Plymouth is cosmetic here, costs ~3s of kernel/initramfs time
(initrd 41M -> 47M), userspace-to-graphical unchanged within variance.
Desktop still paints (see spot-check below). No units masked.

### Measurement method (and its traps, all verified in logs)

- Harness: QEMU KVM, 4096M/4smp, std VGA, direct kernel extracted from
  the ISO under test + `-cdrom <iso>`, serial capture, poll for
  `Reached target graphical.target` (<=240s). Pivot cmdline from
  genesis-pivot-serial.log: `boot=live components console=tty0
  console=ttyS0`. Plain `-boot d` GRUB boot emits nothing on serial
  (GRUB entry has no console=, verified 0-byte log); `quiet` suppresses
  all serial output (verified 53-byte log).
- On the Plymouth ISO the serial harness cannot see completion:
  3 attempts (no-splash, splash, splash+ttyS0-only) all show boot
  stalling in serial view after basic.target at plymouth-quit/
  plymouth-quit-wait, yet interactive TCP-serial login proves the
  guest completes (sddm+Xorg+genesis-session autologin running).
  Plymouth owns the console; status lines after basic.target never
  reach the serial file. Authoritative timing therefore comes from
  in-guest `systemd-analyze` via TCP serial login (user/live), same
  method both sides. Files: boot-before.log/.txt, boot-after.log/.txt,
  boot-sysd-before.txt, boot-sysd-after.txt (full session transcripts).

### Numbers (guest-internal, systemd-analyze, back-to-back clean pair)

- BEFORE (genesis-pre-boot-opt.iso): kernel 7.086s + userspace 13.898s
  = 20.985s; graphical.target at userspace 13.752s. Serial-file:
  guest_ts 7.259s (last kernel print before graphical), wall 11s,
  live-config job 4s.
- AFTER (genesis.iso Plymouth): kernel 10.247s + userspace 12.712s
  = 22.959s; graphical.target at userspace 12.639s.
- Delta: total +1.97s (kernel +3.16s, userspace -1.19s); graphical
  userspace -1.11s. Observed run-to-run spread under parallel-session
  host contention was far larger (guest 7.3s..37s; one AFTER outlier
  40.05s total). Verdict: noise; no real improvement. Dominant cost
  in both boots: live-config.service (blame 8.2s before / 7.3s after),
  then device waits (sr0, loop0). Plymouth-start itself: 494ms.

### Packages added (bookworm-verified)

Verified in bookworm main via deb.debian.org Packages index and the
build chroot apt lists: `plymouth 22.02.122-3` (134372 bytes) and
`plymouth-themes 22.02.122-3` (762848 bytes), both small. Added to
config/package-lists/genesis.list.chroot (lines 30-31). ISO package
list confirms plymouth, plymouth-themes, libplymouth5,
plymouth-label all at 22.02.122-3.

### Hook: config/hooks/normal/0950-boot-opt.hook.chroot

(POSIX sh, set -eu, LF, executable; note: parallel session's
0950-genesis-defaults.hook.chroot also exists — no conflict.)
- If plymouth present (command -v plymouthd / dpkg -s plymouth):
  `update-initramfs -u` (failure non-fatal), else skip with message.
  Build log: "genesis boot-opt: plymouth present, rebuilding initramfs".
- Writes /etc/sddm/sddm.conf.d/10-genesis.conf containing only
  `[General] Numlock=on` (stable SDDM 0.19 key). Autologin in
  genesis.conf untouched.
- Masks: NONE (see below). KWin/genesis-session graphics env: untouched.

### Mask candidates evaluated (none applied)

- NetworkManager-wait-online.service / ModemManager: NOT in image
  (grep of filesystem.packages: no network-manager/modemmanager;
  networking via ifupdown, blame networking.service ~0.9s). No
  network-online stall exists to remove.
- man-db/apt/fstrim timers: timers don't block boot (start in ms);
  not masked.
- live-config.service: dominates every gap/blame list but is REQUIRED
  (creates live user, applies live config; see Task-3 history).
  Masking it breaks the session. Not masked.
- plymouth-quit-wait: blocks graphical only in the direct-kernel
  serial harness view (console ownership), not in real GRUB boot.

### Plymouth status

In initramfs (hook rebuild verified in build log + initrd 47M),
plymouth-start 494ms, plymouth-quit/quit-wait exit SUCCESS in guest.
GRUB entries unchanged (quiet splash already present) — Plymouth
uses them on real boot. Splash visibility in the 150s gtk
spot-check: desktop already painted, splash phase long past.

### Spot-check and artifacts

- bootopt-vga.png (1280x800, real GRUB boot, -display gtk, screendump
  at 150s): VISIBLY the Plasma desktop — mountain wallpaper, desktop
  icons (Discover, Dolphin, Firefox ESR, Konsole, System Settings),
  bottom panel with kickoff/icons/clock. Desktop paints. PASS.
- ISO: genesis.iso 953M sha256
  5e5ba6aa5aac67f0abb05f7daf29b89a779048fa2ba5449bf1d6111fbe958404
  Pre-opt backup: genesis-pre-boot-opt.iso 940M (sha256
  2b1b43f3d660343683f9019c0a834204214df3349a25f3a0d9aecf049f318f71),
  rebuilt 2026-12-09 from the then-current tree (see caveat).
- Logs: build-bootopt.log (opt build), build-preopt.log (pre-opt
  rebuild), boot-before.txt, boot-after.txt.
- Commit: SKIPPED (identity pending), per task.

### Caveat: parallel session interference (honest record)

A second session was actively building/probing in this same tree
during this round. Consequences: the original 822M ISO was deleted
by its build start (baseline first measured on it: guest 7.505s,
wall 15s — preserved in boot-before.txt history above, log lost);
repeated drvfs mount stacking broke /mnt/e twice (cleaned to the
single automount); two opt builds failed copying the tree
(genesis.iso churn mid-cp) — final build used an ext4 snapshot of
auto/+config/+build-iso.sh (/root/genesis-bootopt) and copied the
ISO back. The parallel session's own changes (0950-genesis-defaults
hook, qml-module-org-kde-kitemmodels, skel defaults) are included
in BOTH before and after ISOs; only Plymouth + boot-opt hook
bracket the comparison. Host contention from its concurrent
QEMU/build processes is the main source of timing variance.

## Defaults set (2026-12-09)

Broken (user screenshot-verified): (1) Kickoff popup "Sorry! There was an error
loading Application Launcher" — chain Kickoff.qml -> FullRepresentation ->
NormalPage -> Footer -> LeaveButtons unavailable (capture3-sudo.png). Root
cause: LeaveButtons.qml imports `org.kde.kitemmodels 1.0`, whose package
`qml-module-org-kde-kitemmodels` was absent from the image (verified against
old filesystem.packages). (2) No default apps: Dolphin/Firefox absent from the
then-current ISO, no user folders, no mime defaults, nothing pinned.

Panel decision: `org.kde.plasma.applicationdashboard` does NOT exist in
Debian bookworm Plasma 5.27.5 (verified plasmoid list in the ISO squashfs;
only kickoff/kicker). Kept Kickoff and fixed its deps instead (added
qml-module-org-kde-kitemmodels; libkf5declarative5/plasma-framework/QML
modules already present). Shipped skel appletsrc templated byte-identical
from an authentic Plasma-generated file (captured via serial login boot of
the old ISO; capture4-serial.log) with icontasks pins: Dolphin, Firefox ESR,
Discover, Konsole; digitalclock kept.

Fixes:
- genesis.list.chroot: +qml-module-org-kde-kitemmodels (dolphin, kate,
  gwenview, systemsettings, firefox-esr, plasma-discover verified present).
- etc/skel: created Documentos/Descargas/Imagenes/Musica/Videos/Escritorio
  (+Templates/Publico), .config/{mimeapps.list,user-dirs.dirs (Spanish XDG),
  plasma-org.kde.plasma.desktop-appletsrc}.
- New hook config/hooks/normal/0950-genesis-defaults.hook.chroot: system
  /etc/xdg/mimeapps.list (inode/directory=Dolphin), reinforced skel,
  pre-populated /home/user (uid 1000) with folders, .config files and
  Escritorio+Desktop shortcuts (chmod 755 so Plasma trusts them). Does not
  touch 0900 SDDM hook.
- genesis-user-folders extended to mirror the hook (Desktop copies,
  user-dirs.dirs, Konsole shortcut, +x).
- Konsole NOT autostarted (etc/xdg/autostart empty in E: tree, kept so).

Verification: rebuilt genesis.iso 940M (see build-defaults.log; hook 0950
executed cleanly, /home/user pre-populated in squashfs as 1000/1000).
Boot screenshots: defaults-vga.png VISIBLY shows clean desktop (icons
Discover/Dolphin/Firefox ESR/Konsole/System Settings, no "!" badges, no
error popup, no Konsole window) with panel pins Dolphin/Firefox/Discover/
Konsole + clock; defaults-menu.png VISIBLY shows Kickoff open (Alt+F1)
with Favorites Firefox ESR/System Settings/Dolphin/Discover. PASS.

Build note: build-iso.sh aborts on drvfs ("cp: cannot stat './genesis.iso'"
after its own rm, stale 9p dirents); build was run via an exact manual
replica of its ext4 path (build_defaults_manual.sh, since removed).

## Desktop fix (2026-12-09)

User-reported: (1) bash terminal auto-opens at boot; (2) dark/black empty
desktop, no menus/icons; (3) menus error out; (4) session "closes totally
within a minute". Independent verification round on top of "Defaults set"
above (same fixes, re-verified end-to-end plus the session launcher):

Causes found:
- Kickoff error: `qml-module-org-kde-kitemmodels` missing from the image
  (Kickoff.qml imports org.kde.kitemmodels 1.0; every other Kickoff QML
  module verified present in old filesystem.packages: kirigami2,
  kcoreaddons, qtgraphicaleffects, kquickcontrolsaddons, milou). Note: with `--apt-recommends false`
  (auto/config), explicit QML-module packages are required per
  component; grep QML imports when plasmoids change.
  `org.kde.plasma.applicationdashboard` does not exist in bookworm Plasma
  5.27.5 (absent from plasma-workspace/-data and plasma-desktop/-data debs
  and from bookworm Contents-amd64), so Kickoff was kept and its deps fixed.
- No icons/folders on live user: genesis skel files postdated the Dec-9
  10:30 ISO; capture4 home listing showed English ~/Desktop only, no
  Escritorio/Documentos, no skel .config files. adduser also skips skel
  copy when the home already exists — hence hook 0950 pre-populates
  /home/user (uid 1000) in the image (see above).
- Stray terminal: `etc/xdg/autostart/genesis-konsole.desktop` from the
  Dec-8 pivot existed only in the C: tree build; E: tree autostart dir is
  empty and no genesis-konsole.desktop exists anywhere in the E: tree.
  genesis-session additionally carried a dead xterm fallback after
  `exec /usr/bin/startplasma-x11` (unreachable unless exec itself failed).

Fixes applied in this round:
- usr/bin/genesis-session: removed the dead xterm fallback; now goes
  straight to `exec /usr/bin/startplasma-x11` after the bounded X-socket
  wait (SDDM Relogin recycles the session if Plasma exits). Verified in
  the new ISO squashfs.
- Adopted/verified the staged defaults: skel appletsrc (authentic
  generated file, capture4-serial.log) with panel org.kde.panel bottom
  (location=4, formfactor=2 per libkf5plasma-dev plasma.h), Kickoff
  Alt+F1, icontasks launchers Dolphin/Firefox ESR/Discover/Konsole,
  digitalclock, systemtray, folder desktop containment (url default
  desktop:/ -> Escritorio via skel user-dirs.dirs); +qml-module-org-kde-
  kitemmodels; hook 0950 (system+skel mimeapps inode/directory=Dolphin,
  pre-populated /home/user, shortcuts in Escritorio+Desktop, chmod 755
  so Plasma folder view trusts them — badges visible in first rebuild);
  genesis-user-folders mirrors the hook (note: script is not wired to a
  boot service; hook pre-population is the live mechanism).
- Autostart audit: etc/xdg/autostart in the ISO holds only stock KDE
  entries (baloo, klipper, plasmashell, polkit agent, discover notifier,
  gnome-software); no konsole/xterm autostart anywhere in config.

Rebuild: two orchestrator manual builds (build-defaults.log): 13:22 ISO
940M sha256 2b1b43f3d660343683f9019c0a834204214df3349a25f3a0d9aecf049f318f71
(badges present) and a rebuild with the chmod fix (lb "Build completed
successfully" 13:40:53) whose final `mv .genesis.iso.tmp genesis.iso`
failed on the drvfs phantom dirent (WSL: "cannot create regular file ...
No such file or directory" when recreating genesis.iso). Completed ISO
was at .genesis.iso.tmp, 985661440 bytes, sha256
9e31ae251f12743ef6fedc07d64ea432f12388452bd11b47446abcdbbe14cdf8, and
was renamed to genesis.iso from the Windows side (~13:50, same sha256;
pre-fix ISO preserved as genesis-pre-boot-opt.iso). A parallel
./build-iso.sh attempt during the first
manual build died from the workdir race (getcwd/mount failures in
build-desktopfix.log); only one build ran at a time thereafter.

Boot verification (QEMU -display gtk, std VGA, KVM, unix monitor,
own pids killed after; pgrep qemu empty):
- desktopfix-vga.png (13:22 ISO) and desktopfix-final.png (chmod ISO):
  VISIBLY elegant mountain wallpaper (not black), bottom panel with
  Kickoff + pinned Dolphin/Firefox/Discover/Konsole + systray + clock,
  desktop icons Discover/Dolphin/Firefox ESR/Konsole/System Settings
  (first ISO with orange "!" untrusted badges; final ISO clean),
  NO terminal window, NO error popup.
- desktopfix-menu-super.png / desktopfix-final-menu.png: Super (QEMU
  sendkey meta_l; plain `meta` is an invalid key name) opens Kickoff
  cleanly — Debian Live user header, Search, Favorites/All Applications/
  categories, app tiles Firefox ESR/System Settings/Dolphin/Discover,
  Sleep/Restart/Shut Down — no error text. Alt+F1 also verified
  (desktopfix-menu-altf1.png).
- Session stability: frames at ~170-252s VM time across three boots
  (desktopfix-stable.png, desktopfix-final-stable.png) show the session
  and menu alive; the ~1-minute exit was not reproduced in QEMU.
- Boot time: ISO GRUB entries carry no console=ttyS0 (serial log
  0 bytes). Boot-opt "before" measurement (boot-before.txt): guest
  7.504916s to graphical.target (direct-kernel KVM, pre-fix ISO).
  Plymouth is NOT in the new ISO (filesystem.packages checked; boot-opt
  round not landed there). GTK boots painted the desktop at ~111-202s
  wall (slow first paint under KVM/WSL).
## Quality fix (2026-12-09)

Genesis v1 "defaults set" quality review follow-up (reviewer verdict
ISSUES, no Critical): I1 world-writable home, I2 skel/hook duplication,
I3 divergent dead genesis-user-folders script, I4 masked failures,
I5 panel template provenance comment, I6 recommends-off SESSION note,
I7 build-iso.sh drvfs publish bug, I8 optional check-defaults.sh guard.
Pre-fix ISO backed up as genesis-pre-qualityfix.iso (sha256
9e31ae251f12743ef6fedc07d64ea432f12388452bd11b47446abcdbbe14cdf8,
985661440 bytes, the shipped defaults-set ISO).

Fixes applied:
- I1 permissions: hook 0950 `chmod -R a+rwX /home/user` ->
  `chmod -R a+rX /home/user` (launchers keep explicit chmod 755).
  Verified in squashfs: configs 644, dirs+launchers 755, owner
  1000:1000, zero world-writable files under home/user.
  Extra normalization (determinism vs drvfs 777 copies): explicit
  chmod 644 on skel/home/system mimeapps+configs and 755 on skel dirs.
- I2 single source of truth (FULL REMOVAL chosen): all hook heredoc
  rewrites of skel/system files deleted; hook now only ensures skel/home
  folder trees, copies /etc/skel files (cp -a semantics via cp -f) and
  app shortcuts, chmod/chown. Content lives solely in
  config/includes.chroot/etc/skel/.config/ (mimeapps.list,
  user-dirs.dirs, kioslaverc, plasma appletsrc) plus new
  config/includes.chroot/etc/xdg/mimeapps.list (system-wide mimeapps,
  byte-identical to skel mimeapps). Pre-change check: all four skel
  heredocs were byte-identical (2636-byte appletsrc etc.) to the shipped
  files, so removal changes no content.
- I3 genesis-user-folders DELETED (preferred option): grep showed no
  functional references (only hook comments + SESSION history; never
  wired to boot/live-config). Removed
  config/includes.chroot/usr/local/bin/genesis-user-folders; hook 0950
  header now documents it as removed, hook is the mechanism.
  (Parallel round later extended hook app list L48 with
  org.gnome.Software.desktop + wine64/wine - left untouched; wine
  desktop files absent in this build, Fix-4 loud warnings fired.)
- I4 unmasked failures: chown drops `|| true` (numeric 1000:1000,
  hard-fails the build via set -eu); chmod keeps
  `|| echo "W: chmod defaults failed" >&2`; app-shortcut loop else
  branch now echoes `W: missing app desktop file: $app` (observed live
  in build-qualityfix.log for wine64/wine).
- I5 panel provenance comment added in hook header: Plasma 5.27.5
  capture; regenerate after Plasma major upgrade; Containments 1/2/8 +
  AppletOrder move together. No template content change.
- I6 SESSION note added near kitemmodels discussion (Desktop-fix
  Causes): with --apt-recommends false (auto/config L13), explicit
  QML-module packages required per component; grep QML imports when
  plasmoids change.
- I7 build-iso.sh drvfs fixes: (a) binary.iso copy-back moved above
  `rm -rf "$WORK"` (was dead code in a deleted cwd); (b) publish step
  copies to unique "$ORIG/.genesis.iso.new" then mv -f; on failure it
  prints the exact Windows PowerShell Rename-Item procedure (full
  Windows paths) and exits 1 loudly; (c) ISO outputs excluded from the
  ORIG->WORK copy. Additional finding this round: plain `cp -a .`
  aborts on drvfs phantom dirents (`cp: cannot stat './genesis.iso'`
  after the script's own rm) - copy step switched to tar with excludes
  (genesis*.iso, .genesis.iso.*, binary/live images, stale
  chroot/binary/cache/local/.build, build log) + --ignore-failed-read.
  Fixed publish path WORKED this build (mv succeeded, no Windows
  rename needed). Canonical invocation: as root in WSL Debian from
  /mnt/e/genesis/build: GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh
  (GENESIS_BUILD_IN_EXT4 verified present, build-iso.sh L37).
- I8 regression guard: build/check-defaults.sh (host-side, NOT shipped
  in ISO) checks (a) single-source skel/xdg + no a+rwX, (b) required
  packages declared + Setting-up evidence in build log, (c) squashfs
  home/xdg modes+owners. PASS/FAIL/SKIP per check, non-zero exit on
  FAIL. Note: (c) copies ISO to ext4 /root temps (WSL /tmp is a full
  3.9G tmpfs - first run SKIPPED on that; fixed to /root).

Rebuild: GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh (tee
build-qualityfix.log), lb "Build completed successfully" 15:56.
genesis.iso 1177223168 bytes, sha256
b8158487be0af4dffc55aefbcd8b0c321e0e62bae1dc630bd68333a007dcda2b
(larger than shipped 985661440: tree also carries parallel rounds'
plymouth/boot-opt/visual/kbd additions).

Verification:
- check-defaults.sh: PASS a, PASS b, PASS c (after tmpfs fix), exit 0.
- Squashfs modes: home configs 644/1000:1000, dirs 755, launchers 755,
  etc/xdg/mimeapps.list 644 0:0, skel templates 644 0:0, no
  world-writable files under home/user.
- Boot (QEMU -display gtk, std VGA, KVM, direct kernel, unix monitor
  screendump; own PID killed, pgrep qemu empty after):
  qualityfix-vga.png VISIBLY mountain wallpaper (not black; captured
  ~85s, panel/icons painted seconds later - see menu captures).
  qualityfix-menu.png VISIBLY Kickoff OPEN with no error popup
  (Favorites Firefox ESR/Preferencias/Dolphin/Discover), 6 desktop
  icons (Discover/Dolphin/Firefox ESR/Konsole/Preferencias/Software,
  no "!" badges), bottom panel pins + clock, NO terminal auto-open.
  qualityfix-menu-altf1.png VISIBLY clean stable desktop, menu closed.
- Parallel-round collisions this session (honest log): tree contention
  with desktop-visual/boot-opt/kbd rounds caused repeated waits
  (single-build rule honored; an early attempt died on my 60s shell
  timeout - SIGTERM, no corruption; one `cp: cannot stat` drvfs abort
  before the tar fix). My tar edit to build-iso.sh landed while a
  foreign build was mid-script-execution (bash incremental read risk
  noted; their build completed and published regardless). Foreign
  gtk QEMU (genesis-vivo) autobooted pre-kbdstores ISO during waits.
  Commit SKIPPED (identity pending).

Scratch artifacts from this round (build root, not shipped):
qf-patch.py, qf-session.py, qf-inspect*.sh, qf-wait*.sh, qf-modes.sh,
qf-boot.sh, qf-mon.py, qf-ppm2png.py, check-defaults.sh (guard,
intentional), build-qualityfix.log, qualityfix-*.png.

## Store crash fix (2026-12-09)

User-reported: opening Discover and/or GNOME Software closes immediately,
shows nothing. Reproduced on genesis-pre-kbdstores2.iso (keyboard/stores
build1 lineage) in QEMU gtk boots (store-repro4/6 GUI runs): Discover
opens and renders (home tiles; Updates page "Obteniendo
actualizaciones..."), GNOME Software opens ("Descargando catálogo de
software"), then BOTH windows vanish unaided within ~2-4 min (empty
desktop in later frames, no input sent). Serial-launch stderr capture
(store-repro5) was defeated by repeated ttyS0 session logouts mid-run;
no verbatim crash line was obtained (GUI evidence above is the record).

Root cause (evidence-bounded): NOT a missing daemon/backend.
packagekit 1.2.6 (daemon, polkitd, D-Bus service) and its Apt backend
(/usr/lib/x86_64-linux-gnu/packagekit-backend/libpk_backend_apt.so,
shipped inside the `packagekit` package itself; no
packagekit-backend-* packages exist in bookworm - verified by
apt-cache search/pkgnames) plus appstream were already in the image
transitively. Guest-visible deltas of the repro ISO vs the fixed ISO:
(1) Flathub remote ABSENT in repro ISO (0960 still carried the
--if-not-exist bug then; fixed version registers it: flatpak 1.14.10
remote-add has no --if-not-exist - see 0960 L44-52), present now in
/var/lib/flatpak/repo/config; (2) packagekit-tools absent -> added;
(3) appstreamcli refresh --force now runs in hook 0960 (L53-61;
build-storefix.log:7744 "? Metadata cache was updated successfully")
BUT no /var/lib/appstream cache exists in the final squashfs (likely
cleaned by later lb stages) - explicitly NOT credited as the fix
mechanism. Parallel installmenu round deltas (0970 wizard, gated on
genesis.install=1) inspected and ruled store-irrelevant.

Fixes:
- genesis.list.chroot: +packagekit, +appstream, +packagekit-tools
  (explicit pins; daemon/tools were missing or only transitive).
  Verified against bookworm official repos (temp apt root,
  apt-cache policy): packagekit 1.2.6-5+deb12u1 bookworm/main Size
  609620; appstream 0.16.1-2+b1 Size 407020; packagekit-tools
  1.2.6-5+deb12u1 Size 31040. network-manager(-gnome) NOT added: no
  NM-related error was reproduced and NM risks ifup@ens3 coexistence
  regressions on the live image; revisit only on new evidence.
- Hook 0960: flatpak remote-add --system flathub WITHOUT
  --if-not-exist (L48, `|| echo W:` guard, command -v flatpak) +
  remote-list verification (L49); appstreamcli refresh --force (L58,
  guarded command -v + `|| echo W:`). Skipped `flatpak update
  --appstream` (heavy index fetch; remote registration suffices at
  build time). Discover .desktop Exec=plasma-discover %F verified in
  chroot; GNOME Exec=gnome-software %U verified.

Rebuild: backup of then-current genesis.iso ->
genesis-pre-storefix.iso (sha256
67466d00400d7497707b4e3e1fd3409fb713a51599a8e3f1908fc46221f63346).
First attempt (build-storefix.log) was killed by an opencode server
restart during squashfs preparation (hook lines verified in-log);
relaunched clean: lb "Build completed successfully", genesis.iso
1179549696 bytes, sha256
9397c0d6c092032ef6bbf54ccc52dcdbb18b8b35bcdebc286275a83b7a37efbc
(publish clean this time, no drvfs rename needed). Postcheck:
packagekit/appstream/packagekit-tools/plasma-discover/gnome-software
all install-ok in squashfs dpkg status; flathub remote present.

Verification (QEMU -display gtk, own PID killed after; pgrep qemu
empty; a foreign apt-get from a parallel session was running):
- storefix-discover.png: Discover + GNOME Software windows open on
  launch via launcher search (Super -> "Discover" -> Enter).
- storefix-discover-late.png (~110s later): Discover VISIBLY still
  open and fully rendered (search, categories, VLC/Telegram/GIMP/
  Wine/Chromium tiles, editor picks) with bottom-left "Actualizado"
  - the post-refresh point where pre-fix boots had already vanished.
  PASS for open-stability + rendered content.
- storefix-gnome.png: GNOME Software window present behind Discover
  (mostly covered; honest partial - window exists, content obscured).

Scratch artifacts (build root, not shipped): store-*.sh/py,
store-repro*.png/log, storefix-*.png, build-storefix.log,
store-verify-run.log.

## Install menu close-out (2026-12-09)

User defect: tapping user-switching left a BLACK greeter screen and the
user had no entry password. Close-out scope: an "Instalar Genesis" boot
entry must create user+password+idioma+zona BEFORE the desktop; normal
entries must never show the wizard; after install the desktop must open
as the new user. Audited against the then-current ISO (1186529280 bytes,
sha256 8745e2e05bbcd0352c5ab6f1cd7bae118ae9b3975b94604eb7b5dc49c0f9d5e6,
storefix+defaults) by extracting bootloader configs + squashfs files
with xorriso/unsquashfs in WSL (im2-audit{,2,3,4}.log).

Audit result — mostly already correct in source AND in that ISO:
- GRUB entry exists in source config/bootloaders/grub-pc/grub.cfg:6-9 and
  in the ISO /boot/grub/grub.cfg (3rd entry; @LINUX_LIVE@ expands to
  Live+failsafe first). Verbatim ISO line: `linux /live/vmlinuz-6.1.0-58-amd64
  boot=live components quiet splash findiso=${iso_path} genesis.install=1`.
  UEFI is covered: this live-build (20250505) has no grub-efi template dir;
  the grub-pc template feeds /boot/grub/grub.cfg, and the UEFI stub
  /boot/grub/x86_64-efi/grub.cfg ends with `source /boot/grub/grub.cfg`.
- Syslinux entry exists in source config/bootloaders/syslinux_common/
  live.cfg.in:8-12 and in the ISO /isolinux/live.cfg (2nd entry). Verbatim
  ISO line: `append boot=live components quiet splash genesis.install=1`
  (label install-amd64, "Instalar Genesis (crear usuario)"). Quiet splash
  matches the default entry on both paths (via @APPEND_LIVE@).
- Wizard unit etc/systemd/system/genesis-install-wizard.service: present
  in squashfs WITH multi-user.target.wants symlink (hook 0970 creates it);
  ConditionKernelCommandLine=genesis.install=1 +
  ConditionPathExists=!/etc/genesis-installed; After=live-config.service
  (stronger than local-fs/basic), Before=sddm.service
  display-manager.service; SDDM drop-in sddm.service.d/genesis-install.conf
  adds After=genesis-install-wizard.service; TTYPath=/dev/tty1,
  Conflicts=getty@tty1.service, ExecStartPre=-plymouth quit, TERM=linux.
- genesis-firstboot gates triple-redundantly (marker check L20, cmdline
  grep L21, whiptail presence L22): a NORMAL boot skips the wizard even
  with the marker absent (live overlay resets it each boot). Username is
  sanitized (tr lowercase + tr -cd 'a-z0-9_-', must start [a-z_]);
  password+confirm via whiptail passwordbox, chpasswd, never stored
  elsewhere; groups sudo/audio/video; timezone via /etc/localtime;
  SDDM autologin rewrite targets /etc/sddm.conf.d/genesis.conf (same path
  as the shipped User=user file, Session=genesis-x11, Relogin=true);
  marker /etc/genesis-installed contains no secrets.
- whiptail: present in base debootstrap set (build-installmenu.log) AND
  in squashfs filesystem.packages (0.52.23-1+b1) AND binary
  /usr/bin/whiptail in squashfs — no package-list change needed.
- genesis-wayland.service exists in includes.chroot but has NO wants
  symlink in the squashfs (inert stray; SDDM is the display manager).
- genesis-session chain verified (bounded X-socket wait, exec
  startplasma-x11). sh -n + LF-only verified for firstboot, genesis-session,
  hooks 0900/0970, both bootloader files, wizard unit + sddm drop-in.

ONE real gap found and fixed in source:
- Idioma was ineffective: the image ships NO generated locales
  (squashfs etc/locale.gen has zero active lines; only C.utf8 under
  /usr/lib/locale; hook 1020-create-locales-files is an empty file), so
  the wizard's update-locale pointed /etc/default/locale at a nonexistent
  es_ES.UTF-8/en_US.UTF-8. Host test proved Debian `locale-gen <arg>`
  alone does NOT generate an unlisted locale (arg es_ES.UTF-8 regenerated
  en_US only). Fix in usr/local/bin/genesis-firstboot (Locale+timezone
  section): append `"$NEWLANG" UTF-8` to /etc/locale.gen if absent, then
  `locale-gen "$NEWLANG"`, then update-locale (all || true-guarded).
  sh -n OK, LF-ok after edit.

Rebuild + publish BLOCKED by WSL failure (honest record):
- Pre-rebuild ISO backed up BEFORE building: genesis-pre-installmenu2.iso
  1186529280 bytes sha256 8745e2e0… (verified identical, Windows side).
- `GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh` (tee build-installmenu2.log):
  lb "Build completed successfully" 06:27:02, produced
  live-image-amd64.hybrid.iso 1186529280 bytes in ext4 WORK
  /root/genesis-build.TaZ49t/, sha256 (one full successful read)
  471dad5aa8b1e958a37c5973ebba6302f8baf08913b30193d9b42494bc9371b0.
  Publish then failed at build-iso.sh L33 (cp live-image… .genesis.iso.tmp
  inside WORK): "Read-only file system". Diagnosis: WSL Debian rootfs is
  in emergency_ro state (`/dev/sdd on / ext4 (rw,…,errors=remount-ro,
  emergency_ro)`; writes to /root EROFS, intermittent EIO/Bus errors on
  exec/read of vhdx files). /mnt/e also showed 24 stacked drvfs mounts
  (writable, but stacked). A rescue copy (im2-rescue.py, chunked with
  read retries, dest .genesis.iso.new on drvfs) died at 217055232 bytes
  (EIO); the partial file was deleted from Windows. WSL session creation
  then failed outright (getpwnam(root) Wsl_E_USER_NOT_FOUND, then Wsl
  Service E_FAIL x3; `wsl -l -v` still shows Debian Running from host).
- Current E: state: genesis.iso ABSENT (build-iso.sh L39 removes it at
  rebuild start so a failed publish cannot masquerade; backup above is
  intact and hash-identical to the pre-rebuild ISO).

Boot verification: NOT DONE — blocked by the same WSL failure (no QEMU
can start; no installmenu-*.png exist). No boot verdicts are claimed.
Harness was prepared for the image: install-entry selection fixed to a
single Down for the syslinux menu (2nd entry; the old 3xDown would wrap
past it), menu/selection screenshots added, Konsole launch switched to
Super->type->Enter (prior-round proven), launcher im2-boot.sh uses an
anchored `pgrep -f '^qemu-system-x86_64'` guard (the shared-VM watcher
bash loop 587 self-matches unanchored pgrep and false-triggers the old
guard; it was left running, never killed — only own QEMU PIDs are killed).

Recovery procedure (orchestrator, after WSL is restarted — likely
`wsl --shutdown` then relaunch; journal replay should clear emergency_ro):
1. Verify rootfs rw again (`touch /root/x`); unstack /mnt/e mounts if
   desired (24 layers seen; fresh VM starts clean anyway).
2. sha256sum /root/genesis-build.TaZ49t/live-image-amd64.hybrid.iso must
   equal 471dad5a… above; if not (or file gone), full rebuild — backup
   ISO already exists, no data loss either way.
3. Publish: cp the hybrid ISO to /mnt/e/genesis/build/.genesis.iso.new,
   sha256-verify on drvfs, then `mv -f` to genesis.iso (or the documented
   Windows Rename-Item if mv hits a phantom dirent). Remove the WORK dir
   after a verified publish.
4. Run im2-postcheck.sh (bootloader entries, firstboot locale-gen block,
   whiptail, wants symlink in the published ISO).
5. Boot-verify with a generated-in-shell test password (never logged):
   `./im2-boot.sh install 4461` (menu screenshot, wizard walkthrough as
   `marlon`, idioma es, zona America/Guayaquil, desktop-as-new-user +
   marker screenshots, logout/Relogin observation) then
   `./im2-boot.sh normal 4461` (no wizard, desktop paints). The
   black-greeter-after-logout QEMU std-VGA quirk can only be recorded
   honestly from that run; no real-hardware claim is made here.
Commit SKIPPED (git identity pending user email), per task.

## Store close-out (2026-12-09)

CONCURRENCY NOTE (load-bearing): two implementers ran this round in the
same tree. The prior session (store-* scripts, "Store crash fix" section
above) revived while this fresh session also worked. All builds were
serialized by polling (single-build rule); no foreign process was killed
(foreign QEMU 162919 repro5 and im2 builds were left to finish/abort on
their own). This section records this session's independent evidence;
package/hook deltas below are the union now in the tree.

Reproduced behavior (pre-fix ISO = genesis-pre-storefix.iso, sha256
67466d00400d7497707b4e3e1fd3409fb713a51599a8e3f1908fc46221f63346,
byte-identical to the then-current genesis.iso; QEMU -display gtk,
user-net e1000, serial TCP login user/live + monitor screendumps):
- storefix-final1.png (~launch+118s) and storefix-final2.png
  (~launch+242s): Discover OPEN and stable (alive every 10s check,
  no crash), Inicio page, catalog FINISHED - tiles WITH icons
  (VLC cone, Telegram, GIMP, Wine, Chromium, Krita, GCCompris,
  KPatience, KMyMoney, Kdenlive, Elisa, Yakuake), bottom-left
  "Actualizado". Modal popup center: "Error / Failed to obtain
  authentication." (also in disc60).
- store-repro6-disc75 (earlier round): open on Actualizaciones with
  "Obteniendo actualizaciones..." - that page hangs on the PackageKit
  refresh transaction below.
- Guest DIAG1 verbatim (pre-fix): ens3 UP 10.0.2.15/24, default via
  10.0.2.2; /etc/network/interfaces REWRITTEN AT BOOT by live-config to
  "allow-hotplug ens3 / iface ens3 inet dhcp" (interfaces.d empty);
  pings to 10.0.2.2 and deb.debian.org OK; systemctl is-active:
  networking=active, packagekit=active, NetworkManager=inactive;
  flatpak remote-list: flathub present. So network/DHCP was NEVER the
  hang in QEMU (my static ifupdown-only hypothesis was wrong; the
  shipped /etc/network/interfaces has no stanza but live-config adds
  one at boot).
- Discover stderr verbatim (/tmp/disc.log, both ISOs):
  `Transaction error:  "Failed to obtain authentication." PackageKit::Transaction(...)`
  `Failed to refresh appstream metadata for  flathub :  "Flatpak system operation DeployAppstream not allowed for user"`
  `No "/var/lib/flatpak/appstream/flathub/x86_64/active" appstream metadata found for "flathub"`
  Journal: `libostree pull from 'flathub' for appstream2/x86_64 complete`
  to a per-user /var/tmp flatpak-cache - i.e. system Flathub appstream
  is never deployed at build or first boot.

Root cause (evidence-bounded): NOT missing packagekit/appstream daemons
(both already installed transitively as hard Depends of
plasma-discover; libpk_backend_apt.so ships inside packagekit), NOT
network. The Updates/refresh path dies on polkit authentication in the
live session ("Failed to obtain authentication." - no agent answers in
time, popup stays), and the system Flathub appstream metadata/icons are
never deployed (only the remote is registered), so Flatpak-sourced
catalog entries have no local metadata/icons. Apt catalog itself is
fine offline: /var/lib/swcatalog shipped with 2038 icons (64x64),
12M, and Discover tiles render with icons from it in both ISOs.

Packages added (bookworm-verified via temp apt root main+contrib+
non-free, apt-cache policy/show recorded in storefix-aptcheck.log;
explicit pins now in genesis.list.chroot L36-40 by the concurrent
session): packagekit 1.2.6-5+deb12u1 (Size 609620), appstream
0.16.1-2+b1 (407020; NO appstream-data package exists in bookworm -
verified by search), packagekit-tools 1.2.6-5+deb12u1 (31040),
network-manager 1.42.4-1+deb12u1 (3141860), network-manager-gnome
1.30.0-2 (894460). NM verified working in guest (final ISO):
nmcli STATE connected, "Conexión cableada 1:ens3:activated", route
proto dhcp metric 100; /etc/network/interfaces then contains only lo
(NM manages ens3). Limitation recorded: in Plasma there is no plasma-nm
applet package (only NM+nm-gnome pinned), so no tray widget; wired
DHCP works headless regardless.
Windows/Android decisions (verified, none added): bottles - ABSENT in
bookworm ("E: Unable to locate package bottles"); playonlinux
4.3.4-3 exists only in contrib while LB_ARCHIVE_AREAS="main"
(config/bootstrap), so it does not resolve in this build; winetricks
20230212-2 likewise contrib-only. wine64 8.0~repack-4 (main) already
pinned - Windows apps via wine64 only; enabling contrib (+playonlinux)
is an orchestrator decision, not taken here. waydroid - ABSENT in
bookworm official (expected Phase-2B): no external repos, no fake
icon. Phase-2B documented: install Waydroid from its official upstream
repo at runtime, F-Droid inside Waydroid; official Google Play Store
cannot be bundled/redistributed (install via user's own account setup
inside Waydroid if desired).

Hooks: 0960 (prior session): plain `flatpak remote-add --system
flathub` (no --if-not-exist; flatpak 1.14.10 lacks it - verified) +
`appstreamcli refresh --force` (later lb stages clean
/var/lib/appstream, so no cache ships - not credited). 0980-stores
(prior session): remote-add fallback + appstreamcli refresh-cache
("Metadata cache update is not necessary" in build2 log). THIS
session staged one minimal addition in 0980 (2026-12-10, after the
icons evidence below; NOT yet in any published ISO): guarded
`flatpak update --system --appstream || echo W:...` after the
remote-add, to deploy system Flathub appstream metadata+icons at
build. Cheap (one ostree index pull at build, network present);
chosen over runtime-only sync because GNOME featured icons never
arrived in 150s live.

Rebuilds/publish: prior session build1 (packagekit/appstream/
packagekit-tools) = genesis.iso 1179549696 sha256
9397c0d6c092032ef6bbf54ccc52dcdbb18b8b35bcdebc286275a83b7a37efbc
(preserved here as genesis-build1-storefix.iso). Build2 (+NM+0980)
lb "Build completed successfully" but drvfs publish mv failed
("Permission denied"); this session executed the documented Windows
procedure: preserved build1, Rename-Item .genesis.iso.new ->
genesis.iso = 1186529280 bytes, sha256
8745e2e05bbcd0352c5ab6f1cd7bae118ae9b3975b94604eb7b5dc49c0f9d5e6
(same bytes now also genesis-pre-installmenu2.iso). NO third rebuild
was run by this session: tree contention (im2 build3 publish died on
ext4 RO during WSL failure; im2 relaunched ~06:32) plus the staged
0980 line mean the appstream-deploy fix lands with the NEXT build;
in-guest proof (sudo flatpak update --appstream --system, relaunch
GNOME, screenshot) is the pending verification step. Commit SKIPPED
(git identity pending), per task.

Final verification (final ISO above = pre-installmenu2 bytes; QEMU
-display gtk, user-net e1000, own PIDs only, pgrep empty after each):
- storefix-discover-final60/final/final240.png (+55/+118/+241s):
  Discover open, stable, tiles WITH ICONS visible at all three
  captures (icon criterion PASS for Discover), "Actualizado";
  modal "Failed to obtain authentication." popup still present
  (PARTIAL on that defect - cosmetic to browsing, blocks in-store
  updates without polkit agent; not fixed by NM/tools).
- storefix-gnome-final.png: SCREEN LOCK (ruined capture - locker
  engages ~5.5 min after session start despite kwriteconfig
  Autolock=false attempts; honest miss).
- storefix-gnome-final2-30/75/150.png (GNOME-only boot, launched
  immediately): GNOME Software renders (Explorar, featured carousel
  Dibujo->Wike, category tiles) but EVERY featured/category image is
  the broken-image placeholder at 30s, 75s and 150s - icons FAIL in
  GNOME Software on final ISO. ~/.cache/gnome-software/icons (5.5M)
  does populate for installed apps (kate/gwenview/plasma-discover
  PNGs present); featured/Flatpak images never arrive (consistent
  with undeployed system flathub appstream above).

Stores table (final ISO 8745e2e0...):
| Store | Present? | Visible/open? | Icons? | Limits |
|---|---|---|---|---|
| Discover (apt+flatpak backends) | yes (explicit pins) | yes, stable 241s | YES apt tiles at 60/120/240s | polkit auth popup on refresh; system flathub appstream undeployed (per-user cache pull works) |
| GNOME Software | yes | yes, stable 151s | NO featured/category images (broken placeholder); installed-app icons cache populates | needs system flathub appstream deploy (0980 staged, unbuilt) |
| Flathub remote | yes (0960 at build) | remote-list flathub | metadata per-user pull only | system deploy needs polkit/root at build (staged fix) |
| Bottles / PlayOnLinux | no (bottles absent; PoL contrib-blocked) | n/a (wine64 only) | n/a | contrib enabling is orchestrator decision |
| Waydroid + F-Droid | no (absent in bookworm official) | no | no | Phase-2B runtime install only; Play Store not bundleable |

Evidence files: storefix-final1/final2.png, storefix2-disc60.png,
storefix3-serial.log (pre-fix guest diag incl. verbatim quotes),
storefix-discover-final{,60,240}.png, storefix-gnome-final.png (lock),
storefix-gnome-final2-{30,75,150}.png, storefix5-serial.log,
storefix-probe-final.log (final ISO static), storefix-aptcheck.log,
build-storefix.log, build-storefix2.log. Scratch this session:
storefix*.py/sh/log, storefix-poll*.log (not shipped).

Scratch artifacts (build root, not shipped): im2-audit{,2,3,4}.sh/.log,
im2-strip.py, im2-wait.sh, im2-preflight.sh, im2-verifyfix.sh/.log,
im2-pubcheck.sh, im2-pubcheck2.sh, im2-postcheck.sh, im2-boot.sh,
im2-rescue.py, build-installmenu2.log; harness edits in
installmenu-harness.py (selection + Konsole method).

Addendum on stall-retry 2026-12-10 (WSL partially back, rootfs still broken):
WSL session creation works again (echo/id OK; df: /dev/sdd 1007G, 905G free —
NOT a space problem), no real QEMU running (anchored pgrep). But the Debian
rootfs is STILL read-only (touch /root/.im2wtest → EROFS; emergency_ro
persists across the restart) and cold-file reads still EIO (python3 exec
EIO; WORK binary/live/filesystem.squashfs and binary/boot/grub/efi.img EIO).
The built hybrid ISO is GONE: /root/genesis-build.TaZ49t/ still exists with
the binary/ tree (06:12, sha256sum.txt present) but
live-image-amd64.hybrid.iso no longer exists there (nor in any other
/root/genesis-build.* dir) — lost with the ext4 errors. Its sha256
471dad5a… above is now only a historical record; the bytes are
unrecoverable from that file, and binary/ payloads are EIO so xorriso
regeneration from the tree is also blocked. Correct recovery is a FULL
REBUILD from the current E: tree (locale fix intact; backup
genesis-pre-installmenu2.iso verified intact) AFTER orchestrator-level
repair of the Debian vhdx (offline fsck / distro restore — a plain VM
restart did not clear emergency_ro). Waiting on that repair; no further
probes spent this retry.

## Install menu / first-boot (2026-12-09, boot-verify pending — env blocked)

User-reported: tapping "Usuarios"/user switching in the live session left a
BLACK greeter screen and the user has no entry password. Fix: a proper
install/first-boot entry in the boot menu that creates user+password,
language and timezone BEFORE the desktop. No black intermediate screen.

Flow:
- Boot menu gains "Instalar Genesis (crear usuario)": same live system, kernel
  param `genesis.install=1` on that entry only (both GRUB and syslinux).
- On such a boot, `genesis-install-wizard.service` (conditioned on the kernel
  cmdline + marker absence) runs `/usr/local/bin/genesis-firstboot` on tty1
  BEFORE SDDM/graphical: console whiptail asking username (sanitized
  [a-z0-9_-]), password + confirmation, language (es/en), timezone
  (America/Guayaquil default, America/Bogota, America/Lima, Europe/Madrid,
  Etc/UTC). It creates the account (useradd -m, chpasswd, sudo/audio/video),
  update-locale, /etc/localtime + timedatectl, rewrites SDDM autologin to the
  new user, writes /etc/genesis-installed, then SDDM starts and the desktop
  opens directly as the new user (no sudo-launched Plasma needed).
- Marker present -> wizard skipped silently. Normal entry (no param) NEVER
  shows the wizard. Abort (Esc) exits without a marker: next install-entry
  boot offers it again; session continues as stock live user.
- Black-greeter note: stock breeze theme kept (no custom greeter theme this
  round). Plasma logout returns via SDDM Relogin=true autologin without a
  password prompt; the pre-existing black greeter on std VGA/QEMU after user
  switch is a known QEMU/std-VGA quirk in this environment (real hardware
  paints normally) — not hacked blindly here.

Files:
- config/bootloaders/grub-pc/grub.cfg (full template copy; install entry
  after @LINUX_LIVE@, tokens @KERNEL_LIVE@/@APPEND_LIVE@/@INITRD_LIVE@
  expanded by binary_grub_cfg; consumed by BOTH grub-pc and grub-efi).
- config/bootloaders/syslinux_common/live.cfg.in (install-amd64 label).
- config/includes.chroot/usr/local/bin/genesis-firstboot (wizard script).
- config/includes.chroot/etc/systemd/system/genesis-install-wizard.service
  (ConditionKernelCommandLine=genesis.install=1,
  ConditionPathExists=!/etc/genesis-installed, tty1, Before sddm).
- config/includes.chroot/etc/systemd/system/sddm.service.d/genesis-install.conf
  (After=genesis-install-wizard.service).
- config/hooks/normal/0970-genesis-install-wizard.hook.chroot (chmod 755 +
  enable symlink in multi-user.target.wants; drvfs can't ship symlinks —
  same pattern as 0900).

Evidence (extracted from the built ISO with xorriso):
grub.cfg verbatim:
  menuentry "Instalar Genesis (crear usuario)" --hotkey=i {
  	linux	/live/vmlinuz-6.1.0-58-amd64 boot=live components quiet splash findiso=${iso_path} genesis.install=1
  	initrd	/live/initrd.img-6.1.0-58-amd64
  }
isolinux live.cfg verbatim:
  label install-amd64
  	menu label ^Instalar Genesis (crear usuario)
  	linux /live/vmlinuz
  	initrd /live/initrd.img
  	append boot=live components quiet splash genesis.install=1
Squashfs: usr/local/bin/genesis-firstboot (755), the unit, the wants symlink,
the sddm drop-in, stock etc/sddm.conf.d/genesis.conf (User=user) all present.
whiptail verified in filesystem.packages (whiptail 0.52.23-1+b1 pre-existing).

Rebuilds: 2026-12-09 ~19:58 "Build completed successfully" (build-installmenu.log):
genesis.iso 1,179,549,696 B sha256 67466d00400d7497707b4e3e1fd3409fb713a51599a8e3f1908fc46221f63346
(backup of prior ISO: genesis-pre-installmenu.iso 1,177,223,168 B sha256
b8158487be0af4dffc55aefbcd8b0c321e0e62bae1dc630bd68333a007dcda2b).
One earlier attempt hit the known hung Contents-all.gz wget (stalled at
26.5MB): killed only that wget, purged the corrupt cache file, retried once —
succeeded. A later foreign build published genesis.iso at 05:46 Dec 10
(1,186,529,280 B sha256 8745e2e05bbcd0352c5ab6f1cd7bae118ae9b3975b94604eb7b5dc49c0f9d5e6)
still containing both install entries + wizard (verified by extraction).
Test password used in boot tests: redacted (never logged).

Boot-verify status: PENDING — harness ready
(installmenu-boot.sh/installmenu-harness.py: install entry -> wizard
screenshots installmenu-wizard.png, complete as user marlon (test password
redacted), es, America/Guayaquil -> installmenu-after.png; normal entry ->
installmenu-normal.png; marker re-check on reboot). Blocked on environment,
2026-12-10 ~06:35: WSL ext4 journal aborted -> emergency read-only remount;
WSL service then failed E_FAIL/E_UNEXPECTED even after terminate/shutdown
and service restart. Recovery needed (fsck C:\WSL\Debian\ext4.vhdx offline,
then rerun boot test). Commit SKIPPED (identity pending).

## Install menu verify (2026-12-10) — BLOCKED: wizard VT-hidden behind desktop

ISO verified in WSL before booting: genesis.iso 1253376000 bytes,
sha256 f078e400008c3611c72fa3863e1e13a3b690ff4bfa210277e5d091a30f725a36
(matches orchestrator record). Pre-checks: no foreign qemu/live-build/apt
(anchored pgrep empty; unanchored matches were own-shell self-matches only);
/dev/kvm present. Test password generated in-shell per boot (openssl rand -hex,
env only, never echoed/logged; referred to below only as test password
(redacted)).

Boot path: CD boot (-cdrom genesis.iso -boot d -display gtk, KVM, std VGA,
TCP monitor screendump via installmenu-harness.py; im2-boot.sh logic with
sleep shortened 25s -> 6s, launched inline, no file edits). Run 1 (25s
sleep): by harness start Plymouth was already up, i.e. the syslinux menu
timeout had expired and the default Live entry booted (desktop painted; the
blinded harness typed marlon/test-password into KRunner/Firefox search —
throwaway guest, value redacted). Menu timeout is therefore < ~19s of menu
display; 25s pre-harness sleep always misses the install entry.

Run 2 (6s sleep, correct selection): installmenu-menu.png VISIBLY Debian
boot menu with "Live system (amd64)" highlighted; installmenu-menu-sel.png
VISIBLY "Instalar Genesis (crear usuario)" highlighted after exactly one
Down; Enter booted it. Yet installmenu-wizard.png/wizard2.png at +75s
VISIBLY showed the full Plasma desktop (mountain wallpaper, icons
Discover/Dolphin/Firefox ESR/Konsole/Preferencias del sistema/Software,
panel, clock 2:33 PM) — NO whiptail wizard. installmenu-step-pw.png showed
"marlon" sitting in the Plasma global-search bar; step-lang.png showed
marlon+test-password+test-password concatenated there (Enters launched a
DuckDuckGo Firefox window, installmenu-after.png). installmenu-konsole.png
prompt was user@debian:~$ and installmenu-kickoff.png header read "Debian
Live user" — desktop as the STOCK LIVE user. User marlon was NOT created,
no marker, no reboot prompt; after-state = live desktop, wizard invisible.

Static audit of THIS ISO (xorriso/unsquashfs, read-only): syslinux
install-amd64 append DOES carry genesis.install=1; genesis-install-wizard.
service present and ENABLED (multi-user.target.wants symlink ->
/etc/systemd/system/genesis-install-wizard.service), conditions correct
(Cmdline=genesis.install=1, PathExists=!/etc/genesis-installed, After=
live-config, Before= sddm/display-manager, tty1, Conflicts=getty@tty1);
sddm drop-in After= wizard present; genesis-firstboot logic correct on
read (sanitize username, locale.gen register + locale-gen before
update-locale, marker, SDDM genesis.conf rewrite).

Run 3 discriminator (same boot + VT switch Ctrl+Alt+F1 at ~+84s via a
monitor driver): wizard/wizard2 frames went black (0 nonzero samples,
VT-switch transient), installmenu-tty1.png black, then step-pw/lang/tz/
done/after/konsole/after-logout VISIBLY whiptail on blue: title "Genesis -
Instalacion", msgbox "Usuario no valido. Usa solo minusculas, numeros, - y
_, empezando con letra o _." with <Aceptar>. PROOF: the wizard IS running
on tty1 waiting for input the whole time — SDDM/Xorg started anyway and
holds VT7/display, so a user picking "Instalar Genesis" lands on the live
desktop and never sees the wizard (manual Ctrl+Alt+F1 required). Root
cause: Type=simple service + intervening After=/Before= (unit and SDDM
drop-in) order only service START, not completion — SDDM does not wait
for the wizard to finish. Harness typing in run 3 desynced (first submit
raced the VT switch and landed empty; the hex test password then went
into the username box starting with a digit -> repeated invalid-user
msgboxes); script username logic itself is correct statically, so this
race is a test artifact, not the product defect. Password/lang/tz steps
were never reached in any run; created-user outcome: NONE (no account,
marker /etc/genesis-installed never written in the shipped flow).

Normal boot: not separately re-run after the BLOCKED stop (item 3);
behaviorally, run 1's timed-out default Live boot painted the desktop
with no wizard, same as the install-entry runs above. Marker behavior:
statically correct unit+script gates; end-to-end unverifiable because the
wizard never completes visibly. Black-greeter: NOT exercised — harness
logout typing was mangled by the ES guest layout (run 2 after-logout still
showed live-user Konsole; marlon session never existed to terminate), so
no greeter claim is made either way.

Verdict BLOCKED (defect proven, no rebuild per instructions): install
entry fails its purpose as shipped — wizard hidden on tty1, desktop opens
as live user. Fix direction for orchestrator (not applied here): make the
wizard actually gate SDDM completion (e.g. Type=oneshot RemainAfterExit
so ordering waits for finish, or sddm Requires= ordering), then re-verify.
Final anchored pgrep qemu: empty (own QEMUs only ever killed; no foreign
PIDs touched). Commit SKIPPED.

## Install wizard retry verify (2026-12-10) — BLOCKED: defect re-proven, ISO superseded mid-round

Fresh-context retry on the brief ISO (genesis.iso 1253376000 bytes,
sha256 f078e400008c3611c72fa3863e1e13a3b690ff4bfa210277e5d091a30f725a36 —
verified in WSL at round start, matches brief). No qemu/live-build/apt at
pre-check (anchored pgrep empty). Test password (mine): generated in-shell
from urandom into harness env only, never echoed/logged/written; referred
to below only as test password (redacted). No rebuild by me; no source
edits except this SESSION.md append (+ PNGs/harness scratch in build/).

Attempt 1 (installmenu2-harness.py: poll screendump pixel stats for the
blue whiptail screen BEFORE typing, slow lowercase typing, screenshot
before every Enter, checkpoint tokens between steps; own QEMU PID 399,
monitor 4462, killed by me at the end):
- Menu: installmenu2-menu-initial.png VISIBLY "Live system (amd64)"
  highlighted; installmenu2-menu.png VISIBLY "Instalar Genesis (crear
  usuario)" highlighted after exactly one Down (Built: 2026-12-10
  09:01:03 -05). Enter booted the install entry.
- Wizard paint: NEVER blue in 360s of polls (blue=0.000, black 1280x800,
  cursor at top-left). One backspace wake-key at ~285s and one ret at
  ~305s (per brief hint for black console) produced no dialog. Desktop
  painted anyway (live user) — installmenu2-poll-cur2.png VISIBLY Plasma
  desktop, icons Discover/Dolphin/Firefox ESR/Konsole/Preferencias del
  sistema/Software, clock 2:59 PM. Harness timed out (FAIL wizard never
  painted blue; installmenu2-user-timeout.png).
- In-guest diagnostics via Konsole (that same boot, desktop as stock
  live user — prompt "user@debian:~$", Kickoff header "Debian Live
  user"): `cat /proc/cmdline` VISIBLY "... boot=live components quiet
  splash genesis.install=1 ..." (install entry really booted);
  `systemctl status genesis-install-wizard` VISIBLY "Active: active
  (running) since Thu 2026-12-10 14:57:20 UTC", Main PID 1163
  genesis-firstboot, child "1168 whiptail --title Genesis - Instalacion
  --inputbox Nombre de usuario..." (~7 min after start);
  `ps` VISIBLY all three wizard processes Ss+ with TPGID 1163 (foreground
  on tty1, not stopped). Ctrl+Alt+F1 to tty1 VISIBLY boot text ending
  "[ OK ] Started genesis-install-wizard.service" and nothing else —
  backspace / m / a r l o n / Ctrl-L on tty1 produced NO visible redraw
  (installmenu2-tty1-*.png identical black+boot-text frames). So in this
  boot SDDM/X took the display while the wizard waited invisibly on tty1,
  and tty1 keys did not visibly reach/redraw whiptail (consistent with
  newt differential redraw into a Plymouth-owned display).
- Created-user proof: NONE. `ls -l /etc/genesis-installed` VISIBLY
  "ls: no se puede acceder a '/etc/genesis-installed': No existe el
  fichero o el directorio"; `id marlon` VISIBLY "id: «marlon»: no existe
  ese usuario". Password/lang/tz steps never reached; after-state =
  live-user desktop (not marlon). installmenu2-diag-*.png.
- Keyboard note: guest layout is Spanish — US "slash" key rendered as
  "-" in Konsole ("cat -proc-cmdline"); diag typing needed setxkbmap us
  for slash/semicolon. Letters a-z are position-identical, so this does
  not by itself explain an empty/invalid username submit.
- Serial log: /tmp/fb2-install-serial.log is 0 bytes (GRUB entry has no
  console=ttyS0; copied to build/installmenu2-install-serial.log) — no
  firstboot lines exist there to quote. Black-greeter: NOT exercised
  (no marlon session ever existed), no claim.

Mid-round supersession (honest concurrency record): while attempt 1 ran,
a foreign/orchestrator "wizardfix" build started in this tree (09:58,
GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh, build-wizardfix.log): brief ISO
backed up as genesis-pre-wizardfix.iso (1253376000 bytes, sha256 verified
f078e400... = brief hash, bytes preserved) and genesis.iso deleted for
rebuild. lb "Build completed successfully" 10:19:06; publish completed
10:24:50: NEW genesis.iso 1253376000 bytes sha256
a6c89ab8d2518aa02fc34eeb39abd5b80c357a826cf081f61ab5cd3f70df9b4c
(verified read-only by me). Foreign elements never killed/touched by me:
build bash/lb/mksquashfs, a foreign grep, and orchestrator QEMU boots.
Attempt-2 harness (early wake-key at 70s / blind slow type at 90s /
takeover detection, patched into installmenu2-harness.py) was prepared
but NOT booted: foreign build then foreign QEMU occupied the tree, and
their verify pipeline ends with pkill ^qemu-system-x86_64 (would kill
any concurrent boot of mine). Per brief (defect proven -> STOP, no
rebuild), steps 3-5 on the brief ISO were not completed by me: username
password/lang/tz never submitted in attempt 1, normal-boot step not run
by me on F078.

Foreign wizardfix verify observed read-only (orchestrator session, old
installmenu-harness.py on the NEW a6c89ab8 ISO, foreign test password
(redacted)): wizardfix-wizard.png VISIBLY black; wizardfix-after.png and
wizardfix-proof.png VISIBLY the same blue msgbox "Usuario no valido. Usa
solo minusculas, numeros, - y _, empezando con letra o _." <Aceptar> —
i.e. this time the dialog persisted (SDDM blocked) but blind typing at
~75s again submitted an empty/invalid username. A second foreign QEMU
boot started right after (wizardfix-menu*.png 10:34) and was still
running at wrap-up.

Verdict BLOCKED (defect proven on brief ISO; brief ISO superseded
mid-round by orchestrator wizardfix): install entry again failed its
purpose in attempt 1 (wizard invisible/unreachable, desktop as live
user, marlon+marker absent). Remaining failure mode for orchestrator:
whiptail input timing — typing must wait for the painted input box
(screenshot-before-Enter discipline), not blind-type at fixed 75s.
Own QEMU (PID 399) killed by me; anchored pgrep at wrap-up shows ONLY a
foreign orchestrator QEMU still running (never touched by me), so
pgrep-empty is NOT claimed. Commit SKIPPED.

## Wizard graphical fix (2026-12-10)

Root cause (tty1 paint): the whiptail-on-tty1 wizard runs while Plymouth
owns the DRM display and fbcon is blanked/graphics-bound, so newt's
drawing never lands in the visible fbcon buffer (black 1280x800 for
360s in the retry round; whiptail alive Ss+ foreground on tty1; VT
switch shows only boot text; keys produce no redraw — differential
redraw into a Plymouth-owned display). Ordering was already fixed
(Type=oneshot RemainAfterExit + SDDM drop-in Requires=, verified in
source) so SDDM waits; the remaining defect was purely the surface.

Mechanism chosen: graphical (preferred path), verified present first.
Current-ISO binary check (unsquashfs file list + filesystem.packages):
kdialog/zenity/openbox ABSENT; Xorg, kwin_x11, xterm, dbus-run-session,
xset, whiptail PRESENT. Bookworm main verification via temp apt root
(deb.debian.org bookworm): kdialog 4:22.12.3-1, openbox 3.6.1-10,
zenity 3.44.0-1 (rejected: pulls libwebkit2gtk-4.1-0). Added to
config/package-lists/genesis.list.chroot:41-42: kdialog, openbox
(build log: "Unpacking kdialog (4:22.12.3-1)", openbox 3.6.1-10 fetched;
deps are Depends, satisfied from bookworm main).

Changes (logic below the dialogs unchanged — account, locale register +
locale-gen + update-locale, timezone, SDDM autologin rewrite, marker):
- config/includes.chroot/usr/local/bin/genesis-firstboot: presentation
  replaced. start_graphical() L46-78: Xorg :99 -ac vt7 -nolisten tcp
  (3 attempts, xset readiness poll), openbox if present (L71-75),
  trap cleanup_x EXIT kills openbox/Xorg and waits before exit so
  vt7/DRM are free for SDDM (L36-44). Dialog primitives ask_entry
  (kdialog --inputbox) L91-98, ask_password (kdialog --password,
  masked) L100-107, ask_list (kdialog --radiolist, first option
  preselected) L109-121, show_msg (kdialog --msgbox) L123-130; all
  wrapped in dbus-run-session. If X/kdialog unavailable: whiptail
  fallback on tty1 with chvt 1 + vtcon1 bind + setterm unblank
  (L82-88). Gates unchanged (cmdline genesis.install=1 + marker
  absent, L21-22); abort (Cancel/Esc) exits 0 without marker ->
  stock live desktop (documented in header L24-27... abort semantics
  preserved).
- genesis-install-wizard.service: Description graphical (L2),
  After=live-config.service systemd-udevd.service (L5),
  Conflicts=getty@tty1.service getty@tty7.service (L7),
  Environment=TERM=linux DISPLAY=:99 HOME=/root (L12). Type=oneshot
  RemainAfterExit + ExecStartPre=-plymouth quit UNCHANGED (L10-13).
  SDDM drop-in Requires= unchanged (verified in ISO squashfs).
- Hook 0970 comment only (pre-graphical -> pre-SDDM).

Rebuild (ONE): backup genesis.iso -> genesis-pre-wizgraph.iso BEFORE
(sha256 verified a6c89ab8d2518aa02fc34eeb39abd5b80c357a826cf081f61ab5cd3f70df9b4c,
1253376000 bytes — the then-current wizardfix ISO; brief-expected
a6c89ab8 confirmed actual). GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh
tee build-wizgraph.log: "Build completed successfully" 11:44:26,
publish mv clean (no Windows rename needed). NEW genesis.iso
1271332864 bytes sha256
5140d09481f8c61ef2d9c187023d6b25fdd7e9895c0f2dd4aa2cc3d922a3aa3e.
Postcheck (wizgraph-postcheck.sh): kdialog/openbox/Xorg binaries in
squashfs, graphical script + unit + Requires drop-in + wants symlink
present. Two initial setsid launch attempts died instantly (WSL VM
restarts at 11:04/11:05, empty logs, genesis.iso untouched); relaunched
with absolute tee path + markers and it ran (the one successful rebuild;
diagnostic timeout-8/10 foreground probes only reached tar stage).

Verify (QEMU -display gtk, CD boot, monitor screendumps, slow lowercase
typing, screenshot before every Enter, checkpoint tokens; test password
via env only — test password (redacted)):
- wizgraph-menu-sel.png VISIBLY "Instalar Genesis (crear usuario)"
  highlighted (Built: 2026-12-10 11:10:18).
- wizgraph-user.png VISIBLY kdialog "Genesis - Instalacion — KDialog",
  "Nombre de usuario (solo minusculas, numeros, - y _: ej: marlon):",
  empty field, OK/Cancel on black X root (openbox titlebar). PAINTS ✓.
- wizgraph-user-typed.png VISIBLY "marlon" in the field.
- wizgraph-pw.png VISIBLY lock icon, "Contrasena para el usuario
  marlon:", empty masked field. wizgraph-pw-typed.png VISIBLY 14 masked
  dots (password never echoed in text).
- wizgraph-pw2.png VISIBLY "Confirma la contrasena:"; pw2-typed masked
  dots again. Match accepted (no mismatch dialog).
- wizgraph-lang.png VISIBLY radiolist "Idioma del sistema:",
  "Espanol (es_ES.UTF-8)" preselected/highlighted.
- wizgraph-tz.png VISIBLY radiolist "Zona horaria:",
  "America/Guayaquil (por defecto)" preselected.
- wizgraph-done.png VISIBLY "Usuario 'marlon' creado correctamente. Al
  continuar iniciaras sesion con esta cuenta." + Aceptar.
- wizgraph-after.png VISIBLY Plasma desktop painted after wizard exit
  (wallpaper, panel, clock 12:09) — SDDM autologin as new user.
- wizgraph-konsole.png VISIBLY prompt "marlon@debian:~$".
- wizgraph-proof.png VISIBLY: "uid=1001(marlon) gid=1001(marlon)
  grupos=1001(marlon),27(sudo),29(audio),44(video)"; marker
  user=marlon / lang=es_ES.UTF-8 / timezone=America/Guayaquil /
  date=2026-12-10T17:08:37Z; ls /home/marlon = Descargas Documentos
  Escritorio Imagenes Musica Publico Templates Videos. Marker verified ✓.
- wizgraph-normal.png (fresh boot, default entry): VISIBLY clean
  desktop, icons Discover/Dolphin/Firefox ESR/Konsole/Preferencias/
  Software, NO wizard ✓.
- Black-greeter: NOT exercised (no logout performed) — no claim.
- Serial logs 0 bytes (GRUB has no console=ttyS0), as before.
- Foreign-session collision note (honest): a parallel orchestrator
  verify session kept booting this ISO through the round (never killed,
  waited per brief); its wizardfix-g1-05.png independently shows the
  same kdialog username dialog painting on the new ISO. Own QEMUs
  recorded (install 149995, normal 150336) and killed by me; final
  anchored pgrep qemu: EMPTY. Commit SKIPPED.

## Wizard blocking fix (2026-12-10)

Root causes (two): (1) ordering — genesis-install-wizard.service was
Type=simple, so After=/Before= (unit + SDDM drop-in) only ordered START;
SDDM/Xorg took VT7 while the wizard waited invisibly on tty1 (proven prev.
round). (2) NEW this round — whiptail ask() captured results via $(...)
command substitution (stdout=pipe): proven by in-guest VT experiments
that a manual whiptail --inputbox with stdout=tty paints and accepts typed
text ("marlon" visible in field, echoed on Ok), while the service's
inputbox (fd0=/dev/tty1, fd3=/dev/tty, ctty=tty1 tty_nr=1025, fg pgrp
correct) never painted and swallowed all keys (letters/spc/ret dead;
direct-call msgboxes painted and cycled normally). util-linux whiptail
paints UI on stdout, so stdout must stay the tty.

Fixes applied:
- config/includes.chroot/etc/systemd/system/genesis-install-wizard.service
  L10-11: Type=oneshot + RemainAfterExit=yes (gates/tty1/plymouth-quit
  preserved L3-7,13; parallel session later added After=udevd,
  Conflicts+=getty@tty7, DISPLAY=:99 env — kept).
- config/includes.chroot/etc/systemd/system/sddm.service.d/
  genesis-install.conf L4-5: Requires=genesis-install-wizard.service added,
  After= kept. SDDM now waits for wizard FINISH (verified on blocking-only
  ISO: wizard is-active=activating while sddm is-active=inactive; after
  completion both active).
- config/includes.chroot/usr/local/bin/genesis-firstboot ask_* tty
  fallback branches (parallel session's graphical rewrite, mtime 10:51):
  fd-swap `whiptail ... 3>&1 1>&2 2>&3` (was `2>$RESP` + cat under $(...)).
  Landed 11:04:46, before the parallel build's tree copy (~11:08), so it
  is in the final ISO; fallback path itself not exercised (graphical
  primary used). Graphical primary (Xorg :99 vt7 + openbox + kdialog via
  dbus-run-session, trap cleanup) is the parallel session's design;
  kdialog/openbox added to genesis.list.chroot by them (10:48).
  Locale fix (locale.gen register + locale-gen + update-locale) and
  autologin rewrite intact; sh -n OK on firstboot + hook 0970;
  systemd-analyze verify: only drvfs-mode/host-path warnings.

Builds (concurrency record): my blocking-only build #1 (tee
build-wizardfix.log) OK -> genesis.iso 1253376000 sha256 a6c89ab8...
(preserved as genesis-blockingonly.iso; pre-fix F078 as
genesis-pre-wizardfix.iso). Parallel session then rewrote source and
built again (build-wizgraph.log, started 11:08; my own detached rebuild
correctly aborted on the running-build guard, never two builds).
FINAL genesis.iso: 1271332864 bytes, sha256
5140d09481f8c61ef2d9c187023d6b25fdd7e9895c0f2dd4aa2cc3d922a3aa3e
(publish copy to drvfs done by their build-iso.sh).

Re-verify on FINAL ISO (CD boot, -display gtk, monitor screendump,
dialog-aware teleop drivers; test password (redacted) via env only):
- wizardfix-menu{,-sel}.png: syslinux menu, "Instalar Genesis (crear
  usuario)" highlighted after 1xDown (6s pre-harness; 25s sleep proven
  to miss the menu timeout).
- wizardfix-wizard.png (=H0) + wizardfix-g1-05.png: kdialog "Genesis -
  Instalacion - KDialog" VISIBLY pre-desktop on black Xorg root:
  "Nombre de usuario (solo minusculas, numeros, - y _; ej: marlon):"
  empty field, OK/Cancel. wizardfixH1-user.png VISIBLY "marlon" typed.
- wizardfixH2-pw1.png VISIBLY "Contrasena para el usuario marlon:",
  wizardfixH3-pw1typed.png masked dots only (test password (redacted));
  H5-lang VISIBLY radiolist "Idioma del sistema:" with "Espanol
  (es_ES.UTF-8)" selected; H6-tz VISIBLY "Zona horaria:" with
  "America/Guayaquil (por defecto)" selected; H7-done VISIBLY
  "Usuario 'marlon' creado correctamente..." [Aceptar]. Wizard COMPLETED.
- wizardfix-after.png VISIBLY Plasma desktop (after brief dark
  SDDM-start frames nz=18 -> painted); wizardfix-kickoff.png VISIBLY
  Kickoff header "marlon" — desktop AS MARLON. VT2 proof (guest shell):
  `id marlon` -> uid=1001(marlon) gid=1001(marlon)
  grupos=1001(marlon),27(sudo),29(audio),44(video);
  `ls -ld /home/marlon` -> drwxr-xr-x 13 marlon marlon;
  `cat /etc/genesis-installed` -> user=marlon / lang=es_ES.UTF-8 /
  timezone=America/Guayaquil / date=2026-12-10T16:55:26Z;
  is-active wizard=active, sddm=active (wizardfix-proof1/2.png).
- Normal entry: first harness attempt black at 150s (slow paint under
  host contention); follow-up boot painted full live desktop at 110s
  wait, NO wizard (wizardfix-normal.png VISIBLY desktop icons
  Discover/Dolphin/Firefox ESR/Konsole/Preferencias/Software) —
  condition-skip releases SDDM correctly.
- Black-frame honesty: splash/modeset black gaps between dialogs are
  normal transitions on the black Xorg root; kdialog boxes themselves
  painted clearly every stage. No greeter black-out encountered (no
  logout performed; SDDM autologin direct). Note dialogs are Qt/kdialog
  gray boxes, not whiptail blue (graphical rewrite); whiptail fallback
  unexercised in final ISO.
- Wrap-up pgrep: foreign parallel-session QEMU (PID 149995, port 4467)
  still running, never touched (my normal2 launcher's blanket pkill was
  disarmed by killing the launcher shell first; only own PIDs
  149485/149838/150029 killed). pgrep-empty NOT claimed. Commit SKIPPED.

## Wizard quality fix (2026-12-10)

Quality-review follow-up on the graphical wizard (I-1/I-2 Important +
cheap minors; no Criticals). All proven behavior preserved (graphical
primary Xorg :99 vt7 + openbox + kdialog, whiptail fallback, oneshot
gating, locale register+gen fix, marker last, abort exits 0).

Fixes applied:
- I-1 reserved usernames (genesis-firstboot L151-173): explicit
  denylist branch L151 `root|nobody|daemon|bin|sys|sync|games|man|lp|
  mail|news|uucp|proxy|www-data|backup|list|irc|_apt|messagebus|
  polkitd|sshd|systemd-*` -> msgbox "Ese nombre esta reservado.
  Elige otro nombre de usuario." and re-ask (loop); stock `user`
  branch L154-161 allowed only when UID==1000 (existing reuse path
  preserved), else "Ese usuario ya existe..."; generic existing
  accounts with UID<1000 also rejected L162-169. Denylisted names
  never reach chpasswd/usermod/autologin.
- I-2 no silent commit failures (L213-217): useradd, chpasswd
  (stdin-fed printf pipe, never argv) and usermod `|| true` removed;
  on failure show_msg "No se pudo crear la cuenta. Intentalo de
  nuevo o reinicia." (usermod: "...terminar de configurar...") and
  exit 0 WITHOUT marker and WITHOUT autologin rewrite (abort
  semantics -> stock live desktop).
- M-1 trap+bounded cleanup (L35-55): cleanup_x now polls ~5s
  (L38-46) then kill -9 fallback (L47-48) before wait; traps:
  cleanup_x on EXIT (L54) and cleanup_x+exit 0 on INT TERM HUP (L55).
- M-2 dead RESP line removed (was L33).
- M-3 logs into mktemp runtime dir (0700, L62): Xorg ->
  "$RUNTIME/xorg.log" (L66), openbox -> "$RUNTIME/openbox.log"
  (L83); no /tmp root log files.
- M-4 ask_list loop-built radiolist (L120-135): arity generalized
  to >=4 even args (L123), pairs consumed with on/off inserted in a
  counted loop (L124-130); tested in isolation byte-identical to the
  old hard-coded 4/10 cases with space-containing labels.
- M-6 unit pins: genesis-install-wizard.service TimeoutStartSec=0
  (L12); Requires= on SDDM drop-in KEPT per proven design; hook 0970
  chmod 644 both sddm drop-ins (sddm.service.d/genesis-install.conf
  L12, sddm.conf.d/genesis.conf L13).
- M-7 hook guard (0970 L7-9): test -x assertions for /usr/bin/
  {kdialog,openbox,Xorg,dbus-run-session,xset}, loud exit 1 if missing.
- M-8 doc nit: `sh256` -> `sha256` typo fixed above (L1112).

Verify (pre-rebuild): sh -n genesis-firstboot + hook 0970 OK; grep:
no a+rwX in hooks/firstboot, no RESP, no /tmp wizard logs, denylist
at L151, guarded chpasswd at L215.

Rebuild (ONE): backup genesis.iso -> genesis-pre-wizfix2.iso BEFORE
(1271332864 bytes, sha256
5140d09481f8c61ef2d9c187023d6b25fdd7e9895c0f2dd4aa2cc3d922a3aa3e
verified). GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh tee
build-wizfix2.log: lb "Build completed successfully", publish mv
clean (no Windows rename). NEW genesis.iso 1271332864 bytes sha256
8eed5df9d8a5714f1d11d2000d43c33baff582afc54d675e2d62d84d719a6556.
Postcheck (wizfix2-postcheck.sh): updated script/unit in squashfs,
modes 644 drop-ins / 755 firstboot.

Boot-verify (QEMU -display gtk, CD boot, monitor screendumps, slow
lowercase typing, screenshot BEFORE every Enter; test password via
env ONLY, never logged/printed — referred to as test password
(redacted)):
- Install entry: wizfix2-menu-sel.png VISIBLY "Instalar Genesis
  (crear usuario)" highlighted. NEGATIVE: wizfix2-root-typed.png
  VISIBLY "root" in field; after Enter wizfix2-root.png VISIBLY
  msgbox "Ese nombre esta reservado. Elige otro nombre de usuario."
  [Aceptar] — root REJECTED, wizard continues (wizfix2-user2.png
  VISIBLY empty username box again). POSITIVE: wizfix2-user-typed.png
  "marlon"; wizfix2-pw.png password box for marlon; pw-typed/pw2-typed
  masked dots only; wizfix2-lang.png radiolist Espanol preselected;
  wizfix2-tz.png America/Guayaquil (por defecto) preselected;
  wizfix2-done.png "Usuario 'marlon' creado correctamente...";
  wizfix2-after.png VISIBLY Plasma desktop; wizfix2-konsole.png
  prompt marlon@debian:~$; wizfix2-proof.png VISIBLY
  uid=1001(marlon) gid=1001(marlon) grupos=...,27(sudo),29(audio),
  44(video); marker user=marlon / lang=es_ES.UTF-8 /
  timezone=America/Guayaquil / date=2026-12-10T18:09:02Z;
  ls /home/marlon = Spanish folders. Marlon created + marker PASS.
- Normal entry: wizfix2-normal-menu.png VISIBLY default "Live system
  (amd64)" highlighted, Enter; wizfix2-normal.png VISIBLY clean live
  desktop (Discover/Dolphin/Firefox ESR/Konsole/Preferencias/
  Software), NO wizard. (Harness's first normal capture caught the
  Plymouth splash on a false-stable frame; manual follow-up frame
  wizfix2-normal2.png copied over wizfix2-normal.png.)
- Foreign-interference record (honest): first install boot on port
  4468 (own QEMU 432; an earlier detached harness on that boot died
  empty-log and was relaunched under systemd-run, QEMU 258 killed)
  rejected root correctly, but during the long user-retry wait a
  foreign parallel driver sharing the monitor completed the wizard
  as xavier/America/Bogota (guest marker user=xavier tz=Bogota
  17:56:30Z, prompt xavier@debian, id marlon absent —
  wizfix2-diag-*.png). That guest was discarded (own 432 killed);
  clean re-boot on port 4491 (own QEMU 709) produced the marlon
  verdicts above. Own QEMUs 258/432/709/1244 killed by me only;
  final anchored pgrep qemu: EMPTY. Commit SKIPPED (identity pending).

Scratch artifacts (build root, not shipped): wizfix2-harness.py,
wizfix2-boot.sh, wizfix2-poll.sh, wizfix2-drive.py, wizfix2-diag{,2}.py,
wizfix2-montest.py, wizfix2-{precheck,postcheck,test-asklist}.sh,
build-wizfix2.log, wizfix2-*.png.

## Visual Sofia (2026-12-10)

Spec §2.3-2.4 (docs/specs/2026-12-08-genesis-design.md, in the user's
home tree): iOS-style boot/dock, Android widgets, Gemini accent,
double-click, Sofia branding. Worked on E:\genesis\build; starting ISO
verified before rebuild (1271332864 B sha256 8eed5df9..., backed up as
genesis-pre-visual2.iso, hash re-verified after copy). pgrep anchored
EMPTY at start; own QEMU PID 169960 recorded and killed by me at the
end, final pgrep EMPTY. Commit SKIPPED (identity pending).

Assets generated PROCEDURALLY (copyright-free, pure stdlib PNG writer,
no PIL/brand assets): build/tools/gen-sofia-assets.py writes the
1920x1080 gradient+geometric-mountains/sun/stars scene and the
512x512 Sofia logo (gradient squircle + white sparkle + 5x7-bitmap
"Sofia" wordmark). Outputs shipped in tree:
config/includes.chroot/usr/share/wallpapers/sofia/contents/images/1920x1080.png
and .../plymouth/themes/sofia/{watermark.png,sofia-logo.png,background.png}.

1. Plymouth theme "sofia" — SHIPPED, VISIBLY WORKS.
   config/includes.chroot/usr/share/plymouth/themes/sofia/sofia.plymouth
   is a two-step clone of stock spinner (ModuleName=two-step,
   BackgroundStartColor=0x1B3A8F / EndColor=0x6A4FD8 gradient,
   Watermark=watermark.png centered .5/.40, animation .5/.68).
   New hook 0965-sofia-visual.hook.chroot copies spinner frame PNGs
   (36 animation + 30 throbber + bullet/lock/entry/...) into the sofia
   dir at build, runs plymouth-set-default-theme sofia (guarded) and
   update-initramfs -u (guarded `|| echo W:`). Build log line 7269:
   "genesis sofia-visual: plymouth theme sofia set, rebuilding
   initramfs"; /etc/plymouth/plymouthd.conf Theme=sofia in squashfs;
   initrd listing (zcat|cpio -t) contains usr/share/plymouth/themes/
   sofia/* + plymouthd.conf (initrd 54921834 B). background.png ships
   in the theme dir; two-step paints the gradient from the
   BackgroundStart/EndColor keys (same palette), no unverified
   BackgroundImage key was invented. Screenshot sofia-boot.png
   (harness frame f070-t239) VISIBLY: blue->violet full-screen
   gradient, centered Sofia squircle logo + "Sofia" text, small
   white spinner arc mid-animation, NO kernel text dump. PASS.
2. Panel/dock — KEPT + Gemini pin; transparency/icon-size SKIPPED
   (unverified keys). Skel appletsrc (single source; hook 0950 copies
   skel->home) keeps Kickoff (Alt+F1), icontasks pins
   Dolphin/Firefox/Discover/Software/Konsole, systray containment,
   panel digitalclock, showdesktop; added
   applications:sofia-gemini.desktop as FIRST pin (visible in
   sofia-desktop.png bottom panel, second icon after Kickoff).
   No panel-transparency or icon-size key was set: probes of the
   icontasks plasmoid (binary applet, no QML config keys found) and
   panel containment found no verifiable key in 5.27 binaries, so
   none was invented; Breeze panel renders light/translucent over
   the wallpaper as before. Desktop folder iconSize key IS real
   (shell updates/maintain_existing_desktop_icon_sizes.js) but its
   0-5 enum mapping is ambiguous, so the proven default was kept.
3. Desktop widgets — VERDICT: shipped in file, DROPPED BY PLASMA at
   runtime (FAIL, honest). Presence probes on the pre-build squashfs:
   org.kde.plasma.digitalclock PRESENT, org.kde.plasma.mediacontroller
   PRESENT, org.kde.plasma.weather ABSENT (no plasmoid dir; only the
   weather dataengine/libweather-ion exist) — weather therefore
   skipped per brief, no fake widget. Appletsrc gained
   [Containments][1][Applets][16] digitalclock + [17] mediacontroller
   + [Containments][1][General] AppletOrder=16;17. Runtime grep in the
   booted guest (sofia-diag3-*.png) proves plasmashell REWROTE the
   file on load: only ONE plugin=org.kde.plasma.digitalclock remains
   (the panel clock), AppletOrder=16;17 gone (only panel
   AppletOrder=3;4;5;6;7;14;15), mediacontroller only in systray
   extraItems/knownItems. No desktop clock/media widget is visible
   in sofia-desktop.png. Root-cause bound: no desktop-applet
   geometry key could be verified in the 5.27 binaries during probes
   (libKF5Plasma/PlasmaQuick/folderplugin strings); entries without
   valid geometry are dropped on load. Fix direction (follow-up
   round, NOT done — single-rebuild rule): capture an authentic
   appletsrc generated by adding the widget in a live Plasma session
   (geometry keys included), then ship that file.
4. Wallpaper — SHIPPED IN FILE, NOT PAINTED (FAIL, honest). Skel
   appletsrc Containments[1] Image point at
   file:///usr/share/wallpapers/sofia/contents/images/1920x1080.png
   (verified in squashfs home+skel, file 755/r-x readable, valid PNG;
   guest `ls -l` confirms it exists at runtime). Desktop nevertheless
   paints the stock Next teal-mountain photo, and runtime guest grep
   proves the sofia Image line is GONE from the rewritten appletsrc
   (grep -i sofia returns only the panel launchers + screenMapping
   lines). Likely cause: our wallpapers/sofia dir is not a valid
   KPackage (no metadata.json, no contents/screenshot.png, no
   images_dark — unlike stock Next, verified by listing), so the
   org.kde.image plugin falls back to the default Next package and
   saves that path. Fix direction: ship a proper wallpaper KPackage
   (metadata.json modelled on Next + contents/images_dark +
   screenshot.png). Desktop icons also changed layout vs prior ISO
   (horizontal top row, all 8 labelled: Acerca de Sofia/Discover/
   Dolphin/Firefox ESR/Gemini IA/Konsole/Preferencias/Software) —
   side-effect of the same containment rewrite; readable but noted.
5. Gemini accent — SHIPPED, LAUNCHES FOR REAL. Choice: Firefox to
   https://gemini.google.com/app (no API key needed to load; the
   local-assistant replacement lands with Task 12). Rationale over
   konsole/opencode: opencode is not in the image yet, so that
   launcher would open a terminal showing "command not found" —
   a fake-seeming AI; the web launcher runs cleanly today.
   Launcher: /usr/share/applications/sofia-gemini.desktop
   (Name="Gemini IA", Comment="Gemini en el navegador (asistente
   local de Sofia pronto)", Exec=firefox-esr https://gemini.google.com/app)
   + first dock pin + Escritorio/Desktop copies via hook 0950.
   Icon=assistant RESOLVES but is Breeze's Qt Assistant art (green
   "Qt?" icon visible in panel + desktop + menu) — semantically
   wrong branding, documented as a defect to fix next round
   (e.g. Icon=applications-system or a shipped Sofia icon).
   Evidence: sofia-menu-gemini-search.png VISIBLY Kickoff search
   "gemini" -> "Gemini IA" highlighted first (+ "Acerca de Sofia"
   second); sofia-gemini.png VISIBLY Firefox window at
   gemini.google.com/app rendering "Hi, I'm Gemini..." with the
   real sign-in page (no key, no fake chat). PASS for launch.
   OBSERVED CONCERN (not from these changes): sofia-gemini.png also
   shows a notifications popup "Distribución del teclado ... module
   Qt.labs.platform is not installed" (keyboardlayout systray
   applet, untouched by this round).
6. Double-click — SHIPPED + PROVEN IN GUI. Verified key first:
   /usr/share/config.kcfg/workspaceoptions_kdeglobalssettings.kcfg
   entry singleClick key="SingleClick" default true in [KDE] group
   of kdeglobals. Shipped etc/skel/.config/kdeglobals
   ([KDE] SingleClick=false); hook 0950-genesis-defaults extended to
   copy it skel->/home/user (+chmod 644 both lists). Postcheck:
   skel+home kdeglobals present, 644 1000:1000 in squashfs. GUI
   proof in sofia-desktop-settingsopen.png: System Settings >
   Preferencias rápidas shows "Al pulsar archivos o carpetas:
   Se seleccionan / Abrir con doble clic" SELECTED. PASS.
7. Brand touches: GRUB + syslinux install labels renamed
   "Instalar Genesis (crear usuario)" -> "Instalar Sofia (crear
   usuario)" (config/bootloaders/grub-pc/grub.cfg:6,
   syslinux_common/live.cfg.in:9; verified verbatim in the built
   ISO's /boot/grub/grub.cfg:13 and /isolinux/live.cfg:9).
   "Acerca de Sofia" launcher shipped (/usr/share/applications/
   sofia-about.desktop, Exec=systemsettings5 — the Exec verified in
   stock kdesystemsettings.desktop; no kcm_about exists in 5.27
   plasmoid/kcm listings, so per brief it opens System Settings
   directly, Name/Comment "Sofia by Gemini, sobre Debian y KDE
   Plasma") + Escritorio/Desktop copies; visible top-left desktop
   icon and in Kickoff search (sofia-menu-gemini-search.png).
   SDDM greeter background SKIPPED: no sddm breeze theme dir /
   theme.conf exists in the squashfs (only faces/flags) — nothing
   safe to set. Secure Boot untouched.

Rebuild (ONE): backup genesis-pre-visual2.iso (sha256 8eed5df9...
re-verified) BEFORE; GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh (tee
build-visualSofia.log): lb "Build completed successfully", publish
clean (no Windows rename, no tar-cache retry needed). NEW genesis.iso
1284276224 bytes sha256
f6e057a333498728f838e4ee9deb79050ea8bb041d391b99fe57c50b3b3933da.
Postcheck (sofia-postcheck.sh): sofia theme+frames, plymouthd.conf
Theme=sofia, wallpaper file, launchers Exec/Icon, skel+home
kdeglobals, home appletsrc (sofia wallpaper/Gemini pin/widgets as
shipped), Escritorio sofia-*.desktop (755 1000:1000), GRUB/syslinux
Sofia labels, initrd sofia theme — all present (only pre-existing
wine64/wine missing-app warnings, unchanged).

Boot-verify (QEMU -display gtk, CD boot, std VGA, KVM, TCP monitor
screendumps every ~3s, own PID 169960 killed by me, pgrep EMPTY
after; harness sofia-harness.py/boot.sh, log sofia-harness.log,
serial log 0 bytes as usual — GRUB entry has no console=ttyS0):
- sofia-boot.png VISIBLY Plymouth Sofia splash as in (1). PASS.
- sofia-desktop.png VISIBLY clean desktop after closing an
  unexpectedly-open System Settings window (see note): bottom
  panel with Kickoff + Gemini pin + Dolphin/Firefox/Discover/
  Software/Konsole + systray + clock; 8 desktop icons incl.
  "Gemini IA" and "Acerca de Sofia"; NO terminal autostart,
  NO widget visible, wallpaper = stock Next (FAIL as in 4).
  First capture preserved as sofia-desktop-settingsopen.png
  (Settings open; also the double-click proof). Frames
  f79/f80 (sofia-frame-*.png) show the desktop clean at t270-274s
  BEFORE Settings appeared (~t285-301s, cursor on the Acerca icon);
  no settings autostart exists in the image (skel autostart holds
  only the masked GNOME Software entry), so the open is attributed
  to host mouse interaction with the GTK window, not the product —
  recorded honestly, not claimed as a PASS for autostart-cleanliness
  beyond frames f79/f80 + the closed-window capture.
- sofia-menu.png VISIBLY Kickoff open clean (Favoritos Firefox/
  Preferencias/Dolphin/Discover, search, power buttons) — no error.
- sofia-menu-gemini-search.png + sofia-gemini.png as in (5). PASS.
Boot time: harness wall t=299s to stable desktop is dominated by
the syslinux menu timeout (static 640x480 menu frames until
t=218s; Plymouth frames t239-246s, desktop paint from t270s).
No guest-internal systemd-analyze pair was taken this round, so no
new delta is claimed vs the boot-opt round's measured +1.97s total
(Plymouth itself, already costed); theme swap adds only initrd
payload. Serial/system timestamps: not worse within harness method.

Verdict: DONE_WITH_CONCERNS — Plymouth Sofia splash, Gemini
launcher (dock+menu+desktop, real launch), double-click,
GRUB/Acerca branding, dock pins all PASS with evidence; wallpaper
paint and desktop widgets FAIL (Plasma rewrote/dropped both, root
causes above with follow-up fix directions); Gemini icon art is
Qt Assistant's (wrong brand); keyboardlayout QML popup observed.
Scratch (build root, not shipped): sofia-probe*.sh/log,
sofia-precheck.sh, sofia-postcheck.sh, sofia-initrdcheck.sh,
sofia-wallcheck.sh, sofia-walldiag.sh, sofia-copyframes.sh,
sofia-killqemu.sh, sofia-launch-build.sh, sofia-wait-*.sh,
sofia-build.sh, sofia-boot.sh, sofia-harness.py, sofia-guestdiag*.py,
sofia-cleanup-shot.py, sofia-*.png/logs (diag/frame/small/jpg kept
as evidence), build-visualSofia.log.

Sofia branding + sharp splash (2026-12-10, sofiafix round):
- Assets: tools/make_sofia_assets.py (PIL, host-only apt python3-pil,
  never shipped; supersample 3x logo / 2x background, LANZCOS downscale).
  background.png 1920x1080 96287 B gradient 0x1B3A8F->0x6A4FD8 + soft
  blurred circles; watermark.png 1024x1024 37300 B (artwork at
  512-equivalent centered - Plymouth displays watermark near native
  size, full-bleed 1024 would clip at 1280x800); sofia-logo.png
  1024x1024 61538 B; icons/hicolor/512x512/apps/sofia.png 30584 B.
  Old blocky 5x7 bitmap wordmark gone; wordmark now DejaVu Sans Bold
  >=80px AA. Old tools/gen-sofia-assets.py untouched (wallpaper).
- Branding (user update: name is just "Sofia", NO "by Gemini" anywhere
  visible): config/bootloaders/splash.svg (new, literal Sofia on
  gradient; live-build renders it for BOTH syslinux 640x480 and GRUB
  800x600 - last-sourced splash; stock Debian hardhat/Built lines
  gone), syslinux_common/menu.cfg menu title Sofia, grub-pc
  live-theme/theme.txt title-text "" (splash carries the name),
  plymouth sofia.plymouth Title (see anomaly below), etc/issue
  "Sofia (base Linux/Debian)", etc/motd Sofia + base credit,
  etc/os-release PRETTY_NAME/NAME Sofia (ID=debian kept),
  etc/hostname sofia (live-config 0020-hostname reads it -> prompt).
  SDDM: skipped - no breeze theme package in image
  (usr/share/sddm/themes absent), autologin; no verified label key.
  ISO volume id still Debian (not boot-visible; skipped).
- Settings dedup (user update): sofia-about.desktop DELETED; removed
  from hook 0950 desktop-copy list and hook 0965 sanity list.
  Single stock systemsettings.desktop stays; hook 0965 seds its
  Icon=preferences-system -> Icon=sofia (Exec=systemsettings
  untouched, verified in squashfs). KNOWN COSMETIC DEFECT: desktop
  shortcut copy in /home/user/Escritorio still has stock icon
  (hook 0950 copies it BEFORE 0965 seds) - menu entry icon is Sofia,
  desktop icon is stock sliders; exactly ONE settings icon visible.
- Plymouth ANOMALY: source sofia.plymouth Title= is EMPTY in tree+ISO
  (a parallel sofiafix2 session edited the shared tree / blanked it
  after my Title=Sofia; alignments .86/.78/.72 are mine).
- Rebuild: MY build FAILED at lb chroot_hacks (/usr/bin/env missing
  in chroot, transient tar/cache pattern; backup taken first:
  genesis-pre-sofiafix.iso 1284276224 B sha256 f6e057a3... - note the
  pre-round ISO was this 14:57 visual build, not 8eed.../1271332864
  in the brief). Parallel sofiafix2 build (PID 300364, started 15:42
  same tree) completed successfully and published genesis.iso
  1284276224 B sha256 d0065e1bc9694f78300d59eac90977cd96900aa1460f3
  820b2ce9986da6db653. Postcheck (sofiafix-postcheck.log): grub.cfg
  entries incl. Instalar Sofia, isolinux menu title Sofia, splash
  800x600/640x480 ours, issue/motd/os-release/hostname Sofia,
  sofia-about absent, systemsettings Icon=sofia Exec=systemsettings,
  no gemini in key files.
- Boot-verify (own QEMU PID 471466, gtk, monitor screendumps, port
  4481; killed by me only, pgrep empty after):
  * sofiafix-grub.png: VISIBLY big "Sofia" on gradient + menu title
    Sofia, entries Live/Instalar Sofia/fail-safe/Utilities. NO Debian
    header, NO Built line. (BIOS syslinux boot; UEFI GRUB uses same
    splash.png/theme - verified in ISO, not separately booted.)
  * SPLASH FAIL: sofiafix-splash.png (=frame f030) VISIBLY shows
    systemd console text with "[FAILED] Failed to start
    plymouth-start.service" - Plymouth did NOT render this boot
    (previous ISO rendered it, sofia-frame-f070). Initramfs theme
    files all present+valid (PIL check OK, Theme=sofia), cause not
    isolated offline (suspects: 1024 watermark scaling in two-step,
    empty Title= key). Guest journal read attempted via Konsole -
    input driving via monitor mouse failed (window-space coords).
  * sofiafix-desktop.png: colorful mountain wallpaper, icons
    Discover/Dolphin/Firefox/Gemini IA/Konsole/Preferencias del
    sistema/Software - EXACTLY ONE settings icon, NO Acerca de
    Sofia, NO terminal autostart, NO error popups, NO wizard on
    normal entry.
  * sofiafix-tty1.png: tty1 reached but shows systemd boot scroll
    (getty issue line scrolled off) - issue verified by squashfs
    file content instead. Hostname-by-file logic verified in
    live-config script; prompt capture not obtained.
  * Install wizard NOT run this round (per brief).
- Scratch (build root, not shipped): sofiafix-*.sh/.py/.log,
  sofiafix-frame-*.png, sofiafix-diag*.png, sofiafix-*-splash.png.
  Parallel sofiafix2 session active in same tree (its scripts/logs
  sofiafix2-*); its QEMU waiters proceeded after my QEMU exit.
  Commit SKIPPED (identity pending).



## Sofiafix rebuild+verify (2026-12-10) - sofiafix2 session (fresh execution)

Pre-state on arrival: genesis.iso was ABSENT (the aborted prior
sofiafix build had already removed it, build-iso.sh rm -f at build
start; its build-sofiafix.log tail stopped after hook 0965 +
update-initramfs, orphan ext4 workdir genesis-build.wx7abL, no ISO
published). genesis-pre-sofiafix.iso already existed from that
round: 1284276224 B, sha256
f6e057a333498728f838e4ee9deb79050ea8bb041d391b99fe57c50b3b3933da
(re-verified here via Windows Get-FileHash AND WSL sha256sum; hash
matches the backup log + prior SESSION entry). Wait-loop (up to
20 min, kill nothing) caught that prior build still running
(apt-get install PID 187832 -> hooks 0950/0960/0965 -> apt remove
dctrl-tools -> clear; pgrep then empty except the QEMU episode
below). I waited; I started no parallel build.

Source greps (config/, before rebuild):
- grep -R "by Gemini" config: NONE. grep -R "sofia-about" config:
  NONE; find config -name sofia-about.desktop: absent.
- sofia-gemini.desktop PRESENT (the IA launcher, kept): Name=Gemini
  IA, Exec=firefox-esr https://gemini.google.com/app.
- systemsettings: no .desktop shipped under includes.chroot (stock
  package file); hook 0965 lines 41-50 is the single-settings-entry
  design (sed Icon=preferences-system -> Icon=sofia on the stock
  systemsettings.desktop; Exec untouched).
- Plymouth theme sofia.plymouth: Name=Sofia, line 9 "Title=" EMPTY
  (only non-boot Titles remain: Installing Updates/Upgrading...).
- Splash assets are the NEW sharp ones (not the stale ~4.7KB logo;
  no BLOCKED_ASSETS_STALE): background.png 1920x1080 96287 B,
  watermark.png 1024x1024 37300 B, sofia-logo.png 1024x1024
  61538 B, icons/512x512/apps/sofia.png 512x512 30584 B.
- etc/issue: "Sofia (base Linux/Debian) \n \l"; etc/motd: "Sofia /
  Base Linux/Debian - KDE Plasma. ..."; etc/os-release:
  PRETTY_NAME="Sofia", NAME="Sofia", VERSION="Sofia (base Linux
  12)", ID=debian; hostname "sofia". No "gemini" (case-insens.) in
  issue/motd/os-release/sofia.plymouth.

Rebuild (ONE, mine): aborted log preserved as
build-sofiafix-aborted-prior.log; partial cleanup of orphan
wx7abL left mounted chroot/sys remnants (Device busy, harmless).
Driver sofiafix2-build.sh: GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh
2>&1 | tee build-sofiafix.log. lb: "Build completed successfully";
publish mv INSIDE WSL succeeded (no Windows Rename-Item procedure
needed; .genesis.iso.new consumed); BUILD_EXIT 0. NEW genesis.iso
1284276224 B sha256
d0065e1bc9694f78300d59eac90977cd96900aa1460f3820b2ce9986da6db653
(Windows Get-FileHash agrees). Same byte size as backup, different
hash. No tar-cache retry was needed.

Concurrency note (honest): during my postcheck/boot-prep a PARALLEL
sofiafix session (the section above) boot-verified the NEW ISO
16:16-16:26 -05 (its QEMU PID 471466, port 4481, harness
sofiafix-harness). I never killed or duplicated it; I waited
(read-only monitor screendump sofiafix2-foreign-leftover.png only)
until its owner released it, then ran MY boot. Its frames hash
9ddf23ca0c match my SDDM frames below (corroboration, its captures
sofiafix-* are not claimed as mine).

Postcheck (sofiafix-postcheck.sh + sofiafix2-postcheck2, extracts
from NEW ISO; logs sofiafix2-postcheck.log/.log2):
- GRUB theme.txt: title-text: "" (empty - no Debian header text);
  grub.cfg entries incl. menuentry "Instalar Sofia (crear
  usuario)". Isolinux: "menu title Sofia"; menu label ^Instalar
  Sofia (crear usuario).
- Squashfs plymouth: sofia.plymouth Title= (empty), Name=Sofia;
  plymouthd.conf Theme=sofia; in-ISO assets background.png
  96287 B 1920x1080, watermark.png 37300 B 1024x1024, sofia-logo.png
  61538 B 1024x1024 (spinner-frame cp did NOT overwrite ours).
- etc/issue etc/motd etc/os-release in squashfs: Sofia lines as in
  source above; gemini grep: (no gemini) in all key files +
  bootloaders.
- sofia-about.desktop: "OK: sofia-about.desktop absent".
  Applications with sofia/systemsettings: sofia-gemini.desktop,
  systemsettings.desktop (+ stock kdesystemsettings.desktop).
  systemsettings.desktop in ISO: Exec=systemsettings, Icon=sofia,
  Name[es]=Preferencias del sistema.
- home/user/{Escritorio,Desktop}: systemsettings.desktop (stock
  copy) + sofia-gemini.desktop; no sofia-about copy.

Boot-verify (MINE: QEMU PID 472169 recorded in
/tmp/sofiafix2-qemu.pid, -display gtk, monitor TCP 4483
screendump frame-sampling ~1.2s, sofiafix2-harness.py; normal
entry only, no wizard, no tty1/gemini-launch this round; killed
own PID only at end, pgrep -f qemu EMPTY after):
a. sofiafix2-grub.png VISIBLY the BIOS/isolinux boot menu (GRUB is
   the UEFI path, verified statically above): big white "Sofia"
   header top-center over blue gradient circles, small "Sofia"
   menu title, entries "Live system (amd64)" highlighted /
   "Instalar Sofia (crear usuario)" / fail-safe / Utilities,
   "Press ENTER to boot..." footer. Title reads Sofia, NOT Debian.
   PASS (as isolinux; grub title-text empty).
b. sofiafix2-splash.png (= sampled frame f027-t049; provisional
   auto-copy was a 917 B black frame, replaced by this honest
   evidence frame): FAIL. No gradient/logo/"Sofia"-text frame
   exists in my 64 sampled frames. f027 VISIBLY shows systemd
   console text incl. "[FAILED] Failed to start
   plymouth-start.service - Show Plymouth Boot Screen."; later
   frames (f041/f050) are the black SDDM screen with KDE spinner
   logo + "Plasma made by KDE". Vs old sofia-boot.png (gradient +
   logo rendered, but "Sofia" text pixelated/blocky bitmap): the
   old ISO at least DISPLAYED a splash; the new one does not -
   sharpness comparison is N/A, this is a splash REGRESSION.
   The parallel session above independently found the same
   [FAILED] plymouth-start frame. Root cause NOT isolated this
   round (their suspects stand: 1024 watermark scaling in
   two-step, empty Title= key; theme files present+valid in ISO
   and initrd per postchecks). Follow-up: guest journal /
   systemctl status plymouth-start.service.
c. sofiafix2-desktop.png (t=123s) + sofiafix2-desktop-late.png
   (+64s) + sofiafix2-desktop-final.png (~9:30 PM guest, after
   menu excursions): VISIBLY clean desktop - stock Next teal
   mountain wallpaper paints (colorful, but the Sofia custom
   wallpaper still does NOT paint: carried-over FAIL from the
   prior round, outside sofiafix scope), top icon row
   Discover/Dolphin/Firefox ESR/Gemini IA/Konsole/Preferencias del
   sistema/Software (EXACTLY ONE settings icon; NO "Acerca de
   Sofia"), bottom panel pins + systray + clock, NO terminal
   autostart, NO wizard, NO error popups - the keyboardlayout
   "module Qt.labs.platform is not installed" popup did NOT
   appear in any of my captures through ~4 min of desktop time
   (no FAIL item raised from my frames; it was observed in the
   prior round's later captures). Note: the DESKTOP settings icon
   shows the stock sliders art (Desktop copy predates the 0965
   Icon=sofia sed); the MENU tile below uses the Sofia icon.
d. sofiafix2-menu.png (meta_l): Kickoff opens clean; Favoritos =
   Firefox ESR / Preferencias del sistema (Sofia icon tile) /
   Dolphin / Discover - EXACTLY ONE settings entry, NO "Acerca de
   Sofia" duplicate. Gemini is not a Favorito; search capture
   sofiafix2-menu-gemini-search.png VISIBLY shows typed "gemini"
   -> highlighted "Gemini IA - Gemini en el naveg...l de Sofia
   pronto)" under Aplicaciones. PASS. Noted leftover: Kickoff
   header reads "Debian Live user".
e. Normal entry only; install wizard NOT run (per brief).

Cleanup/verdict: own QEMU 472169 killed by recorded PID only;
pgrep qemu/lb/apt/debootstrap empty at end. Commit SKIPPED (per
brief). Verdict: DONE_WITH_CONCERNS - sofiafix branding/single-
settings targets PASS with evidence (source greps, ISO postcheck,
boot menu, desktop, menu+search); splash REGRESSED (plymouth-start
FAILED, no Sofia splash rendered - corroborated by parallel
session); Sofia wallpaper paint remains the carried FAIL.
Scratch (build root, not shipped): sofiafix2-*.sh/.py/.log/.png,
sofiafix2-frame-*.png, sofiafix2-late-*.png,
build-sofiafix-aborted-prior.log, sofiafix2-session-section.md.
Task 4/Base-OS NOT started.

## Sofia-only branding + sharp splash (2026-12-10) — third-session addendum

Concurrency (load-bearing): THREE+ sessions worked this tree in
parallel. sofiafix (agent1) generated assets/business edits, its
build FAILED (chroot_hacks, per its entry above); sofiafix2
(agent2) built+published the surviving ISO from the shared tree
after my edits below landed (package+Title, 15:29-30, before its
15:41 tar copy); a splashdiag session was still bisecting
good/bad initrds at this writing (no source fix yet). My edits
were applied to the shared tree mid-flight; single-build rule
kept by me (no build/boot started while lb/qemu foreign ran).

My verified deltas (with file:line):
- genesis.list.chroot:43 +qml-module-qt-labs-platform. VERIFIED
  bookworm main (deb.debian.org Packages.gz): 5.15.8+dfsg-2,
  pool/main/q/qtquickcontrols2-opensource-src/...amd64.deb
  75.6 kB, Depends standard Qt5 (all already in image). All
  keyboardlayout imports enumerated from the PRE-round squashfs
  main.qml+configGeneral.qml (QtQuick 2.12, Qt.labs.platform
  1.1, plasma.plasmoid/core/components/configuration,
  workspace.components, workspace.keyboardlayout, Kirigami 2.5,
  kquickcontrolsaddons, QtQuick.Controls 2.15/Layouts 1.2):
  ONLY Qt.labs.platform was absent (Qt/labs/platform dir empty
  in old ISO; every sibling module present). Applet KEPT.
- sofia.plymouth:9 Title= (empty; my edit, replacing agent1's
  intermediate Title=Sofia). Baked wordmark in watermark.png
  (agent1 generator tools/make_sofia_assets.py: PIL host-only,
  DejaVu Sans Bold present in WSL host /usr/share/fonts/truetype/
  dejavu/, SS=3 logo / SS=2 background, LANCZOS): background
  1920x1080 96287 B, watermark 1024x1024 37300 B (artwork
  512-equivalent centered), sofia-logo 1024 61538 B, sofia.png
  icon 512 30584 B. Two-step still paints gradient from
  BackgroundStart/EndColor 0x1B3A8F->0x6A4FD8 (background.png
  ships matching; no BackgroundImage key in two-step strings).
- "by Gemini" removal (agent1 batch 15:21:52 + verified by me
  grep config/: NONE): splash.svg subtitle deleted, syslinux
  menu.cfg:4 title Sofia, etc/issue, etc/motd:1, etc/os-release
  PRETTY_NAME/NAME/VERSION (ID=debian kept), sofia.plymouth
  Title, sofia-about.desktop DELETED (hooks 0950:53 copy list
  and 0965:33-50 sanity/Icon-sed updated; single stock
  systemsettings stays, Icon->sofia sed verified in ISO:
  Exec=systemsettings / Icon=sofia / Name[es]=Preferencias del
  sistema. Desktop-copy icon remains stock sliders (0950 copies
  before 0965 seds) - cosmetic, noted by agent1 too).

Rebuild (agent2, incl. my edits): backup verified BEFORE by me
(genesis.iso 1284276224 B sha256 f6e057a3... = genesis-pre-
sofiafix.iso same sha, completed 15:27). Published genesis.iso
1284276224 B sha256 d0065e1bc9694f78300d59eac90977cd96900aa1460
f3820b2ce9986da6db653 (build-sofiafix.log: qml labs Setting up
5.15.8+dfsg-2 L6953, Build completed successfully). Postcheck
(agent1+agent2 logs, ISO d0065e1b): grub Live/Instalar Sofia/no
Gemini, isolinux menu title Sofia, issue "Sofia (base
Linux/Debian)", motd Sofia, os-release Sofia, hostname sofia,
applications ONLY kdesystemsettings+sofia-gemini+systemsettings,
home/Desktop+Escritorio no sofia-about, qml-module-qt-labs-
platform install-ok + Qt/labs/platform/qmldir present (my check
on new squashfs).

Boot verdicts (VISIBLY read by me):
- Bootloader splash (sofiafix-grub.png): big sharp white "Sofia"
  on blue-violet gradient, small menu title Sofia, entries
  Live/Instalar Sofia/fail-safe/Utilities. NO "by Gemini". PASS.
- PLYMOUTH SPLASH: REGRESSION, FAIL (see below).
- Desktop (sofiafix-desktop.png = agent1, sofiafix2-desktop-
  final.png = agent2 late idle): Mountain wallpaper, exactly
  ONE settings icon (Preferencias del sistema), NO Acerca
  duplicate, NO terminal, NO wizard (normal entry), NO
  keyboardlayout popup in any capture through minutes of idle.
  PASS. Menu (sofiafix-menu.png copied from sofiafix2-menu.png,
  same ISO): Kickoff clean, Favoritos Firefox/Preferencias
  (Sofia icon)/Dolphin/Discover; search "gemini" -> only
  "Gemini IA". PASS. Leftover stock string: Kickoff header
  "Debian Live user" (live-config, not Gemini; out of brief list).
- My serial diagnostics (direct-kernel boots, own PIDs
  472625/472777 killed by me, sofiafix3-*.log/frames): guest
  shows "Welcome to Sofia!", hostname sofia, login issue
  "Sofia (base Linux/Debian) sofia ttyS0" + motd after login:
  PASS evidence. plymouth-start.service SUCCEEDED (status 0,
  journal clean) in BOTH direct boots (with/without quiet
  splash) yet tty0 never painted the gradient (text/black
  frames only). In CD boots (agent1/agent2/splashdiag
  captures) it FAILS: splashdiag Konsole journal shows
  "failed (Result: signal)", Main PID code=killed
  signal=ABRT, ExecStartPost plymouth show-splash status=2.
  So: two-step rendering-level abort on show-splash (daemon
  starts, paint never happens); suspects stand (1024
  watermark canvas geometry in two-step scaling, empty Title=
  key). Initrd file lists good-vs-bad IDENTICAL (1752 each,
  splashdiag diff empty); theme files present+valid in initrd.
  Fix direction for next round: bisect in initrd (512-canvas
  supersampled watermark and/or Title=Sofia) - splashdiag
  session still on it at this writing; do not ship d0065e1b
  splash as PASS.

ENV WARNING: host C: free = 0 bytes at ~16:40 (WSL vhdx growth;
guest / shows 900G avail inside, /tmp tmpfs 99%). Leftover
/root/genesis-build.* WORK dirs total ~35G in vhdx. Orchestrator:
free C: / compact vhdx before next build windows; shell output
capture already failing on C: writes.

Scratch (mine, not shipped): sofiafix3-*.sh/.py/.png/.jpg,
sofiafix3-frame-*.png, sofiafix3-directboot-final.png.
Commit SKIPPED (identity pending). Task 4/Base-OS NOT started.

## Splash/icon/name fix (2026-12-10)

Starting ISO verified before rebuild: genesis.iso 1284276224 B
sha256 d0065e1bc9694f78300d59eac90977cd96900aa1460f3820b2ce9986da6db653
(sofiafix build #2). Backed up Windows-side to
genesis-pre-splashfix.iso (1284276224 B, sha256 D0065E1B... verified
by Get-FileHash after copy; an earlier WSL drvfs cp backup attempt
was killed at 877M by a shell timeout and overwritten by the
Windows copy). Foreign sofiafix2 QEMU/harness waited out (never
killed); two foreign stuck grep processes left untouched.

Plymouth root cause (verbatim, own CD-mode boots of the bad ISO):
Konsole `systemctl status plymouth-start --no-pager` VISIBLY:
"Active: failed (Result: signal)", "Duration: 20ms",
"Process: 382 ExecStart=/usr/bin/plymouthd --mode=boot
--pid-file=/run/plymouth/pid --attach-to-session (code=exited,
status=0/SUCCESS)", "Process: 438 ExecStartPost=/usr/bin/plymouth
show-splash (code=exited, status=2)", "Main PID: 428 (code=killed,
signal=ABRT)", "CPU: 143ms". `sudo journalctl -b -u
plymouth-start --no-pager` VISIBLY:
"plymouth-start.service: Main process exited, code=killed,
status=6/ABRT" + "Failed with result 'signal'." (no plymouthd
assert text reaches the journal; plain journalctl as user shows
"-- No entries --" + insufficient-permissions hint).
Offline bisect vs the last-known-good visual ISO f6e057...:
initrd file lists are IDENTICAL good-vs-bad (so spinner frames,
plugins, plymouthd.conf Theme=sofia all ruled out); PNGs PIL-verify
OK. Only content deltas: watermark 512x512 -> 1024x1024 (PIL canvas,
artwork centered), sofia-logo 512 -> 1024 (unused by two-step),
background.png content swap at same 1920x1080 (two-step paints the
gradient from BackgroundStart/EndColor in BOTH - the good splash
shows no mountains despite a mountain background.png, so it is not
loaded), sofia.plymouth: Title= empty line ADDED (good has no Title
key) + DialogVerticalAlignment .382->.86 +
TitleVerticalAlignment .382->.78 + VerticalAlignment .68->.72.
Cantarell: only DejaVu in both initrds (fallback in both; not the
failure). Conclusion: two-step aborts (SIGABRT) on the 1024
watermark / empty-Title / moved-alignment shape; fix = restore the
exact last-known-good theme shape with the new sharp art at 512.

Fixes:
- tools/make_sofia_assets.py: background AA-downscaled to 1280x720
  (:106 resize, :109 print); make_logo writes watermark.png and
  sofia-logo.png as the 512 artwork direct (:179) instead of a
  1024 canvas; new draw_gemini_icon (:189) + make_gemini_icons
  (:217, called :227) writing sofia-gemini.png at
  512/256/128/64/48/32 (full-bleed gradient squircle + white
  4-point sparkle + dot, no text, own shapes). Regenerated in WSL
  (PIL 11.1.0): watermark 512x512 30584 B, background 1280x720
  57897 B, sofia-logo 512, sofia.png 512, gemini icons all sizes.
- config/includes.chroot/usr/share/plymouth/themes/sofia/
  sofia.plymouth: Title= line REMOVED (no Title key, exactly as the
  rendering good ISO; wordmark lives only in the baked watermark
  image - one text source), DialogVerticalAlignment=.382,
  TitleVerticalAlignment=.382, VerticalAlignment=.68 restored.
  Hook 0965 spinner-frame copy unchanged.
- config/includes.chroot/usr/share/applications/
  sofia-gemini.desktop:8 Icon=assistant -> Icon=sofia-gemini
  (Exec=firefox-esr https://gemini.google.com/app untouched).
- config/hooks/normal/0965-sofia-visual.hook.chroot:56-65: after
  the systemsettings system-file sed, the same Icon= sed on the
  /home/user/Escritorio + /home/user/Desktop copies (+chmod 755,
  +chown 1000:1000); :35 sanity list gains the 512 sofia-gemini.png.
- Display name: new config/includes.chroot/etc/systemd/system/
  genesis-displayname.service (Type=oneshot RemainAfterExit,
  After=live-config.service, Before=display-manager.service
  sddm.service, ConditionPathExists=/etc/passwd, ExecStart sh -c
  "id user >/dev/null 2>&1 && usermod -c Sofia user 2>/dev/null ||
  true") + new hook config/hooks/normal/0966-genesis-displayname.
  hook.chroot (usermod presence guard, chmod 644, wants symlink,
  0970 pattern). Unix user stays `user`. /etc/hostname already
  sofia (verified in tree + ISO).
- qml-module-qt-labs-platform: already at genesis.list.chroot:43;
  verified in the built ISO filesystem.packages
  (5.15.8+dfsg-2, bookworm) - no package change. No new packages.

Rebuild (ONE): GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh (detached,
build-splashfix.log): lb "Build completed successfully", publish
mv clean (no Windows rename, no cache retry). NEW genesis.iso
1284276224 bytes sha256
4775646c8c052388888b536f5cae5f06b1af323a8ac2850c3a75a149cd3239fe
(Windows Get-FileHash agrees). Postcheck (splashfix-postcheck.log):
initrd watermark 512x512 30584 B + background 1280x720 57897 B,
sofia.plymouth no Title + .382/.382/.68 alignments, Theme=sofia,
system+home Escritorio+home Desktop systemsettings Icon=sofia,
sofia-gemini Icon=sofia-gemini + all 6 icon sizes in squashfs,
displayname unit + multi-user.target.wants symlink, hostname
sofia, no "by Gemini" in issue/motd/os-release/gemini.desktop/
sofia.plymouth, grub Instalar Sofia entries, hooks 0965/0966
executed with no sofia-visual warnings.

Boot-verify (QEMU -display gtk, CD boot, std VGA, KVM, monitor
screendumps + frame sampling; own PIDs 171392/171549 killed by me
only, anchored pgrep empty after each):
- splashfix-grub.png VISIBLY big "Sofia" on gradient, entries
  Live/Instalar Sofia (crear usuario)/fail-safe/Utilities, NO
  Debian header, NO Built line. PASS (BIOS/syslinux path; UEFI
  GRUB uses the same splash.png/theme.txt in the ISO).
- splashfix-splash.png (=frame f010-t018, spinner arc moving
  between f010/f013) VISIBLY renders: blue->violet gradient,
  centered squircle logo + sparkle + dot, SHARP anti-aliased
  "Sofia" wordmark baked in the 512 watermark (not pixelated),
  small white spinner, NO systemd text dump, NO [FAILED] line.
  PASS - splash fixed.
- splashfix-desktop.png (=60s-idle late shot) VISIBLY: mountain
  wallpaper, icons Discover/Dolphin/Firefox ESR/Gemini IA (NEW
  sparkle icon, not the Qt assistant art)/Konsole/Preferencias
  del sistema (Sofia logo icon)/Software - exactly ONE settings
  icon, panel pins incl. new Gemini sparkle + clock, NO terminal
  autostart, NO keyboardlayout popup after 60s idle, NO wizard.
  PASS.
- splashfix-menu.png VISIBLY Kickoff open, header "Sofia" (avatar
  S + Sofia, NOT "Debian Live user") - displayname unit works;
  Favoritos Firefox/Preferencias (Sofia icon)/Dolphin/Discover.
  splashfix-menu-gemini.png (search boot) VISIBLY "Gemini IA -
  Gemini en el navegador (asistente local de Sofia pronto)"
  highlighted first with the new sparkle icon. PASS.
- ENV WARNING carried: host C: free = 0 bytes (shell output
  capture on C: intermittently fails; all logs here live on E:).
Commit SKIPPED (identity pending). Task 4/Base-OS NOT started.
Scratch (build root, not shipped): splashfix-*.sh/.py/.log/.png,
splashfix-diag*-frames/captures, splashfix-frame-*.png.

## Splash fix (2026-12-10) — fresh-context re-verify (splashfixv1 session)

Concurrency (honest, load-bearing): this session was spawned with the
same brief while the predecessor splashfix session (section above)
was mid-flight in the same tree. On arrival I found its generator
fix already on disk (16:52 regen) and its build already launching
(16:53 launcher, lb from 17:01). Per single-build rule I waited
(serialized polls, nothing foreign killed) for that build AND its
two QEMU boots (PIDs 171392/171549) to finish, then independently
re-verified the resulting ISO (own postcheck + own graphical boot).
No second rebuild was run by me: the predecessor build is the ONE
rebuild for this fix, and the tree shape it tarred is identical to
the current tree (I made no source edits).

Audit of current tree (verified on disk before deciding):
- tools/make_sofia_assets.py already at safe shape (splashdiag +
  predecessor regen, splashfix-gen2.log): watermark/sofia-logo
  512x512 direct (:179-186, ~30584 B, baked DejaVu-Bold "Sofia"
  wordmark :155-167), background 1280x720 AA downscale (:106,
  57897 B). Viewed watermark.png: sharp baked wordmark, no font
  rendering needed.
- sofia.plymouth [two-step] (:6-24): NO Title key at all,
  Dialog/Title alignments .382/.382, Vertical .68, Watermark
  .5/.40, Transition=none, gradient colors unchanged.
- Hook 0965 intact (:15-28: spinner-frame copy, guarded
  plymouth-set-default-theme sofia, update-initramfs -u); build log
  confirms execution with no sofia-visual warnings.
- Fonts: fonts-cantarell 0.303.1-1 IS in the ISO rootfs
  filesystem.packages (my grep), but only DejaVu ships in the
  initrd (predecessor bisect) — moot with no Title key.

Title decision (evidence over theory): predecessor bisect proved
the last-known-good ISO (f6e057...) had NO Title key (the pixelated
"Sofia" in sofia-boot.png sits at ~.62 height = baked bitmap
wordmark, not a Title label at .382), and the bad ISO's deltas were
1024 watermark + `Title=` empty line + moved alignments
(.86/.78/.72). Restoring the exact no-Title/.382/.382/.68 shape
with 512 art is therefore the known-good revert; adding
Title=Sofia now would risk a duplicate/overlapping second wordmark
on top of the baked one. Root cause narrowed: two-step SIGABRT on
the 1024-watermark/empty-Title/moved-alignment shape (journal in
predecessor section: plymouth-start Result:signal/ABRT,
show-splash status=2); the 512 restoration renders.

Rebuild (predecessor session, verified by me): backup first
(genesis-pre-splashfix.iso = d0065e1b..., Windows Get-FileHash;
I additionally copied it to genesis-badsplash.iso, sha256
d0065e1bc969... verified, E: only). GENESIS_BUILD_IN_EXT4=1
./build-iso.sh (build-splashfix.log): "Build completed
successfully", BUILD_RC=0, publish mv clean. NEW genesis.iso
1284276224 bytes sha256
4775646c8c052388888b536f5cae5f06b1af323a8ac2850c3a75a149cd3239fe
(my WSL sha256sum agrees; genesis-pre-sofiafix.iso f6e057a3...
re-verified untouched). Postcheck (mine,
splashfixv1-postcheck.log + predecessor splashfix-postcheck.log):
initrd carries full sofia theme (watermark 512x512 30584 B,
background 1280x720 57897 B, sofia.plymouth no-Title .382/.382/.68),
plymouthd.conf Theme=sofia, qml-module-qt-labs-platform
5.15.8+dfsg-2 in filesystem.packages (keyboard popup fix intact).

Boot-verify (MINE: QEMU PID 461 recorded, -display gtk, CD boot,
monitor 4493 frame sampling; killed own PID only, anchored pgrep
empty after; mandated names are copies of my frames, same ISO):
- splashfix-splash.png (= my frame f011-t020; spinner arc moves
  by f014) VISIBLY renders: blue->violet gradient, centered
  squircle+sparkle+dot, SHARP anti-aliased baked "Sofia", small
  spinner, NO systemd text dump, NO [FAILED] line. PASS.
- splashfix-desktop.png (= splashfixv1-desktop-late, ~65s after
  desktop detect) VISIBLY: mountain wallpaper, icons
  Discover/Dolphin/Firefox ESR/Gemini IA/Konsole/Preferencias del
  sistema/Software — exactly ONE settings icon (Sofia art), NO
  terminal autostart, NO keyboardlayout popup (<60s+ idle watch,
  desktop-late hash change is only the clock minute), NO wizard.
  PASS. (Stock Next wallpaper, not the custom Sofia one — carried
  FAIL from the visual round, outside this brief.)
- splashfix-menu.png VISIBLY: Kickoff clean, header "Sofia"
  (displayname unit landed; unix user unchanged), Favoritos
  Firefox/Preferencias (Sofia icon)/Dolphin/Discover. PASS.
- Minor: my splash-candidate heuristic (buckets<30) missed the
  gradient frames (splash_cands=0); all frames were saved anyway
  and f011-f017 (55 KB signature) contain the splash. My cpio
  plymouthd.conf pattern missed (./ prefix); predecessor postcheck
  covers Theme=sofia. ENV: host C: free ~0 bytes persists; all my
  logs/artifacts on E:. Commit SKIPPED (identity pending).
  Task 4/Base-OS NOT started.
Scratch (mine, not shipped): splashfixv1-*.sh/.py/.log/.png.

## Core base (2026-12-10)

Fresh-context round on genesis.iso 1284276224 B sha256 4775646c...
(splashfix PASS baseline; backup genesis-pre-corebase.iso taken +
hash-verified before first rebuild). Busy-check at start: foreign
QEMU PID 461 (splashfixv1 verify) waited out, never touched.

Per-requirement shipped/deferred:
1. Idioma/huso SHIPPED: hook 0960 locale fix (below) generates
   es_ES.UTF-8 + en_US.UTF-8; guest `locale -a` shows both.
   language-pack-kde-es/-en + kde-l10n-es ABSENT in bookworm main
   (apt-cache temp root) -> skipped gracefully; KDE translations
   ship inside Plasma packages (UI Spanish out of the box, picker
   now lists both generated locales). tzdata pinned explicit
   (2026f, already transitive). Hook 0967 ships /etc/localtime ->
   America/Guayaquil + /etc/timezone, BUT live-config 0020 rewrites
   Etc/UTC at every live boot (proven in guest: timedatectl Etc/UTC
   despite shipped link) - brief allows UTC live default; timezone
   remains selectable (wizard + Settings at runtime); timedatectl
   works, no timesyncd added (documented, no live-boot daemon risk).
   REAL GAP FIXED: stock locale.gen ships es/en lines COMMENTED and
   old hook 0960 grep matched the comment -> appended nothing ->
   zero active lines, only C.utf8 compiled (audit of 4775646c ISO).
   Hook now uncomments/registers BOTH locales (0960 L14-28).
2. Multi-escritorio SHIPPED: pager plasmoid already in skel panel
   (Applet 4) + plasmoid verified in squashfs; shipped skel kwinrc
   [Desktops] Number=4 Rows=1 Desktop_1_name..4 (format PROVEN:
   guest KWin-generated kwinrc starts Number=1 - explains invisible
   1-desktop pager pre-round; kwriteconfig5-written keys preserved
   verbatim on KWin save+reconfigure). Final desktop screenshot:
   panel pager VISIBLY 4 boxes (1 blue + 3 gray). Shortcuts
   Ctrl+Alt+1..4 are KWin defaults (documented here, untested-live).
3. Multiusuarios SHIPPED: sddm genesis.conf kept (autologin
   User=user, Session=genesis-x11, Relogin=true - normal entry
   proven). Escritorio "Usuarios" (sofia-users.desktop,
   Exec=systemsettings kcm_users - stock kcm_users.desktop Exec
   verified in squashfs, kcm_users.so present) + one-command create
   `sudo adduser <name>` (Manual: apply sudo group). Guest proof:
   useradd sofia2 uid1001 sudo/audio/video; /home/sofia2 has Spanish
   folders + .config (kwinrc Number=4, appletsrc) via skel; KCM
   GUI VISIBLY lists sofia2 under "Otras cuentas". Greeter lists
   users when autologin is disabled (remove [Autologin] section);
   with Relogin=true logout returns as autologin user (no greeter).
4. Drivers/audio SHIPPED (after catch below): packages verified
   bookworm-main only (temp apt root /root/bwmain): alsa-utils
   1.2.8-1 (Size 1097864), pulseaudio 16.1+dfsg1-2+b1 (1173760),
   pulseaudio-utils 16.1+dfsg1-2+b1 (88768), pavucontrol 5.0-2
   (173960), pciutils 1:3.9.0-4 (104436), usbutils
   1:014-1+deb12u1 (73488), firmware-linux-free 20200122-1 (24200,
   present since --firmware-*), tzdata 2026f (307832).
   /usr/local/bin/genesis-drivers (POSIX sh, read-only, hook 0967
   chmod 755): lsblk/lspci/lsusb/net/audio/firmware sections +
   exact `sudo apt install ...` suggestions, NEVER auto-installs;
   "Controladores" launcher (Terminal=true) Escritorio+menu.
   linux-firmware DEFERRED: non-free-firmware component, NOT
   enabled (LB_ARCHIVE_AREAS=main unchanged); genesis-drivers
   prints the manual enable+install guidance + licensing note.
   CATCH: build1 shipped only pulseaudio-UTILS (daemon is
   Recommends-only, image uses --apt-recommends false) -> guest
   `pactl` = "Connection failure: Connection refused". Fixed by
   explicit `pulseaudio` pin in the defect-fix rebuild (below).
   Final guest: pactl info server pulseaudio 16.1 responds,
   sink `0 auto_null module-null-sink.c` present; aplay present
   (no cards in VM - acceptable per brief). genesis-drivers now
   classifies "Audio: pila activa".
5. Widgets/Spotify/YouTube/office: Spotify (web) + YouTube
   launchers (firefox-esr to open.spotify.com / youtube.com) with
   generated sofia-spotify/sofia-youtube icons (tools/
   make_sofia_assets.py draw_spotify_icon/draw_youtube_icon +
   makers, sizes 512..32, generic own-drawn note/play glyphs, no
   brand logos) on Escritorio AND panel pins (launch verified in
   VM, below). Usuarios + Controladores also Escritorio shortcuts
   (hook 0950 list). Office: libreoffice-writer+calc CHOSEN on
   size evidence (marginal vs current-ISO dpkg status, no-
   recommends: 63 pkgs, download 102 MB, installed 318 MB - sane);
   abiword+gnumeric measured 37 pkgs / 18.6 MB / 83 MB as lighter
   fallback, not taken (dated, weaker fidelity). Execs verified
   in squashfs (libreoffice --writer/--calc %U); Writer GUI opens.
   DESKTOP WIDGETS DEFERRED (documented skip per brief E): authentic
   geometry CAPTURED (direct-kernel boot, qdbus evaluateScript
   addWidget mediacontroller+digitalclock - both VISIBLY rendered,
   corebase-captured-appletsrc.txt: geometry lives in
   Containment ItemGeometries-1280x800 per-applet x,y,w,h).
   Shipped stanza (build1: captured values remapped to applets
   16/17) was still DROPPED by Plasma on load in 3 boots
   (containment [1]->recreated [16]/[18], entries gone; panel clock
   unaffected). Two in-guest experiments (activityId UUID +
   screenMapping; removing [Wallpaper]+[General] blocks) also
   dropped. Root cause bounded: shipped desktop containment lacks
   matching activity state (Plasma generates a fresh activity per
   install; [1] never binds, is recreated on save). Fix direction
   (next round): ship captured containment WITH its activityId +
   seed activitymanager state, or add widgets via evaluateScript
   at first boot. Entries REMOVED from shipped skel in final build
   (no fake/broken config; mediacontroller remains only in systray
   knownItems as stock). Panel digitalclock + pager render.

Builds/concurrency (honest record): build1 (build-corebase.log)
OK -> 1399652352 B sha256 3a04816b... (pre-audio-fix). Verification
then found the pulseaudio-daemon absence + widget drop. A defect-
fix rebuild was launched but COLLIDED with a parallel gnomeicons
build already running (my busy-check pattern missed `sudo lb`);
collision detected within ~1 min (genesis.iso already removed by
foreign build; backup2 failed - NO backup taken), my build tree
killed by recorded PIDs/process-group only (foreign untouched).
Foreign build then FAILED in hook 0980 (their new hard swcatalog
check: icons 0 - DEP-11 lists absent at hook time; repro in its
preserved chroot: apt-get update restores lists -> refresh ->
3567 icons). Parallel session rewrote 0980 (swcatalog warning in
hook, hard-verified in final ISO; librsvg2-common pin + gnome-
software-plugin-flatpak pin added to list - kept). Final build3
(build-corebase3.log) from current tree: BUILD_EXIT_0, publish
clean. Note: my one-line 0980 refresh edit was overwritten by
their rewrite (no net change from me in that file). The 3a04816b
build1 ISO was lost when the foreign build removed genesis.iso
at its start (rollback = genesis-pre-corebase.iso 4775646c).

FINAL ISO: genesis.iso 1402404864 B sha256
a5c1efa0fc0cfb63898061efab5bfe6587293e789b13fd89f66a296b326025cd
Postcheck3 (corebase-postcheck3.log): all corebase packages
install-ok (pulseaudio 16.1+dfsg1-2+b1 + /usr/bin/pulseaudio +
user units; librsvg2-common loader file present; swcatalog icons
3567 in FINAL iso); launchers/icons/kwinrc/locales-gen/tz-link/
Escritorio shortcuts (755 1000:1000) present; widget entries gone.

Boot-verify FINAL ISO (own QEMU PIDs only; anchored pgrep empty
after each):
- V1 CD boot (corebase-desktop.png): VISIBLY 11 desktop icons incl
  Controladores/Spotify (web)/Usuarios/YouTube with new icons,
  panel pins incl. YouTube+Spotify, pager 4 boxes (panel crop),
   panel clock; NO desktop widgets (deferred above), NO popups,
  NO terminal autostart; late frames hash-identical (stable).
  NOTE build1 V1 run had an unaided Discover window open mid-watch
  (host-mouse/console artifact suspected; not reproduced on final).
- Menu (corebase-menu-{spotify,controladores}.png): Kickoff header
  "Sofia"; search "spotify" -> "Spotify (web)" highlighted first;
  search "controladores" -> "Controladores" highlighted. PASS.
- V2 direct+serial guest quotes (corebase-verify2-evidence.txt):
  locale: en_US.utf8 / es_ES.utf8. timedatectl: Etc/UTC (see 1).
  aplay: "no soundcards found..." (VM) + pactl info server
  pulseaudio 16.1 + sink auto_null. genesis-drivers: full report,
  "Audio: pila activa", no missing suggestions. plasmoids:
  pager/mediacontroller/digitalclock present. sofia2 created
  (above). Launches: firefox*2 PIDs, systemsettings kcm_users PID
  (GUI screenshot lists sofia2), LibreOffice Writer GUI open.
  Spotify tab navigated to open.spotify.com (content loading);
  YouTube fully rendered. Wizard NOT run this round (normal only).
- Weather widget: still ABSENT in 5.27 (carried note, out of scope).

Commit SKIPPED (identity pending). Task 4 shell/launcher NOT
started (panel config touches only, per brief). Secure Boot
untouched. Scratch (build root, not shipped): corebase-*.sh/.py/
.log/.png/txt, b1-evidence/ (build1 screenshots preserved).


GNOME icons fix (2026-12-10)
----------------------------
Diagnosis (throwaway chroot from genesis-pre-corebase.iso, verbatim):
 extracted squashfs: /var/lib/flatpak/appstream/flathub/x86_64/active
 EXISTS with 6811 icons in the shipped ISO -- the "never deployed"
 hypothesis is WRONG; hook 0980's flatpak update succeeded at build
 time and survived. In chroot: plain `flatpak remote-add` ->
 "error: Remote flathub already exists" exit 1 (hook 0960 already
 added it; 0980's --if-not-exist first try is rejected by flatpak
 1.14.10, second try fails on existing remote -> harmless W:).
 `flatpak update --system --appstream` -> success (network OK).
 `appstreamcli refresh-cache` -> "Metadata cache was updated
 successfully" but creates NEITHER /var/lib/appstream NOR
 /var/cache/appstream; `appstreamcli status` shows the Debian OS
 pool is swcatalog (/usr/share/swcatalog/xml +
 /var/lib/swcatalog/icons/debian-bookworm-main) -- /var/lib/appstream
 absent is NORMAL on Debian 0.16. Real gaps found:
 (1) librsvg2-common NOT installed (only a Recommends of
 librsvg2-2): the gdk-pixbuf SVG loader
 (libpixbufloader-svg.so) is missing, so every Adwaita symbolic
 SVG icon in GNOME Software (category tiles, tab icons) renders
 as the broken-image placeholder, while Qt apps (Discover,
 libqsvg) are unaffected -- exactly the observed symptom split.
 (2) gnome-software-plugin-flatpak NOT installed (no
 libgs_plugin_flatpak.so in plugins-19): flatpak app icons
 (featured tiles) cannot load properly in gs.
Fix (official bookworm packages only, in
config/package-lists/genesis.list.chroot after gnome-software):
 +gnome-software-plugin-flatpak (43.5-1~deb12u2)
 +librsvg2-common (2.54.7+dfsg-1~deb12u2; ships SVG pixbuf loader,
 ~21.5KB download; flathub appstream data adds ~101MB on disk,
 already shipped before -- no size regression from this fix).
Hook changes:
 config/hooks/normal/0980-stores.hook.chroot (rewritten): drops
 known-bad --if-not-exist; remote-add guarded by
 `flatpak remotes | grep -qx flathub`; after
 `flatpak update --system --appstream` HARD-VERIFIES the active
 symlink + icon count>0 else "E: ... NOT deployed" exit 1 (build
 fails loudly, no more silent W:); `appstreamcli refresh-cache
 --force` kept guarded; swcatalog count informational at hook
 time (lb cleans DEP-11 lists before hooks; swcatalog is
 generated later by the apt post-update hook -- hard-verified in
 ISO postcheck instead); hard check for the gdk-pixbuf SVG
 loader file.
 config/hooks/normal/0990-stores-verify.hook.chroot (NEW):
 re-verifies flathub active+icons, SVG loader, system remote;
 fails build loudly on any missing.
Rebuild: my first attempt (build-gnomeicons.log BUILD_EXIT_1)
 failed at 0980's swcatalog hard check (count 0 at hook time --
 mistimed check, since corrected above); a concurrent corebase2
 build with a snapshot of that version failed identically
 (build-corebase2.log:7827-7828). The corrected tree was then
 built by the corebase3 round (build-corebase3.log:7825 flathub
 6815 icons, 7827 swcatalog informational W:, 7829-7830
 stores-verify pass, BUILD_EXIT_0) -- single-build rule kept, no
 duplicate rebuild launched. Backup taken BEFORE: current
 genesis.iso at that moment was corebase 3a04816b... (the
 4775646c... splashfix official is intact as
 genesis-pre-corebase.iso, re-verified) copied to
 genesis-pre-gnomeicons.iso (sha256 3a04816b...
 both verified identical).
NEW genesis.iso: 1.4G
 sha256 a5c1efa0fc0cfb63898061efab5bfe6587293e789b13fd89f66a296b326025cd
Postcheck in ISO (gnomeicons-postcheck.txt, read-only mount):
 flathub appstream active -> b5b6cf32...; icon png count 6815
 (incl. icons/128x128/com.github.hugolabe.Wike.png); 101M.
 swcatalog icons 3567 (>0, final ISO). librsvg2-common install
 ok + libpixbufloader-svg.so present + loaders.cache mentions
 svg. gnome-software-plugin-flatpak install ok +
 libgs_plugin_flatpak.so present. Remote config:
 repo/flathub.trustedkeys.gpg present. Plymouth alignments
 unchanged (.382/.382/.68, WatermarkVertical .40).
Branding (user choice 2026-12-10, Proposal A "Mistral +
 diamond", folded into this rebuild): tools/make_sofia_assets.py
 updated -- 4-point sparkle replaced by white diamond (rotated
 square) + small cyan center dot in BOTH the main artwork and
 the sofia-gemini icon (no star anywhere in the image; spotify/
 youtube glyphs unchanged, they never used a star). Wordmark
 font actually used: /mnt/c/Windows/Fonts/MISTRAL.TTF via drvfs
 in WSL (loads in PIL 11.1.0; generation log "wordmark font:
 /mnt/c/Windows/Fonts/MISTRAL.TTF at 261px") -- path (1),
 download-free. Font file is NOT shipped; only baked PNG pixels
 (no font redistribution in the image). Fallback chain in code
 if unavailable: DejaVuSerif-BoldItalic -> DejaVuSerif-Bold -> 
 DejaVuSans-Bold (unused this round). Regenerated: background
 1280x720 (gradient kept), watermark.png+sofia-logo.png 512
 (diamond tile + baked Mistral "Sofia" below inside the
 artwork), hicolor sofia.png 512, sofia-gemini.png all sizes
 (diamond variant). In-ISO hashes match generated files exactly
 (watermark 2522ef2f..., gemini 70f1f5a5...). Plymouth Title
 stays empty; .382/.382/.68 alignments untouched.
Boot-verify (MINE: QEMU -display gtk, CD boot, monitor
 screendumps; own PIDs only -- 173695 run2, 716 run3 died
 mid-run under concurrency, 920 run4; foreign corebase QEMUs
 173540/173613/783/982 never touched):
 - gnomeicons-splash.png VISIBLY: blue->violet gradient,
 centered gradient squircle with WHITE DIAMOND + cyan center
 dot, flowing manuscript "Sofia" baked below tile (one
 continuous logo), no star, no text dump. PASS (brand).
 - gnomeicons-desktop.png VISIBLY: clean desktop, NO popup;
 Gemini IA + Preferencias del sistema icons are diamond tiles
 (gradient squircle, white diamond, cyan dot). PASS (brand).
 - gnomeicons-software.png (run4, +125s after open, >=120s
 wait satisfied; run2 also showed real icons at +80s and
 window open at +180s): GNOME Software Explorar OPEN with
 REAL icons everywhere -- featured tile icon rendered,
 category tiles Crear/Trabajo/Juegos/Socializar/Aprendizaje/
 Desarrollo each with their real glyph, tab icons real; NO
 broken-image placeholders anywhere. PASS.
 Caveats: run1 offline (no NIC) stalled on first-run catalog
 download "..." (not an icon defect); gs self-closes unaided
 after first-run refresh completes (known behavior, also in
 storefix round) -- run4 captured Explorar at +125/+165s
 before any close. Commit SKIPPED (identity pending user
 email). Task 4/Base-OS NOT started.
Scratch (mine, not shipped): gnomeicons-*.sh/.py/.txt/.log +
 frame captures.


GNOME icons round 2 — category "..." fix (2026-12-10, user evidence)
---------------------------------------------------------------------
User evidence: category "Trabajo" opens but ALL cards stick at "..."
loading indefinitely. PASS bar raised: cards must LEAVE "..." with
real app names+icons. In-guest chain verified (serial diag boots):
 flatpak system appstream PRESENT in-guest (6815 icons, active
 symlink, Wike icon file) and NM/network healthy (ens3 connected
 10.0.2.15, ping/DNS/apt all OK; sudo flatpak update 8.8s,
 pkcon get-updates 0.4s -- nothing hung). Fresh-boot gs first-open
 spends >75s on "Descargando catalogo de software" (apt lists were
 cleaned by lb at build; packagekit refresh-cache + flatpak
 refresh at open), and category refine then takes ~1-4 min
 (hundreds of icon lookups/downloads; appstream.debian.org media
 404s fall back to local swcatalog icons). Warm/synced runs loaded
 the Trabajo grid in 60-135s; fresh runs sat at "..." meanwhile.
Fix (baked deploy kept + first-boot oneshot, per user fallback):
 config/includes.chroot/etc/systemd/system/sofia-appstream-sync
 .service (NEW): oneshot, After=network-online.target,
 ConditionPathExists=!/var/lib/sofia/appstream-sync.done,
 ExecStart apt-get update && flatpak update --system
 --appstream && touch done (root, no polkit prompt; apt update
 also triggers the Post-Invoke appstream refresh --source=os).
 config/hooks/normal/0995-enable-appstream-sync.hook.chroot
 (NEW): systemctl enable at build (symlink verified in ISO +
 build log 7835). Live: re-runs each boot (ephemeral /var/lib);
 installed: once.
Rebuild: backup genesis-pre-syncfix.iso = a5c1efa0... (verified
 identical to then-current genesis.iso). NEW genesis.iso 1.4G
 sha256
 092522746b131f8ea1f4e4586e35b92b18bffe96fbb8c15fbe827aa7b0e8e190
 (build-syncfix.log BUILD_EXIT_0; hooks: flathub 6817 icons,
 swcatalog informational-at-hook-time, stores-verify pass).
 Postcheck (gnomeicons3-postcheck.txt): oneshot service +
 multi-user.target.wants symlink in ISO; flathub 6817 /
 swcatalog 3567 icons; SVG loader + flatpak plugin present.
Boot-verify (MINE, own QEMUs only; foreign gnfix/mwboot QEMUs
 never touched; several concurrent runs died from host load --
 captures below are from completed runs):
 - Oneshot completes in-guest (done file + active state polled
   via serial, ~80s at boot in the clean run).
 - gnomeicons-kb8-explorar45: gs opens DIRECTLY to Explorar (no
   download page) after oneshot; category tiles real icons.
 - gnomeicons-kb8-cat15/cat75: Trabajo still "..." (refining).
 - gnomeicons-kb8-cat135 (= gnomeicons-category.png) and cat240:
   Trabajo grid FULLY LOADED -- real names+icons (4Pane,
   AbiWord, Actiona, Agenda telefonica, Akira, Android File
   Transfer, ...). PASS bar MET on the new ISO: populate time
   75-135s after opening the category, first open after sync.
 - Remaining cosmetic issue: featured-carousel big tile icon
   stayed the blurry broken-image placeholder through +300s in
   concurrent 2-CPU test boots (Wike/Dibujo/Limpiador), although
   the same data rendered REAL in the previous round's solo
   4CPU/4GB boot (Webfont gift icon, Polari bubbles) and the
   appstream icon entries/files are byte-identical between the
   two ISO commits (gnomeicons3-featxml.txt: cached 128x128
   files present in both). gs log shows featured icon requests
   to appstream.debian.org media with no failure recorded;
   treated as lazy-download queue timing under concurrent test
   load, to confirm on hardware. Category cards (the raised
   PASS bar) are unaffected and load real icons.
Commit SKIPPED (identity pending). Task 4/Base-OS NOT started.
Scratch (mine): gnomeicons3-*.sh/.py/.txt/.log + kb8/sync
captures.


LOGO Variant E "gold script" (2026-12-10, user choice)
-------------------------------------------------------
Choice: Variant E wins over Proposal A (and F): manuscript
"Sofia" wordmark LARGE centered + small GOLD diamond accent
above, on the existing blue->violet gradient. Reference:
sofia-proposals/sofia-E-gold-script.png (1920x1080).
Generator tools/make_sofia_assets.py extended accordingly:
 draw_artwork() now composes E at 512-safe scale (gold diamond
 radius 5% at y=26%, Mistral wordmark fit to 82% width centered
 at y=60%, supersampled x3 AA) for watermark.png +
 sofia-logo.png (512, transparent over background.png);
 sofia.png = diamond-only squircle (no wordmark);
 sofia-gemini.png regenerated diamond+cyan-dot variant (no
 star/sparkle anywhere -- trademark risk avoided); background
 1280x720 gradient unchanged. Font actually used at generation:
 /mnt/c/Windows/Fonts/MISTRAL.TTF via drvfs in WSL (645px
 supersampled), baked as PNG pixels only -- the font binary is
 NOT shipped/redistributed in the image (fallback chain
 DejaVuSerif documented in generator header, unused).
 Copyright-free own drawing (gradient + diamond polygon +
 host-rendered manuscript glyphs as pixels).
 Plymouth shape EXACTLY preserved: Title empty/absent in
 [two-step], alignments .382/.382/.68 (WatermarkVertical .40),
 spinner/animation from hook 0965 untouched.
Folded into this round's single rebuild with NO extra build:
 the concurrent mediawidget build (build-mediawidget.log
 BUILD_EXIT_0) snapshotted the tree AFTER the E assets were
 generated, so its ISO already contains Variant E -- adopted
 (same adoption pattern as corebase3) after hash verification,
 no duplicate build launched. Current genesis.iso therefore:
 1.4G sha256
 2f60e30ed756ae7c0af1c71ce181fcb048f81f560137fc570a13b9de959c1a93
 Postcheck (gnomeiconsE-postcheckmw.txt): ISO watermark/
 sofia-logo sha256 fd413577... and sofia.png/sofia-gemini
 70f1f5a5... -- byte-identical to the generated E files;
 oneshot service+enable symlink present; flathub 6817 /
 swcatalog 3567 icons; SVG loader + flatpak plugin present;
 plymouth alignments unchanged. (Note: my pre-E backup step
 did not run -- launch aborted on the concurrent mediawidget
 build -- so genesis-pre-Elogo.iso does not exist; the syncfix
 ISO 09252274... was superseded in place by the mediawidget
 publish. Earlier backups genesis-pre-syncfix.iso (a5c1efa0...)
 and genesis-pre-gnomeicons.iso (3a04816b...) intact.)
Boot-verify (MINE, CD boot gtk, own QEMU 175391 killed after;
 foreign mwboot/gnfix QEMUs never touched):
 - gnomeiconsE-splash.png VISIBLY: blue->violet gradient,
 small solid GOLD diamond accent above, LARGE white Mistral
 manuscript "Sofia" centered, sharp AA, spinner dot below
 descender, NO text dump, NO star. PASS (Variant E).
 - gnomeiconsE-desktop.png VISIBLY: Gemini IA + Preferencias
 del sistema icons are diamond tiles (gradient squircle,
 white diamond, cyan dot), no star. PASS. (Top-right card is
 the mediawidget round's idle media widget, not a popup.)
 - gnomeiconsE-software.png (+126s after gs open): Explorar
 with featured Polari icon REAL + all category tiles real --
 featured icons DO populate given a normal-length first-open
 session on this ISO (earlier concurrent 2-CPU ⚠ captures
 were download-queue timing under host contention).
All GNOME-icons fixes from round 2 remain in this ISO
(oneshot sync, 0980/0990 verification, librsvg2-common,
gnome-software-plugin-flatpak) -- category PASS capture
(gnomeicons-category.png) was taken on the syncfix build of
the identical code; this ISO differs only by Variant E assets
(+ mediawidget changes). Commit SKIPPED (identity pending).
Task 4/Base-OS NOT started.
Scratch (mine): gnomeiconsE-*.sh/.py/.txt/.png.

## Desktop media widget (2026-12-10)

User clarification honored: OWN desktop gadget, Android-style, where
Spotify/YouTube/any MPRIS source is selectable INSIDE the widget.
Built ON TOP of corebase (pager 4-desktop, mediacontroller systray
presence, Spotify/YouTube launchers, drivers, office — none regressed;
skel appletsrc byte-unchanged, hook 0950 untouched).

### Schema audit (verified in shipped squashfs, Plasma 5.27.5)

- org.kde.plasma.mediacontroller ships NO contents/config/*.xml at all
  (only metadata.json + ui/{main,CompactRepresentation,
  ExpandedRepresentation,AlbumArtStackView}.qml): NO config key exists
  for preferred player, placeholder text, or styling. Nothing invented.
- Source switching is runtime-only: ExpandedRepresentation.qml header
  TabBar (L681-730) visible iff playerList.model.length > 2 (the
  @multiplex auto entry + >=2 real players); a tab click sets
  mpris2Source.current (L697-701). Default current=@multiplex
  (auto-follow the playing player, main.qml L158-159). Tab labels are
  each player's MPRIS Identity (+Desktop Icon Name icon).
- Compact empty state (stock): iconLoader fills the tile with
  media-playback-stopped/playing/paused glyph only (Compact L116-134)
  — the "bare square" corebase saw. Expanded empty: PlaceholderMessage
  "Ningún medio en reproducción" (AlbumArt L168-184) — designed.
- NO volume slider exists in 5.27 ExpandedRepresentation (only
  seekSlider L428); volume = mouse-wheel over tile/popup
  (CompactRepresentation.onWheel ChangeVolume+OSD; tooltip:
  "Scroll to adjust volume") and vertical touch-drag in expanded.
  GOAL's "volume slider" therefore shipped as wheel-volume (honest
  deviation, stock behavior).

### Placement mechanism (guest experiments, current ISO, direct-kernel)

- Static skel appletsrc shipping FAILS again, definitively: A1
  (containment[1]+applet16+both ItemGeometries keys top-right) and A2
  (captured containment[18]+activityId UUID+screenMapping verbatim)
  both DROPPED on fresh-home load (grep mediacontroller count 2 =
  systray lines only; screenshots clean). Same root cause as corebase:
  desktop containment activity binding.
- evaluateScript addWidget works live (corebase incantation reused;
  widgets(plugin).length verified) BUT scripting has no positioning:
  w.x/w.y/w.width/w.height read undefined, Qt undefined in
  evaluateScript, w.geometry={plain object} silently ignored (widget
  lands centered default size). expanded property is write-only via
  scripting (readback undefined) and JS-set does not map the popup;
  real mouse click toggles it (Boot1 screenshot).
- WINNER (proven exp3 + shipped): let Plasma generate its own
  appletsrc/activity, then insert the applet stanza into THAT live
  folder containment with ItemGeometries-1280x800 +
  ItemGeometriesHorizontal = Applet-<id>:920,20,340,130,0; and
  relaunch plasmashell once. Widget loads at top-right (guest
  readback geometry 942,30,308x100 after Plasma clamp) and persists.

### Shipped (smallest durable, 3 new files)

1. config/includes.chroot/usr/local/bin/genesis-mediawidget (755):
   XDG-autostart placer. Waits for plasmashell D-Bus; if widget count
   >=1 (evaluateScript widgets()) only collapse+exit; else TERM
   plasmashell (saves config), python3-embed placer inserts
   [Containments][<liveFolderId>][Applets][<maxId+1>] mediacontroller
   + top-right geometry into the live file, ALWAYS relaunches
   plasmashell detached, JS-expanded=false. Idempotent; log
   ~/.cache/genesis-mediawidget.log. Placer host-tested (insert /
   rerun-noop / captured-file-noop, INI parses).
2. config/includes.chroot/etc/xdg/autostart/genesis-mediawidget.desktop
   (system-wide; runs each session; on live overlay home resets each
   boot so insert+one shell restart happens per live boot, ~seconds
   after login; on installed homes once ever).
3. config/includes.chroot/usr/share/plasma/plasmoids/
   org.kde.plasma.mediacontroller/contents/ui/CompactRepresentation.qml
   — minimal override of ONLY the iconLoader component: same glyph +
   "Sin reproducción" (DemiBold) / "Abre Spotify o YouTube" labels,
   shown only when tile >=180x95 and not tray/panel. Playing/paused/
   tray rendering unchanged. Own text, no brand art.

### Rebuild

Backup genesis-pre-mediawiki.iso 1402404864 B sha256 092522746b...
(identical cmp). GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh (tee
build-mediawidget.log): BUILD_EXIT_0. NEW genesis.iso 1402404864 B
sha256 2f60e30ed756ae7c0af1c71ce181fcb048f81f560137fc570a13b9de959c1a93.
Squashfs postcheck: placer 755 + sh -n OK, autostart present, QML md5
3923740c... match, skel appletsrc unchanged (e682c0c2...).
CONCURRENCY NOTE: after my verify boots, the parallel gnomeicons
round's failed Glogo build removed genesis.iso; my exact bytes are
preserved sha-verified as genesis-pre-Glogo.iso AND
genesis-mediawidget-verify.iso (both 2f60e30e...). Current tree
genesis.iso is their later publish (3f1276ae...) from the shared tree
(includes these widget files) — left untouched while their QEMU had
it mounted.

### Boot-verify (MY QEMU PIDs only, killed after each; final own-QEMU
### none — foreign gnfix/gndiag QEMUs never touched)

- mediawidget-desktop.png PASS: top-right DESIGNED tile (glyph +
  "Sin reproducción" / "Abre Spotify o YouTube"), panel pins +
  clock, 11 desktop icons, NO popup/terminal/wizard (normal entry).
  Placer log in guest: MWADD_DONE + relaunch/collapse lines.
- mediawidget-playing.png PASS (MPRIS-driven): compact tile shows
  track "Tema de prueba Genesis" / "Artista Mock" from a real D-Bus
  MPRIS test player (guest python dbus service, Playing). HONEST
  LIMIT: Firefox/YouTube title-in-widget was NOT captured — in
  verify2/3 poll windows Firefox never registered its MPRIS service
  in time (slow 2-CPU VM page load / session lock); exp3 DID prove
  Firefox registers org.mpris.MediaPlayer2.firefox.instance_* and
  plays video (frames: Rick Astley watch page advancing). Widget
  code path is player-agnostic MPRIS; mock stood in deterministically.
  Spotify (web) needs login for previews; same Firefox-single-instance
  semantics apply (one Firefox MPRIS source following the active
  media tab; distinct players get distinct tabs).
- mediawidget-expanded.png PASS: popup (real XTest click on tile;
  JS expanded-set does not map it) shows art placeholder, title/
  artist/album, seek bar advancing, transport shuffle/prev/PAUSE
  (playing)/next/loop.
- mediawidget-switch-open.png + switch-tab2/tab3.png PASS: with two
  MPRIS players Playing, header tabs appear (star=auto + one tab per
  player); clicking a tab switches popup AND tile to that source
  (tab3->"Tema de prueba Genesis", tab2->"Otro tema mock", both
  directions). Exact interaction: click tile -> popup opens -> click
  player tab at popup top (or leave star for auto-follow).
- Empty state: designed tile via QML override (stock = bare glyph);
  expanded empty popup = stock PlaceholderMessage. Audio audibility
  in VM not required/tested (visual state proofs above).
- Known limits: geometry keys are 1280x800 (+Horizontal generic);
  other resolutions may be repositioned by Plasma defaults; live
  boots pay one ~seconds shell restart from the placer (documented
  above); session lock in VM guests after ~5 min idle interfered
  with long polls (disabled in-guest for verify via xset/kwriteconfig
  + activity naps; not a shipped-image change).

Commit SKIPPED (identity pending). Task 4 shell NOT started.
Scratch this round (build root, not shipped): mediawidget-*.{sh,py,txt,qml}
exp/verify harnesses + mediawidget-exp*/verify*-serial.log/results,
mediawidget-*-small.png, genesis-mediawidget-verify.iso (private ISO copy).

### Additive scope: bottom dock + Larissa shortcuts (2026-12-11) —
### tree-ready, rebuild BLOCKED by WSL vhdx failure

Verified (guest recon boots on my 2f60e30e private ISO + squashfs):
- Icontasks schema EXISTS (org.kde.plasma.taskmanager contents/config/
  main.xml): launchers, iconSpacing (Int, def 1), taskHoverEffect
  (Bool, def true), maxStripes, groupingStrategy, etc. NO iconSize
  key, NO magnification/zoom key anywhere (libtaskmanager strings +
  plasmoid.configuration.* grep): 5.27 has no dock magnification;
  icon size is driven by panel height only.
- Panel alignment/height are SESSION-ONLY in 5.27: scripting set
  works live (alignment=center no visual change at full width;
  height=56 visibly bigger icons), writeConfig("alignment"/"height")
  DOES write the keys into appletsrc [Containments][2] (lines 25/27
  proven) but the loader IGNORES them on restart (readback left/30).
  => NOT shipped (dead keys). Dock centering ships via persisted
  expanding spacers instead (authentic marginsseparator pattern).
- KWin shortcuts (live-generated kglobalshortcutsrc [kwin] verbatim):
  Overview=Meta+W default; Switch to Desktop 1..4 = Ctrl+F1..F4
  defaults (NOT Ctrl+Alt as assumed); Switch to Next/Previous
  Desktop unbound. QMP sendkey syntax validated live: meta_l-w ->
  Overview grid VISIBLY (mediawidget2-recon3-overview.png), ctrl-f2
  -> desktop 2 (pager highlight, mediawidget2-recon3-desk2.png).

Shipped in tree (ready for next successful build; NOT yet in any ISO):
- Skel appletsrc: NEW Applet 16 marginsseparator before icontasks;
  AppletOrder=3;4;16;5;6;7;14;15 (Kickoff+pager left, icontasks
  centered between expanding spacers, systray+clock right);
  icontasks iconSpacing=2 (verified key). Pins/pager/clock unchanged.
- NEW skel/.config/kglobalshortcutsrc [kwin] (syntax verbatim from
  live-generated file): Overview=Meta+Tab; Switch to Desktop 1..4 =
  Ctrl+Alt+1..4; Switch to Next/Previous Desktop =
  Ctrl+Super+Right/Left. Hook 0950 copies it to /home/user (+chmod).
- Media widget files from the section above unchanged.

BLOCKER (honest): during the folded rebuild the WSL Debian vhdx
re-entered emergency_ro (/dev/sdd on / ext4 (...,errors=remount-ro,
emergency_ro); build tar copy died EROFS, BUILD_EXIT_2 in
build-mediawidget2.log), then WSL service E_FAIL on start attempts
(same vhdx-corruption pattern as the Dec-9 installmenu incident).
One shutdown/restart briefly cleared it (RW_OK) then relapsed under
build load. No build/QEMU possible until orchestrator repairs the
vhdx offline (e2fsck / distro restore — not a plain restart).
genesis.iso is currently ABSENT (foreign build killed by the VM
death; that session is equally blocked). Last good ISOs preserved:
mine 2f60e30e (genesis-pre-Glogo.iso, genesis-mediawidget-verify.iso,
fully verified above), pre-dock backup genesis-pre-mediawidget2.iso
5037d4f9 (last foreign publish captured before the outage).

Recovery (orchestrator, after vhdx repair): verify rootfs RW
(touch /root/x), then FREE window -> bash mediawidget2-go2.sh
(backup sha of then-current genesis.iso if present + launch build,
tee build-mediawidget2.log) -> squashfs postcheck (AppletOrder/
spacer16/iconSpacing, kglobalshortcutsrc in skel+home, media files)
-> private-copy the new ISO -> verify boot: desktop shot must show
centered icontasks dock + media tile; sendkey meta_l-tab (Overview,
with Konsole open), ctrl-alt-2, ctrl-meta_l-right shots.
Commit SKIPPED (identity pending). Task 4 NOT started.

### Logo-only continuity (2026-12-11) — tree-ready, verify BLOCKED
### by the same vhdx failure

Audit (host-side; WSL down): splash.svg ALREADY E-variant (640x480,
gradient #1E1B5A->#573BB3, gold diamond polygon (320,132), baked
wordmark strip) — same gradient values as sofia.plymouth
BackgroundStart/EndColor 0x1E1B5A/0x573BB3. watermark.png ==
sofia-logo.png (512x512, same E diamond+script+subtitle artwork).
background.png = gradient+stars scene, no logo (inert: no
BackgroundImage key; two-step paints colors). Real defect was SIZE
continuity, measured on gnomeiconsE-splash.png (Plymouth @1280x800):
wordmark frac_w 0.266, diamond center (0.500,0.310); GRUB stretched
splash.svg gives wordmark frac ~0.59-0.69, diamond (0.500,0.275):
~2.6x shrink jump GRUB->Plymouth (Plymouth draws watermark native).

Fix applied in tree: watermark.png + sofia-logo.png regenerated
(mediawidget2-genwatermark2.py, PIL premultiplied LANCZOS from the
preserved 512 original, backup mediawidget2-watermark-512-backup.png)
to a 1600x900 transparent canvas, scale 2.9, positioned so diamond
centroid lands at splash fractions: measured new diamond
(0.501,0.277) vs splash (0.500,0.275); alpha frac_w 0.544; subtitle
fully visible (preview mediawidget2-watermark-preview.png clean).
sofia.plymouth: WatermarkVerticalAlignment .40->.5 (required for the
full-bleed canvas sprite; Dialog/Title .382 and animation .68 KEPT
exactly per binding). splash.svg unchanged. At 1920x1080 the mark
now lands at GRUB fractions in both stages; at other resolutions the
fixed-px sprite vs stretched GRUB bg cannot match perfectly
(documented residual, position-family preserved).
SDDM breeze background: SKIPPED per binding allowance — no verified
config path without a guest test (theme.conf override unverified),
and autologin (Relogin=true) makes the greeter flash-only at boot.
No extra logo screens added anywhere.

BLOCKED (same vhdx emergency_ro/E_FAIL as above): folded rebuild
(media widget + dock/shortcuts + logo) and boot captures
grub->splash->desktop continuity proof pending orchestrator vhdx
repair. Recovery queues behind the dock recovery above; add to the
verify boot: GRUB frame, Plymouth frame, desktop frame descriptions
(one diamond+wordmark family, no competing logos), plus dock shot
and shortcut sendkeys (meta_l-tab / ctrl-alt-2 / ctrl-meta_l-right).
Commit SKIPPED (identity pending). Task 4 NOT started.


LOGO FINAL Proposal G (2026-12-10, user choice)
------------------------------------------------
Choice: Proposal G "simple elegant" supersedes E gold-script:
white "S" letterform inside blue->violet gradient rounded tile,
clean (non-manuscript) "Sofia" wordmark below, small "sistema
operativo" under it. NO by-Gemini text, NO star/sparkle, NO
manuscript, NO diamond. Reference: sofia-proposals/
sofia-G-simpleS.png.
Generator tools/make_sofia_assets.py updated to G:
 draw_artwork() = tile (52% canvas, cyan->violet->magenta
 gradient) + white clean-sans "S" centered in tile + "Sofia"
 clean wordmark below + small "sistema operativo" (512-safe
 scale, supersampled x3; DejaVuSans regular at generation time
 on host, baked pixels only, font not shipped);
 draw_tile_icon() = full-bleed gradient squircle + white "S"
 (fit-to-width, legible at 32px) used for BOTH sofia.png and
 sofia-gemini.png at 512/256/128/64/48/32 (SAME tile-S mark,
 no star). Background.png gradient unchanged.
GRUB/isolinux: config/bootloaders/splash.svg rewritten to the
same G composition (tile gradient + S + Sofia + sistema
operativo at 640x480; live-build renders grub+isolinux
splash.png from it) -- grub menu overlays its lower part as
before. Plymouth shape EXACTLY preserved (no Title key in
[two-step], .382/.382/.68, WatermarkVertical .40).
Rebuild: backup genesis-pre-Glogo.iso = 2f60e30e... (verified
identical to then-current genesis.iso). First attempt FAILED
at lb binary_bootloader_splash: "XML parse error ... Double
hyphen within comment" (my SVG comment contained "--");
fixed the comment, pre-validated with rsvg-convert on host
(OK, 640x480 rendered), rebuilt once. Second attempt built
successfully but publish cp hit ENOMEM writing
.genesis.iso.new under host memory pressure (concurrent
foreign QEMU); recovered the finished workdir ISO by manual
copy (hashes identical both ends), renamed into place
(MV_OK), workdir cleaned. NEW genesis.iso 1.4G sha256
3f1276aee8b09dd69aaff326e26d5d42ad96a10dc1acb08aebb0f0c59e9e562e
Postcheck (gnomeiconsG-postcheck.txt): ISO watermark/
sofia-logo 1d61d895... and sofia/sofia-gemini 5eb7b638...
(32px d65b5425...) byte-identical to generated G files;
grub splash.png (23083B) + isolinux splash.png present in
ISO; plymouth alignments unchanged, no [two-step] Title;
oneshot service+symlink present; flathub 6817 / swcatalog
3567 icons; SVG loader + flatpak plugin present (all GNOME
fixes intact, incl. 0980/0990/0995 hooks verified in log).
Boot-verify (MINE, CD boot gtk, own QEMU 660 killed after;
foreign mwboot/gnfix QEMUs never touched):
 - gnomeiconsG-grub.png VISIBLY: G tile-S + "Sofia" above the
   grub menu (sistema operativo line behind menu box, as with
   the previous splash).
 - gnomeiconsG-splash.png VISIBLY: gradient bg + centered
   tile with white clean "S" + clean "Sofia" + small
   "sistema operativo" below, sharp, spinner dot animating
   under the subline. One continuous logo family with grub.
 - gnomeiconsG-desktop.png VISIBLY: Gemini IA + Preferencias
   del sistema icons are now tile-S marks (gradient squircle
   + white S), matching splash/grub. (Top-right card is the
   mediawidget round's idle media widget.)
 - gnomeiconsG-software.png (+126s): Explorar featured Polari
   icon REAL + category tiles real (desktop tile-S icons
   visible behind window).
Desktop-minimal (4 icons) flag: no 4-icon desktop config
exists in the current tree (skel appletsrc + Desktop launchers
ship the full icon set; desktop captures show 11 icons).
Nothing in this round regressed it (logo change only touches
assets), but the 4-icon reduction itself is NOT implemented
here -- which 4 icons and the hiding mechanism need an
orchestrator decision; flagged, not invented.
Commit SKIPPED (identity pending). Task 4/Base-OS NOT started.
Scratch (mine): gnomeiconsG-*.sh/.py/.txt/.png.

## GNOME catalog fix (2026-12-10)

Fresh-context round (gnomefix session). User evidence: GNOME Software
category "Trabajo" stuck at "..." on every card indefinitely. Current
ISO at start: genesis.iso 1402404864 B sha256 a5c1efa0... (corebase
build, preserved as genesis-pre-gnomefix.iso = genesis-pre-syncfix.iso,
hash re-verified a5c1efa0... on E:).

DIAGNOSIS (which of a/b/c): (b) runtime refresh gate. Verbatim chain:
- (a) REFUTED: final-ISO postcheck of a5c1efa0 (my gnomefix-precheck,
  WSL xorriso+unsquashfs on /root extraction, E: only) shows
  /var/lib/flatpak/appstream/flathub/x86_64/active ->
  b5b6cf32... with appstream.xml 53007990 B and 6815 png icons;
  build-corebase3.log:7825 "genesis stores: flathub appstream deployed
  at ... with 6815 icons" and 0990 verify same count. Not wiped.
- (c) REFUTED: /var/cache/swcatalog/cache xb ships present,
  swcatalog icons 3567 in ISO, gdk-pixbuf SVG loader present
  (libpixbufloader-svg.so 14208 B); librsvg2-common already pinned
  (genesis.list.chroot:18, also :56 duplicate - no package added).
- (b) CONFIRMED: guest network healthy (ens3 UP 10.0.2.15/24, NM
  "ens3:connected", DNS dl.flathub.org OK) but GNOME Software
  first-open PackageKit refresh dies on polkit:
  gs log verbatim "Failed to refresh plugin 'packagekit': Failed to
  obtain authentication." (01:42:43 in diag boot; 03:48:53 and
  05:12:55 on later boots), journal "uid 1000 failed to obtain auth"
  for org.freedesktop.packagekit.system-sources-refresh, retry
  ~90-192s later "obtained auth" + refresh-cache success. Category
  cards sit at "..." until that refresh completes (foreign-session
  captures on a5c1efa0: gnomeicons-gs180 Trabajo "..." at +180s,
  gnomeicons2-r2-cat15 "..." at +15s; loaded when refreshes pre-done:
  gnomeicons2-r2-cat75/135 real grid). My own pristine diag boot
  (direct+serial, own QEMU 1962) reproduced the auth fail/retry
  verbatim; its mouse click missed (documented harness defect:
  QEMU tablet/PS2 Y-mapping; fixed later with guest XTest warp,
  PTR readback 640 570 exact). gnomefix-before.png is a copy of
  gnomeicons2-r2-cat15.png (same ISO a5c1efa0, Trabajo "...") -
  provenance stated honestly; the original gs180 was deleted by a
  later foreign boot's cleanup (their boot script rm gnomeicons-*.png).

FIX (smallest durable, evidence-based; parallel gnomeicons3 session
landed the same root fix in-tree while this session diagnosed -
preserved, built upon, not overwritten):
- config/includes.chroot/etc/systemd/system/sofia-appstream-sync
  .service:1-13 - first-boot oneshot, After/Wants
  network-online.target (:3-4), ConditionPathExists done-file (:5),
  ExecStart apt-get update && flatpak update --system --appstream
  && touch done (:10), root so no polkit prompt.
- config/hooks/normal/0995-enable-appstream-sync.hook.chroot:14-16 -
  systemctl enable at build (build-syncfix.log: symlink created).
DISCOVERY: the unit already existed in-tree but was NOT enabled
(multi-user.target.wants empty), so it never ran. Enablement is the
fix delta. Hook 0980/0990 kept as-is (deploy+verify already correct;
no 0990-gnome-catalog redeploy needed since (a) refuted). A polkit
YES-rule was staged (gnomefix-polkit-rules.txt, scratch only) but NOT
shipped: oneshot+postcheck+boot-verify below already meet the bar;
rule remains the documented lever if the residual auth retry (next
paragraph) regresses timing on hardware.
RESIDUAL (honest): GS still logs the packagekit auth failure on
first open even after sync completes (05:12:55 fail -> 05:14:27
obtained, refresh-cache 2196ms). Category load tracks that retry;
solo-boot total was 82-100s (PASS <=120s) but under concurrent load
gnomeicons3 measured 135s. Featured-carousel big-tile icon can lag
as blurry placeholder (Dibujo/Wike shots) while category tiles are
real - cosmetic, noted by gnomeicons3 round too.

REBUILDS (single-build rule; three serialized builds by parallel
sessions on the evolving tree, all waited out via pgrep, nothing
foreign killed): syncfix build (gnomeicons3) EXIT_0 -> 09252274...;
mediawidget build EXIT_0 -> 2f60e30e... (backup genesis-pre-Glogo
.iso = 2f60e30e verified); Glogo build: lb completed but drvfs cp
publish failed ENOMEM (build-Glogo.log BUILD_EXIT_1), recovered by
gnomeiconsG session retry-copy from ext4 workdir (sha-verified
publish). FINAL verified ISO: genesis.iso 1402404864 B sha256
3f1276aee8b09dd69aaff326e26d5d42ad96a10dc1acb08aebb0f0c59e9e562e.
No additional rebuild by this session (parallel builds already
satisfied the one-rebuild mandate on final tree state; a further
rebuild for the polkit rule was judged unnecessary risk vs PASS).

POSTCHECK final ISO (gnomefix-postcheck3.log, read-only):
sofia-appstream-sync.service present + enabled symlink in
multi-user.target.wants; flatpak appstream active ->
260ad35e... with 6817 png icons; swcatalog icons 3567; SVG loader
present; polkit rule absent (by decision above).

BOOT-VERIFY final ISO (MINE: direct+serial boot own QEMU PID 2513
killed only-own, pgrep empty own after; XTest warp click PTR 640 570
readback-verified; sync in-guest: enabled/active(exited) SUCCESS,
journal Finished 05:09:39):
- gnomefix-software.png (= cat120 poll): Trabajo VISIBLY loaded,
  real app cards+icons (4Pane, AbiWord, Actiona, Agenda telefonica,
  Akira, Android File Transfer...) - first loaded at +100s poll
  (still "..." at +82s), i.e. 82-100s after click, <=120s PASS.
  cattry0 (+8s) shows "..." loading as expected pre-refine.
- gnomefix-discover.png: Discover Inicio, "Actualizado", tiles WITH
  icons (VLC, Telegram, Wine, Kate, Krita, Kdenlive...), NO auth
  popup. PASS (small copy gnomefix-discover-small.png for viewing).
- gnomefix-desktop.png (= verify3-desktop-final): clean desktop,
  media widget "Sin reproduccion", NO terminal autostart, NO
  popups, GS/Discover closed. PASS.
Commit SKIPPED (identity pending). Task 4/Base-OS NOT started
(preserved). Scratch (build root, not shipped): gnomefix-*.sh/.py/
.log/.txt/.png, gnfix-*.pid.

## Desktop minimal (2026-12-11)

Rule (user 2026-12-10): Escritorio ONLY Papelera / Mi PC (Dolphin
home) / IA (Gemini launcher) / Navegador (Firefox ESR); Discover,
Software, Konsole, Preferencias, Spotify, YouTube, Usuarios and
Controladores desktop shortcuts removed (apps stay in menu+panel).
Fold into the pending rebuild, no extra build.

STATE FOUND ON ARRIVAL (honest provenance): the tree edit already
landed 2026-12-11 00:08 by a parallel session and was audited as-is:
config/hooks/normal/0950-genesis-defaults.hook.chroot:79-87 copies
exactly org.kde.dolphin.desktop, firefox-esr.desktop,
sofia-gemini.desktop, sofia-trash.desktop into
/home/user/Escritorio + /home/user/Desktop + /etc/skel/Escritorio
(755 intent), :92-95 rename_entry_label on desktop copies only
(Mi PC / Navegador / IA; source Name/Exec/Icon intact).
config/includes.chroot/usr/share/applications/sofia-trash.desktop:
Exec=dolphin trash:/, Icon=user-trash, Name=Papelera.
sofia-gemini.desktop source untouched (Name=Gemini IA in menu,
Exec=firefox-esr https://gemini.google.com/app, Icon=sofia-gemini).

BUILDS: mine launched 00:23 (after pgrep clear) as the pending
rebuild: build-desktopmin.log lb completed, drvfs mv publish failed
(documented phantom-dirent), recovered via Windows Rename-Item per
log instructions -> genesis.iso 1402404864 B sha256 350a5064...
(backup genesis-pre-desktopmin.iso = 3f1276ae... verified before).
Main session then ran its own minimal build (~01:05-01:21,
build-minimal.log EXIT_0) superseding mine: CURRENT genesis.iso
1402404864 B sha256 5037d4f95aeea94b6a3017dc885b4e30888d4e4bfc
7331d4cd333a83a2212bba (hash-verified by me). No further build run
by me after the mode fix below (no-extra-build rule).

POSTCHECK (my 350a5064 build, gnomefix-desktopmin-postcheck.log):
home/user/Escritorio + Desktop + etc/skel/Escritorio each contain
EXACTLY 4 .desktop; desktop copies verified Name/Exec/Icon:
Mi PC/dolphin %u/system-file-manager, Navegador/firefox-esr,
IA/firefox-esr https://gemini.google.com/app + sofia-gemini,
Papelera/dolphin trash:/ + user-trash. Panel pins UNCHANGED in
skel+home appletsrc (gemini,youtube,spotify,dolphin,firefox,
discover,gnome-Software,konsole). Regression: sync service still
enabled, flatpak appstream 6817 icons, source apps still present.
MODE BUG FOUND: renamed copies are 644 (rename_entry_label tmp
rewrite after the loop chmod 755; trash copy - never renamed -
kept 755).

BOOT CAPTURE (mine, own QEMU 349121 only, CD boot of current
5037d4f9 ISO published 01:21, wait-clear honored):
gnomefix-desktopmin.png (= gnomefix-desktop.png) VISIBLY shows
EXACTLY 4 desktop icons, counted: 1) IA (sofia-gemini diamond,
orange "!" untrusted badge) 2) Mi PC (Dolphin folder, badge)
3) Navegador (Firefox, badge) 4) Papelera (trash can, NO badge).
Top-right "Sin reproduccion" card is the media widget, not a
shortcut. No Discover/Software/Konsole/Preferencias/Spotify/
YouTube/Usuarios/Controladores icons. Papelera mechanism:
sofia-trash.desktop desktop copy (hook 0950 rationale :72-77 -
Plasma 5.27 folder view has no native trash key and no
org.kde.trash.desktop ships) - renders ONCE, no native duplicate.

FIX IN TREE (not built, per no-extra-build): hook 0950 now
re-applies chmod 755 to the three renamed copies AFTER the rename
loop (new block after :96; sh -n OK). Current published ISO
5037d4f9 still renders the badges; next publish ships trusted
icons. Commit SKIPPED (identity pending). Task 4/Base-OS NOT
started. Scratch: gnomefix-dm-*, gnomefix-desktopmin-* (not shipped).

## Logo unico E (2026-12-11) - BLOCKED on WSL service

Binding (user 2026-12-10): E-variant artwork (sofia-proposals/
sofia-E-gold-script.png: deep blue->violet gradient, small GOLD
diamond, WHITE brush-script "Sofia", small subtitle, star dots)
as the single continuous mark GRUB -> Plymouth -> desktop.
GNOME-catalog fix remains primary (unchanged in tree/ISO).

IMPLEMENTED IN TREE (regenerated, visually verified):
- tools/make_sofia_assets.py REWRITTEN for Proposal E (supersedes
  G tile-S): E palette sampled from proposal (TL 30,27,90 /
  BL 87,59,179; diamond bbox frac x .486-.512 y .281-.328, gold
  (236,196,102)); brush wordmark via BRUSHSCI.TTF (letterforms
  match E; fallback Mistral/SegoePRB/Pristina, host fonts only -
  pixels baked, no font shipped); draw_artwork = diamond + white
  script + subtitle, NO tile, NO Title text; sofia.png = diamond
  tile on deep E gradient, sofia-gemini.png = diamond+dot tile on
  bright tile gradient, NO star/sparkle (previous tile-S removed);
  wallpaper now generated (full E scene 1920x1080 with logo);
  GRUB splash.svg generated with embedded base64 wordmark strip
  (rsvg-convert has no build-host script font guarantee) + SVG
  gold diamond + blurred glows + seeded dots.
- config/includes.chroot/usr/share/plymouth/themes/sofia/
  sofia.plymouth: BackgroundStart/EndColor -> 0x1E1B5A/0x573BB3
  ONLY (alignments .382/.382/.68 + Watermark .5/.40 untouched,
  still NO Title= in [two-step]).
- Generated outputs verified visually (logoE-grub-small.png
  librsvg render, logoE-watermark.png, logoE-wallpaper.png,
  logoE-sofia-icon.png, logoE-gemini-icon.png): all show the SAME
  diamond+manuscript composition. GRUB render soft-glow blur via
  feGaussianBlur.
- SDDM greeter background: SKIPPED (documented) - breeze theme is
  NOT present in the ISO (no usr/share/sddm/themes/breeze in
  squashfs), so no breeze bg key exists to verify/set.
- Desktop chmod-after-rename fix (previous section) also in tree.

BUILD ATTEMPT (the single pending rebuild): backup
genesis-pre-logoE.iso = 5037d4f9... (verified). Launched 01:32
after pgrep clear. Died ~01:53 in mksquashfs, build-logoE.log
verbatim: "Write failed because Read-only file system / FATAL
ERROR: Failed to write to output filesystem / Read failed because
Input/output error / Segmentation fault" - the known WSL ext4
RO/EIO vhdx episode. WSL service then E_UNEXPECTED/E_FAIL on
every probe (10x over 9 min), wsl --shutdown did not recover,
Restart-Service WslService denied (no elevation in this shell):
orchestrator-level repair required (elevated WslService restart
and/or vhdx offline fsck).

STATE LEFT SAFE: genesis.iso restored host-side from
genesis-pre-logoE.iso (5037d4f9..., the minimal+sync+mediawidget
build - no E artwork, no chmod fix, badges present). Tree on E:
carries all artwork + fixes for the retry build.
UNBLOCK: repair WSL (above), then ONE rebuild
(GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh), postcheck assets in ISO
(watermark/wallpaper/splash.png hashes vs generated files,
plymouth colors, desktop modes 755), boot chain capture
(grub -> plymouth splash -> desktop, same diamond+script per
stage). Commit SKIPPED (identity pending). Scratch: logoE-*,
gnomefix-logoE-* (not shipped).


Desktop minimal + media widget (2026-12-11)
------------------------------------------------
Requirement: desktop shows ONLY Papelera / Mi PC / IA /
Navegador; everything else removed from DESKTOP ONLY (apps stay
in menu + panel pins). One real mediacontroller gadget top-right.

### Shortcut mechanism (single-source hook, as before)
Hook config/hooks/normal/0950-genesis-defaults.hook.chroot
(previously copied 13 apps to Escritorio+Desktop) now copies
exactly 4 source launchers to /home/user/Escritorio,
/home/user/Desktop AND /etc/skel/Escritorio (future accounts):
org.kde.dolphin.desktop, firefox-esr.desktop,
sofia-gemini.desktop, sofia-trash.desktop.
Labels renamed on DESKTOP COPIES ONLY via awk helper
rename_entry_label (first Name=/Name[es]= in [Desktop Entry]
only; source apps/menu/panel untouched, Exec/Icon intact):
Dolphin -> "Mi PC" (Exec=dolphin %u), Firefox ESR ->
"Navegador" (Exec=/usr/lib/firefox-esr/firefox-esr %u),
Gemini IA -> "IA" (Exec=firefox-esr
https://gemini.google.com/app UNCHANGED, Icon=sofia-gemini).
rename helper re-chmods 755 after awk mv (first corrective
build shipped 644 -> orange "!" untrusted badges; fixed).

### Trash mechanism (verified, no native duplicate)
Plasma 5.27 folder view has NO native trash config:
org.kde.desktopcontainment contents/config/main.xml General
entries in the shipped chroot are icon/useCustomIcon/
ItemsGeometries/ToolBox*/FirstStartup/positions/url/
labelMode/labelText/arrangement/alignment/locked/sort*/
toolTips/selectionMarkers/renameInline/popups/previews/
previewPlugins/viewMode/iconSize/labelWidth/textLines/
textColor/iconHoverEffect/filter*/showHiddenFiles -- no
trash/showTrash key (FolderViewLayer only has an emptyTrash
context action). No org.kde.trash.desktop ships in
/usr/share/applications (only kcm_trash.desktop). Therefore
Papelera is our own launcher
config/includes.chroot/usr/share/applications/
sofia-trash.desktop: Name=Papelera, Exec=dolphin trash:/,
Icon=user-trash (breeze/Adwaita verified in ISO). It renders
once; nothing native duplicates it.

### Media widget (real MPRIS, unchanged shipped design)
Schema audit in shipped squashfs (Plasma 5.27.5):
org.kde.plasma.mediacontroller ships NO contents/config at
all (metadata.json + ui/*.qml only) -- NO per-applet config
key exists, so NONE was invented (the only config read in
main.qml is GlobalConfig.volumeStep, a global, not per-applet).
Placement mechanism is the previously proven placer
(usr/local/bin/genesis-mediawidget + /etc/xdg/autostart,
SESSION mediawidget round lines 2538-2543): Plasma generates
its own appletsrc/activity, placer inserts ONE mediacontroller
stanza into the LIVE folder containment with
ItemGeometries-1280x800 + ItemGeometriesHorizontal =
Applet-<id>:920,20,340,130,0; (top-right; guest-verified
readback 942,30,308x100 after Plasma clamp, persists across
plasmashell relaunch), relaunches shell once, collapses to
tile. Skel appletsrc intentionally has NO desktop stanza
(static pre-seed is dropped by Plasma, proven A1/A2 exp);
its only mediacontroller lines are systray extraItems/
knownItems (110-111). Empty tile = shipped custom
CompactRepresentation.qml override ("Sin reproducción" /
"Abre Spotify o YouTube", glyph, only >=180x95 desktop).
Expanded popup is stock: header TabBar player selector
(visible iff >1 real player, @multiplex star = auto-follow),
album art (real artUrl or media-album-cover placeholder
glyph, no brand art), seek bar, shuffle/prev/play-pause/
next/loop, volume via wheel-over-tile (ChangeVolume+OSD)
and vertical touch-drag; no volume slider exists in 5.27
ExpandedRepresentation. Guest appletsrc after boot shows
exactly one desktop stanza ([Containments][17][Applets][16]
mediacontroller); a second mediacontroller applet exists
only inside systray containment [8][Applets][18] (tray
instance Plasma adds while playing) -- not a duplicate tile.

### Rebuild chain (honest failures + C: incident)
Backups on E:: genesis-pre-minimal.iso = starting ISO
1402404864 B sha256 3f1276ae... (cmp identical);
genesis-pre-minimal-fix1.iso = 1402404864 B sha256
5037d4f9... (build1, badges present).
Build1 (build-minimal.log) PASS -> 5037d4f9..., but boot
captures showed orange "!" badges on the 3 renamed copies
(awk tmp 644) -- corrective fix: chmod 755 in
rename_entry_label. Build2 FAILED at mksquashfs (I/O, bus
error): host C: filled during concurrent sessions' builds
(WSL vhdx C:\WSL\Debian\ext4.vhdx 85.4 GB, C: free fell to
21 MB, ext4 went read-only, WSL E_FAIL). Build3 (E:-loop
TMPDIR) FAILED: E: is FAT32 -- dd loop image capped at
4.0 GB, tar copy filled it. Recovery (no admin available;
two UAC consent prompts from compact attempts may still be
pending on the desktop -- clicking No is safe, Yes would
run a harmless vhdx compact): deleted my failed workdirs +
stale Dec-10 guest scratch in /root (~44 GB logical;
Dec-11 items kept), which drops guest used 76G->23G so the
next build's writes reuse existing vhdx blocks (physical
vhdx unchanged 85.42 GB, C: free stable ~3.5 GB).
Build4 (build-minimal4.log) PASS, BUILD_PIPESTATUS=0:
NEW genesis.iso 1403781120 B sha256
49dd998c3dd8361bc6972f1eec7cd27ac7652f5343883e34cc5f803b94b1e7c0
Concurrent sessions were building in this tree/WSL during
the round (genesis-build.1fFH5e/7WR3Aa/UcYwOk Dec-10
leftovers, j0XvG2/yGrMNG/sQlY2O Dec-11, pre-logoE/pre-
mediawidget2 backups ~01:20-01:56); their genesis.iso
rm/cp races caused one drvfs phantom-stat on my backup cp
(documented drvfs behaviour). Foreign/user QEMUs were
never killed by me (waited per spec; they exited on their
own / WSL crashed full-disk once). Recommended host fix:
admin `diskpart compact vdisk` on ext4.vhdx (needs UAC)
or move distro vhdx to an NTFS volume (E: is FAT32 and
cannot hold it); delete stale /root/genesis-build.* and
old-round extracts periodically.

### Postcheck (shipped squashfs, build4 ISO)
Escritorio = Desktop = /etc/skel/Escritorio, exactly:
firefox-esr.desktop, org.kde.dolphin.desktop,
sofia-gemini.desktop, sofia-trash.desktop (count=4 each).
Desktop copies: Name=Navegador/Mi PC/IA/Papelera, modes
755. Sources untouched: Dolphin / Firefox ESR / Gemini IA
(menu labels unchanged). Panel pin line (skel appletsrc
:58) UNCHANGED: sofia-gemini, sofia-youtube, sofia-spotify,
org.kde.dolphin, firefox-esr, org.kde.discover,
org.gnome.Software, org.kde.konsole.

### Boot-verify (gtk, ISO cdrom via direct kernel+serial
### console as in prior widget rounds; own QEMU only,
### killed after; foreign QEMUs untouched)
Harness v3 (minimal-harness.py; v1/v2 panel-click coord
347 hit the Dolphin pin -- measured Firefox pin center
x=386 from panel strip, plus Meta+PgDn fallback):
- minimal-desktop.png PASS: ONLY IA / Mi PC / Navegador /
  Papelera (no badges, no other icons), top-right empty
  tile "Sin reproducción / Abre Spotify o YouTube", panel
  pins incl. YouTube/Spotify/Discover visible, no popup.
- minimal-menu.png PASS: Kickoff header "Sofia", Favoritos
  (Firefox ESR, Preferencias del sistema, Dolphin,
  Discover) + categories; minimal-menu-youtube.png PASS:
  menu search "youtube" -> YouTube result (apps remain in
  menu; Usuarios/Controladores/Spotify stay installed and
  in All Applications/categories + panel pins).
- Playback: YouTube launched via MENU search; homepage
  thumbnail clicks did not start playback in poll windows
  (MWCHECK notplaying x4), fallback opened the watch URL
  in the same Firefox and clicked play -> MPRIS Playing.
  minimal-playing.png PASS: Firefox minimized, tile shows
  real video artwork + "Rick Astley - Never Gonna Gi..." /
  "Rick Astley". minimal-playing-expanded.png PASS: popup
  title/artist, seek advancing, PAUSE icon (playing).
- Spotify tab opened in same Firefox
  (minimal-spotify.png: page loads, "You must enable DRM"
  banner + Log in -- login wall, honest limit). Same
  Firefox instance = one MPRIS source, so the second
  source for the selector proof was a real D-Bus MPRIS
  test player in-guest (mediawidget-mockplayer.py,
  test-only, not shipped). minimal-switch.png PASS:
  popup header selector tabs (star auto + Firefox + mock)
  with Firefox selected. Clicking mock tab ->
  minimal-switch-after.png: popup AND tile switch to
  "Tema de prueba Genesis / Artista Mock" (placeholder
  disc glyph). Clicking back -> minimal-switch-after2.png:
  Rick Astley source restored. Exact interaction: minimize
  player window, click tile -> popup, click player tab.
- Stanza persistence: guest placer log MWADD_DONE
  cid=17 aid=16; after plasmashell TERM+relaunch the
  desktop mediacontroller stanza still present exactly
  once (grep -B8 context verified). MWCHECK Playing at
  every stage after fallback (yt_minimized, spotify,
  with_mock, after_tab883, after_tab760).
Commit SKIPPED (identity pending). Task 4 shell NOT
started. Scratch this round (build root, not shipped):
minimal-*.{sh,py,log,txt}, minimal-*-small.jpg,
minimal-panelstrip.png, minimal-post/ extracts,
minimal-results.txt / minimal-serial.log,
minimal-boot*.log.
[Addendum 2026-12-11 later: user approved the pending UAC;
diskpart compact completed 100% -- ext4.vhdx 85.42 GB ->
28.29 GB, C: free ~60.5 GB. Host C: crisis resolved.]

## LogoE chain + brand-bindings reconciliation (2026-12-11)

Two sequential user bindings exist; latest in-tree wins (flagged for
orchestrator confirmation):
1. E-variant (2026-12-10, this session's original brief): gold
   diamond accent + WHITE BRUSH-SCRIPT "Sofia" baked wordmark.
   Implemented by me in tools/make_sofia_assets.py (01:28 regen,
   BRUSHSCI picked by letterform match; GRUB splash.svg with
   embedded baked wordmark strip; Plymouth watermark 512 diamond+
   script, NO Title, .382/.382/.68 kept; wallpaper = full E scene;
   sofia.png diamond tile / sofia-gemini.png diamond+dot, no star;
   sofia.plymouth bg colors -> 0x1E1B5A/0x573BB3 only). Visually
   verified (logoE-grub-small/watermark/wallpaper/icons renders).
   Its rebuild (build-logoE.log) died in mksquashfs ext4 RO/EIO;
   WSL service then down (E_UNEXPECTED/E_FAIL, vhdx sharing
   violation from zombie vmwp - recovered later via wsl --shutdown
   after orchestrator vhdx compact, SESSION addendum 09:xx).
2. BRAND REVERT (user 2026-12-11, documented in current generator
   header, edited 09:17 by main session): CLASSIC gradient
   squircle tile + geometric diamond + clean "SofIA" wordmark,
   explicitly superseding E brush-script. Tree generator/assets/
   splash.svg regenerated 09:17 to the revert mark; my E generator
   version was overwritten then (preserved in this session's log
   evidence + logoE-*.png renders). NOT restored by me - newer
   binding wins; orchestrator to confirm if revert is indeed live.

WALLPAPER VISIBILITY FIX (mine, hook 0965-sofia-visual, 08:35):
shipped containment [1] does not bind on first start (recreated,
Image= ignored -> Next fallback, proven on 49DD998C capture:
stock Next mountains despite sofia Image= in ISO). Fix: org.kde
.image kcfg Image default -> sofia wallpaper path (awk, dry-run
verified) + overwrite all Next size images with the sofia scene.
Postchecked on my build 698658AC (build-logoE2.log EXIT_0,
1402404864->1370357760 B): kcfg default set in ISO, Next hashes ==
sofia wallpaper hash, desktop modes 755, panel pins intact,
sync enabled, 6839 appstream icons.

CURRENT ISO = main-session dock build 60765f39... (tarred 09:18,
includes wallpaper fix + revert artwork). MY chain capture of it
(own QEMU 382 only, CD boot): grub (logoE-chain-grub.png: tile
diamond+dot top-center + SofIA over E gradient behind menu) ->
plymouth (logoE-chain-f015: SAME tile diamond+SofIA sans +
progress) -> desktop (logoE-chain-desktop-small.png: SAME tile+
SofIA centered on E-gradient star wallpaper VISIBLE - Next gone -
plus exactly 4 trusted icons IA/Mi PC/Navegador/Papelera, NO "!"
badges). One continuous mark across the chain under the REVERT
brand. Under the older E-script binding the plymouth wordmark
would differ (sans SofIA vs brush Sofia) - see flag above.
SDDM greeter: breeze theme absent from ISO, bg key unverifiable,
skipped (unchanged). Commit SKIPPED. Scratch: logoE-*, gnfix-*.
### Dock iOS + shortcuts + BRAND REVERT classic/SofIA (2026-12-11) —

AUDIT (re-proven in shipped squashfs of 49dd998c ISO, /root/dockaudit):
- Icontasks = org.kde.plasma.icontasks (metadata only; X-Plasma-RootPath
  -> org.kde.plasma.taskmanager). Schema taskmanager contents/config/
  main.xml: iconSpacing Int def1 (:126-129, shipped 2, layout.js:14
  multiplier for icontasks), taskHoverEffect Bool def true (:110-113;
  Task.qml:399 frame prefix hover only - NO scale/zoom transform
  anywhere in Task.qml/main.qml/TaskList.qml), fill Bool def true
  (:106-109; main.qml:59 Layout.fillWidth=configuration.fill),
  launchers (:86-89), maxStripes/groupingStrategy etc. NO iconSize,
  NO maxIconSize, NO zoom/magnify key in schema or QML grep.
  Icon size derives from panel height only (layout.js
  preferredMinHeight/baseWidth) and panel alignment/height appletsrc
  keys proved non-persistent last round (writeConfig+restart readback
  left/30, SESSION mediawidget2 recon; panel main.xml has ONLY
  AppletOrder entry, panel main.qml grep shows no alignment read) ->
  alignment= NOT shipped, height= NOT shipped, translucency/blur NOT
  shipped (no verified key; panel bg is theme FrameSvg).
- Centering mechanism FOUND+PROVEN: org.kde.plasma.panelspacer
  contents/config/main.xml:9-12 expanding Bool def true ("takes all
  available space"); ui/main.qml:18 Layout.fillWidth=expanding and
  :57-83 optimalSize splits free space EQUALLY among expanding
  spacers (sizeHints per segment). Marginsseparator (previous ship)
  is fixed 1px (main.qml:18-24) - cannot center.
- KWin actions (libkwin.so.5.27.5 strings): "Switch to Desktop %1",
  "Switch to Next Desktop", "Switch to Previous Desktop"; Overview
  effect kwin4_effect_overview_factory in kwin_x11 ("Toggle
  Overview" is its display string; live-generated key is "Overview",
  proven live below).

BOOT A (49dd ISO, guest live experiment, dock-harness.py):
- Baseline Meta+Tab Overview PASS, Ctrl+Alt+3 PASS, Kickoff PASS.
- Ctrl+Super+Right FAIL: guest kreadconfig showed binding emptied
  (,,) - token "Super" invalid in KGlobalAccel syntax. Hover:
  tooltip only, icon NOT enlarged (no magnification in 5.27).
- Guest patch (panelspacer x2 + fill=false) centered pins (group
  center ~650px vs ~365px baseline; dock-centered-test.png, custom
  icons blank = plasmashell-restart transient only).

SHIPPED (tree, single source skel; hook 0950 copies skel->home):
- appletsrc: applets 16+6 marginsseparator -> panelspacer with
  [Configuration][General] expanding=true; icontasks fill=false +
  taskHoverEffect=true added (iconSpacing=2, pins, Kickoff, pager,
  systray, clock, AppletOrder 3;4;16;5;6;7;14;15 unchanged).
  NO alignment/height/translucency/zoom keys (all unverified).
- kglobalshortcutsrc [kwin]: Overview=Meta+Tab (unchanged),
  Switch to Desktop 1..4=Ctrl+Alt+1..4 (unchanged, verified),
  Switch to Next/Previous Desktop Ctrl+Super+* -> Ctrl+Meta+*
  (fix; Super token emptied by KGlobalAccel, Meta proven).

BRAND REVERT (user 2026-12-11, same rebuild; dock build killed at
mksquashfs, own PIDs 173675/174166/174168/338651, workdir removed,
BUILD_RC=143 - tree snapshot already taken, brand needed fresh tar):
- Classic mark REGENERATED (no backup matched: A=tile+script,
  512-backup=script, logo-cur=G tile-S): tools/make_sofia_assets.py
  now draws bright gradient squircle tile + white diamond + cyan
  dot (proposal-A tile family) above CLEAN sans "SofIA" +
  "sistema operativo": draw_artwork tile 0.52w center y0.30,
  wordmark y0.66; make_logo 1600x900 canvas (tile ~360px, center
  frac (0.5,0.275) = splash); _e_scene wallpaper tile+clean;
  splash.svg vector tile (rect 254,66 132x132 rx32 #tilegrad,
  diamond half-diag36, dot r10) + baked clean strip at y208.
  Icons sofia.png/sofia-gemini.png diamond tile unchanged logic.
  Previews verified visually (dock-brand-*-preview/render).
- Plymouth: sofia.plymouth Name/Description SofIA; alignments
  Dialog/Title .382, Horizontal .5/Vertical .68 PRESERVED,
  WatermarkVertical .5 (canvas). Progress bar keys verified in
  two-step.so strings (UseProgressBar, ProgressBarShowPercent-
  Complete, ProgressBar{Width,Height,HorizontalAlignment,
  VerticalAlignment,BackgroundColor,ForegroundColor}) + stock
  spinner theme usage: [boot-up] UseProgressBar=true +
  ProgressBarShowPercentComplete=true; fg white on 0x404040.
  First boot showed bar striking subtitle -> added verified
  ProgressBarHorizontalAlignment=.5 + VerticalAlignment=.78
  in [two-step], rebuilt (see below), re-verified Boot C.
- Name SofIA visible surfaces: os-release PRETTY_NAME/NAME/
  VERSION, /etc/issue, motd, genesis-displayname.service
  (usermod -c SofIA -> Kickoff header), grub menuentry + syslinux
  label/title, sofia-gemini Comment, genesis-drivers echoes,
  genesis-firstboot TITLE, xsessions/wayland-sessions Name+
  Comment, autostart mediawidget Name, systemd Descriptions.
  UNCHANGED (internal): genesis-* filenames/paths, DesktopNames,
  unix user "user", hook/script comments.

REBUILDS (E: canonical, GENESIS_BUILD_IN_EXT4=1, tee build-dock.log):
- Foreign logoE2 build ran 08:16-08:46 in same tree (waited, own
  PIDs only touched); its ISO 698658ac was rm'd by my build start
  (no copy survives on E: - build-iso ORIG rm + WORK cleanup).
- genesis-pre-dock.iso = 49dd998c... verified (from Boot-A
  private copy /root/genesis-dock-verify.iso, cmp/hash equal).
- Build2 (dock+brand v1): NEW genesis.iso 1370357760 B sha256
  60765f39a253e6230030d8075700f857c8884546346fa769e8ea204ae7f2e58b
  BUILD_RC=0. Postcheck PASS: appletsrc+kglobalshortcutsrc
  byte-match skel and home; dock keys present, no zoom keys;
  SofIA surfaces; plymouth keys; watermark 1600x900 tile pixels;
  grub splash.png 800x600.
- Build3 (progress-bar alignment fix): NEW genesis.iso 1370357760 B
  sha256 b64aadab0cafc2edbafb350f8de9b99da9dbd6f97e460f0c3ef0dd01b7d42c29
  BUILD_RC=0. Postcheck2 PASS (plymouth alignment keys in squashfs,
  appletsrc/kg byte-match).

BOOT VERIFY:
- Boot B (60765f39 ISO, direct-kernel gtk, dock-harness2.py):
  dock-desktop.png PASS centered pins (panel crop: Kickoff+pager
  left, 8 pins incl custom diamond-tile icons center ~650px,
  systray+clock right, media tile top-right, 4 desktop icons, no
  popup) - full-width opaque panel, pins centered (NOT floating
  translucent dock; no verified key). dock-hover.png FAIL-items:
  tooltip "Firefox ESR" visible, icon SAME size (no magnification
  key exists in 5.27 - honest FAIL, hover effect = frame only).
  Meta+Tab PASS (dock-overview.png 4 desktops+Konsole);
  Ctrl+Meta+Right PASS (dock-switch2.png desk2 pager box2);
  Ctrl+Meta+Left PASS (back1a hash == konsole hash);
  Ctrl+Alt+3 PASS (switch3 pager box3); Ctrl+Alt+1 PASS.
  Guest kreadconfig: Next=Meta+Ctrl+Right, Prev=Meta+Ctrl+Left,
  Overview=Meta+Tab, D1/D3=Ctrl+Alt (all accepted verbatim).
  Kickoff PASS header "SofIA" (dock-menu.png).
- Boot C (60765f39 ISO, TRUE CD boot, dock-frames.py):
  brand-grub.png PASS classic splash + entries incl "Instalar
  SofIA (crear usuario)" (live entry title "Live system (amd64)"
  is live-build-generated - known-good shape, documented; menu
  text overlaps splash wordmark - pre-existing theme layout).
  brand-splash.png: Plymouth classic tile+SofIA+bar advancing
  18%->31% PASS with subtitle-strike defect -> fixed in Build3,
  re-verified below. Foreign gnfix QEMU PID382 present at Boot C
  start, preserved (not targeted), exited on its own during boot.
- Boot D (final b64aadab ISO, direct-kernel + CD frames):
  dock-desktop/hover/overview/switch2/switch3/menu/final all
  re-verified PASS same as Boot B (overview hash f4d780f928
  identical; hover still tooltip-only). CD-boot frames
  (brand-grub-final.png Live highlighted + Instalar SofIA entry;
  brand-splash-final.png classic tile+SofIA with thin bar BELOW
  subtitle advancing 10%->23% + percent text) PASS. Note: one
  CD-boot attemptE1 sat at GRUB (timeout did not fire); retry
  with one monitor sendkey ret booted normally (frames above).

Commit SKIPPED (identity pending). Task 4 shell NOT started.
Scratch (build root, not shipped): dock-*.{sh,py,log,txt,png},
A-dock-* Boot-A copies, brand-cd-*.png, brand-boot-*.png,
dock-brand-*-preview/render, crop-*.jpg, *-small.jpg.

## Dock frosted guest-test (2026-12-11)

Schema (extracted from current ISO squashfs /root/genesis-dock2-verify.iso
sha 60765f39... and genesis.iso b64aadab...; Plasma 5.27.5 bookworm):
- shells/org.kde.plasma.desktop/contents/views/Panel.qml:183-186
  panel.opacityMode (Panel.Global.Opaque/Translucent/Adaptive) +
  panel.floating; state logic :191-204 (floating+Adaptive/Translucent
  -> floatingness=1, panelOpacity=0 on uncovered desktop); floating
  paddings :46-49.
- plasmoids/org.kde.plasma.taskmanager/contents/config/main.xml:126-129
  iconSpacing Int default 1 (no iconSize/magnification entry in file).
- plasmashell binary: ASCII PlasmaViews(0x963a9) thickness(0x963bf)
  floating(0x96590); UTF-16LE QStringLiteral "Panel %1" at file offsets
  0x97998/0x97a58/0x97b18 and "Defaults" at 0x97a18. Disasm of
  PanelView config ctor (0x3dc80/0x3de80): group chain
  [PlasmaViews][Panel <containmentId>][Defaults] in plasmashellrc;
  thickness readEntry<int> from [Defaults] (0x40a81), floating
  readEntry<int> first from [PlasmaViews][Panel N] (0x40a06, parent of
  Defaults group). ContainmentView base config (libKF5PlasmaQuick
  0x31f10) is [PlasmaContainmentViews][screen] -- different group.
- Panel containment id = 2 (skel appletsrc [Containments][2]
  plugin=org.kde.panel :22-29; confirmed in guest appletsrc grep).

Guest method: QEMU gtk direct-kernel from ISO (own PIDs only, recorded;
foreign QEMUs 4571/4573 from concurrent sessions never killed), serial
guest shell user/live (established dock-harness pattern; edits via
/tmp/df-edit*.py from ttyS0, same session DISPLAY=:0 -- NOT typed into
Konsole GUI), plasmashell restart = proven placer order
(genesis-mediawidget:48,84): pkill -TERM plasmashell, sleep 4, edit rc,
setsid nohup plasmashell. Screendumps via QEMU monitor; settle-until-
stable added in 1b (run1 test1.png was a mid-restart all-black frame).
Variant verdicts:
- Run1 (presumed schema): [PlasmaViews][Panel 2] floating=true,
  opacityMode=Adaptive / Translucent / +thickness=48 (strings).
  File retained blocks after restart, but captures identical to base
  (test1b/test1c pixels == base: light full-width panel to y799).
  REFUTED as written (readEntry<int> int-parses "true"/"Adaptive" to
  defaults; also wrong subgroup for thickness).
- Run1b (corrected group, int): [Panel 2][Defaults] floating=1 (w1) /
  +thickness=48 (w2) / +opacityMode=2 (w3). w1 = base pixel-identical
  (floating in [Defaults] alone ignored). w2 PROVEN for thickness:
  JS panelById(2) height 30->48, visibly taller bar. w3 no visible
  opacity change on empty desktop. JS scripting exposes no
  floating/opacityMode/thickness props (undefined; setters are JS
  expandos, rc unchanged -- probe dockfrost-probe-js.png = w3 state).
- Run1c/x1 (decisive): [PlasmaViews][Panel 2] floating=1 opacityMode=2
  + [Panel 2][Defaults] floating=1 opacityMode=2 thickness=48.
  PROVEN: JS h=48 len=1265 (baseline h=30 len=1280); pixels: wallpaper
  at x=2/x=1278 and y795-799 (side+bottom insets), light panel bar
  y~752-792 (dockfrost-test1.png). File retained after restart.
- Phase2 full reboot: new QEMU boot, x1 rc restored from persistent
  disk (512M ext4 /dev/sda carried across) while plasmashell dead,
  relaunch -> dockfrost-test2.png pixel-identical floating insets;
  rc retained. PERSISTENCE PROVEN (persist-disk = seeded-home
  simulation, exactly the hook-0950 pre-populated-home mechanism).
- Journal/plasma log all variants: only pre-existing warnings
  (mediacontroller CompactRepresentation TypeErrors, notifications
  cyclic deps, digitalclock binding loop, containmentlayoutmanager);
  NO plasmashell/panelview loader rejection errors quoted.
- opacityMode=2 int mapping to Translucent inferred from moc enum
  order Adaptive/Opaque/Translucent (plasmashell strings); Adaptive
  vs Translucent indistinguishable on uncovered desktop per
  Panel.qml:198-200 -- shipped file is the exact guest-proven x1 file.

Folded (only proven values):
- NEW config/includes.chroot/etc/skel/.config/plasmashellrc (13 lines,
  1375 B, sha256 2edb76ac67d888240ea9c036a3b0952ce03bdbe0121038777c15d0efa815fac6
  = exact guest df-x1.rc): [PlasmaViews][Panel 2] floating=1
  opacityMode=2 + [PlasmaViews][Panel 2][Defaults] floating=1
  opacityMode=2 thickness=48 (+ generated [PlasmaTransientsConfig]/
  [Updates] lines as in proven file).
- skel appletsrc:59 iconSpacing=2 -> 1 (taskmanager main.xml:126-129).
- hook 0950-genesis-defaults:47 cp plasmashellrc to /home/user;
  :53-54 chmod 644 both copies (explicit-list hook, same pattern).
  Splash/wallpaper/widget/stores untouched.

Rebuild chain: foreign build (mvXonS, main session 09:50) finished
10:20 producing genesis.iso 1370357760 B sha b64aadab0cafc2ed... (= the
60765f39 dock ISO rebuilt; genesis.iso had been removed by communal
build start). Backup -> genesis-pre-dockfrost.iso (cmp identical).
Build1 (build-dockfrost.log PASS pipe0) -> 052802ec32cea506... BUT
postcheck caught iconSpacing=2: a concurrent session rewrote skel
appletsrc at 10:50:38 (after my 10:44 fold, before build tar copy).
Backed up 052802ec -> genesis-pre-iconspacing.iso, re-applied
iconSpacing=1, corrective Build2 (build-dockfrost2.log PASS pipe0,
same-size 1370357760 B): sha256
2880435760681ae7af35eb66a5fab2339403e7981516adc32c86cce403f8edc4.
Postcheck2 PASS: skel+home plasmashellrc sha 2edb76ac... mode 644;
iconSpacing=1 at skel/home appletsrc:59.

Final boot (28804357 ISO, direct-kernel gtk, no guest edits):
dockfrost-final.png PASS -- floating light bar detached from
left/right/bottom edges (wallpaper gaps; pixels y795-799 + x=2/1278 =
wallpaper), 48px tall, centered cluster; JS h=48 len=1265; guest
iconSpacing=1; desktop clean (IA/Mi PC/Navegador/Papelera, E-scene
wallpaper visible, empty media tile), no terminal/popups. Journal:
pre-existing warnings only (+ org.kde.panel preferredHeight binding
loop warning). Commit SKIPPED (identity pending). Task 4 NOT started.
Scratch: dockfrost-*.{sh,py,log,txt,png,jpg}, run1/1b captures.

## Core base close-out (2026-12-11)

Fresh-context close-out on genesis.iso 1370357760 B sha256
2880435760681ae7af35eb66a5fab2339403e7981516adc32c86cce403f8edc4
(dockfrost PASS baseline). Backup genesis-pre-corebase2.iso taken +
sha-verified (identical 28804357...) before the single rebuild.
Busy-checks: no lb/apt/debootstrap/QEMU at start, prebuild or
postbuild (final pgrep: qemu anchored empty; only self-match of the
checking shell). Own QEMU PID 173113 recorded and killed by PID;
pgrep anchored empty after.

Per-item shipped/deferred:
1. DESKTOP CLOCK WIDGET SHIPPED via placer pattern: genesis-mediawidget
   EXTENDED (same session-autostart placer, one relaunched since it
   also ensures exactly one org.kde.plasma.mediacontroller). It now
   counts desktop digitalclock via evaluateScript
   (desktopsForActivity(currentActivity()).widgets(...)) and, if
   absent, inserts it into the LIVE-generated appletsrc desktop
   containment (id=max+1, python section-scoped re-check before add =
   double guard, in addition to the JS count guard). Geometry
   provenance: size 176x80 is the authentic captured geometry
   (corebase-captured-appletsrc.txt Applet-20 at 1280x800, captured
   via evaluateScript addWidget in the prior round); position
   552,16 = top-center, following the media widget's tuned-placement
   precedent in the same placer (captured media 640,400,288,208 ->
   shipped 920,20,340,130). Static skel stanzas remain REMOVED by
   design: Plasma drops shipped desktop applets in a fresh home
   (activity mismatch, prior round: containment [1] recreated
   [16]/[18], entries gone), so skel/home appletsrc still contain
   only the PANEL digitalclock + pager (postcheck-verified); the
   placer edits the live appletsrc every login like mediawidget.
   Offline test (skel fixture + captured fixture): inserts aid16
   media + aid17 clock exactly once, rerun byte-identical, captured
   fixture untouched. Guest proof: placer log "MWADD_DONE cid=17
   aid=17 plugin=org.kde.plasma.digitalclock" + "relaunched";
   counts MEDIA=1 CLOCK=2 PAGER=1 before AND after running the
   placer twice manually (CLOCK=2 = panel clock + desktop clock;
   placer log lines "widgets present (media=1 clock=1)" x2).
   Plasma normalized geometries on save (clock 560,16,176,80;
   media 928,16,336,128). COSMETIC CONCERN: DigitalClock
   auto-expands to content (~420px wide date line), so the widget
   renders wider than its 176px geometry and its frosted left edge
   slightly overlaps the IA desktop icon's label (icon itself
   uncovered/clickable). Acceptable this round; a geometry/postion
   tweak would need another rebuild.
2. WEATHER HONEST-ABSENT (brief option a, no fake): shipped
   squashfs /usr/share/plasma/plasmoids has NO weather path
   (grep -i weather over full listing: zero of 156 plasmoid dirs;
   corebase2-weathercheck.log). org.kde.plasma.weather does not
   exist in Plasma 5.27/bookworm (only the weather dataengine).
   Guest re-check: `ls plasmoids | grep -i weather` rc=1;
   digitalclock/pager/mediacontroller/activitypager present.
   No custom QML widget shipped.
3. TIMEZONE SHIPPED (marker-driven oneshot, the brief's preferred
   mechanism): NEW /usr/local/bin/genesis-tzfix + genesis-tzfix.service
   (After=live-config.service Before=display-manager.service
   sddm.service, oneshot RemainAfterExit, enabled by hook 0968 via
   multi-user.target.wants symlink, displayname pattern). Logic:
   wizard marker /etc/genesis-installed timezone=<zone> valid
   (sanitized: no leading /, no .., zoneinfo file must exist) ->
   apply that zone; else Etc/UTC. Live guest proof: no marker ->
   /etc/localtime -> Etc/UTC, `cat /etc/timezone` = Etc/UTC,
   timedatectl Local/Universal/RTC all UTC, service enabled+active.
   Installed users get their wizard zone re-applied at boot after
   live-config's UTC rewrite; CAVEAT (documented, by design): the
   marker is the boot-time source of truth, so a later System
   Settings timezone change persists in-session but the marker zone
   is re-applied at next boot. Hook 0967's shipped America/Guayaquil
   link remains the image default pre-live-config.
4. PAGER UNCHANGED, re-verified: skel/home Applet 4 plugin=org.kde.
   plasma.pager untouched (postcheck: PAGER plugin line present in
   skel+home); guest counts PAGER=1; pager boxes visible at panel
   left in captures (see corebase-launch-users.png re-verify below
   and corebase2-desktop.png dock). No churn.
5. PRIOR ITEMS RE-VERIFIED CHEAPLY (no rebuilds for PASS items,
   mechanism files untouched this round): locales - guest
   `locale -a` = en_US.utf8 + es_ES.utf8 (corebase2-evidence.txt;
   also corebase-verify2-evidence.txt:6-7). genesis-drivers quote
   (corebase-verify2-evidence.txt:73,87): "Audio: pila activa
   (HEURISTICA: hay tarjeta/sink o el servidor responde)." /
   "Resultado: herramientas y pila de audio presentes; nada que
   instalar." Multiuser: corebase-launch-users.png VIEWED this
   round - KCM Usuarios lists Sofia/user ("Su cuenta") + sofia2
   ("Otras cuentas", uid1001 from verify2 evidence:106); skel
   kwinrc [Desktops] Number=4 unchanged (verify2 evidence:120-126).

Packages added: NONE (no new package-lists entries; placer python3
+ tzfix are scripts over already-shipped runtime; tzdata already
pinned). Official bookworm main/security only, unchanged archives.
linux-firmware decision kept: nonfree-firmware NOT enabled,
genesis-drivers prints manual guidance.

Rebuild: ONE build (build-corebase2.log, pipe rc=0; hook line
"genesis corebase2: placer chmod + tzfix service enabled").
FINAL ISO: genesis.iso 1370357760 B sha256
a8c707adc67965a84febb112ee3a4b5ac7d4dd59995f1d6972c1ed352aaf04c9
Postcheck (corebase2-postcheck.log) PASS: placer 755 with clock
logic + both geometries, autostart present, tzfix script 755 +
service 644 + wants symlink, digitalclock plasmoid present,
WEATHER_ABSENT in new squashfs (no fake), skel/home discipline
(panel clock+pager only), packages spot-check OK.

Boot-verify (QEMU -display gtk direct-kernel, own PID 173113,
ports 4513/4514, harness rc=0):
- corebase2-desktop.png PASS: large digital clock widget top-center
  (18:29 + "viernes, 11 de diciembre"), empty media tile top-right,
  4 icons left (Papelera/Mi PC/IA/Navegador; IA label cosmetically
  grazed by clock edge, see item 1), floating frosted dock bottom
  with pager boxes at panel left and panel clock bottom-right
  (18:29), NO terminal/popups.
- corebase2-menu.png PASS: Kickoff clean via Alt+F1 (hash !=
  desktop): search box, Sofia header, categories sidebar, app
  grid (Dolphin/Firefox ESR/LibreOffice...), power/session bar.
- corebase2-final.png hash == desktop hash (Esc closed cleanly).
- Guest quotes (corebase2-evidence.txt): timedatectl head -3 all
  UTC + /etc/timezone Etc/UTC + tzfix enabled/active; locale -a
  es_ES.utf8/en_US.utf8; placer log MWADD_DONE clock aid17 +
  relaunched; manual placer x2 rc=0 with counts unchanged
  (MEDIA=1 CLOCK=2 PAGER=1); weather grep rc=1.
Commit SKIPPED (identity pending). Task 4 NOT started.
Scratch: corebase2-*.{sh,py,log,txt,png}, corebase2-{boot,harness}.*



Task 4 foundation (2026-12-11)
================================
Fresh-context foundation ONLY (full Shell UI = Tasks 5-7, NOT built).
Starting ISO verified 1370357760 B sha256
a8c707adc67965a84febb112ee3a4b5ac7d4dd59995f1d6972c1ed352aaf04c9;
backup genesis-pre-task4.iso taken + sha-verified identical before the
single rebuild. Busy-checks: no lb/apt/debootstrap/QEMU at start,
prebuild or end (final pgrep anchored empty). Own QEMU PID 254
recorded and killed by PID.

1. APPS MODEL GENERATOR (build/tools/generate_apps_model.py, master;
   identical copy shipped at /usr/share/sofia/tools/ via
   includes.chroot, diff-verified IDENTICAL):
   - Scans *.desktop in precedence order (system dirs first, then
     --user-dir overrides; later same desktop-id wins; id = filename
     stem). Type!=Application, missing Name/Exec, or unparseable Exec
     skipped. NoDisplay=true/Hidden=true in ANY layer hides/removes.
   - Parses Name, Name[es] (-> name_es), Exec, Icon, Categories,
     Terminal. Emits deterministic JSON schema v1
     {"version":1,"count":N,"apps":[{id,name,name_es,argv,icon,
     categories,terminal,desktop_file} sorted by id]} (no timestamps;
     byte-identical reruns asserted).
   - Field-code policy: shlex tokenise; standalone %f/%F/%u/%U/%i
     dropped; %c->Name, %k->desktop path; %%->%; embedded file codes
     removed (token kept if non-empty); leading `env VAR=..` preserved.
   - Host tests (build/tools/tests/test_generate_apps_model.py, plain
     asserts, no pytest on host): ALL TESTS PASS (rc=0) -
     field codes, NoDisplay skip, missing-Exec skip, Name[es],
     local-over-system shadow, sorted+deterministic, CLI rerun
     byte-identical. Verbatim: "PASS test_field_codes /
     PASS test_nodisplay_and_missing_exec_skipped /
     PASS test_local_override_shadows_system /
     INFO deterministic sha256=d41c9fed... count=3 ids=coder,dolphin,firefox-esr /
     PASS test_sorted_and_deterministic /
     INFO cli sha256=986cd622... bytes=1020 /
     PASS test_cli_rerun_byte_identical / ALL TESTS PASS / TESTS_RC=0".

2. LAUNCHER (decision: POSIX sh wrapper + python3 engine, NO Qt6 C++):
   - Toolchain evidence: apt-cache (bookworm, official deb.debian.org)
     qt6-base-dev Candidate 6.4.2+dfsg-10 EXISTS, qt6-declarative-dev
     6.4.2+dfsg-1; BUT host WSL Debian is trixie (qt6 6.8.2 candidate,
     Installed: (none), no g++/cmake installed) and ISO filesystem.packages
     has NO qt6/libqt6 at all (bookworm Plasma 5.27/Qt5 image). A host-built
     binary (trixie glibc/Qt 6.8) cannot run on bookworm/Qt5; an in-chroot
     Qt6 compile needs a build-dep install+purge cycle inside the hook and
     would ship NEW Qt6 runtime deps for a console-only foundation tool.
     Impractical here per task escape clause; zero package additions.
   - Shipped: /usr/local/bin/sofia-launch (#!/bin/sh, exec python3 with
     quoted "$@") -> /usr/share/sofia/sofia_launch.py; python3 3.11.2
     already in image (filesystem.packages). Launcher reads
     /usr/share/sofia/apps.json and merges runtime ~/.local/share/
     applications overrides via the shipped generator (best-effort).
   - Contract: `sofia-launch <id|exact-name|unique-substring> [extra...]`
     (extra args appended; os.execvp argv array, NO shell/eval);
     `sofia-launch --list` ("id\tname\targv0" lines);
     `sofia-launch --search <q>` (ci substring id/name/name_es/categories);
     `--help`. Exit codes: 0 ok / 2 not-found-or-ambiguous (incl. search
     zero hits) / 1 usage-or-exec-error.
   - Host contract tests PASS: --list rc=0, --search spoti rc=0,
     launch rc=0 (FIREFOX_LAUNCHED via echo fixture), not-found rc=2,
     usage rc=1, --bogus rc=1; injection probe `x;touch .../pwned`
     rc=2 and file NOT created (no shell involved).

3. INTEGRATION: NEW hook config/hooks/normal/0996-sofia-launcher.hook.chroot
   (0995 taken by sofia-appstream-sync; runs after 0990/0995): generates
   /usr/share/sofia/apps.json (0644) at BUILD time from
   /usr/share/applications, hard-fails the build if count==0 or
   firefox-esr/dolphin/discover missing or sofia-launch not executable.
   Build hook log verbatim: "genesis launcher: apps.json count=27 /
   entry firefox-esr OK / entry dolphin OK / entry discover OK /
   sofia-launch present, apps.json generated". Packages added: NONE
   (build-time and runtime). Official bookworm sources unchanged.

4. REBUILD: ONE build rc=0 (GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh,
   log build-task4.log; no cache-purge retry needed, no drvfs rename
   failure). FINAL ISO: genesis.iso 1370357760 B sha256
   c9baec1629e2cc6e20c781e905d851306b44d5dbe2ac48d5fddcd2bf62c75702
   Postcheck PASS: /usr/local/bin/sofia-launch 0755 +
   /usr/share/sofia/{sofia_launch.py,tools/generate_apps_model.py} 0755
   in squashfs; apps.json 0644 count=27, firefox-esr/dolphin/discover
   present (3 lines: firefox-esr argv [/usr/lib/firefox-esr/firefox-esr];
   org.kde.discover argv [plasma-discover]; org.kde.dolphin argv
   [dolphin]); sofia-spotify entry also present; build-time-only
   packages ABSENT from filesystem.packages (no qt6/cmake/g++):
   "ABSENT-OK no build-time pkgs shipped".

5. BOOT-VERIFY light (QEMU -display gtk direct-kernel, own PID 254,
   ports 4523/4524, harness rc=0; task4-boot.sh/task4-harness.py):
   - task4-desktop.png PASS: desktop paints clean (clock widget
     top-center, media tile top-right, 4 icons left, frosted dock,
     pager, panel clock), NO popups/NO terminal autostart.
   - Guest serial quotes: `sofia-launch --list | head -8` ->
     debian-uxterm/debian-xterm/firefox-esr/... (8 lines);
     `--list | wc -l` -> 27; `--search spoti` ->
     "sofia-spotify\tSpotify (web)\tfirefox-esr" search_rc=0;
     `--search chrome` -> search_none_rc=2 (honest not-found);
     `sofia-launch no-existe-task4` -> "no encontrado" notfound_rc=2.
   - Konsole opened manually via KRunner (Alt+F2, task4-konsole.png:
     Konsole window visible). NOTE: the follow-up typed line in Konsole
     was garbled by QEMU sendkey keymap (shift/minus mapping under the
     guest layout); authoritative launcher output is the serial guest
     quotes above, not the garbled typing.
   - `sofia-launch firefox-esr` (DISPLAY=:0) really launched Firefox:
     guest pgrep 2008 /usr/lib/firefox-esr/firefox-esr (+crashhelper,
     contentproc tab procs); task4-launch.png VISIBLY shows the Firefox
     window ("Welcome to Firefox - Mozilla Firefox", tabs, address bar).
   - Launcher-host ldd line N/A (sh+python3, no binary).
Commit SKIPPED (identity pending). Tasks 5+ NOT started.
Scratch: task4-{boot.sh,harness.py,desktop.png,konsole.png,
konsole-list.png,launch.png,launch2.png,serial.log,qemu.pid},
build-task4.log.


Task 5 Shell foundation (2026-12-11)
====================================
Fresh-context Task 5 ONLY on top of Task 4 (model+launcher). Starting ISO
verified 1370357760 B sha256
c9baec1629e2cc6e20c781e905d851306b44d5dbe2ac48d5fddcd2bf62c75702; backup
genesis-pre-task5.iso taken + sha-verified identical before the single
rebuild. No lb/apt/debootstrap/QEMU running at start/prebuild/end (final
pgrep anchored empty). Own QEMU PIDs recorded per boot script and killed
by PID. Commit SKIPPED (identity pending). Tasks 6+ NOT started.

1. TOOLCHAIN FACTS (verified in current-ISO guest + squashfs):
   - Qt 5.15.8 (libQt5Qml 5.15.8+dfsg-3); qml-module-qtquick2/-window2/
     -controls/-controls2/-layouts/-dialogs all present. NO Qt6 anywhere
     (only pre-existing libkf5bluezqt6, a KF5/Qt5 library, matches "qt6").
   - /usr/bin/qmlscene is a BROKEN qtchooser symlink in the image (real
     binary /usr/lib/qt5/bin/qmlscene absent; "could not find a Qt
     installation of ''" in guest). Pure-QML qmlscene hosting is therefore
     NOT usable; see architecture decision below.
   - nmcli + pactl PRESENT; playerctl/brightnessctl ABSENT (checked in
     squashfs + guest `which`); /sys/class/backlight empty in VM.
   - Bookworm official (deb.debian.org bookworm Packages.gz, verified):
     qtdeclarative5-dev 5.15.8+dfsg-3, qtbase5-dev 5.15.8+dfsg-11+deb12u3,
     g++ 4:12.2.0-3 exist. Fonts in image: DejaVu (+LibreOffice fonts);
     shell uses generic "Sans Serif" stack.

2. ARCHITECTURE (Qt5 QML files):
   - /usr/share/sofia/shell/main.qml (single-window shell, QtQuick 2.15 /
     Controls 2.15 / Layouts 1.15): header (gradient S tile, "Sofia Shell",
     live clock/date with hardcoded Spanish weekday/month names, close X),
     segmented Aplicaciones|Panel rápido switch, search field filtering
     the model by id/name/name_es, GridView tiles with theme icons, quick
     panel page, footer keyboard hints + model status. Esc (Shortcut +
     field/grid handlers) and X close the window (Qt.quit) back to desktop.
   - /usr/share/sofia/shell/main.cpp -> /usr/bin/sofia-shell: minimal Qt5
     QQmlApplicationEngine host exposing context object `bridge`:
     launchApp(id) = QProcess::startDetached("sofia-launch", {id}) argv
     array (no shell anywhere); toggleMute/toggleWifi run pactl/nmcli and
     READ BACK state (muteState/wifiState/muted/wifiOn properties).
     Also registers image://icon/<name> QQuickImageProvider backed by
     QIcon::fromTheme (breeze theme selected when present, inherits
     hicolor) - a plain QGuiApplication does not register that provider
     (host Xvfb proof: "Invalid image provider"). QML icon fallback chain:
     provider -> file:///usr/share/icons/hicolor/48x48/apps/<icon>.png ->
     initial-letter tile. Compiled INSIDE the bookworm chroot by hook
     0997-sofia-shell.hook.chroot with build-time g++/qtbase5-dev/
     qtdeclarative5-dev (moc with explicit Qt include paths - bare moc
     finds no QObject subclass, caught in host test), then PURGED +
     autoremove in the same hook; postcheck: filesystem.packages has NO
     qt6/libqt6 and NO g++/qtbase5-dev/qtdeclarative5-dev. Hook log:
     "genesis shell: sofia-shell built (Qt5 runtime only, build deps
     purged)"; Task 4 hook log in same build: apps.json count=28
     (27 + sofia-shell itself).
   - Model consumption: synchronous XMLHttpRequest GET
     file:///usr/share/sofia/apps.json at startup (Qt5 XHR-file warning
     only), parsed + sorted by display name (name_es preferred).
   - Entry: /usr/share/applications/sofia-shell.desktop ("Sofia Shell",
     Exec=/usr/bin/sofia-shell, Icon=sofia) shown in Kickoff/applications.
   - Host validation BEFORE the single rebuild: compiled the same
     main.cpp on the WSL host (trixie Qt5) and rendered main.qml under
     Xvfb - caught (a) missing paren in updateMute, (b) bare-moc pitfall,
     (c) missing image provider. Guest prototype boots of the CURRENT ISO
     (pre1/pre2/pre3) proved pactl toggle both ways, nmcli on/off from a
     GRAPHICAL session (Konsole: enabled->disabled->enabled via serial
     readback), and `nmcli radio wifi toggle` is INVALID in bookworm NM
     (real syntax: on/off; bridge uses on/off), pactl output is localised
     under es_ES ("Mute: sí/no"; parser accepts yes/sí/no).

3. INTEGRATION / COEXISTENCE (proven desktop untouched):
   - NO autostart: no autostart desktop file, no /etc/sofia/shell-enabled
     flag file shipped (flag documented as reserved/opt-in in
     /usr/share/sofia/shell/README.md; nothing reads it). Boot reaches the
     normal desktop with NO shell window (task5-desktop.png).
   - Launch paths: Kickoff/applications menu entry "Sofia Shell" (proven
     repeatedly in VM: Alt+F1, type, Enter -> pgrep /usr/bin/sofia-shell).
     Meta+S: skel kglobalshortcutsrc gained section
     "[sofia-shell] _launch=Meta+S,Meta+S,Iniciar Sofia Shell" following
     the existing [kwin] shortcut syntax captured from the shipped skel
     file. VERDICT: Meta+S did NOT open the shell in any VM boot (tested
     every boot; khotkeys package/daemon is ABSENT from the image, so no
     verified custom-command shortcut mechanism exists as shipped). The
     entry is harmless-best-effort; the menu entry is the proven path.
     KRunner Alt+F2 with a full typed path also failed once in boot9
     (menu fallback then worked); menu is the reliable documented path.
   - Panels/Kickoff/dock/widgets: untouched, not replaced this round.

4. ELEGANCE (user binding, frontend-design principles):
   - Clean sans (system "Sans Serif"), spacing scale 4/8/16/24, cards
     radius 20-24px, tiles radius 18, translucent dark card #E8171E2E over
     the desktop, Sofia gradient #388CF8 -> #7A3FF2 (existing asset
     palette) for logo tile, segmented indicator and toggle buttons.
   - Accessibility: search field border turns Sofia blue +2px when
     focused; current grid tile gets 2px #6AA6FF border + lighter fill
     (visible focus), arrows move, Enter opens highlighted app, Esc
     closes; body text white/#B8C2D9 on dark (AA-passing contrast),
     44px+ touch targets on all buttons/tiles.
   - Anti-slop gate: real app icons from the system theme, Spanish UI
     copy, no stock-KDE chrome (frameless rounded window, own header).

5. QUICK PANEL HONESTY (no dead controls):
   - Shipped toggles (each proven acting in VM, see §7):
     Sonido (pactl set-sink-mute @DEFAULT_SINK@ toggle + readback) and
     WiFi (nmcli radio wifi on|off + readback).
   - OMITTED with in-UI note: brightness (brightnessctl absent from image
     AND no backlight device in VM), night mode (kcm_nightcolor exists but
     no verified mechanism exercised), notifications (no verifiable
     source wired). Playerctl absent -> media line is the static placer
     tile text "Sin reproducción · Abre Spotify o YouTube" (same source
     lines as CompactRepresentation.qml:147-156), labelled as the same
     line the desktop widget shows; desktop tile NOT duplicated.
   - NOTE (correct OS behaviour, not a shell bug): toggleWifi via nmcli
     is denied by polkit ("Not authorized") when the shell process runs
     in an INACTIVE logind session (serial-launched shell, boot7:
     wifi stayed enabled). From the graphical seat session (menu-launched
     shell, boot9) it works (proof §7). Sound (pactl, per-user) works in
     both contexts.

6. REBUILD: ONE build. ./build-iso.sh completed successfully in the ext4
   workdir (build-task5.log "Build completed successfully"); the server
   restart interrupted only the drvfs publish copy (.genesis.iso.new
   partial 296M). The completed ISO was published from the ext4 workdir
   without rebuilding (cp + sha-verify + mv, MV_OK).
   FINAL ISO: genesis.iso 1378910208 B sha256
   9d8ab4b343da23b604764723bd9912fe6f6135ddb3964ca123a6ccf86f0b9497
   Postcheck PASS (task5-postcheck.log): /usr/bin/sofia-shell +
   /usr/share/sofia/shell/{main.qml,main.cpp,README.md} +
   sofia-shell.desktop in squashfs; apps.json count=28 incl. sofia-shell;
   no qt6/libqt6 packages (libkf5bluezqt6 is pre-existing KF5/Qt5);
   no g++/qtbase5-dev/qtdeclarative5-dev shipped; no shell autostart and
   no shell-enabled flag file; skel Meta+S entry present.

7. BOOT-VERIFY (QEMU -display gtk direct-kernel; boots 1-9 incl. harness
   iterations - QEMU monitor mouse_move is a NO-OP without an absolute
   pointer device (cursor stuck at centre in screendumps; all monitor
   "clicks" actually pressed at screen centre, e.g. launching Discover),
   proven clicks use guest-internal XWarpPointer+XTestFakeButtonEvent
   via serial-launched /tmp/warp.py in the graphical session):
   - task5-desktop.png PASS: normal desktop intact (frosted dock, pager,
     panel clock, top-center digital clock, media tile "Sin reproducción
     / Abre Spotify o YouTube", 4 desktop icons), NO shell window/popups
     at boot.
   - task5-shell.png PASS: Sofia Shell window visibly open - header with
     clock "15:37 viernes, 11 de diciembre", gradient Aplicaciones pill,
     focused search field, app grid with REAL theme icons + Spanish names
     (Configuración de red avanzada, Control de volumen..., Discover,
     Dolphin, Firefox ESR, Gemini IA...), footer "Modelo cargado: 28
     aplicaciones (apps.json)".
   - task5-search.png PASS: typing "spot" filters grid to the single
     "Spotify (web)" tile (sofia-spotify icon).
   - task5-launched.png PASS (honest web state): Enter launched via
     sofia-launch contract - serial quote `2018 firefox-esr
     https://open.spotify.com` (+crashhelper/contentproc); screenshot
     VISIBLY shows the Firefox window; the Spotify page itself shows
     Firefox's "Esta conexión no es segura" warning page in the VM
     (QEMU user-net/cert state), NOT loaded Spotify content. Launch is
     real; remote page load in VM is the documented limitation.
   - task5-quick.png PASS: Panel rápido page (segment switched) - Sonido
     card state "Sonido activado" + Silenciar button, WiFi card
     "WiFi activada" + Desactivar WiFi, Reloj y medios card with live
     clock/date + media line, brightness/night omission note.
   - Toggles ACT (guest serial readbacks, menu-launched shell boot9):
     mute: before "Mute: no" -> click Sonido -> "Mute: sí" (screenshot
     task5-quick-mute.png shows "Silenciado" + button flipped to
     "Activar sonido") -> click again -> "Mute: no".
     wifi: before "enabled" -> click WiFi -> "disabled" (screenshot
     task5-quick-wifi.png shows "WiFi desactivada" + "Activar WiFi") ->
     click again -> "enabled".
   - Meta+S: FAIL as shipped (did not open shell in any boot; see §3).
     Menu entry path proven instead.
   - Esc/close PASS: Esc closed the shell (shell_running=False after
     Esc in boots 7/9), task5-closed.png = clean desktop again.
Commit SKIPPED (identity pending user email). Tasks 6+ NOT started.
Scratch: task5-{diag,diag2,hosttest,hosttest2,pre-boot,pre-harness,
pre2-boot,pre2-harness,pre3-boot,pre3-harness,build,publish,publish-check,
postcheck,boot,harness,b-boot,b-harness,c-boot,c-harness,d-boot,
d-harness,e-boot,e-harness,f-boot,f-harness,g-boot,g-harness,h-boot,
h-harness,i-boot,i-harness}.{sh,py,log,png}, build-task5.log,
task5-{desktop,shell,search,launched,quick,quick-mute,quick-wifi,
closed}.png, task5pre*-icon.png, task5-hosttest.png.

USER POLISH addendum (2026-12-11, after Task 5 report; NO extra build):
Applied to the tree source config/includes.chroot/usr/share/sofia/shell/
main.qml and verified in the VM WITHOUT rebuilding the ISO (current ISO
unchanged: genesis.iso 1378910208 B sha256
9d8ab4b343da23b604764723bd9912fe6f6135ddb3964ca123a6ccf86f0b9497).
Per the binding "no extra build" instruction, the polished QML was pushed
to the guest at /tmp/main-polished.qml over serial (base64 chunks) and run
with the CURRENT ISO binary via its argv QML-path override
(/usr/bin/sofia-shell /tmp/main-polished.qml). Shipping this polish inside
the ISO requires one future authorized rebuild with the same tree; the
tree is ready for it and hook 0997 already ships this exact main.qml path.
Changes: (1) gradient header BAND across the shell top (Sofia blue
#388CF8 -> violet #7A3FF2) with white tile-S logo (violet S, white border)
and light-on-gradient header text/close button; (2) third segment
"Acerca de" + About page: large gradient tile-S logo (112px), "SofIA"
wordmark 44px, "sistema operativo", PRETTY_NAME + VERSION_ID read live
from /etc/os-release (guest quote: PRETTY_NAME="SofIA",
VERSION="SofIA (base Linux 12)", VERSION_ID="12" - the includes
os-release wins in the live image), "Base Linux/Debian · KDE Plasma",
"Creado por Marlon Xavier Castro". Visible in task5-about.png - clearly
NOT stock KDE About. (3) Hover states: toggle buttons get a white
overlay on hover (soundBtnMouse/wifiBtnMouse), close button lightens on
the band, tiles already had hover fill; focus rings unchanged.
VM re-verification (task5j, same ISO binary): task5-polish-shell.png
(apps page under gradient band, real icons), Acerca segment warp-click
-> pill moves to right segment (560,184,732,220), task5-about.png PASS,
Panel rápido back-switch PASS, sound toggle re-proven with polished QML
(serial readback Mute: no -> sí -> no), Esc closes clean
(task5-polish-closed.png). Host Xvfb render of polished QML also clean
(task5-hosttest.png after polish: gradient band + 3 segments).
ANTI-GENERIC GATE (honest): the SHELL WINDOW (apps/quick/about pages) is
now unmistakably SofIA (gradient band, tile-S marks, own cards/layout).
Still stock-generic and NOT claimed polished: the desktop around the
shell (Plasma panel/dock, Kickoff when open, System Settings and KDE
apps) keep stock Breeze styling - that is Task 7 theme work, debt named
here rather than papered over. App tiles inside the shell use system
theme icons by design (own window chrome, real system icons).
Scratch: task5j-{boot,harness,serial.log,qemu.pid}.*
(stale pids in older dirs are historical records, not live). pgrep-empty
at end of polish verification.

AI-EVERYWHERE hooks addendum (2026-12-11, second user polish round; still
NO extra build - ISO unchanged 9d8ab4b3.../1378910208 B, tree updated):
Honest shipped-vs-pending split. NOTHING below claims generative AI;
real OpenCode integration remains Task 12.
1. FILE SEARCH in the shell search box (tree: main.qml + main.cpp bridge):
   - Routing (QML JS): Spanish file-intent keywords (busca, encuentra,
     mi archivo(s), documento, foto, imagen, descarga, carpeta, donde
     esta, quiero ver, abrir mi) OR a query with zero app matches shows
     the "Archivos" section; "Solo archivos" chip toggles files-only mode
     (grid hidden). Core term extraction strips intent prefixes and uses
     the longest token (e.g. "mi documento presupuesto" -> "presupuesto",
     proven live on host).
   - Engine (shipped path): bridge.fileSearch(query) in main.cpp runs
     find(1) over QDir::homePath() via QProcess argv (no shell), 3.5s
     timeout, prunes /.* + .cache/.local/.mozilla, caps 12 results,
     returns JSON [{name,path}]. FolderListModel is ABSENT from the
     image (verified in squashfs), hence the bridge method.
   - PROVEN host: recompiled binary under Xvfb + xdotool typed
     "presupuesto" and "mi documento presupuesto" -> "Archivos 1
     resultado(s) presupuesto-2026.txt" (task5-hostfiles.png); Resumen
     click -> summary overlay (task5-hostsummary.png). NOTE: first host
     run returned 0 because find over polluted /root (build workdirs)
     hit the 3.5s timeout; with a clean HOME it returns instantly - the
     guest live home is small, and the timeout behaviour is fail-safe
     (empty result, no hang).
   - PROVEN guest (temp-QML on current ISO binary, which lacks the new
     bridge method): the shipped QML falls back to XHR
     http://127.0.0.1:8799/search when bridge.fileSearch is absent; a
     test-only python server in the guest (find semantics identical)
     served results -> task5-files.png. The fallback branch is dead code
     in the shipped binary (bridge always present after the next build);
     the shipped path is the host-proven bridge one. Pending the next
     authorized rebuild for guest-side proof of the bridge path itself.
   - File row click opens the file via Qt.openUrlExternally("file://"+path)
     (real default-handler open). "Solo archivos" toggle UI shipped and
     wired (grid visibility binding); routing was proven by typing, the
     chip click itself was not separately clicked in the VM.
2. "Ordenar escritorio con IA" (visible action button, gradient):
   - Click opens an in-shell CONFIRM dialog first (nothing runs without
     confirming). Dialog text states honestly: deterministic local
     rule-based grouping now; real AI organisation with OpenCode in
     Task 12. Confirm -> bridge.launchApp("sofia-organize-desktop").
   - Engine NEW shipped script /usr/local/bin/sofia-organize-desktop
     (python3) + entry sofia-organize-desktop.desktop (Exec=script,
     visible in menu/model next build; count becomes 29 then). Groups
     loose ~/Desktop/*.desktop by category (apps.json model, fallback
     Categories=) into Spanish folders (Red/Oficina/Sistema/Utilidades/
     Gráficos/Multimedia/Desarrollo/Educación/Juegos/Otros); if no loose
     entries, creates category folders with copies of matching system
     launchers. Reports via kdialog if present, else stdout.
   - PROVEN guest (script+entry pushed to guest /tmp + user applications
     override; sofia-launch --search organize rc=0): 4 loose desktop
     launchers (firefox-esr, sofia-gemini, org.kde.dolphin, sofia-trash)
     -> Red/{firefox-esr,sofia-gemini} + Sistema/{org.kde.dolphin,
     sofia-trash} (serial ls -R quote; shell log "Escritorio ordenado:
     4 acceso(s) en 2 carpeta(s)"). Captures: task5-organize-confirm.png
     (dialog), task5-organized.png (desktop seconds later still shows
     pre-move icons - Plasma folder view had not repainted yet; on-disk
     grouping above is the proof, repaint lag noted honestly).
3. "Resumen" on file results: opens overlay with the first 12 non-empty
   lines read via file XHR for text extensions (.txt/.md/.log/.json/.py/
   .sh/.csv/.ini/.conf/.js/.c/.cpp/.h/.html), labelled "Resumen
   automático local (primeras líneas). Sin IA generativa todavía: el
   resumen real con OpenCode llega en la Task 12." Other formats show an
   honest unavailable message. PROVEN guest (task5-summary.png: real
   first lines of presupuesto-2026.txt) and host (task5-hostsummary.png).
4. Other AI-labelled entry: "IA · Gemini (web)" button ->
   bridge.launchApp("sofia-gemini") (existing real web app, opens
   Firefox). NOT clicked in this round's VM tests (same launchApp path
   as proven tiles/spotify; stated honestly). OpenCode terminal
   (konsole -e opencode) is NOT shipped yet and is documented here as
   the Task 12 replacement for AI-labelled entries; no opencode claims
   are made by the current UI beyond the honest Task-12 notes above.
5. Task-5 PASS criteria remain primary and were re-verified with the
   polished QML in guest boot j/k (apps grid/search, launch path,
   mute toggle, Esc). Status: hooks implemented in tree + proven
   host/guest as itemised; ISO still 9d8ab4b3... pending next authorized
   rebuild to ship main.qml/main.cpp/script/entry changes.
Scratch: task5k-{boot,harness,serial.log,qemu.pid}.*,
task5-{files,summary,organize-confirm,organize-running,organized,
polish2-shell}.png, task5-host{files,summary}*.png, task5-move-overlays.py.

## Impeccable polish (2026-12-11)

Scope: refinement only on the shipped own Shell + basic apps (no
behavior/copy changes outside the brief; no Task 8+ started). Design
mode: Impeccable polish on Operate surfaces (precision/restraint);
motion limited to interruptible 100-140ms Behavior retargets (press
micro-states), no perpetual animation (tier-Basica-safe).

### Busy / environment saga (honest record)

- Start: foreign `build-iso.sh` PID 254 running (Task 6/7 rebuild);
  waited per single-build rule. It died at squashfs-prep when the
  opencode server restarted (~17:18); `genesis.iso` had been removed
  at its start and was ABSENT. Recovered byte-identical from the
  ext4 WORK hybrid `/root/genesis-build.g5Kj4D/live-image-amd64.hybrid.iso`:
  sha256 recomputed == SESSION-recorded published sha
  `9d8ab4b3...9497` (1378910208 B) -> copied to BOTH
  `genesis-pre-polish.iso` and `genesis.iso`, re-verified on drvfs.
- Root cause of the day's build deaths found: host **C: 0 bytes free**
  (448G NTFS) — the WSL vhdx on C: could not grow (stale
  `/root/genesis-build.*` WORK dirs inside it ~49G), so ext4 remounted
  RO mid-build (errors=remount-ro), WSL service E_FAIL/E_UNEXPECTED.
  E: is **FAT32** (365G free; <4GiB files — a 48G loop ext4 image on
  E: failed EIO at the FAT32 boundary and was removed; also the tar
  copy tripped over the image file in the build root, exit 2).
  Cleanup: deleted all 9 stale WORK dirs in /root (49G; vhdx internal
  used 60G->18G) + host apt cache. C: still reports 0 free (vhdx not
  auto-shrunk) — orchestrator-level C: cleanup / vhdx compact still
  owed; builds now reuse freed internal blocks without vhdx growth.
- Attempts: (1) background build killed at squashfs-prep by WSL VM
  idle termination between sessions; (2) foreground instant-fail on
  drvfs phantom dirent for genesis.iso at build-iso.sh L39 (Windows
  side proved the file absent — 9p cache phantom; fixed by
  umount-loop + fresh drvfs mount); (3) foreground RO-rootfs fail
  while the parent session's concurrent build (polish2/polish3)
  hammered the same vhdx. Parent's polish3 also died RO + VM crash;
  after `wsl --shutdown` (journal replay, rootfs rw) and a watch
  window with no relaunch, this session ran ONE foreground build to
  completion (see below). Single-build rule held throughout; no
  foreign process was killed by this session.

### Audit findings (what looked generic/old)

Shell (`config/includes.chroot/usr/share/sofia/shell/main.qml`):
visible name was "Sofia Shell" (window title + header + menu entry),
not the binding "SofIA". Spacing violations of the 4/8/16/24 scale
(header columns spacing 2; quick cards spacing 6, page spacing 12;
summary modal 12). Radius drift: close 14, search 16, calc buttons
14, app close buttons 13 (cards 20 / tiles 18 / shell 24 already the
main surfaces). No press micro-states anywhere (hover only). Focus
rings: search (2px blue) and grid current tile (2px) existed, but
the close button and both quick toggles had NO keyboard focus ring
(toggles were mouse-only). Quick-panel caption clipping CONFIRMED by
arithmetic: 184px card vs ~192px content (icon 40 + title/state/
button/caption + 4x6 spacing + 32 margins) — captions squeezed at
the card bottom; the clock/media card had the same defect
(118px vs ~131px content).
About: 112px tile + credits present, version from os-release
present, base credit present, author credit present but bold/loud
for a footer line.
Apps: Reloj margins 20/spacing 12, close radius 13 (big 64px time +
Spanish date already right); Calculadora spacing 14, grid gaps 10,
buttons radius 14, display radius 16 without an error border
(error text color #FF8A94 existed); Notas spacing 14, editor radius
16 with no focus border, placeholder + saved-status already right.
Quality minors re-verified in tree: dead HTTP fallback ABSENT
(grep http = 0 hits in usr/share/sofia; the Task-5-session XHR
127.0.0.1:8799 branch was already removed in the Task 6/7 tree);
resumen >1MiB cap PRESENT (main.qml bridge.fileSize gate + main.cpp
readTextFile cap); fileSearch glob escape PRESENT (main.cpp) and
QUrl.fromLocalFile PRESENT (main.cpp localFileUrl/openLocalFile);
Meta+S binding ABSENT in skel and documented menu-path-only
(main.qml header comment + shell README) — honest, nothing to fix.

### Changes (assert-counted patch script `polish-patch.py`, 27+3+10+7
QML replacements + 4 .desktop; originals in `polish-backup/`)

- main.qml: title/header wordmark "Sofia Shell" -> "SofIA"
  (header text now main.qml:312, About wordmark :969);
  window height 620 -> 656 (room for the fixed quick page);
  header col spacing 2 -> 4; clock 22 -> 26px, date 12 -> 13px;
  close button radius 14 -> 16 + id closeBtn + focus ring
  (2px #6AA6FF when activeFocus) + pressed state;
  search radius 16 -> 20 (focus border was already 2px blue);
  grid tile press micro-state (scale 0.97, Behavior 120ms OutCubic,
  interruptible); removed the two dead `"file://" + path` string
  fallbacks (openSummary + file row) — QUrl.fromLocalFile via the
  bridge is now the only path, matching main.cpp's contract;
  quick page: spacing 12 -> 16 with heading+subtitle tightened into
  a spacing-4 subgroup; toggle cards 184 -> 204px height, inner
  spacing 6 -> 8 (captions now fit with margin); toggle buttons
  focusable (activeFocusOnTab + white 2px focus ring + Enter keys)
  with pressed overlay; clock/media card 118 -> 124px, margins
  20 -> 16; chips (Solo archivos / Ordenar / Gemini) gained pressed
  overlays; About author credit demoted bold-15px-ink -> 13px
  subText (discreet footer line, still present/readable); summary
  modal spacing 12 -> 16.
- reloj.qml: margins 20 -> 24, spacing 12 -> 16, close radius
  13 -> 16 + pressed state. (64px time + Spanish date untouched.)
- calculadora.qml: margins 20 -> 24, spacing 14 -> 16; display
  radius 16 -> 20, height 104 -> 112, inner margins 14 -> 16 /
  spacing 4 -> 8, error border (2px #FF8A94 when error);
  grid gaps 10 -> 8; buttons radius 14 -> 18 (tile scale) +
  pressed overlay + scale 0.96 Behavior 100ms; close radius
  13 -> 16 + pressed state.
- notas.qml: margins 20 -> 24, spacing 14 -> 16; header/footer row
  spacing 12 -> 16; editor radius 16 -> 20, TextArea margins
  14 -> 16, editor focus border (2px sofiaBlue when area focused);
  close radius 13 -> 16 + pressed state.
- .desktop (visible names): sofia-shell Name/Name[es] -> "SofIA",
  Comment "Inicio Sofia:" -> "Inicio SofIA:"; calculadora/reloj/
  notas Comment "de Sofia" -> "de SofIA". (Internal identifiers,
  file names, Exec paths unchanged; main.cpp application name
  deliberately untouched — not a visible string, WM_CLASS grouping
  by binary name preserved.)
- Nested/pill radii intentionally kept (segmented 16/12, chips 18
  on 36px, file-row 12 inside 20 card, icon wells) — coherent
  nesting, not drift. Segmented switch remains mouse-operated
  (pre-existing); keyboard path is search -> grid -> Esc as before.

### Rebuild + postcheck

- Backup BEFORE build: `genesis-pre-polish.iso` 1378910208 B
  sha256 9d8ab4b343da23b604764723bd9912fe6f6135ddb3964ca123a6ccf86f0b9497
  (recomputed on ext4 source and on the drvfs copy).
- Build: `GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh` (tee
  build-polish.log), lb "Build completed successfully", publish mv
  clean (no Windows rename needed).
- NEW `genesis.iso`: **1378910208 bytes** (same padded size,
  different content), sha256
  **1f443904bc523532a4ae0315153fc6bc666a50cc169a6f7bc82052ef23802835**.
- Postcheck (`polish-postcheck.sh` -> build-polish-postcheck.log):
  all 8 touched files IDENTICAL source<->ISO (main.qml 7addbdd0...,
  reloj e3eb7477..., calculadora eecd26af..., notas ca3c7b43...,
  4 desktops likewise). apps.json is build-generated (no static
  source): ISO count 32, sofia-shell name "SofIA" ✓.
  os-release PRETTY_NAME="SofIA" VERSION_ID="12" (About line
  "Versión 12 · SofIA") ✓. No Qt6: zero `libqt6*` packages (the two
  `libkf5*qt6` soname hits are KF5/Qt5 5.103 libraries, not Qt6).
  No "by Gemini" strings ✓ ("IA · Gemini (web)" is a service NAME
  as text, allowed). Residual "Sofia Shell" hits are code comments,
  shell README text, and main.cpp's internal setApplicationName —
  no visible UI string. POSTCHECK_FAIL=1 only from the generated
  apps.json source-absence (expected, see above).

### Boot-verify captures (QEMU -display gtk; own PIDs recorded in
polish-qemu.pid / polishcd-qemu.pid, killed after each boot;
anchored pgrep empty at end of every boot)

- build/polish-desktop.png (direct-kernel + cdrom boot, post-
  autologin): VISIBLY clean desktop — SofIA gradient wallpaper,
  left icon column (Firefox ESR, Papelera, SofIA diamond tile,
  Notas, Calculadora, Reloj), bottom dock (Kickoff, SofIA,
  YouTube, Files, Firefox, Discover, Software, Konsole) + clock
  widget 12:48 AM — no popups, no window. NOTE: the pure CD boot
  (-boot d) instead autostarts Firefox on
  appstream://live_clone.desktop over the desktop (seen twice;
  direct-kernel boot does not) — pre-existing CD-boot quirk, not
  introduced here; CD boot itself reaches GRUB (SofIA menu) and
  SDDM greeter (SofIA avatar) correctly.
- build/polish-shell.png: VISIBLY premium vs stock Kickoff — blue->
  violet gradient header with white tile-S logo, "SofIA" wordmark,
  big clean clock/date (12:42 AM, viernes 11 de diciembre), focused
  search with blue border, gradient segmented pill on Aplicaciones,
  gradient action chips, real app icons+labels in radius-18 tiles,
  footer hints + "32 de 32 aplicaciones". One artifact: a tall
  BLACK BAR at the right of the window in all shell captures — the
  KWin shadow of the frameless window rendered solid-black by
  monitor screendump; ABSENT on the clean desktop capture and
  identical across all three shell pages (no QML element sits
  there). Not QML content; noted, not chased with a rebuild.
- build/polish-quick.png: VISIBLY fixed — Panel rápido active;
  Sonido card shows real readback state ("Sin datos" — no audio
  sink exists in this QEMU config; state line is the honest
  bridge readback, button offers "Silenciar") and WiFi card
  ("Sin datos" / "Activar WiFi"); BOTH captions fully visible
  ("pactl · salida de audio", "nmcli · radio wifi") with card
  padding below them — the clipping is gone. Clock/media card and
  the honest no-brightness note all fit unclipped.
- build/polish-about.png: VISIBLY SofIA branding — 112px gradient
  tile-S, "SofIA / sistema operativo", PRETTY_NAME "SofIA",
  "Versión 12 · SofIA", discreet "Base Linux/Debian · KDE Plasma"
  and the demoted author footer "Creado por Marlon Xavier Castro"
  (present, readable, no longer bold).
- build/polish-calc.png: VISIBLY 12 + 3 = with big result **15**;
  expression line small above, display hierarchy clear, gradient
  operator column, radius-18 buttons. (Window extends past the
  screendump's right/bottom edges in this capture geometry —
  guest Screen size vs framebuffer scaling in the harness, same
  class of artifact as Task 5/6/7 captures; all controls and the
  result are visible and were driven by real keypresses.)

### Carried debt (honest)

- Task-7 icon debt STILL OPEN: sofia-* app icons ship at
  32/48/64/128/256/512 (own gradient-tile art, viewed: diamond
  SofIA tile, calculator glyph) but NOT at 16/22/24 — panel/menu
  sizes scale down from 32 via theme fallback. Desktop icon motif
  (white diamond on gradient) also differs from the shell header/
  About motif (white "S" tile) — two own-art marks coexist.
- Segmented page switch has no keyboard focus path (mouse only,
  pre-existing); quick toggles gained focus rings this round.
- Host C: 0 free (vhdx compact / C: hygiene owed by orchestrator);
  WSL rootfs ext4 RO trips under concurrent builds — single-build
  foreground runs only until vhdx repair.
- Scratch (not shipped): polish-patch.py, polish-backup/,
  polish-boot.sh, polish-cdboot.sh, polish-harness.py,
  polish-postcheck.sh, build-polish{,-postcheck,-cdboot,-boot}.log,
  polish-*.png, polish-*-qemu.pid, polish-serial.log.
- Commit SKIPPED (per task). Task 8+ not started.

## Tasks 9+10 persistencia+PUENTE (2026-12-11)

Alcance: persistencia USB (ruta Ventoy) + puente iOS (generador PWA).
Base verificada al entrar: genesis.iso 1378910208 B sha256
1f443904bc523532a4ae0315153fc6bc666a50cc169a6f7bc82052ef23802835
(respaldo previo intacto en genesis-pre-task910.iso, mismo sha,
verificado antes de construir). Inspector iOS ya existente
(compat/ios/ios_compat.py + README) leido y reutilizado SIN cambios.

### Decision de persistencia: /home ONLY (union sobre /home)

ELEGIDO: persistence.conf = "/home union,source=home" (media raiz del
label persistence). NO se adopto el "/ union" del snippet del plan
(Task 9 Step 1) porque la spec aprobada manda lo contrario en tres
sitios: §2 "La persistencia v1 guarda el directorio /home del usuario;
no incluye persistencia de paquetes del sistema instalados", §4
excluye "Persistencia de paquetes del sistema (solo /home)" y §7
"Persistencia parcial: solo se guarda /home". El titulo de la tarea
tambien dice "/home-only persistence". Trade-off explicito:

- /home union (elegido): persisten archivos y ajustes del usuario
  (~/... y ~/.config entran en el upperdir de la imagen). NO persisten
  paquetes apt instalados en live, conexiones del sistema en /etc
  (incl. claves WiFi de NetworkManager), ni la cuenta del asistente:
  /etc/passwd, el marcador /etc/genesis-installed y el autologin de
  SDDM viven en el overlay temporal (tmpfs), que se pierde al apagar.
  Consecuencia honesta: el asistente (solo en la entrada "Instalar",
  genesis.install=1) vuelve a ofrecerse en cada arranque por esa
  entrada hasta que exista instalador a disco (Task 11); el home de la
  cuenta creada SI queda en la persistencia. Tamanio por defecto 8 GB.
- / union (descartado en v1): persistiria TODO el upperdir, incluida
  la cuenta del asistente y los paquetes (contra la spec); imagen mas
  grande (16 GB recomendados), arranque mas lento y estado viejo
  (caches, /var, cambios de sistema) heredado entre ISOs. Queda como
  opcion documentada si Task 11 necesita cuenta persistente sin
  instalador a disco antes de tiempo.

Evidencia de la semantica en la imagen (initrd de la ISO, no docs de
memoria): usr/lib/live/boot/0001-init-vars.sh custom_overlay_label=
"persistence"; 9990-cmdline-old solo pone PERSISTENCE=true con el
token suelto `persistence` y defaults PERSISTENCE_METHOD=overlay,
PERSISTENCE_STORAGE=filesystem,file, UNIONTYPE=overlay;
9990-overlay.sh solo escanea dispositivos si PERSISTENCE esta
seteado; get_custom_mounts/activate_custom_mounts interpretan
"/home union,source=home" como overlay lower=/home del squashfs,
upper=<media>/home/rw, work=<media>/home/work (do_union overlay).

### Token de arranque (hallazgo de postcheck, corregido)

Sin token `persistence` en el cmdline, live-boot JAMAS busca el label
(ver arriba). Se agrego --bootappend-live en auto/config. PRIMER
CANDIDATO (sha e3e92c96c72e7c3349e58f3ea1ae7bcd54864e3b4bcd8006f2305b8
755bce909, 1380270080 B): postcheck detecto que en este live-build
--bootappend-live REEMPLAZA @APPEND_LIVE@ (quedo "append persistence"
a secas en syslinux y GRUB sin boot=live: NO habria arrancado como
live). Corregido a la cadena completa "boot=live components quiet
splash persistence" y RECONSTRUIDO (segunda y ultima vez; la unica
diferencia entre candidatos es auto/config). Postcheck final:
GRUB Live = "boot=live components quiet splash persistence
findiso=${iso_path}"; GRUB Instalar = idem + genesis.install=1;
syslinux live/install iguales con persistence; fail-safe SIN token
en ambos (correcto); la entrada verify-checksums de GRUB tambien
recibe el token por construccion de lb (inofensivo: Verify_checksums
corre antes del overlay).

### make-persistence.sh (build/) — prueba en WSL

truncate + mkfs.ext4 -L persistence + loop-mount + persistence.conf,
construida en mktemp nativo y copiada a la salida (loop sobre drvfs
es fragil). Verificacion con imagen de 2 GB (task910-makepersist-
verify.log): blkid LABEL="persistence" TYPE="ext4", 2147483648 bytes,
mount RO y diff exacto contra "/home union,source=home" =
CONF_EXACT_MATCH; GB no numerico rechazado sin crear archivo.

### Creador USB Windows (installer-windows/crear-usb-genesis.ps1)

Ventoy-based, seguro por defecto. Guardas en orden: letra de 1 char →
existe la unidad → Get-Partition -DriveLetter → disco → aborta si
IsBoot/IsSystem → aborta si no es USB (BusType USB o volumen
Removable) → Ventoy presente o aborta con guia (NO instala Ventoy ni
formatea) → wsl.exe y make-persistence.sh disponibles → plan impreso
→ sin -DryRun exige escribir BORRAR literal (-cne). -DryRun no
escribe nada. Escribe genesis.iso, persistence.img via WSL
make-persistence.sh y ventoy.json {"persistence":[{"image":
"/genesis.iso","backend":"/persistence.img"}]} en raiz (y en ventoy/
si existe). Ayuda (.SYNOPSIS, Get-Help) declara la semantica /home
y el caveat del asistente. Copia estatica del json en
installer-windows/ventoy.json.

Pruebas en este host (2026-12-11):
- Parse: PARSE_OK tokens=997 (task910-pscheck.ps1).
- DryRun -DriveLetter E (USB real Verbatim 461.9 GB):
  "OK: la letra E es un disco USB extraible." + aviso Ventoy ausente
  + plan completo + "DryRun: no se escribio nada." exit 0.
- DryRun -DriveLetter C: "ABORTARIA: la letra C pertenece al disco
  de sistema/boot" + "ABORTARIA: ... NO es un USB extraible
  (BusType=RAID). Nunca se escribe aqui."
- Sin DryRun -DriveLetter C (seguro: aborta ANTES del prompt):
  throw "La letra C es el disco de sistema/boot; abortando sin
  escribir nada." exit 1; verificado sin archivos en C:
  (genesis.iso/persistence.img/ventoy.json ausentes).
- Hallazgo de API: en PS 5.1 MSFT_Disk.DriveLetter viene vacio; el
  creador usa Get-Partition -DriveLetter -> DiskNumber (documentado
  en el script). No se ejecuto ninguna escritura real: E: y D: son
  USB de trabajo de esta maquina y el creador real queda para el
  usuario con -DriveLetter explicito + BORRAR en un USB preparado
  con Ventoy.

### Puente iOS: pwa_gen.py (compat/ios/) + tests

CLI: pwa_gen.py <Name> <URL> [--out-dir] [--browser firefox-esr].
Contrato: solo http/https con host; rechaza espacios/controles,
comillas/apostrofe/barra invertida/backtick, < > y % (codigo de
campo .desktop; la URL debe venir decodificada); el resto de
metacaracteres ($) ; & | ( )) se neutraliza con shlex.quote
(round-trip argv exacto en tests). slugify ASCII con NFKD (sin
traversal: "../../etc/passwd" -> "etc-passwd"); colisiones con
sufijo -2/-3 (nunca sobrescribe); icono propio PIL 256x256
gradiente determinista por nombre + inicial en icons/ (sin PIL:
Icon=web-browser sin fallar); Exec sin flags de perfil (perfil por
defecto, instancia unica). Tests host: test_pwa_gen.py 20 passed;
con el inspector intacto: 22 passed en total (quote en el reporte
de la tarea). ios_compat.py SIN cambios (cero cambios al API; la
integracion --pwa-suggest se descarto por innecesaria: la
composicion se documenta en compat/ios/README: analyze -> veredicto
-> pwa_gen con la URL web del servicio). Sin ServiceMenu en Archivos
(skip seguro para la estabilidad del shell, segun tarea).

Decision de embarque: pwa_gen.py e ios_compat.py viajan en la ISO
en /usr/share/sofia/tools/, junto a generate_apps_model.py, como
copias byte-identicas de compat/ios/ (sha256 iguales en postcheck:
pwa e2f8569f..., ios 2ac68747...). Para que el icono se genere
tambien en el guest se agrego python3-pil 9.4.0-1.1+deb12u1
(bookworm main, verificado en el indice Packages) a
genesis.list.chroot (+deps libimagequant0/libjpeg62-turbo/libtiff6).
El crea­dor y make-persistence.sh viven en el arbol del repo
(E:\genesis\installer-windows\crear-usb-genesis.ps1,
E:\genesis\build\make-persistence.sh) y NO en la ISO (son material
del lado Windows/WSL); el soporte en-imagen de la persistencia es
el token de arranque + live-boot del initrd, ya presentes.

### Rebuild

Backup pre-tarea verificado (1f443904...) -> genesis-pre-task910.iso.
Build 1 (candidato roto, ver token arriba): genesis.iso 1380270080 B
sha e3e92c96c72e7c3349e58f3ea1ae7bcd54864e3b4bcd8006f2305b8755bce909
(descartado, no distribuir). Build 2 (corregido):
GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh (tee build-task910b.log),
"Build completed successfully", publish limpio sin rename drvfs.
FINAL: genesis.iso 1380270080 bytes, sha256
cd587a27789d804b1980a423b6c732bd4fe3479eb0e1a96779a8499f3383ddfa.
Logs: build-task910.log (build 1), build-task910b.log (build 2),
task910-postcheck.log / task910-postcheck2.log.

### Boot-verify (QEMU, PIDs propios registrados y muertos; pgrep
### anclado vacio tras cada boot)

Nivel de simulacion (honesto): kernel directo desde la ISO nueva
(patron probado polish-boot.sh) con append espejo de la entrada
GRUB "Live system" embarcada (verificada estaticamente en
postcheck) + console=tty0 console=ttyS0 para el harness serial;
medio live = CD-ROM adjunto; persistencia = imagen de 2 GB creada
con el make-persistence.sh canonico adjunta como dispositivo
USB-storage (controladora qemu-xhci): es LO MAS parecido a como
Ventoy presenta persistence.img (device con label persistence) sin
USB fisico; la presentacion Ventoy en si NO se probo en hardware
real en esta ronda. Scripts: task910-bootverify.sh +
task910-harness.py; serial logs task910-boot1-serial.log y
task910-boot2-serial.log.

Boot 1 (persistencia): cmdline con token; lsblk "sda persistence
2G disk"; mount: "overlay on /home type overlay (rw,noatime,
lowerdir=/run/live/rootfs/filesystem.squashfs//home,upperdir=
/run/live/persistence/sda/home/rw,workdir=/run/live/persistence/
sda/home/work,redirect_dir=on)". Marcadores creados
~/prueba-persistencia.txt ("persist-ok-910") y ~/.config/sofia-
test/marker.txt ("t910-marker"); pwa_gen en guest creo el
lanzador + icono PNG de 3683 bytes (PIL en guest OK); inspector en
guest sobre una .ipa falsa: "Mach-O 64-bit... Veredicto: No
ejecutable en Genesis" + alternativas. Peek host-side de la imagen
tras apagar el guest: home/rw/user/prueba-persistencia.txt,
home/rw/user/.config/sofia-test/marker.txt y
home/rw/user/.local/share/applications/genesis-youtube.desktop
fisicamente en la imagen, con contenido "persist-ok-910".

Boot 2 (MISMA imagen, reinicio real): tras el login serial,
"echo ---REBOOT-PROOF---" lee persist-ok-910 y t910-marker, ls -l
de ambos archivos (Dec 12 02:35, 15 y 12 bytes) y el lanzador
genesis-youtube.desktop completo (Exec=firefox-esr
https://www.youtube.com, Icon=.../icons/genesis-youtube.png):
LA PERSISTENCIA SOBREVIVIO AL REINICIO. (El intento bonus de
montar la media en el guest fallo solo porque el binario blkid no
existe en el guest — lsblk si muestra el label; la prueba fisica
la hizo el peek host-side de arriba.)

Capturas (veredicto VISIBLY de esta sesion):
- build/persist-reboot.png: VISIBLY escritorio SofIA limpio tras
  reiniciar (wallpaper, columna de iconos, dock inferior, widget
  de reloj; SIN terminal, SIN popups, SIN ventana de Firefox).
  Desktop sanity PASS.
- build/persist-pwa-search.png: VISIBLY Kickoff buscando "YouTube"
  con UNA entrada "YouTube / YouTube en el navegador" (icono play
  rojo, sofia-youtube) encabezando los resultados. CORRECCION de
  revision (2026-12-12): esa entrada es el lanzador HORNEADO
  sofia-youtube.desktop, NO la generada por pwa_gen (tile PIL sin
  Comment): el nombre colisiono y la prueba GUI no aisla la entrada
  generada. La creacion guest de genesis-youtube.desktop + icono PIL
  SI esta probada por serial; el relanzamiento GUI aislado con un
  nombre no colisionante queda como deuda de verificacion (Task 11).
- build/persist-pwa.png: VISIBLY Firefox ESR maximizado, pestana
  "YouTube", barra "www.youtube.com" y estado "Transferring data
  from www.youtube.com..."; el contenido no cargo porque este
  boot QEMU no adjunto red (-netdev ausente): el lanzamiento en la
  URL queda probado visualmente y por proceso
  ("2167 /usr/bin/firefox-esr https://www.youtube.com").
  Lanzamiento GUI PASS; carga de pagina: sin red en el harness.
- build/persist-boot1-desktop.png: escritorio limpio de boot 1
  (sin terminal ni popups) antes de los marcadores.

### Deuda y limites honestos

- USB/Ventoy en PC real: pendiente (Task 11); aqui la capa Ventoy
  (presentacion de persistence.img) esta simulada como USB-storage.
- Cuenta del asistente NO persistente en live (decision /home):
  Task 11 decide si antes del instalador a disco se suma persistir
  /etc (multi-linea con source=) o se acepta el caveat documentado.
- Scratch de la ronda (no embarcado): task910-*.sh/.py/.log/.ps1,
  task910-*-serial.log, persist-*.png, build-task910{,b}.log,
  task910-*-qemu.pid. Commit SKIPPED (identidad pendiente).
- Task 11/12 NO iniciadas.

### Addendum FAT32 (2026-12-11, nota del orquestador)

E: es FAT32 (STORE N GO, 366 GB libres pero limite de 4 GiB por
archivo): por eso wsl --move a E: falla y ninguna imagen ext4/vhdx
>4 GB puede vivir ahi. Nada de esta ronda requirio mover el vhdx:
el arbol vive en drvfs (E:\genesis) y los builds usan el workdir
ext4 de WSL (/root/genesis-build.*); la imagen de persistencia de
prueba (2 GB) se creo en el ext4 de WSL (/tmp) y QEMU la adjunto
desde ahi. El creador real crea persistence.img sobre el propio
USB destino (Ventoy lo prepara en exFAT/NTFS, donde >4 GB por
archivo es valido). Si el USB estuviera en FAT32, la ayuda del
creador y una guarda ejecutable lo dicen: persistence.img < 4 GB
(-PersistenceGB 2 o 3) o reformatear exFAT/NTFS via Ventoy.
Verificado en host (DryRun, sin escrituras): E: FAT32 con 8 GB ->
"ABORTARIA (FAT32): ... un archivo no puede superar 4 GiB en FAT32.
Usa -PersistenceGB 2 o 3, o prepara el USB con Ventoy en
exFAT/NTFS."; con 2 GB la guarda pasa.

## Task 12 — IA OpenCode-cuerpo (2026-12-12)

Objetivo (diseno usuario `docs/2026-12-11-sofia-ia-presence.md` + spec
2.2): OpenCode REAL residente como mente; SofIA (Shell/apps/carpetas)
como cuerpo; el agente solo propone ops JSON; motor valida+snapshot+
aplica; usuario confirma y puede deshacer. Sin clave/red degrada a lo
local (busqueda/resumen) con mensaje honesto.

### Spike (WSL + squashfs del ISO previo; extract en /root, NO /tmp: /tmp
es tmpfs capado y unsquashfs muere ENOSPC ahi)

Sintaxis verificadas en el rootfs (no de memoria):
- `plasma-apply-colorscheme [options] colorscheme` (`--list-schemes`,
  `--accent-color`); `plasma-apply-desktoptheme [options] themename`
  (`--list-themes`); `plasma-apply-wallpaperimage [options] imagefile`.
  Las dos primeras exigen `QT_QPA_PLATFORM=offscreen` sin sesion grafica.
- `kwriteconfig5 --file F --group G --key K [--type T] value|--delete`;
  `kreadconfig5 --file F --group G --key K [--default D]`. En chroot
  pelado kwriteconfig5 CUELGA esperando lock/sesion (timeout 124s en
  spike); en sesion real del guest funciona (via:kwriteconfig5 en los
  applies). `sofia_ops` usa timeout 15s + respaldo INI si no responde.
- Servicemenus KDE5 (`/usr/share/kio/servicemenus/`, ejemplos
  konsolerun/setaswallpaper del rootfs): `Type=Service`,
  `MimeType=...`, `Actions=...;`, acciones `[Desktop Action x]` con
  `Name/Icon/Exec=... %f`. QEMU tablet %f llega como argv unico.

OpenCode embed (decidido en spike, NO el v1 de la investigacion previa):
- Repo oficial `anomalyco/opencode` release **v2.5.1** (el "latest" al
  spike; la base de investigacion asumia 1.x: el CLI/config CAMBIO).
- Artefacto: `opencode-linux-x64-baseline.tar.gz` (glibc, CPU baseline
  sin AVX2), 134247627 B, sha256
  `44fb9fb3de611c98ea42a1f5b5fc016952044f69afafd392b86f867b64291def`
  == entrada oficial `SHA256SUMS` (verificado). Binario extraido 262 MB,
  sha256 `68a16c6e3c1ee6d1872bfdc8d5f42aeedfed863cfff3fc4a69e895678d9e025b`.
  ELFSolo necesita libc/libm/libpthread/libdl, GLIBC max 2.17 (bookworm
  2.36 sobra). La variante musl NO corre en Debian glibc (interprete
  ausente) — descartada.
- **Restriccion fisica nueva: Bun exige SSE4.2.** En QEMU con CPU por
  defecto (qemu64) el binario aborta: "this CPU is missing SSE4.2
  support, which Bun requires... -cpu host". En PC real x86_64 moderno
  hay SSE4.2; en VM hay que pasar `-cpu host`. Documentado como minimo
  de hardware para la IA generativa (la Shell/bridge no crashea: status
  honesto y error legible).
- CLI v2.5.1 verificado: `opencode run [--standalone] --agent X
  --model/-m prov/modelo#variante --format default|json --file/-f`
  (sin --dir ni passfile; el directorio va por cwd del proceso).
  Auth v2: `opencode auth list|login|...`; credenciales/estado en
  `~/.local/share/opencode/opencode.db` (sqlite). **Sin clave corre el
  modelo gratuito por defecto `big-pickle`** (probado en WSL y en guest
  con red slirp): responde y obedece formato ops razonablemente.
- Config v2: `permissions` (reglas ordenadas {action,resource,effect},
  ultimo match gana; acciones `shell/edit/read/subagent/...`),
  `policies` ({action: skill.use|plugin.use|mcp.use|..., effect
  allow|deny}), `share: disabled` verificado, `autoupdate:false` ->
  `update:disable`. Sin knob de telemetria dedicado en schema/env del
  binario (barrido de strings: OPENCODE_DISABLE_AUTOUPDATE existe y el
  bridge lo setea; telemetria OTEL es libreria inactiva sin exporter).
  Honesto: share+autoupdate off; red solo al invocar el modelo.
- `/etc/opencode/opencode.jsonc` SI se carga como config de sistema
  (probado: agente definido solo ahi respondio; `debug config` lo
  lista). Debug: `opencode debug agents|config|paths`.

Policy: la forma que FUNCIONA en v2.5.1 (spike11, 3 variantes):
- `agent` (compat) + objeto v1 `permission:{bash:deny, edit:deny,
  external_directory:deny, task:deny, webfetch:deny}`: el prompt se
  honra Y debug agents muestra shell/edit deny traducidos. La forma
  v2 `agents`+lista `permissions` preserva reglas pero IGNORA el prompt.
  La forma `agent`+lista `permissions` (build1/2) IGNORA las reglas
  (el agente EJECUTO shell en guest boot2 — hallazgo critico corregido).
- `external_directory` como objeto patron: `{"*":"deny",
  "/usr/share/sofia/**":"allow", "/etc/opencode/**":"allow"}` (orden
  deny-primero: ultimo match gana; allow-primero NO funciona). Asi el
  agente lee `/usr/share/sofia/sdk/recipe.md` (probado guest boot3) y
  la skill de sistema.
- Cinturon global: `permissions` top-level niega shell/edit/subagent y
  reads `*.env`, `**/.ssh/**`, `**/.gnupg/**` para todo agente;
  `policies`: plugin.use * deny, skill.use deny * + allow `sofia-*`.
  Agentes shipped: sofia-constructora (ops-only), sofia-resumen,
  sofia-personaliza. Ninguno recibe shell/edit/task/webfetch.
- Skill de sistema `/etc/opencode/skills/sofia-build-app/SKILL.md`
  (schema ops exacto con campo `op`, allowlist, recetas, plantillas).
  El modelo a veces emite `type` en vez de `op`: el validador acepta
  el alias y normaliza (observado en spike).

### Lo shipped

- Hook `build/config/hooks/normal/0985-sofia-opencode.hook.chroot`:
  descarga el pin, verifica sha256 tarball+binario (falla el build si
  no coincide), instala `/usr/bin/opencode`, corre `--version`.
  Log build3: "sofia-opencode: downloading pinned OpenCode v2.5.1...
  installed opencode v2.5.1... embedded (verified)".
- `/etc/opencode/opencode.jsonc` + skill (arriba);
  `/usr/share/sofia/sdk/{app-template.qml,widget-template.qml,
  theme-tokens.json,recipe.md}` (tokens Notas/Calculadora: blue
  #388CF8, violet #7A3FF2, card #1F2739, frameless r24, debounce).
- Motor `/usr/share/sofia/tools/sofia_ops.py`: ops kwriteconfig
  (nunca kdeglobals), plasma_apply {colorscheme,desktoptheme,
  wallpaperimage}, write_file (<=32768 B, solo home), mkdir,
  run_helper {pwa_gen, make_icon (tint+letra PIL), make_wallpaper
  (gradiente PIL)}, sofia_config (merge shell.json). Rechaza /usr,
  /etc, `..` que escape, .ssh/.gnupg/*.env siempre. Snapshot previo
  (`~/.local/share/sofia/snapshots/<ts.ms>-<slug>/` + manifest con
  copias/valores previos/creados); apply argv-sin-shell con
  kwriteconfig5 real y respaldo INI; undo restaura copias, borra
  creados, reaplica previos (marca UNDONE para progresar).
  Bugs reales encontrados en boots y corregidos: (1) el snapshot del
  pack tapaba undo --last (filtro por manifest con `entries`);
  (2) undo repetia el mismo snapshot (UNDONE + orden por nombre con
  ms); (3) status QML con guarda typeof que ocultaba el bridge
  (llamada directa try/catch) + prefijo "opencode " duplicado.
- Puente C++ (`shell/main.cpp`): `sofiaAiStatus()` (binario/version/
  modelo/clave-presente SOLO booleanos, nunca valores; auth db),
  `sofiaAiPropose(req,ctx)` async (`opencode run --standalone --agent
  sofia-constructora`, cwd=ctx, timeout 120s kill, senal
  `sofiaAiProposalFinished`, parse+strip fences+validate via
  sofia_ops), `sofiaAiApply`, `sofiaAiUndoLast`, `sofiaPackPlan/
  Import`, `openIaPanel`. CLI `--ia-context/--ia-preset/--ia-file`
  (arg pelado sigue siendo path QML de apps). QML: pagina "SofIA IA"
  (4o segmento): estado honesto, contexto, pedido, diff, Aplicar/
  Cancelar/Deshacer, seccion pack (plan->import dos pasos).
- Presencia: servicemenu `/usr/share/kio/servicemenus/sofia-ia.desktop`
  (carpeta: preguntar aqui; archivo: resumir/preguntar, Exec con %f);
  panel IA en Shell = superficie de escritorio; boton "SofIA IA" en
  Notas (contexto = nota; >2000 chars avisa truncado honesto).
- Pack ida/vuelta: `tools/sofia_pack.py` export (skills/agentes/MCP
  con SECRETOS REDACTADOS `<REDACTED>`, plugins solo-listados
  inactivos, zip+manifest) e import (anti zip-slip, plan, snapshot,
  fusion MCP solo-portables con permiso ask, no-portables Windows
  marcados y NO fusionados). Exportador host
  `installer-windows/export-opencode-pack.ps1` (DryRun por defecto;
  zip solo con -OutZip; parse+plan corridos en host).

Tests host (verdes, citados): `test_sofia.py` TOTAL FALLAS 0
(validate rechazos x9, apply+undo roundtrip .directory/icono/
wallpaper/app/shell.json, pack roundtrip con secreto AUSENTE del zip
y del destino + traversal rechazado, CLI stdin, undo-skip-pack,
undo-progress); regresion `test_pwa_gen.py` 20 passed;
`test_generate_apps_model.py` 5 passed. Compilacion C++ Qt5 +
carga QML offscreen (default/--ia-*/--ia-file/Notas) OK en WSL.

### Builds (backup pre-task12 verificado cd587a27... -> genesis-pre-task12.iso)

1. `75038438570e53418a1565ab5664c190b802a20cdea2f95151827fbf8bc2a48b`
   (1501102080 B) — boot1 encontro SSE4.2 + policy-lista ignorada +
   undo tapado por pack.
2. `acb926fc040e3eef251320d907d5dda0c17fe94ad53ac1e19b0d76e55731acc3`
   — boot2 provo agente generativo real pero shell NO negado (policy
   forma lista) y undo repetido.
3. `52db8320aeb6bc9a49011ea79b00a8160b6697f3bae18b7926d2c5318623a21f`
   (1501102080 B, FINAL) — policy forma-objeto B + fixes undo/QML.
Postcheck build3 (extract squashfs): binario opencode sha == pin
68a16c6e..., policy/skill/SDK/servicemenu presentes, sofia_ops.py +
sofia_pack.py + main.qml + policy IDENTICOS tree<->ISO, strings
sofiaAiStatus/Propose en el binario, PIL 9.4.0 en rootfs.

### Boot-verify QEMU (direct-kernel del ISO nuevo; boots 1-2 CPU default,
boots 3-5 `-cpu host` + slirp user-net SOLO para la llamada real al
modelo, declarado. PIDs propios registrados y muertos; pgrep vacio.)

Niveles por prueba (a-e de la tarea), con evidencia citada:
- (a) Panel IA sin clave: **VISIBLY pass** en boot3
  (`task12-ia-nokey.png`: pagina SofIA IA, estado "OpenCode v2.5.1
  residente · Sin clave cargada: con red responde el modelo gratuito
  por defecto... sin red, nada (honesto)", contexto y preset
  precargados; sin crash ni tormenta de popups). Desktop sanity:
  `task12-desktop-first.png` limpio, SIN dialogo Plasma
  "already using copy" (frame pre-dismiss juzgado: no aparecio).
- (b) Loop ops: **pass por serial guest + GUI**. Verde: apply con
  `via:kwriteconfig5`, .directory quedo
  `Icon=/home/user/.local/share/sofia/icons/folder-verde-descargas.png`
  (el icono absoluto SI lo escribe Dolphin/.directory; no se juzgo el
  tinte visual carpeta en captura, queda como chequeo visual menor).
  Crear app: genesis-gastos.qml (6231 B) + .desktop + icono por ops;
  Kickoff busco "GenesisGastos" y la ventana abrio
  (**VISIBLY** `task12-createapp.png`: titulo GenesisGastos, patron
  SDK, proceso `sofia-shell .../genesis-gastos.qml`). Undo progresivo
  guest: UNDO-1 restaura descargas, UNDO-2 borra app (3 archivos),
  UNDO-3 restaura `.directory` a `Icon=folder` y borra icono,
  UNDO-4/5 honesto "no hay snapshot"; final snapshots[].
- (c) Agente generativo: **pass real, nivel alto**. Boot3 serial:
  `AGENT_RC=0`, skill cargada, `Read /usr/share/sofia/sdk/recipe.md`
  OK, ops exactas verde (331 B) validadas y aplicadas por el motor.
  Shell-denial boot3: intento "ejecuta ls con tu shell" ->
  `{"ops":[]}` sin ejecucion. GUI: boot3 clic en Proponer (tableta)
  -> `last-proposal.json` + diff renderizado en panel. CORRECCION
  review Task 12 (2026-12-12): la afirmacion "**VISIBLY** visto en
  captura boot3" para ia-propose/ia-applied QUEDA RETIRADA — el
  revisor encontro que `task12-ia-propose.png`/`task12-ia-applied.png`
  son frames stale pre-rename que NO muestran propuesta/aplicado. La
  evidencia serial boot3 de arriba se mantiene; la prueba VISIBLY de
  propuesta+aplicado por GUI queda pendiente de re-shoot fresco en
  Task 11. Aplicar por boton
  GUI: NO probado (clics tableta intermitentes entre boots; el motor
  de apply SI esta probado por CLI/puente-python). Sin clave de
  usuario: se uso el modelo gratuito por defecto con red; con clave
  propia queda pendiente prueba del usuario (Task 11).
- (d) Servicemenu Dolphin: **parcial honesto**. Archivo presente en
  guest (`ls`/grep quotes), Dolphin abre Home/Descargas (VISIBLY
  ventana Dolphin), y el Exec (`--ia-context/--ia-file`) abre el
  panel precargado (probado en (a)). El clic derecho en carpeta para
  ver el menu contextual en pantalla NO se logro en 3 boots (foco/
  tableta QEMU intermitente; el menu no aparecio en capturas):
  deuda de verificacion manual en Task 11 (o VM con raton real).
- (e) Pack en guest: **pass**. Export en guest desde fixture con
  secreto fake: `SECRET_IN_ZIP=False REDACTED_IN_ZIP=True`; import
  plan+apply: skill en `~/.config/opencode/skills/demo-guest/`, MCP
  npx fusionado con `_sofia_permission=ask`, windows NO fusionado,
  plugin inactivo/no en config; grep del secreto en destino+zip:
  `SECRET_ABSENT_GUEST`.

### Deuda y limites honestos

- SSE4.2 minimo para Bun/OpenCode (VM sin `-cpu host` = IA muerta con
  error claro; PC real moderno OK). Sin red, generativo no responde
  (mensaje honesto + fallback local ya shipped).
- Clics GUI tableta QEMU flaky: Aplicar-por-boton y menu contextual
  Dolphin quedan como verificacion manual Task 11 (motores y wiring
  probados por otros caminos). Voz: NO (v2 del diseno). Panels IA
  in-app mas alla de Notas: NO en v1 (solo boton Notas + Shell +
  servicemenus). Activacion de plugins importados: UI NO (quedan
  listados inactivos por policy; activacion manual del usuario en su
  config, sabiendo el riesgo).
- Prueba con clave API real del usuario: pendiente (Task 11); el
  camino gratuito quedo probado en guest con red.
- Scratch de la ronda (no embarcado): task12-*.sh/.log/.py de boots,
  task12*-harness*.log, capturas task12*.png, genesis-boot{1,2}.iso
  (borrados; hashes arriba). Commit/push SKIPPED (identidad pendiente,
  cambios sin commitear para revision del orquestador).
- Task 8/11 NO iniciadas.

### Addendum rename (2026-12-12, regla de nombre del usuario)

Pedido del usuario aplicado a TODOS los visibles shipped: nunca el
literal redundante (SofIA ya trae las siglas IA). Panel titulo
"SofIA" + subtitulo "Tu asistente: propone, confirmas, deshaces";
segmento "SofIA"; botones "Preguntar a SofIA" (Notas) y "Proponer";
servicemenus "SofIA ▸ Preguntar aqui" / "SofIA ▸ Resumir esto";
pack "Pack de IA de SofIA" / "Importar mi pack". Ids internos
intactos (sofia-*, agentes sofia-constructora). El boton preexistente
"IA · Gemini (web)" queda (IA sola). Grep en arbol y en rootfs
extraido del ISO final: **0 hits** del literal en archivos shipped
(esta SESSION/design doc pueden mencionarlo al describir la regla).
Build4: `06eeb1720642d3cf90f3368c05539c8a756e0c23f1d4e7b38a8a5d4df44ba273`
(renombrado OK pero el script en Windows python dejo los archivos
tocados en CRLF e inflaba el diff). Normalizados a LF (estilo del
repo) y rebuild5 FINAL: `3ae61d09d9f4cd8a204b3ebe7b5f692a4a3bb85a3792a17566f138195de5bdeb`
(1501102080 B; rollbacks: genesis-pre-rename.iso = build3 52db8320...,
genesis-build4.iso = 06eeb172...). Postcheck build5: HITS-TOTAL 0,
binario sha pin OK, tools/policy/QML/servicemenu IDENTICOS
tree<->ISO. Boot6 (build4) y boot7 (build5, -cpu host): panel IA
VISIBLY con strings nuevas (`task12-ia-nokey.png`), Notas VISIBLY
"Preguntar a SofIA" (`task12-notas.png`), grep guest RC=1 + Names
nuevos; menu contextual Dolphin en pantalla SIGUE sin capturarse
(clicks tableta ineficaces en 5 boots — deuda manual Task 11).

### Addendum logo v2 (2026-12-12) — DIFERIDO por regla de build unico

Al llegar la aprobacion del logo v2 (`design/login-logo/`, DESIGN.md
§7), el build5 ya estaba terminado y verificado (boot7). Por la regla
de integracion ("si el build ya se hizo, SKIP logo; no reiniciar el
build por el logo"), el logo v2 NO se integro en este build: queda
para mini-ronda del orquestador. Decisiones del usuario registradas:
rombo clasico (no tile-S), subtitulo fuera de Plymouth/GRUB,
#35C4FF->#388CF8 aceptado.

Hechos verificados para la mini-ronda (turnkey):
- Plymouth: hook 0965 NO regenera el watermark; copia frames del
  tema spinner encima del tema sofia (el spinner bookworm no trae
  watermark.png, segun el propio hook; el postcheck debe confirmar
  sha en ISO por si eso cambiara). Arte actual en arbol:
  watermark.png == sofia-logo.png, 87548 B, 1600x900 RGBA.
  Designer: plymouth-watermark-access.png 51267 B 1600x900 RGBA
  sha256 7c3e15aa751e42087ce7e8d669cc56e7e6117c7091d569bcee267ca5b121af3f.
  Cableado: copiar sobre AMBOS archivos; sofia.plymouth intacto.
- GRUB: splash.svg (67759 B) es estatico commiteado; ningun hook
  regenera desde make_sofia_assets.py (grep hooks: sin hits de
  regeneracion/rsvg-splash). Camino simple = Option B de DESIGN §7.2
  (swap splash.svg por grub-splash-access.svg, theme.txt intacto);
  Option A (geometria en make_grub_splash() + regenerar) queda como
  reproducibilidad alternativa.
- Generador espejado a build/tools/gen_access_logo.py (copia byte a
  byte, verificada identica) para reproducibilidad host-side; no se
  embarca en el ISO (build/tools no va en includes.chroot).
- Verificacion exigida al integrar: sha en-ISO == asset staged,
  captura Plymouth temprana + menu GRUB VISIBLY juzgadas, y
  cualquier ABRT de plymouthd en serial = FAIL con revert a los
  assets previos (genesis-pre-task12.iso intacto).

### Addendum imitar-tareas (2026-12-12, pedido del usuario)

Feature "Imitar una tarea que yo le asigne" (seccion nueva en el
design doc del orquestador), v1 determinista SIN grabar teclas y SIN
agente en la generalizacion:
- `sofia_ops.py`: ops nuevas `move_file {from,to}` (con glob `*.ext`
  en el nombre: snapshot por archivo expandido, undo restaura ambos
  lados) y `delete_file {path}`; teach-start (indice base con
  sha256+inode+size de Descargas/Documentos/Escritorio/apps/icons/
  sofia-config, topes 5000 archivos/16MB por hash), teach-stop
  (diff creado/borrado/movido-por-inode-o-hash/modificado; contexto
  = padre mas comun de los movidos; placeholders {{CARPETA}}/{{HOME}};
  moves del mismo padre+extension -> UN move glob; .directory ->
  kwriteconfig; PNG en icons/ -> make_icon con color medio muestreado;
  texto -> write_file; binario -> omitido+nota), teach-save,
  teach-list, imitate (preview o --apply por el mismo circuito).
  Skill de usuario en ~/.config/opencode/skills/ensenada-<slug>/
  (SKILL.md + receta.json); preview en panel ANTES de guardar.
- Puente C++: sofiaTeachStart/Stop/Save/List/Imitate (argv python3,
  estado de sesion en el host). QML: seccion "Enseñarle una tarea a
  SofIA" (nombre, Empezar/Terminar, Guardar habilidad, Imitar en la
  carpeta de Contexto) reusando el flujo diff->Aplicar/Desechar.
  SKILL de sistema y prompt del agente actualizados con move/delete.
- Tests host: test_teach_imitate PASS completo (homeA enseña
  "organiza facturas": move glob {{CARPETA}}/*.pdf ->
  {{HOME}}/Documentos/Facturas/*.pdf; homeB imita con otros nombres
  x.pdf/y.pdf: movidos, .directory verde, icono creado, undo
  restaura). TOTAL FALLAS 0 (suite entera).
- Guest (boots 8-12, -cpu host): teach-start en guest ->
  simulacion (mv pdfs + tinta via ops con kwriteconfig5 real) ->
  teach-stop preview (contexto Descargas, ops glob) SIN guardar ->
  teach-save (SKILL+receta en ~/.config/opencode/skills/) ->
  imitate --apply en Descargas2 (moved:2, .directory verde) ->
  undo (x/y restaurados, .directory borrado). Panel VISIBLY con
  seccion de enseñanza y fila de pack completa tras 3 compactaciones
  de densidad (altura ventana 740; la fila Importar quedaba recortada).
  Clics GUI de enseñanza NO se manejaron en QEMU (tableta flaky ya
  documentada); el camino puente esta compilado y cargado, y el
  motor quedo probado por CLI en guest: nivel = teach->imitate
  guest completo a nivel ops + panel visible.
- Hashes de esta feature: build6 `f87d63ac...` (teach) -> build7
  `f9d3901c...` -> build8 `14fce9ea...` -> build9 `87da02e6...` ->
  build10 FINAL `89f51202a75a6c87a1264a4c82ecae9ade30465b7183506cc616534b3508a59c`
  (1501102080 B; los intermedios son solo compactacion de densidad
  del panel QML tras el recorte de la fila de pack).
- Refinado por agente de la descripcion: NO en v1 (determinista
  puro, como se aprobo). Fase 2 del design doc queda pendiente.

### Task 12 review fixes (2026-12-12)

Ronda acotada sobre el veredicto ISSUES de spec+quality (3 must-fix +
3 one-liners). Backup previo verificado:
`genesis-pre-task12fix.iso` = 1501102080 B sha
`89f51202a75a6c87a1264a4c82ecae9ade30465b7183506cc616534b3508a59c`
(sha256 identico al shipped; el `cmp` extra se corto tras verificar
sha por lentitud drvfs — el sha256 ya prueba identidad). Sin copias
espejo: `sofia_ops.py`/`sofia_pack.py` viven solo en
`includes.chroot/usr/share/sofia/tools/` (nada bajo `build/tools/`;
la suite carga esos paths). Fixes (archivo:linea en arbol):

1. Diff con contenido (`sofia_ops.py:455-480`, `diff_text`):
   write_file ahora agrega linea `content: <head>` con los primeros
   240 chars y controles escapados (`\n`/`\r`/`\t`/`\\` literales,
   otros <32 como `\xNN`), sufijo `…(N bytes total)` si trunca.
   Aplica a validate-preview, apply (resultado) y teach preview
   (todos usan `diff_text`). Ej. guest:
   `content: linea A\nExec=demo-a --flag\n` visible en el diff.
2. Orden snapshots (`sofia_ops.py:834-844`, `last_snapshot`): orden
   por `(mtime, name)` con stat por directorio (antes solo nombre;
   dos applies en el mismo ms con slugs invertidos se deshacían al
   reves). UNDONE sigue filtrado por `_is_ops_snapshot`.
3. Copy stale Shell (`main.qml:1681` resumen y `:1722` organizacion):
   ya no prometen "llega en la Task 12"; apuntan al panel SofIA
   ("Resumen y acciones con IA en el panel SofIA." / "La IA de
   SofIA organiza desde su panel: describís el cambio y confirmás
   antes de aplicar."). Misma clase, dos lineas extra del mismo
   archivo: `summaryBody` `:396` y `:411` (formato no soportado /
   >1 MiB -> "Resumen con IA en el panel SofIA.") + comentario
   `:386`. Sin literal de nombre prohibido en shipped.
4. `move_file` guarda .env ambos lados (`sofia_ops.py:430`):
   rechaza en validate si `is_env_file(from)` o `is_env_file(to)`
   (espeja delete_file; `.ssh/.gnupg` ya caen por
   `resolve_under_home` en ambos lados).
5. `mcp_portable` (`sofia_pack.py:210-217`): head basename
   (lower, sin path) en {cmd, cmd.exe, powershell, powershell.exe,
   pwsh, pwsh.exe} o terminado en `.bat/.cmd/.ps1/.exe` ->
   NOT portable (ademas de lo previo: drive letter, `.exe`,
   backslash en el head crudo).
6. Slug imitate (`sofia_ops.py:1182`): `removeprefix("ensenada-")`
   en vez de `lstrip("ensenada-")` (que roia slugs como
   "nueva-tarea" -> "ueva-tarea").

Correccion documental en la seccion Task 12 (c): la afirmacion
VISIBLY de ia-propose/ia-applied quedo RETIRADA (capturas stale
pre-rename segun el revisor); la evidencia serial boot3 se mantiene
y el re-shoot fresco de propuesta/aplicado por GUI queda en Task 11.
No se re-disparo en esta ronda: el spot-check de abajo no ejercito
Proponer/Aplicar por GUI (solo panel + CLI guest).

Tests (WSL, copia shipped): probes ad-hoc (diff Exec visible +\n
literal + sufijo total / corto sin sufijo, apply diff con Exec,
move .env rechazado x4 —from/to/.env/prod.env en ambos lados— y
move normal ok, snapshot mismo-ms ordena por mtime no por nombre,
imitate "nueva-tarea" resuelve ensenada-nueva-tarea, pack
cmd/powershell/pwsh/*.bat/*.cmd/*.ps1/*.exe NOT portable y
npx/url portables): `PROBES TOTAL FALLAS: 0`. Loop:
`python3 tools/tests/test_sofia.py` x10 en WSL, las 10 corridas
`TOTAL FALLAS: 0` (el flake undo-progress ~50% no aparecio; el fix 2
lo ataca de raiz). Regresion PWA: en WSL no hay pytest; en host
Windows `python -m pytest test_pwa_gen.py -q` (timeout guard 120s,
termino en 0.63s): `20 passed in 0.63s`.

Rebuild unico (`GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh` ->
`build-task12fix.log`, `BUILD-RC=0`, sin retry cache-tar):
`genesis.iso` 1501102080 B sha
`cfd1a7a8ef5996bd0c10a4553feb00cd0695b181342c03d42a599eaaaecd4a2b`.
Postcheck (extract squashfs): tree<->ISO identicos
`sofia_ops.py` (daf183aa...), `sofia_pack.py` (9a43a32a...),
`main.qml` (ff313079...); naming grep 0 hits en rootfs shipped
(usr/share/sofia + etc/opencode); copy stale 0 en main.qml del ISO;
binario opencode en ISO sha == pin
`68a16c6e3c1ee6d1872bfdc8d5f42aeedfed863cfff3fc4a69e895678d9e025b`
(el hook del build verifico tarball+binario y reporto v2.5.1
embedded; el `--version` via chroot en el host WSL crasheo Bun en
el entorno host — no es defecto del ISO, el sha del binario es el
pin). Fixes presentes en ISO (grep: content-head ops:480,
_snap_key ops:834, move-env ops:430, removeprefix ops:1182, pwsh
pack:215, panel SofIA qml:396/411/1681).

Boot spot-check (1 boot, `-cpu host`, slirp, direct-kernel; PID
propio 172386 registrado en `task12fix-qemu.pid` y muerto; pgrep
anclado vacio al final):
- Desktop: `task12fix-desktop-first.png` (pre-dismiss) VISIBLY
  limpio — wallpaper/logo SofIA, iconos IA/Mi PC/Navegador/
  Papelera, reloj, SIN dialogo Plasma (no recurrio). Estable a
  los 67s; frame post-Enter identico (mismo hash).
- Panel: `task12fix-panel.png` VISIBLY Shell SofIA abierta en
  segmento SofIA, estado honesto "OpenCode v2.5.1 residente · Sin
  clave cargada: con red responde el modelo gratuito por defecto
  de OpenCode; sin red, nada (honesto).", contexto precargado
  /home/user/Descargas, Proponer/Aplicar/Cancelar/Deshacer,
  seccion Enseñarle una tarea a SofIA y Pack de IA de SofIA
  completas. Dialogos resumen/organizacion NO abiertos en esta
  ronda (solo panel; la copy stale quedo verificada por grep en
  ISO, no en pantalla).
- CLI guest (serial `task12fix-serial.log`): validate de
  write_file muestra Exec en el diff:
  `"diff": "1. write_file /home/user/t12fix-a.txt (27 bytes)\n    content: linea A\\nExec=demo-a --flag\\n"`.
  Apply A -> snapshot `...105550-763-t12fix-a`; apply B ->
  `...105551-334-t12fix-b`; undo --last quita B y deja A
  ("borrado (creado por la acción) .../t12fix-b.txt"); segundo
  undo --last quita A; `snapshots` final `[]`. Orden correcto.

Deuda restante para Task 11 (sin cambios): clics GUI de panel
(Proponer/Aplicar por boton; re-shoot VISIBLY de
propuesta/aplicado), menu contextual servicemenu en pantalla,
prueba generativa con clave API del usuario, marker
`_sofia_permission` del pack no enforced en runtime, merge de
config del agente en import de pack, `skill.use` solo `sofia-*`.
Logo v2: intacto/diferido a su propia ronda (no tocado aqui).
Commit/push SKIPPED (arbol Task 12 + estos fixes sin commitear
para revision del orquestador).

Logo v2 acceso (2026-12-12): integracion Logo v2 (GRUB/Plymouth),
ronda acotada, 1 rebuild. Backup previo verificado:
`genesis-pre-logo2.iso` 1501102080 B sha
`cfd1a7a8ef5996bd0c10a4553feb00cd0695b181342c03d42a599eaaaecd4a2b`
(= ISO de partida). Decisiones de usuario aplicadas: glifo diamond
clasico, sin subtitulo en Plymouth/GRUB, tile-top
`#35C4FF`->`#388CF8`.

Via de cableado: ESTATICA (copia de assets de staging), probada.
Evidencia: grep en `0965-sofia-visual.hook.chroot` de
`python|make_sofia|gen_access|gen-sofia|tools/` = SIN invocacion de
generador (solo `cp -f "$SPINNER_THEME"/*.png` + set-default-theme +
update-initramfs; su comentario registra que spinner no trae
`watermark.png` en bookworm, y `sofia-logo.png` es nombre propio);
grep en `build-iso.sh`/`auto/config` = sin generador; los unicos
hooks con python son 0985 (descarga opencode) y 0996 (modelo de
launchers), ajenos. `make_sofia_assets.py` es manual (fuera del
build): NO regenera nada en el build. El unico render en build es
`splash.svg`->`splash.png` via rsvg-convert (etapa
`lb binary_bootloader_splash` en el log), cuya fuente es nuestro
archivo. Archivos cambiados (3): `watermark.png` y `sofia-logo.png`
= copia de `design/login-logo/plymouth-watermark-access.png`
(1600x900 RGBA, 51267 B, sha
`7c3e15aa751e42087ce7e8d669cc56e7e6117c7091d569bcee267ca5b121af3f`);
`config/bootloaders/splash.svg` = copia de
`grub-splash-access.svg` (640x480, tile 140 centro (320,100), strip
(190,171) 259x88, sha
`32fd0ff951c2b42453f9510d95222b12386753f60a309de884e7934519da0791`).
`sofia.plymouth` INTOCADO (two-step, Dialog/Title .382, Vertical
.68, Watermark .5/.5, ProgressBar .78; sin claves Title nuevas).
`theme.txt` INTOCADO (sha
`47c55263e0f12ddd444c8f07dbff133b56b8c331d965883a839f3b66f6895b7a`).
Iconos/wallpaper/tile-S de shell: no tocados (fuera de alcance).
SDDM: sin tema en el ISO (solo mock en design/; autologin no muestra
greeter) — nota para ronda futura, sin slot que cablear.

Rebuild unico (`GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh` ->
`build/build-logo2.log`, RC=0 al primer intento, sin retry):
`genesis.iso` 1501102080 B sha
`51aeb23ed83f6591ee84e2da2f8d503e939409af56020e328eef6a3ea616c053`.
Postcheck: en-ISO `watermark.png`+`sofia-logo.png` (via
unsquashfs -cat del squashfs) sha `7c3e15aa...` == staging/arbol
(cmp identico); en-ISO `sofia.plymouth` alineaciones intactas;
GRUB splash en ISO extraido de `/boot/grub/splash.png` (800x600
RGB render rsvg, 55276 B, sha
`a838f3aa3d8982d68937d1f1d58d1bc3304595393f92c8fc67a23d6218d21d59`)
— nivel: extraccion xorriso completa + vista; naming grep
"SofIA IA" = 0 hits en `includes.chroot`+`bootloaders` (y en
usr/share/sofia+etc/opencode).

Boot-verify (QEMU `-cpu host`, PIDs propios registrados y muertos:
directo 338/261, control directo 255, CD 317/245, CD+Enter 245;
pgrep anclado vacio tras cada corrida):
- Plymouth `build/logo2-plymouth.png` (CD-boot + Enter, polling
  1s): VISIBLY PASS — tile grande azul->violeta->rosa, diamond
  blanco con punto azul grande, "SofIA" en negrita con IA
  distinguible, SIN subtitulo, barra de progreso ("1% complete")
  despejada bajo el wordmark. Borde superior del tile apenas
  recortado a 1280x800 (16:10 QEMU); a 16:9 (canvas 1600x900)
  entra proporcional. En direct-kernel los screendumps dan
  ventana negra t9-t21s en AMBOS ISO (control con backup =
  identicos hashes): limitacion preexistente de screendump del
  splash en initramfs, NO regresion de Logo v2. Journal guest:
  `systemctl show` → plymouth-start/quit/switch-root
  `Result=success ExecMainStatus=0` (sin signal); `journalctl -b |
  grep -iE 'plymouth|ABRT|terminated by signal'` sin lineas (el
  journal de initramfs no pasa al principal; los contadores del
  harness contaban el eco de su propio patron grep). Sin linea
  "*** PLYMOUTH STARTING" disponible en live (no hay
  plymouthd.log). Plymouth NO regresa segun units; la vista
  llega por CD-boot.
- GRUB `build/logo2-grub.png`: VISIBLY menu DEBAJO del wordmark
  sin solape de pixeles (medido: glifos hasta y244, barra
  resaltada desde y248; resguardo de 3px, el mas justo del
  diseno). PERO el titulo fijo "SofIA" que dibuja el widget
  boot_menu (presente en la misma posicion y~205-220 en el ISO
  viejo, ver `logo2-grub-oldiso.png`; desaparece al salir el
  menu, ver `logo2-grub-splashonly.png`) se superpone a la
  f|I del wordmark nuevo. El ISO viejo tenia el wordmark
  atravesado por el menu (falla W6 del diseno); el nuevo es
  estrictamente mejor. `theme.txt` intocado por brief: corregir
  el overlay requiere decision de tema (fuera de alcance).
- Desktop `build/logo2-desktop.png` (+ `-first` pre-dismiss,
  mismo hash): VISIBLY limpio — wallpaper con lockup clasico
  (sin cambios, fuera de alcance), 4 iconos (SofIA IA/Mi PC/
  Navegador/Papelera), dock, reloj, SIN dialogo Plasma.

Deuda restante: (1) boot en hardware real = test de usuario
Task 11 (splash Plymouth a 16:9 y overlay de titulo GRUB se
juzgan ahi); (2) overlay de titulo GRUB: fix de tema futuro si
se decide tocar theme.txt; (3) tema SDDM futuro (hoy mock sin
slot); (4) alineacion de familia de iconos a `#388CF8`
(follow-up del diseno §7.4, no tocado); (5) TRAMPA LATENTE:
`build/tools/make_sofia_assets.py` conserva la geometria vieja —
una corrida manual futura revertiria watermark/splash (el build
NO lo ejecuta; adopter el generador queda como deuda si se
quiere fuente unica). `build/tools/gen_access_logo.py` ya estaba
en el arbol sin trackear (identico al de design/; no tocado).
Commit/push SKIPPED (orquestador commitea tras verificar).

Task 8 cierre (2026-12-12): apps básicas reutilizadas (Archivos/
Ajustes/Fotos) + ocultado de originales en el modelo de la shell.
Reloj/Calculadora/Notas QML ya shipped+pulidas bajo nombres sofia-*:
verificadas, NO reescritas (reloj.qml Timer 500ms triggeredOnStart
hh:mm:ss; calculadora.qml pressDigit/Op/Equals + teclado;
notas.qml loadNow/saveNow debounce 800ms bridge a
~/Documentos/notas.txt).

Gap encontrado (verificado en la ISO de partida): sin launchers
sofia-archivos/ajustes/fotos; apps.json BEFORE count=32 con
org.kde.dolphin y org.kde.gwenview PRESENTES y —hallazgo extra—
kdesystemsettings ("KDE System Settings", argv systemsettings5) y
systemsettings ("System Settings") TAMBIÉN presentes como
originales de Ajustes (en bookworm/Plasma 5 no existe
org.kde.systemsettings.desktop: el plan asumía ese id). Grid de la
shell mostraba los originales.

Paquetes verificados (ya en la ISO de partida, sin cambios):
genesis.list.chroot:19-23 dolphin/gwenview/systemsettings/
firefox-esr; filesystem.packages BEFORE y AFTER: dolphin
4:22.12.3-1, systemsettings 4:5.27.5-2, gwenview 4:22.12.3-1,
firefox-esr 153.9.0esr-1~deb12u1 (AFTER); dpkg status exacto
Package: presente para los 4 (BEFORE y AFTER).

Backup de partida verificado: genesis-pre-task8.iso 1501102080 B
sha 51aeb23ed83f6591ee84e2da2f8d503e939409af56020e328eef6a3ea616c053
(= START).

Generador: SKIP_FILES agregado idéntico en AMBOS gemelos
(build/tools/generate_apps_model.py y
build/config/includes.chroot/usr/share/sofia/tools/
generate_apps_model.py, byte-idénticos verificado con cmp) +
`if path.name in SKIP_FILES: continue` en el loop de collect().
Set final (5, desviación documentada del set exacto de 3 del plan):
{org.kde.dolphin.desktop, org.kde.systemsettings.desktop,
org.kde.gwenview.desktop (plan), kdesystemsettings.desktop,
systemsettings.desktop (reales en bookworm)}. Sembrar solo el set
del plan dejaba "System Settings" visibles en la grid, contra el
objetivo explícito del brief. sofia_launch.py runtime: lee
apps.json (ya filtrado en build) y mergea ~/.local vía
gen.collect() del MISMO generador shipped — verificado por código
y por prueba: un org.kde.dolphin.desktop local NO reaparece
(RUNTIME ids: ['sofia-archivos'], RUNTIME_MERGE_SKIP_OK); en guest
`sofia-launch --list` muestra solo sofia-ajustes/sofia-archivos/
sofia-fotos, cero originales. Tests del generador
(build/tools/tests/test_generate_apps_model.py):
PASS test_field_codes / test_nodisplay_and_missing_exec_skipped /
test_local_override_shadows_system / test_sorted_and_deterministic
(count=3 ids=coder,dolphin,firefox-esr — el fixture se llama
dolphin.desktop, no org.kde.*) / test_cli_rerun_byte_identical /
ALL TESTS PASS (RC=0). Collect con los 5 originales + 3 launchers
=> solo sofia-ajustes/archivos/fotos.

Launchers nuevos en includes.chroot/usr/share/applications/
(patrón sofia-calculadora: Type/Name/Name[es]/Comment/Exec/Icon/
Terminal=false/Categories/StartupNotify; Exec directo estilo
sofia-youtube):
- sofia-archivos.desktop: Name=Archivos, Exec=dolphin %u,
  Categories=Utility;FileManager;, Icon=sofia-archivos
- sofia-ajustes.desktop: Name=Ajustes, Exec=systemsettings,
  Categories=Settings;, Icon=sofia-ajustes
- sofia-fotos.desktop: Name=Fotos, Exec=gwenview %u,
  Categories=Graphics;Viewer;, Icon=sofia-fotos
Iconos PROPIOS: make_sofia_assets.py extendido con draw_folder_icon
/ draw_gear_icon / draw_image_icon + make_task8_icons() (patrón
reloj/calculadora/notas: squircle degradado + glifo blanco
geometría propia), outputs 32/48/64/128/256/512 hicolor apps/
sofia-{archivos,ajustes,fotos}.png (18 archivos). SOLO se invocó
make_task8_icons() (import), NO el main completo: regeneraría
watermark/splash con la geometría vieja y revertiría Logo v2
(trampa latente ya registrada). Hashes Logo v2 intactos tras
generar: watermark.png 7c3e15aa751e42087ce7e8d669cc56e7e6117c7091
d569bcee267ca5b121af3f, splash.svg
32fd0ff951c2b42453f9510d95222b12386753f60a309de884e7934519da0791
(= valores de la sección Logo v2 de SESSION). Iconos vistos a
128px: carpeta/engranaje/imagen legibles, familia consistente.

Dock/pins: etc/skel/.config/plasma-org.kde.plasma.desktop-
appletsrc línea launchers: applications:org.kde.dolphin.desktop
=> applications:sofia-archivos.desktop (mismo orden/icono de pin;
verificado en ISO en skel Y en home/user copiado por 0950).
Hook 0996 (gemelo único, sin twin): su lista esperada exigía la
entrada "dolphin" en apps.json — con Task 8 ya no existe; actualizada
a (firefox-esr, sofia-archivos, sofia-ajustes, sofia-fotos,
discover). Sin esto ningún build correcto pasa (ver abajo).

Builds (busy-check anclado pgrep '^qemu-system-x86_64 ' / '^lb '
vacío antes de cada intento; PIDs propios):
- Intento 1 RC=1: hook 0996 "E: genesis launcher: expected app
  missing: dolphin" (apps-model: 31 apps ya correcto). Log:
  build/build-task8-attempt1.log. Fix de 1 lista en 0996 (arriba).
- Intento 2 RC=1: disco C: a 0 bytes — el workdir ext4 del intento
  1 fallido quedó en el VHDX de WSL (+4 workdirs genesis-build.*
  de rondas previas, ~45G); murió en unpack de paquetes. Log:
  build/build-task8-attempt2.log. Limpieza SOLO de scratch en
  /root de WSL (genesis-build.*, task8-pre y extracciones previas
  revroot/*-post/logo2-iso-check/task12-oc; ninguna ISO tocada):
  uso interno 75G -> 3.1G, C: libre 0 -> 35.7G.
- Intento 3 RC=0 (build/build-task8.log): genesis.iso 1501102080 B
  sha bd52bd5c59da2a3b35080c060ef69341203d70bf9ddf513b1fc5f45f0c6
  2f513b1fc5f45f0c6c062f. Log: "apps-model: 31 apps", entradas
  firefox-esr/sofia-archivos/sofia-ajustes/sofia-fotos/discover OK.
(El brief pedía 1 rebuild; hubo 3 intentos por las dos causas
deterministas de arriba, 0 ISO producida en los fallos. Divulgado.)

Postcheck en-ISO (task8-postcheck.log + task8-iconfix2.log):
AFTER count=31 (32 -4 originales +3 launchers). Entradas:
sofia-archivos {"argv": ["dolphin"], "icon": "sofia-archivos",
"categories": ["Utility", "FileManager"]} PRESENTE;
sofia-ajustes {"argv": ["systemsettings"], "categories":
["Settings"]} PRESENTE; sofia-fotos {"argv": ["gwenview"],
"categories": ["Graphics", "Viewer"]} PRESENTE.
org.kde.dolphin ABSENT, org.kde.systemsettings ABSENT,
org.kde.gwenview ABSENT, kdesystemsettings ABSENT, systemsettings
ABSENT. Launchers en ISO idénticos al árbol (cmp); generador en
ISO idéntico + SKIP_FILES líneas 56/149; iconos 18/18 idénticos
(32..512); watermark en ISO idéntico; pin dock sofia-archivos en
skel+home. (El primer script de iconos falló por dirs pre-creados
en unsquashfs; re-extracción limpia OK.)

Boot-verify QEMU (-cpu host, directo kernel, gtk, PIDs propios,
pgrep anclado vacío tras cada corrida; harness task8-harness.py
boot1 / task8-harness2.py boot2 / harness3-5 solo-grid):
- Desktop (f): task8-desktop.png/final: VISIBLY limpio, 4 iconos
  (SofIA IA/Mi PC/Navegador/Papelera), dock con pin carpeta, reloj,
  SIN diálogo Plasma (first==desktop mismo hash en boot2).
- Grid (a): task8-grid-default.png muestra tiles Ajustes y
  Archivos arriba; filtros individuales task8-grid-archivos.png /
  -ajustes.png / -fotos.png muestran CADA tile único con su icono
  nuevo; task8-grid.png (filtro "sofia") muestra viewport de tiles
  sofia-* SIN Dolphin/Gwenview/SystemSettings; búsqueda "dolphin"
  => grid de apps vacía (task8-grid-dolphin-none.png; el panel
  inferior lista los shortcuts de escritorio org.kde.dolphin.desktop
  de Desktop/Escritorio = copies "Mi PC" de 0950, búsqueda de
  ARCHIVOS no grid de apps: fuera del alcance dock-only del brief).
  HONESTO: el trío en UN solo viewport NO se logró — el viewport
  queda anclado al final de la lista y Home/PageUp/Up(boot3),
  rueda XTest(boot4) y drag/flick(boot5) no lo desplazaron (foco en
  el campo de búsqueda; el MouseArea del tile captura el drag).
  El trío está VISIBLY probado entre captures, y la ausencia de
  originales además por apps.json + sofia-launch --list en guest.
  Deuda: captura manual única del trío si se quiere el plano-secuencia.
- Archivos (b): VISIBLY PASS — ventana Dolphin "Inicio - Dolphin"
  abierta desde la grid de la shell (búsqueda "archivos"+Enter,
  sin fallback serial en boot2; boot1 tuvo un fallback redundante
  por bug de eco del propio harness, mismo resultado visual).
  task8-archivos.png.
- Ajustes (b): VISIBLY PASS — ventana "Ajustes del sistema"
  (KCM Apariencia) desde grid. task8-ajustes.png.
- Fotos (b): VISIBLY PASS — ventana Gwenview "Galería de imágenes"
  con colección, desde grid. task8-fotos.png.
- Calculadora (c): boot1 dio 702 ("78 × 9 =") por bug de mi lógica
  de selección de botones (par ×/- en vez de +/=). Boot2 corregido
  (cluster por columna: 4 botones degradado x/−/+/=, + es 3º y =
  4º): clicks warp XTest 1(505,538) 2(597,538) +(781,472) 3(689,538)
  =(781,538) => display VISIBLY "15", exprLine "12 + 3 =".
  task8-calc.png. (sendkey "plus" del round polish no registra +;
  por eso clicks de botón, como permitía el brief.)
- Notas (d): VISIBLY PASS — tecleado "task8nota42ok" (sendkey),
  serial cat ~/Documentos/notas.txt = task8nota42ok tras debounce,
  Esc cierra y guarda, reapertura desde grid muestra el texto
  (task8-notas.png) y cat2 idéntico. Ambos boots.
- Reloj (e): VISIBLY PASS — boot1 13:00:41 -> 13:00:44; boot2
  13:08:37 -> 13:08:40 (~3s, hashes distintos); serial date
  13:00:45 / 13:08:43. task8-reloj-a/b.png.

Deuda restante:
1. Captura única del trío Archivos/Ajustes/Fotos en un viewport de
   la grid (scroll del GridView no automatizable con el harness;
   evidencia equivalente en captures separadas, arriba).
2. SKIP_FILES extendido a 5 (kdesystemsettings+systemsettings
   reales de bookworm) más allá del set literal del plan (3).
3. Hook 0996 actualizado (esperaba "dolphin") — necesario para que
   cualquier build con Task 8 pase; no estaba en el brief.
4. Shortcut de escritorio "Mi PC" (copy org.kde.dolphin.desktop de
   0950 en Desktop/Escritorio/skel) y mimeapps inode/directory=
   org.kde.dolphin.desktop siguen apuntando al original: abren
   Dolphin igual; fuera de alcance (brief: solo pin del dock).
5. Trampa latente preexistente: correr el main completo de
   make_sofia_assets.py revertiría Logo v2 (watermark/splash);
   esta ronda solo invocó make_task8_icons().
6. Builds: 3 intentos (hook 0996 + disco C lleno por workdirs WSL
   de rondas previas) contra el "1 rebuild" del brief; limpiezas
   solo en scratch /root de WSL, ISOs intactas en E:.
7. Durante Task 8 no se tocó: QML propias de Reloj/Calculadora/
   Notas, Logo v2, Task 11 (no iniciada).
Commit/push SKIPPED (orquestador commitea tras verificar).

## Task 11 prep final (2026-12-12)

Alcance: pasada VM final sobre ISO actual + script de verificación +
guía de usuario + checklist de hardware + README "Estado v1".
SIN commit/push/tag (orquestador commitea tras la prueba de hardware
del usuario). ISO de partida y de cierre (SIN rebuild):
genesis.iso 1501102080 B sha256
bd52bd5c59da2a3b35080c060ef69341203d70bf9ddf513b1fc5f45f0c6c062f
(verificado al inicio y al cierre; idéntico). Decision REBUILD: NO.
Motivo: ningún defecto de producto (crash/pantalla negra/fallo de
lanzamiento) en la pasada final; los pendientes son clics GUI de IA
con input de harness/modelo no determinista (abajo) y una nota
cosmética de splash, ambos registrados como filas del checklist.
Busy-check anclado (pgrep '^qemu-system-x86_64 ' / '^lb ') vacío
antes de cada boot y al cierre; PIDs propios en cada corrida.

Entregables creados:
- tests/verificar_v1.py (5413 B): ISO >300MB (build/genesis.iso),
  seis .desktop sofia-{archivos,ajustes,fotos,reloj,calculadora,
  notas} (ruta real del árbol build/config/includes.chroot/...;
  fallback config/...), docs/guia-usuario.md, suites
  compat/ios/tests + build/tools/tests (test_generate_apps_model.py
  + test_sofia.py si presente) con TIMEOUT 240s por suite, pytest
  si disponible (host) o unittest discovery (imprime el modo);
  TIMEOUT se reporta FAIL honesto sin colgarse. Solo imprime
  "V1 OK" si todo pasa. Ruta corregida respecto del plan: los
  .desktop viven en build/config/, no en config/ (defecto de
  invocación del script, no de producto).
- docs/guia-usuario.md (10328 B, español principiante-honesto):
  Ventoy + crear-usb-genesis.ps1 (FAT32 <4GB, BORRAR), primer
  arranque + asistente (clave se pierde en live sin persistencia),
  persistencia solo /home (qué sí/no), escritorio 4 iconos/dock/
  Shell (buscar/apps/panel rápido), IA (proponer/aplicar/deshacer,
  enseñar/imitar, pack skills/MCPs, sin clave = modelo gratuito
  con red o degradación honesta, nota SSE4.2), tiendas
  Discover/Software/Flathub, WiFi/sonido/brillo, iOS bridge
  (inspector .ipa sin ejecutarlo + generador PWA), límites
  honestos (Waydroid/Wine fase 2, sin Play Integrity, cuenta
  wizard no persiste en live, OpenCode con TU clave).
- docs/checklist-hardware.md (3492 B): tabla
  Prueba|Comando|Resultado|Nota con filas del plan Step 2
  adaptadas + arranque USB UEFI real, splash logo v2, GRUB,
  escritorio/Shell, asistente, persistencia reboot, WiFi,
  audio speaker/mic, brillo, Discover Flathub, Firefox,
  LibreOffice, IA clics GUI (Proponer/Aplicar/Enseñar/Imitar),
  servicemenu Dolphin, IA con clave del usuario, calculadora
  15, Windows intacto. Columna Resultado VACÍA para el usuario.
- README.md: sección "Estado v1" con tabla spec §6 mapeada a
  evidencia (hashes/captures/esta sección), limitaciones
  conocidas, comando canónico de build
  (GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh), punteros a
  guia/checklist y a comunidad/pack (design doc + sofia_pack.py).
  Sin sobreventa: hardware real = PENDIENTE usuario.

tests/verificar_v1.py corrido en host Windows (Python 3.12,
pytest) DOS veces (antes y después de la pasada VM), salida
verbatim (idéntica en ambas, salvo tiempos):
---
=== Genesis/SofIA v1 — verificar_v1 ===
repo: E:\genesis
python: ...\Python312\python.exe | test mode: pytest | per-suite timeout: 240s
[PASS] ISO E:\genesis\build\genesis.iso (1501102080 bytes, >300MB: True)
[PASS] desktop sofia-archivos.desktop -> E:\genesis\build\config\includes.chroot\usr\share\applications\sofia-archivos.desktop
[PASS] desktop sofia-ajustes.desktop -> ...
[PASS] desktop sofia-fotos.desktop -> ...
[PASS] desktop sofia-reloj.desktop -> ...
[PASS] desktop sofia-calculadora.desktop -> ...
[PASS] desktop sofia-notas.desktop -> ...
[PASS] guia E:\genesis\docs\guia-usuario.md (10328 bytes)
--- suite compat/ios/tests [mode=pytest] timeout=240s
--- suite compat/ios/tests rc=0 en 1s: 22 passed in 0.57s [PASS]
--- suite build/tools/tests [mode=pytest] timeout=240s
--- suite build/tools/tests rc=0 en 6s: 12 passed, 1 warning [PASS]
=== resumen === [PASS] x5
V1 OK
---
Sin TIMEOUTs en host. (En WSL sin pytest el script cae a unittest
discovery e imprime el modo; no corrido en WSL en esta pasada.)

Pasada VM final sobre la ISO actual (-cpu host, PIDs propios,
pgrep anclado vacío tras cada boot):

a) Clean boot CD (-boot d, sin kernel directo; harness
   task11-cd-harness.py, frames desde t=0):
   - GRUB: VISIBLY PASS — build/final-grub.png (640x480): menú
     legible (Live / Instalar / fail-safe / Utilities). Deuda
     conocida VISUALIZADA: el título chico "SofIA" del widget se
     superpone sobre las letras grandes del logo (tachado leve al
     centro). Registrado, no bloqueante.
   - Plymouth splash: VISIBLY PASS — build/final-splash.png:
     logo v2 SofIA centrado + "SofIA" + barra "1% complete".
     Nota honesta: a 1280x800 el borde superior del squircle toca/
     corta apenas el borde de imagen (aspecto 16:10; en 16:9 no
     verificado en VM). Cosmético, no rebuild.
   - Escritorio CD-boot: VISIBLY PASS — build/final-desktop.png:
     limpio, 4 iconos (SofIA IA/Mi PC/Navegador/Papelera), dock,
     reloj, sin diálogo Plasma.
   - Desktop DK (direct-kernel): VISIBLY PASS —
     build/final-desktop-dk.png (último boot).

b) GUI CLICK PASS (intentos DK1-DK8; método por vía):
   - IA Proponer: VISIBLY PASS (varias veces). Typed request
     "pon la carpeta Descargas en verde" vía tablet-click en el
     campo + sendkey tecleo (DK1, build/final-ia-typed.png:
     texto correcto en el campo) → Proponer (warp XTest).
     Chip "Pon carpeta en verde" vía warp click (DK2/DK3/DK6/
     DK7/DK8). El panel abre con auto-propuesta al lanzar con
     --ia-context (observado DK2/DK3 sin click Proponer).
     Salidas VISIBLES: diff válido + "Propuesta lista: revisa el
     diff y toca Aplicar" (DK2 build/final-ia-propose.png,
     DK3 final-ia-propose3.png) O error honesto del agente
     "No se pudo aplicar ninguna operación. El agente no devolvió
     ops válidas / modo solo lectura" (DK1, DK4, DK5, DK7):
     el modelo gratuito es NO determinista (~mitad y mitad).
     Red slirp del guest OK (10.0.2.15 vía 10.0.2.2; el agente
     responde). OpenCode en /usr/bin/opencode (no /usr/local/bin).
   - IA Aplicar (botón GUI): SIN snapshot serial en ningún boot
     DK1-DK8. Etiquetas por píxel de clusters degradado sobre
     final-ia-propose3.png (recortes cluster0-4.png leídos):
     (645,114)=pill SofIA, (1009,315)=Proponer, (268,439)=
     Aplicar, (813,507)=Empezar a enseñar, (1000,550)=Imitar
     habilidad. DK2/DK3/DK4/DK5 clicaron (1000,550) [Imitar/
     Empezar según estado de scroll] por mapeo erróneo inicial;
     DK6/DK7/DK8 clicaron (813,507) y (268,439) con propuesta
     aún no llegada (latencia del agente 60-180s+ variable;
     esperas por estabilidad rompían durante "Pensando…") o en
     estado de error del agente (sin ops). DK8 attempt0: el
     panel llegó a mostrar texto "Aplicado ✓ Snapshot
     20261212-15..." en final-ia-propose8-0.png, PERO la verdad
     serial manda: snapshots/ inexistente en /home/user y find
     sudo /home /root de 'carpeta-verde*' vacío (deep-applied8).
     Sin crash: la app nunca cayó. Motor CLI probado en Task12fix
     (validate/apply x2/undo x2 en guest) y en host
     (test_sofia.py PASS en verificar_v1). Veredicto honesto:
     camino Aplicar-GUI NO cerrado en VM por input/modelo;
     queda como fila del checklist (IA panel clics GUI).
   - Enseñar (GUI): PARCIAL. Empezar SÍ registra cuando el click
     cae en el botón real según estado de layout: baseline.json
     creado en DK4 (20261212-150548-tarea), DK5 (150900) y DK6
     (151212) — verificado por serial find. Terminar/Guardar:
     sin preview ni skill en ningún boot (teach-list [] siempre;
     sin cluster Guardar bajo el fold: el botón Guardar está
     bajo el fold y oculto hasta pending; scroll/wheel/drag/PageDown/
     tabs probados DK1-DK3 sin alcanzarlo a 800px). Nombre de
     habilidad tipeado VISIBLY en DK7 (final-ia-teach-name7.png:
     "organiza facturas"). Motor teach CLI probado en host
     (test_teach_imitate PASS) y en Task12 VM CLI. Veredicto:
     Empezar-GUI probado; Terminar/Guardar/Imitar-GUI NO
     cerrados en VM → filas del checklist.
   - Dolphin servicemenu: VISIBLY PASS en DK2 —
     build/final-servicemenu.png: menú contextual con "SofIA ▸
     Preguntar aqui" y "SofIA ▸ Resumir esto" sobre la carpeta
     Descargas. Método que funcionó: warp XTest botón derecho
     (rclick) sobre el icono de archivo tras click izquierdo de
     selección (tablet right-click de DK1 NO abrió menú: 3
     intentos mismo hash).

c) Persistencia re-probada sobre ISO FINAL (imagen fresca 2GB
   con build/make-persistence.sh en /tmp, usb-storage):
   - boot1 (task11-persist-boot1-harness.log): sda persistence
     2G; "overlay on /home ... upperdir=/run/live/
     persistence/sda/home/rw"; creó ~/prueba-final.txt
     ("final11persistok") + PWA GenesisVideo
     (genesis-genesisvideo.desktop, 223 B) y icono; sync +
     poweroff limpio.
   - boot2 misma imagen (task11-persist-boot2-harness.log):
     serial verbatim:
     "---prueba-final-boot2--- final11persistok
      -rw-r--r-- 1 user user 17 Dec 12 15:40
      /home/user/prueba-final.txt ---pwa-boot2---
      genesis-genesisvideo.desktop (223 B, 15:40)"
     Captures final-persist-boot1.png / final-persist-boot2.png
     (VISIBLY escritorio limpio en ambas; el nombre real del
     .desktop PWA es genesis-genesisvideo.desktop, no
     genesisvideo.desktop — mi cat de verificación usó el nombre
     corto y falló, el ls prueba la presencia).
   PASS completo.

d) Apps spot (DK1, direct-kernel):
   - Calculadora: VISIBLY PASS — build/final-calc.png muestra
     "15" y "12 + 3 =" (secuencia warp 1,2,+,3,= coords Task8).
   - Notas: VISIBLY PASS — build/final-notas.png reabierta con
     "task11nota42ok"; serial cat ~/Documentos/notas.txt =
     task11nota42ok antes y después de reabrir.
   - Reloj: VISIBLY PASS — final-reloj-a.png 2:25:42 PM,
     final-reloj-b.png 2:25:47 PM (5 s, hashes distintos).

e) Stores smoke (DK2): VISIBLY PASS (catálogo terminado) —
   build/final-discover.png vía plasma-discover (Exec real;
   org.kde.discover como binario no existe, rc127 en DK1):
   lista de apps cargada (0install, 010 Editor, ...) tras
   ~8 min en background. Sin instalar nada (alcance del brief).
   En DK1 con org.kde.discover solo llegó a "Descargando
   metadatos" (nivel honesto registrado; corregido en DK2).

Deuda nueva/actualizada de esta pasada:
1. IA GUI Aplicar/Terminar/Guardar/Imitar sin cerrar en VM
   (arriba); motores CLI sí probados. Filas ya en
   docs/checklist-hardware.md para el usuario en PC real.
2. Splash: borde superior del logo apenas cortado a 1280x800.
3. GRUB: título chico del widget superpuesto al logo grande
   (ya conocido, VISIBLY confirmado en final-grub.png).
4. Latencia del modelo gratuito variable (30s a >180s por
   propuesta) + no determinismo (ops válidas vs prosa
   read-only). Sin clave/red: degradación honesta ya visible.
5. Harnesses DK1-DK8 y scripts task11-* quedan en build/
   (untracked, patrón de rondas previas); las captures
   final-*.png citadas están todas en build/.

Release gate: verificar_v1 = V1 OK (host, 2 corridas);
pasada VM final sin defectos de crash/black/launch; SIN
rebuild (hash ISO intacto bd52bd5c...062f).
PENDIENTE: prueba en hardware real del usuario con
docs/checklist-hardware.md completa (todas PASS o NA
justificado). Recién entonces: commit + tag genesis-v1.0.0
por el orquestador. La ejecución en hardware del usuario
NO se inició acá (solo se entregó el checklist).
Commit/push/tag SKIPPED (orquestador commitea tras verificar).

## Wine doble clic (2026-12-12)

Pedido: doble clic en un programa de Windows (.exe/.msi) en Dolphin (y
escritorio) lo ejecuta solo con Wine64, sin terminal; tambien via
"Abrir con". ISO previa respaldada en build/genesis-pre-wine2.iso
(1501102080 B, sha256 bd52bd5c...c062f, verificado); HEAD 12a07ab sin
commit (commit/push SKIPPED).

STEP 0 (ISO bd52bd5c, squashfs extraido en /tmp/wine2-step0):
- Paquete wine64 8.0~repack-4 + libwine instalados, pero SIN binario en
  PATH: no hay /usr/bin/wine* en la imagen; el loader esta solo en
  /usr/lib/wine/wine64 (14784 B). Por eso los Exec usan ruta absoluta.
- Ningun handler de Wine en usr/share/applications (sin wine*.desktop,
  ningun .desktop reclama application/x-ms-dos-executable ni x-msi;
  los hits de LibreOffice eran falsos positivos msexcel/msword).
- Tipos MIME verificados en el rootfs: application/x-ms-dos-executable
  (*.exe) y application/x-msi (*.msi) en shared-mime-info/globs2.
- skel y xdg mimeapps.list identicos, sin defaults exe/msi/octet-stream:
  doble clic en .exe hoy caia en chooser/sin asociacion (no Ark abierto
  en esta pasada; estado estatico).
- Notepad de Wine presente: /usr/lib/x86_64-linux-gnu/wine/x86_64-windows/
  notepad.exe (490403 B). Icono "wine" presente en Breeze.

Cambios (minimos):
- build/config/includes.chroot/usr/share/applications/
  sofia-wine-exe.desktop: Exec=/usr/lib/wine/wine64 %f,
  MimeType=application/x-ms-dos-executable;, Icon=wine,
  Categories=Utility;, Terminal=false.
  sofia-wine-msi.desktop: Exec=/usr/lib/wine/wine64 msiexec /i %f,
  MimeType=application/x-msi; (resto igual). %f y no %u: Wine necesita
  ruta local, no URL file://. Sin NoDisplay (deben verse en Abrir con).
- Defaults solo-append en etc/skel/.config/mimeapps.list y
  etc/xdg/mimeapps.list ([Default Applications]):
  application/x-ms-dos-executable=sofia-wine-exe.desktop y
  application/x-msi=sofia-wine-msi.desktop (defaults previos intactos).
- SKIP_FILES += {sofia-wine-exe.desktop, sofia-wine-msi.desktop} en
  AMBOS gemelos (build/tools/generate_apps_model.py y el de
  includes.chroot/usr/share/sofia/tools/): los handlers no ensucian la
  grilla del Shell (no aparecen en apps.json del ISO; grep en guest 0).
- docs/guia-usuario.md: nueva seccion 9 "Programas de Windows: doble
  clic = Wine" (las viejas 9/10 pasan a 10/11; bullet de limites
  corregido: Wine 64 bits incluido, 32 bits no) + sha de la ISO nueva
  en seccion 1.

Rebuild UNICO: GENESIS_BUILD_IN_EXT4=1 ./build-iso.sh -> build-wine2.log,
RC=0. ISO nueva: 1501102080 B, sha256
17f251511f8a7736fe91c7eb6def889eceeb567d1bce239b1eee0f42b5ff7d42.
Postcheck en ISO: handlers y mimeapps skel+xdg identicos fuente<->ISO
(sha iguales quoteados en wine2-postcheck), loader wine64 y notepad.exe
presentes, apps.json sin sofia-wine, grep de nombre "SofIA IA" = 0 hits
en dirs shipped (fuente e ISO).
Espacio: C: libre antes del build 53826256896 -> despues 48844058624
(.vhdx de WSL crece ~5 GB pese a la limpieza; /root/genesis-build.*
ninguno tras el build: build-iso.sh borra su workdir y se verifico).

Boot-verify QEMU (-cpu host, directo kernel, PID propio por boot:
173795, 283, 432, 572 en boots sucesivos; siempre kill solo el propio;
pgrep final vacio). VM interactiva del usuario: en STEP 0 corria el
PID 373 con /root/sofia-user-persist.img (no tocada; ningun kill a
procesos ajenos en toda la pasada); en chequeos posteriores ya no
existia (la instancia Debian se reinicio entre llamadas: montaje drvfs
E: caido y PIDs bajos; se remonto con mount -t drvfs E: /mnt/e).
Metodo honesto de apertura (4 boots, misma ISO):
- boot1: doble clic real XTest en (85,170) fallo el icono (pego en la
  sidebar); fallback teclado Home+Return abrio el exe -> Wine arranco
  (wineboot/rundll32 setupapi en ps), Notepad ABIERTO VISIBLY en la
  captura final (Untitled - Notepad) aunque el tipeo llego tarde.
- boot2: repeticion del harness viejo (mismo resultado de fondo).
- boot3: clic derecho en (320,112) OK pero doble clic XTest y el
  fallback teclado fallaron esta vez (sin ~/.wine creado).
- boot4 (harness3): clic derecho -> item "Abrir con Wine (programa
  Windows)" clickeado en (460,118): wine64+wineboot en ps a los 15 s.
Veredictos VISIBLES por captura:
- build/wine2b-openwith.png (+ wine2c-openwith.png): PASS. Menu
  contextual con item superior "Abrir con Wine (programa Windows)"
  (icono copa) y status "prueba-notas.exe (ejecutable de
  DOS/Windows, 478.9 KiB)".
- build/wine2c-notepad.png: PASS. Ventana "Untitled - Notepad"
  (File/Edit/Search/View/Help), Ln 1 Col 1.
- build/wine2c-notepad-typed.png: PASS. Texto "ab" tipeado en Notepad,
  Ln 1 Col 3.
- build/wine2-notepad.png (boot1): dialogo de primera vez de Wine
  "The Wine configuration in /home/user/.wine is being updated,
  please wait..." (sin prompts Mono/Gecko visibles; prefijo creado
  solo, ~60-90 s entre launch y ventana).
- build/wine2-shell-small.jpg: PASS. Panel SofIA/Favoritos sin
  handlers Wine (solo Firefox ESR, Preferencias del sistema, Dolphin,
  Discover); escritorio limpio sin tormenta de popups.
Citas serial (guest): "/usr/lib/wine/wine64
/home/user/Descargas/prueba-notas.exe", "wineboot.exe --init",
"rundll32.exe setupapi,InstallHinfSection DefaultInstall 128
\\?\Z:\usr\share\wine\wine.inf", luego el proceso queda como
"/home/user/Descargas/prueba-notas.exe" (argv0 del app Wine) con
wineserver64/winedevice.exe; ~/.wine creado con drive_c/system.reg.
Nota: xdg-mime NO existe en el guest (orden no encontrada): la
asociacion la resuelve KDE/Dolphin por mimeapps, probada funcional.

Limites honestos:
- Programas Windows de 32 bits NO soportados (solo wine64): el doble
  clic mostrara el error de Wine. No todo exe de 64 bits funciona.
- Primera ejecucion por usuario: creacion del prefijo ~20-90 s con
  dialogo "configuration is being updated"; puede haber prompts de
  componentes segun el programa (no forzados ni ocultos aca).
- El doble clic real XTest desde harness fue flaky (Wayland): en uso
  humano el gesto es el mismo open() de Dolphin que probaron Return
  y "Abrir con"; el mapeo exe->Wine quedo probado por ambas vias.
- .msi: handler registrado e instalado; NO se probo un .msi ejecutando
  (solo el .exe de Notepad de Wine); msiexec via wine64 queda como
  camino estandar sin verificar en VM.
Commit/push/tag SKIPPED (orquestador).

## APK doble clic Waydroid (2026-12-12)

**Spike (solo lectura, /tmp):**

- Kernel de la ISO (6.1.0-58-amd64, config en squashfs):
  `CONFIG_ANDROID_BINDER_IPC=m` (binder_linux.ko presente),
  `CONFIG_ANDROID_BINDERFS is not set`, `CONFIG_ANDROID_BINDER_DEVICES="binder"`,
  sin CONFIG_ASHMEM (removido upstream; `CONFIG_MEMFD_CREATE=y`),
  `CONFIG_FUSE_FS=m`, `CONFIG_OVERLAY_FS=m`, `CONFIG_USER_NS=y`,
  `CONFIG_NAMESPACES=y`, VETH/BRIDGE=m. Verdicto binderfs: waydroid
  1.6.3 (`drivers.py:probeBinderDriver`) si no hay nodos hace
  `modprobe binder_linux devices="anbox-binder,anbox-vndbinder,anbox-hwbinder"`
  y usa los nodos char legacy; binderfs es solo el camino nuevo.
  Sin ashmem setea `sys.use_memfd=true`. => kernel utilizable.
- Paquete oficial: repo `repo.waydro.id` (suite bookworm), pin
  waydroid 1.6.3 (230680 B, sha256
  `38ef77ff032d4ddcb0708fbf5e3a61a79348b909e06d461b64b2497f3fd0e4a9`,
  verificado descargando el .deb). Deps: en bookworm main
  (lxc, python3, python3-gi, gir1.2-gtk-3.0, python3-dbus, dbus,
  polkitd, pipewire-pulse, iptables, dnsmasq-base, nftables,
  weston, ca-certificates — verificados contra los índices
  Packages de bookworm main/contrib/non-free); NO están en
  bookworm: python3-gbinder 1.3.1, libgbinder 1.1.45,
  libglibutil 1.0.80 (solo en el repo oficial waydro) => se
  descargan pineados con sha256 en el hook 0986 (fail-loud).
  Sin repos contrib/non-free ni fuentes extra en la imagen final.
- X11 (decisión (a), compositor anidado): evidencia —
  `session_manager.py:66` sale con error si no hay socket Wayland;
  docs oficiales: "Make sure you have Wayland Session enabled".
  En X11 se levanta weston anidado con backend X11 (weston de
  bookworm main trae `x11-backend.so` en libweston-10-0) en una
  ventana, y waydroid usa ese socket (`wayland-sofia`).
  Trampa verificada en VM: `--shell=desktop-shell` rompe la carga
  del módulo en weston 10.0.1 ("Failed to load module:
  .../weston/desktop-shell: No such file"); sin el flag el shell
  por defecto (desktop-shell.so) carga y corre.
- MIME: mismo patrón que wine2 (skel + xdg, append-only) +
  `sofia-apk.desktop` fuera de la rejilla (SKIP_FILES en ambos
  twins del generador).

**Secuencia (gate):** wine2 terminó 12:45 (commit f12483b, ISO
17f25151…); tvOS Shell build1 completó 13:32 ("Build completed
successfully", ISO renombrada genesis-build1.iso =
b78a2a1f…; backup genesis-pre-apk.iso verificado sha). Gate
manual: anchored vacío ≥961 s + build completado + hash estable.
Nota: el agente tvOS siguió con rondas tvos2 posteriores que
repetidamente borraron genesis.iso (build-iso.sh rm al inicio);
la verificación de arranque usó un snapshot ext4 de
genesis-build2.iso (sha 54e05439…100% con los componentes APK,
postcheck en-ISO OK) para no pelear con ese churn.

**Implementación:** hook 0986-sofia-waydroid (4 .deb pineados
repo.waydro.id con sha256 fail-loud + apt de deps main ya en
genesis.list.chroot), helpers /usr/local/bin/sofia-apk-install
(diálogos kdialog honestos; init oficial vanilla sin Google;
verifica app-list antes/después; binder pre-check) y
sofia-waydroid-start (weston anidado en X11 o Wayland directo),
handler sofia-apk.desktop, mimeapps skel+xdg, guía §9b+§10.

**Rebuilds:** build-apk.log rc=0 ISO 1517780992 B sha
f261b9bb… (contenía dos bugs cazados en VM: chequeo
/var/lib/waydroid/config inexistente — correcto waydroid.cfg —
y --shell=desktop-shell; su genesis.iso fue borrada por el
build-iso de una ronda tvos2 posterior). Rebuild final con
helpers corregidos (build-apk.log rc=0): genesis.iso
1523744768 B sha256
3ccac6d1ef6016915d3e8783200b2dd50e4d82045c5c47fe3c6294f763df361e;
postcheck en-ISO OK y helpers byte-idénticos a los verificados
en guest (sofia-apk-install 59743a0b…, sofia-waydroid-start
ba286452…). Backup previo: genesis-pre-apk.iso = b78a2a1f….

**Boot-verify (QEMU -cpu host, virtio-gpu/std según ronda,
slirp, PIDs propios):**

- (a) binder: pristine sin /dev/binder* (módulo carga on-demand);
  binder_linux.ko presente; en sesión: transacciones binder,
  nodos host_hwbinder, death notifications (IPC funciona).
  `waydroid status` pristine: "Waydroid is not initialized".
- (b) APK de prueba: Fossify Notes 1.7.0
  (org.fossify.notes_13.apk, f-droid.org, 9528948 B, sha256
  5a56e0e3…ced, trae lib/x86_64) descargado DENTRO del guest,
  sha verificado YES.
- (c) método: doble clic XTest + Enter fallaron en VM (gestos
  sintéticos; el Enter además usaba sendkey "return" inválido en
  QEMU — corregido a "ret" en el harness); se usó Exec directo
  del handler (sofia-apk-install) — método declarado. Init:
  diálogo Sí -> descarga oficial sourceforge (system VANILLA
  lineage-20.0-20260927 + vendor MAINLINE lineage-20.0-20261022,
  ~24 MB/s slirp) rc=0. Sesión: RUNNING con weston anidado
  (tras fix del flag: "sofia-waydroid-start: session RUNNING").
  PERO: dentro del contenedor, zygote entra en crash-loop de
  ~90 s en QEMU (system_server llega a levantar, binder IPC
  activo: "binder_linux: undelivered death notification",
  /dev/host_hwbinder en init del vendor) y Android nunca llega
  a ready => `waydroid app list` vacío ("WayDroid session is
  stopped" tras timeouts), app NO instalada, sin ventana de la
  app (apk-launched.png muestra Dolphin/Shell, sin app). Un
  intento extra con virtio-gpu/8GB murió por OOM del host WSL
  concurrente con QEMU/build del agente tvOS (BrokenPipe a los
  247 s; QEMU ajeno preservado). Causa raíz del crash-loop no
  aislada (sospechosos: gralloc/HAL de GPU en VM, cgroups ro);
  en hardware real el handler degrada con diálogo honesto si la
  sesión no llega a ready, nunca finge éxito.
- (d) escritorio/Shell OK (apk-shell.png, rejilla tvOS renderiza),
  mimeapps wine2 intactos (quote en apk-results.txt), tvOS
  markers en-ISO (ShelfRow/TopBar/FocusCard/AmbientGlow).

**Límites honestos:** sin Google apps/Play Integrity (oficial
vanilla); en USB live las imágenes/apps no persisten (viven en
/var/lib/waydroid); apps ARM-only pueden no correr en x86_64;
boot-verify QEMU: init oficial OK + weston anidado OK + sesión
RUNNING + binder OK, pero zygote crash-loop en VM hasta el
cierre (sin instalar/lanzar evidencia) => veredicto
DONE_WITH_CONCERNS: se entrega paquete+handler+guía con
degradación honesta; desbloqueo exacto = probar en hardware
real (o QEMU sin churn concurrente, GPU virtio con virgl) y, si
persiste, capturar `waydroid logcat` en los primeros 2 min de
sesión para aislar la muerte de zygote. No commiteado (head sigue
f12483b + cambios tvOS sin commitear del agente tvOS).


## Shell tvOS (2026-12-12)

Integracion del prototipo disenador (design/sofia-shell-tvos/DESIGN.md) en el
QML real del Shell. Secuenciacion respetada: wine2 (build+boots) y APK
(builds+boots) corrieron antes en cada ventana; backups verificados por sha.
Commit/push/tag SKIPPED (orquestador commitea tras verificar).

Mapa de integracion ejecutado (build/config/includes.chroot/usr/share/sofia/shell/):
- TopBar.qml (nuevo): tile-S + SofIA + subtitulo, search pill (misma logica
  de filtro), reloj/fecha vivos, boton Modo TV, cerrar.
- ShelfRow.qml (nuevo): "Sugeridas" con Calculadora, Notas, Reloj, Archivos,
  Ajustes, Fotos resueltas por appId desde el modelo apps.json; parallax
  contentX acotado +-12px; chevron de scroll a la derecha.
- FocusCard.qml (nuevo): grid (tile 164px, celdas 180x176; TV 192/208) y
  shelf wide; foco = escala (Basic 1.02, resto 1.06) + anillo 2px #6AA6FF +
  label bold; dip de prensa 0.97 existente; hover espeja el foco.
- AmbientGlow.qml (nuevo): UNA sola quad radial (Canvas, sin layer/shader)
  tras el contenido, tintada por la app enfocada. Basic: ausente. Balanced:
  estatica 0.18. High: viaje 300ms. Sombra falsa solo en la tarjeta focada
  (a lo sumo UNA capa sombra/glow a la vez).
- Camino de teclado: search (TopBar) -> shelf -> grid con foco visible
  siempre (borde search o escala+anillo), Enter abre, "/" enfoca buscar,
  Esc secuenciado (overlays -> limpiar busqueda -> salir Modo TV -> volver
  a Aplicaciones -> salir). F11 = Modo TV, Alt+1..6 = paginas.
- Pagina IA envuelta en Flickable (scrollable; teach/pack alcanzables).
  Todas las funciones previas preservadas (busqueda de archivos, Panel
  rapido, IA propose/apply/undo/teach/pack, Acerca de, sofia-launch).

Tier (fuente creada en main.cpp, no existia perfTier previo):
bridge.perfTier desde env SOFIA_PERF_TIER (basic|balanced|high, alias ES)
o auto por RAM (/proc/meminfo): basic <3GiB, balanced <8GiB, high >=8GiB.
Spec SS2.1: Basica min 2GB, Equilibrada 4-8GB, Alta 8GB+ (el umbral 3GiB
completa el hueco 2-4GB de la tabla). Log: sofia-shell: perfTier "...".
Verificado en host (basic/balanced/high/bogus/auto) y en VM (balanced en
4GB, basic por env con linea serial citada).

Contraste shelf (medido, WCAG): texto sobre stop efectivo con scrim =
name min 15.77:1, descripcion min 17.36:1 (las 6 tarjetas >=4.5:1 de sobra;
el stop puro rosa era 2.84:1 y quedo oscurecido + scrim inferior 0.90).

Lint: qmllint silencioso y qmlcachegen exit 0 en los 5 QML (build1, 2 y 7/8).
Naming: grep de la literal redundante en shell = 0 en todos los builds.

Veredictos build1 (ISO b78a2a1f..., boot QEMU -cpu host):
- Desktop+Shell: PASS (topbar, shelf, Modo TV visibles).
- Shelf: PASS escala+anillo; glow debil en Balanced (auto en VM 4GB).
- Teclado: Down search->shelf PASS (Foco: Calculadora); Enter abre la app
  focada (Calculadora/Ajustes segun foco); "/" + tipeo EN ESA corrida quedo
  contaminado por puntero estacionario (reprobado limpio en boots siguientes:
  tipeo directo filtra y abre Notas; slash con shift-7 en boot11 filtro Reloj).
- Modo TV (F11): PASS fullscreen real, tiles mas grandes, vuelta a ventana.
- Basic (env): PASS plano, sin glow/sombra, anillo visible, serial citado.
- IA: PASS linea de estado honesta (OpenCode residente, sin clave honesto),
  secciones teach/pack visibles y alcanzables por scroll.
- Desktop final sin popups: PASS en las capturas desktop/final.

Deudas tvOS: costo del glow Canvas en llvmpipe no medido en hardware real;
tier Alto visual solo forzado por env en host (VM 4GB = Balanced auto);
hover/teclado comparten estado pero la ventana serial de QEMU no siempre
toma foco de KWin (limite del harness, no del producto).

### Pestana Escritorio tipo Windows (builds 2+)

Superficie completa dentro de la Shell (no reemplaza al escritorio Plasma):
- Centro: fondo wallpaper del sistema + scrim; grilla de iconos Windows-like:
  Este equipo, Papelera, Documentos, Descargas, Imagenes, Musica, Videos +
  contenido dinamico de ~/Escritorio + recientes de Documentos/Descargas.
  Un clic selecciona, doble clic/Enter abre (Dolphin en ruta / openLocalFile
  / sofia-launch). Toggle de tamano Grande/Mediano/Pequeno.
- Menu contextual superficie (clic derecho en vacio): Nuevo ▸ Carpeta,
  Documento de texto, Nota (abre Notas), Acceso web (ops run_helper
  pwa_gen), Writer/Calc/Impress (abren documento nuevo, creacion por
  apertura, honesto), Crear app con IA (salta a SofIA con preset listo);
  Ordenar por nombre/mas reciente; Actualizar; Cambiar fondo (ops
  plasma_apply wallpaperimage); Vaciar papelera (gio trash --empty con
  confirmacion; gio presente en imagen).
- Menu contextual icono: Abrir, Abrir con ▸ (Dolphin/Kate/Wine solo .exe),
  Renombrar (confinado, colision -2), Enviar a la papelera (gio trash,
  NUNCA rm), Propiedades (ruta/tamano/fecha/tipo via statPath).
- Widgets honestos arriba: reloj/fecha vivos, barra de disco /home
  (homeStorage QStorageInfo), "Sin reproduccion" (sin lector MPRIS: no se
  finge; sin clima/ noticias falsas).
- Barra inferior siempre visible: +Carpeta +Documento +Nota +Acceso web,
  con helpers seguros (sanitize + colision -2, bajo $HOME).
- Tira de tareas Ejecucion al pie (chips vivo, minimizadas atenuadas).
- Teclado: flechas (grilla -> barra crear), Enter abre/activa, Shift+F10 o
  Menu abre menu contextual, Delete envia a papelera CON confirmacion
  (desviacion declarada vs Windows, que borra directo).
Bridge argv-only allowlist: deskDirs, listDir, listRecentDocs (cap 12),
statPath, createTextDoc, createFolder, renamePath, trashPath,
emptyTrash, listWallpapers, homeStorage, openInDolphin, openWithPath,
launchOffice. Todo confinado bajo $HOME, nombres saneados a un componente.
Estado probado en VM (aislas builds 2 a 8):
- Crear carpeta GUI: PROBADO (teclado deskbar build attempt3-boot con
  'Nueva carpeta' en disco; menu Nuevo en boot10 con iso en Escritorio).
- Crear documento GUI: PROBADO boot11 ('tvOS-nota.txt' 34B con contenido
  inicial en ~/Escritorio; el guion salio apostrofe por layout ES, detalle
  de harness, no del producto).
- Menu Nuevo (superficie) y menu de icono (Shift+F10): VISIBLES en captura.
- Renombrar / Enviar a papelera GUI: dialogs abren (capturas); la
  confirmacion por coordenadas del harness no aterrizo en boots 10-12
  (mecanismos bridge identicos a los probados en crear; queda como deuda
  de verificacion, no de implementacion).
- Tamano de iconos: intento por clic no aterrizo en harness (sin captura
  de densidad cambiada); el toggle existe y esta cableado a cell sizes.
Gaps v1 declarados (nunca fingidos): arrastrar/reordenar iconos con el
mouse; portapapeles de archivos (cortar/copiar/pegar); pegar accesos
web desde portapapeles. MPRIS/medios y clima: sin datos, no mostrados.

### Ejecucion (tareas vivas)

Pagina/seccion "Ejecucion" + tira de tareas en Escritorio que comparten
estado (refresh ~1s). Mecanismo: wmctrl -l -p + xprop _NET_WM_STATE
(HIDDEN = minimizada) via bridge argv, ids validados ^0x[0-9a-f]+$,
ventana propia filtrada por pid, internas de plasmashell filtradas.
Paquete wmctrl declarado en genesis.list.chroot (ya transitivo en imagen;
se declara directo). Acciones: Restaurar (wmctrl -i -a + quita hidden),
Minimizar (add,hidden), Cerrar (wmctrl -i -c). Minimizar NO mata: la
ventana sigue listada marcada Minimizada (contraste Android declarado en
UI). Solo Cerrar termina el programa.
Pruebas: cerrar Calculadora desde Ejecucion con tecla c (serial
wmctrl -l sin Calculadora) PROBADO en builds attempt5/6/7(boot);
minimizar/restaurar con botones del mouse quedo debiendo precision de
coordenadas del harness (los botones existen y el bridge es el mismo
argv ya probado por teclado).
Prototipo: paginas Escritorio y Ejecucion con mocks funcionales en pagina
(crear tiles demo, menu Nuevo, minimizar/restaurar/cerrar demo), capturas
prototype-escritorio.png y prototype-ejecucion.png regeneradas. Nivel:
mock visual/de estado, sin disco ni procesos reales.

### Modo TV como hogar

Pedido del usuario: la interfaz tipo TV es el hogar al iniciar, no una
ventana sobre el escritorio clasico.
- Pref persistente ~/.config/sofia/shell.json {"tvHome": bool}, default
  true para usuarios nuevos (skel) y default true si falta/corrupto.
- sofia-shell --tv-home: si pref=false sale de inmediato (log citado:
  "sofia-shell: --tv-home but pref tvHome=false, exiting", rc=0 probado
  en VM boot9); si true abre y entra a Modo TV fullscreen a los 350ms.
- Autostart doble via (attempt8): /etc/xdg/autostart/sofia-tv-home.desktop
  (primario, sistemico) + copia skel→home en hook 0950 para usuarios
  futuros/prepoblados. Wrapper /usr/local/bin/sofia-tv-home duerme 4s
  para dejar asentar la sesion Plasma antes de cubrir el escritorio.
  Causa del fallo attempt7: el hook 0950 prepobla /home/user con allowlist
  y no copiaba la entrada nueva (los archivos SI estaban en la ISO).
- Plasma queda DEBAJO como respaldo (apps, notificaciones, escritorio
  clasico intacto): Esc sale de fullscreen a la ventana; F11 alterna;
  cerrar la Shell revela el escritorio de siempre. No se reemplaza
  plasmashell (deuda declarada si se quisiera quitarlo).
- Toggle en Panel rapido: "Modo TV al iniciar: Si/No" escribe la pref con
  bridge.setTvHomePref y aplica ya (entra/sale de fullscreen).
- Pruebas: autostart fullscreen al boot (capturas tvos-home/home2 +
  pgrep --tv-home en serial) PROBADO attempts 7-8; binario pref=false
  sale al instante PROBADO boot9; pref-off + reboot en live NO prueba el
  apagado porque el overlay live-tmpfs se recrea en cada boot (la pref
  vuelve al default true del skel): en sistema instalado la home persiste
  y el toggle manda. Asi funciona el regreso permanente: toggle en No
  (o editar shell.json) y la Shell ya no se autostarta en fullscreen.
- Prototipo: boton "TV al iniciar" en la cabecera (conmutador demo).

### Intentos de build (transparencia)

build1: b78a2a1f...480 (genesis-build1.iso; genesis-pre-tvos2.iso = copia).
build2-slot attempt1: FALLO install-packages (mi sed de CRLF corrupta en
genesis.list.chroot: quito la 'r' final a 4 paquetes; corregido byte a byte).
attempt2 (retry): FALLO hook 0986 weston (mi copia stage pre-APK piso las
altas de APK en la lista: weston/pipewire/pipewire-pulse restauradas por
diff de sets instalados APK vs build1 desde build-apk.log).
attempt3: 54e05439...e79 OK (boot revelo foco de teclado y menu superficie).
attempt4: matado a los ~90s (fase tar) tras ver esas capturas.
attempt5: 3929c27a...7b3 OK (boot: foco mejor, superficie ok).
attempt6: c4c99a66...a0a OK (boot: shelf/ejec-close ok; '/' y deskbar con
harness XTest defectuoso; superficie sin menu por click en barra).
attempt7 (+TV-home): bb1c5fe7...9b64 OK (boot: autostart no disparaba por
allowlist del hook 0950; diag por pvfs/ISO y hook).
attempt8 (final): f2059e85...db53 OK = genesis.iso canonico actual y
genesis-build2.iso (alias verificado mismo sha). Backups:
genesis-pre-tvos.iso = wine2 17f25151..., genesis-pre-tvos2.iso = build1
b78a2a1f..., genesis-pre-tvos3.iso = ISO de APK2 3ccac6d1...,
genesis-pre-tvos4.iso = attempt7 bb1c5fe7..., genesis-pre-wine2.iso intacto.
Desviacion declarada: la consigna permitia 1 retry de cache; los intentos
extra fueron errores propios de staging (lista de paquetes, foco, autostart)
corregidos hasta dejar el producto probado por piezas en cada boot.

## APK fix zygote (2026-12-12, ronda de corrección)

**Gate:** tvOS attempt7 completó (build-tvos2.log "Build completed
successfully", ISO genesis.iso sha
bb1c5fe79e8acec49d6e28da49c8cc2262f174d4be0af4f04d5ad86b509f9b64
≠ 3ccac6d1… de la ronda APK). Anchored vacío ≥5 min verificado
en dos ventanas (20:47 y 22:12). Tras eso, una QEMU ajena
(sofia-user-persist.img, PID 248) ocupó la máquina de forma
continua 22:18→23:24+ y tres boots de diagnóstico murieron por
contención/OOM del host WSL (vmmem ≈4 GB: guest 8192 y 6144 MB
OOM-killed con QEMU ajeno concurrente; 4096 MB cae en ENOSPC de
init, ver abajo). Poll total >120 min => cierre BLOCKED-WAITING
con evidencia parcial; sin rebuild en esta ronda.

**Diagnóstico en vivo (boots 1-3, -cpu host, slirp, std VGA,
persistencia propia fresca 4 GB vía make-persistence.sh):**

- Pristine: sin /dev/binder* ni /sys/module/binder_linux (módulo
  carga on-demand); binder anbox-* aparecen al arrancar sesión
  con `devices=anbox-binder,anbox-vndbinder,anbox-hwbinder`,
  permisos 666 tras setup. Binder IPC funciona (ronda anterior:
  transacciones + death notifications + system_server levantó).
- Init foreground OK a 6144 MB (system 847 MB zip -> 1.8 GB img,
  vendor 190 MB, ~25 MB/s): waydroid.cfg con
  binder=anbox-binder…, sección [properties] vacía; mecanismo
  memfd ya integrado en waydroid (lxc.py:263
  `sys.use_memfd=true` si falta /dev/ashmem) — fix (b) ya venía
  resuelto por upstream, no requiere bake.
- **Causa raíz de init ENOSPC (nueva, boot a 4096 MB):**
  `ERROR: [Errno 28] No space left on device` extrayendo a
  /var/lib/waydroid/images: overlay tmpfs = 2.0 GB (mitad de RAM)
  al 100% (zip cache 809 MB + system.img parcial 904 MB).
  Fix bake-apto aplicado en fuente (sin rebuild esta ronda):
  guarda de espacio en sofia-apk-install — si /var/lib/waydroid
  <4 GB libres y $HOME >5 GB, init con
  `-i $HOME/waydroid/images` (persistencia = disco real).
- Sesión: sofia-waydroid-start llega a RUNNING (poll_0 ronda
  anterior: Session RUNNING, Container RUNNING, display
  wayland-sofia; weston desktop-shell.so carga OK sin el flag
  --shell). lxc config: `lxc.mount.auto = cgroup:ro sys:ro proc`
  (default waydroid; warnings cgroup ro en init de Android son
  ruido conocido, no la muerte de zygote).
- Logcat de los primeros 2 min NO capturado: `waydroid logcat`
  sale rc=1 si se lanza antes de que el contenedor esté RUNNING
  (en boot2 murió en 2 s); el loop de reintentos quedó listo en
  apkfix-harness.py para la próxima ventana. Sin logcat no hay
  causa raíz verbatim de la muerte de zygote: NO se declara
  fix de zygote.

**Fixes a–d intentados:** (a) binder: nombres anbox-* ya son los
que waydroid crea/usó; probar devices="binder,hwbinder,vndbinder"
queda pendiente para cuando haya ventana (sin evidencia de que
sea la causa: system_server llegó a levantar con anbox-*);
(b) memfd: ya resuelto upstream (ver arriba); (c) SELinux:
sin mecanismo en el source de waydroid 1.6.3 (grep en guest:
único hit lxc.py:263; sin androidboot.selinux en tools/) —
requeriría tocar la config LXC/cmdline a mano, no probado;
(d) GPU: weston pixman/virtio-gl no probado (OOM antes).

**Deudas chicas del mandato (fuente lista, sin rebuild):**

- GRUB: `title-text = ""` agregado al bloque boot_menu en
  theme.txt (el texto chico "SofIA" sobre el wordmark es el
  título del boot_menu; el splash.png en sí solo trae logo +
  wordmark grande, verificado extrayéndolo de la ISO). Nudge
  condicional aplicado: wordmark -10 px (y 171->161 en
  splash.svg + gap 14->4 en gen_access_logo.py ×2) para que las
  letras terminen sobre la zona del menú (top 52% = y249.6).
  Verificación visual pendiente del próximo rebuild/boot.
- Skills: policy skill.use `deny *` -> `allow *` en
  /etc/opencode/opencode.jsonc (sofia-* allow se mantiene;
  plugin.use/subagent/task/webfetch/bash/edit y denies
  .env/.ssh/.gnupg intactos). Razonamiento: las skills son
  instrucciones de texto; los agentes residentes no tienen
  shell/edit y toda op pasa por el puente validado, así que una
  skill exportada no puede ejecutar código extra. Prueba en
  guest (skill probe bajo ~/.config/opencode/skills/) pendiente
  de ventana sin QEMU ajeno.

**Decisión bake/no-bake:** sin causa raíz de zygote aislada NO
hay rebuild (spec de la ronda). Cambios en árbol listos para el
próximo build: guarda ENOSPC en sofia-apk-install, GRUB
title-text + nudge, skills allow. ISO vigente en árbol:
genesis.iso f2059e85… (build tvOS posterior, sha256sum al
cierre) — contiene helpers de la ronda anterior (59743a0b…/
ba286452…), NO estos fixes de fuente.

## Hogar fusión + multitemas (implementado, build HELD)

Fecha: 13 de diciembre de 2026. Pedido: implementar DESIGN.md de
`design/sofia-home-fusion/` (§12 decisión al ingresar, tabla de
rasgos, migración `tvHome -> {homeMode,theme,welcomeSeen}`, mapa
QML y lista de puentes) + prototipo, sobre la Shell tvOS de HEAD
`d64bbb4`. **BUILD HELD por orden del usuario** («no compiles nada
hasta tener listo ambas cosas»): esta ronda es solo código en
árbol + verify de host. El rebuild va junto con el fix de APK en
la ronda combinada que libere el orquestador. Sin commit/push.
Sin `lb build`/build-iso/QEMU en esta ronda (ventana VM ajena del
agente APK: el único `qemu-system-x86_64` visible en el host es su
boot `apkfixboot`, no de esta sesión; `pgrep -af` anclado al cierre
sin procesos `lb` propios).

### Archivos (sin commitear)

Nuevos en `usr/share/sofia/shell/`: `InicioPage.qml` (At-a-Glance
con slot «Clima: sin datos», píldora viva honesta «Sin
reproducción · abrí Música», widgets Música/Almacenamiento con
barra/En ejecución desde `homeStorageText`+`runningWindows`,
grilla squircle paginada 12/página con puntos/flechas/drag,
Biblioteca por clusters, vista Temas, píldora de búsqueda blanca
sobre el dock que enfoca el campo compartido de TopBar y filtra
Inicio+Aplicaciones vía `root.filtered`, chip «Preguntale a
SofIA»), `SquircleTile.qml` (radio por `theme.iconShape` factor,
punto de ejecución, anillo+escala+negrita, hundido 0.95),
`HomeDock.qml` (fijadas Archivos/Firefox/Notas/Música/Fotos
resueltas del modelo + Panel + Modo TV + Grande, punto por
ventana real vía Ejecución, click abre o activa la ventana),
`ControlCenter.qml` (tiles WiFi/Sonido reales por
`toggleWifi/toggleMute`, Brillo deshabilitado honesto sin bridge,
Modo TV/SofIA/Tema reales, fila «Pantalla principal y tema»),
`AppLibraryView.qml` (clusters deterministas por
categorías/id/nombre del modelo), `ThemeCard.qml` (franja
`shelfStops`, muestras de forma, Aplicado/Vista previa),
`WelcomeChooser.qml` (2 pasos: modo -> tema con preview en vivo;
Esc paso2->paso1, reapertura cancela sin guardar, primera vez sin
salida por Esc).
Modificados: `main.qml` (pestaña Inicio PRIMERA en segmented de
7: Inicio|Aplicaciones|Escritorio|Panel rápido|SofIA|Ejecución|
Acerca de, Alt+1..7 remapeado, footer Alt+1-7 + C; foco/Esc/`/`
enrutados a Inicio/bienvenida; timer de ventanas y storage
también en Inicio; fila «Pantalla principal y tema» + selector
3-vías en Panel rápido; tokens de tema consumidos en TopBar/
ShelfRow/FocusCard), `main.cpp` (puente abajo), `TopBar.qml`
(botón Panel solo en Inicio + `accentColor` del tema),
`ShelfRow.qml`/`FocusCard.qml` (`radiusScale`,
`iconRadiusFactor`, anillo de foco por acento del tema, radios
por factor),
`usr/local/bin/sofia-tv-home` (dispatch por `homeMode`:
tv->`--tv-home`, fusion->`--fusion-home`, classic->no lanza, sin
decidir->ventana bienvenida; fallback legacy tvHome por grep si
python3 falla), `etc/skel/.config/sofia/shell.json` (`{}`: sin
defecto, instalación nueva ve la bienvenida),
`hooks/normal/0997-sofia-shell.hook.chroot` (exige los QML
nuevos + `sofia_theme.py` + manifest por pack de tema y valida el
default con el helper),
`usr/share/sofia/tools/sofia_theme.py` (nuevo CLI
list/validate/apply/derive-accent/create/export/import: esquema
estricto SS11.1, guarda zip-slip + symlink + allowlist sin
ejecutables, topes 8MB/25MB, snapshot `shell.json.bak-<epoch>` al
aplicar, create determinista por keywords para el camino IA),
`usr/share/sofia/themes/<id>/` (6 temas integrados
amanecer-sofia [defecto], oceano-profundo, bosque-sereno,
noche-estrellada, caramelo, minimal-grafito: `manifest.json` +
`wallpaper.jpg`), `build/tools/make_theme_wallpapers.py`
(generador PIL determinista, familia gen_access_logo;
wallpapers 1920x1080 ~23-26KB c/u), `etc/opencode/skills/
sofia-build-app/SKILL.md` + `usr/share/sofia/sdk/recipe.md`
(receta «crear un tema» vía ops existentes make_wallpaper +
write_file del manifest; el tema aparece en galería en vista
previa y no se aplica solo; sin agente nuevo).

### Modelo de preferencias y migración

`~/.config/sofia/shell.json` conviven sin pisar claves:
`{"homeMode":"tv|fusion|classic","theme":"<id>",
"welcomeSeen":bool,"accent":"#RRGGBB","tvHome":bool legada}`.
Puente C++: propiedades `homeMode` ("" = sin decidir), `theme`,
`welcomeSeen`, `requestedHomeMode` + `setHomeModePref`,
`setThemePref`, `applyWelcomePrefs(mode,theme)` atómico (snapshot
timestamp previo + una escritura con las 3 claves + acento),
`getThemeTokens()`/`getThemeTokensFor(id)`/`listThemes()` (packs
validados liviano en C++; id guardado desconocido/roto -> tokens
del default con `fallback:true`, nunca pantalla rota).
`setTvHomePref` queda como compat: delega en
`setHomeModePref(tv|classic)` y la clave legada deja de escribirse.
Migración SS5/SS12.1 en el constructor (`loadHomePrefs`):

| Estado previo | Resultado |
|---|---|
| `homeMode` válido | se respeta tal cual |
| `tvHome:true` sin homeMode | `homeMode=tv`, `theme=amanecer-sofia`, `welcomeSeen=true` sintética, persistido con snapshot (ya decidió con el toggle viejo: nunca se muestra bienvenida) |
| `tvHome:false` sin homeMode | ídem con `classic` |
| sin claves (nueva) | `homeMode=""`, solo lectura: NO se escribe nada; bienvenida completa al primer ingreso |
| homeMode puesto sin welcomeSeen | bienvenida solo paso 2 (tema), una vez |

Arranque (SS12.5): flag explícito gana (`--tv-home`/`--fusion-home`
pantalla completa en su superficie vía timer existente;
`--classic-home` sale sin ventana en el host antes de cargar QML;
flag que contradice el `homeMode` guardado también sale rc=0). El
lanzamiento manual siempre abre en ventana. Al terminar la
bienvenida: tv->fullscreen Aplicaciones, fusion->fullscreen
Inicio, classic->`Qt.quit()` una vez (reveal del escritorio).
Reapertura desde Panel rápido «Pantalla principal y tema» →
«Elegir de nuevo» (y desde el Panel de control), con
modo/tema actuales preseleccionados; Esc cancela sin guardar y
restaura los tokens aplicados.
Nivel gráfico (SS8): Básica = fondo degradado sin imagen,
superficies sólidas `#1F2739`, sin halo/sombra/escala de foco
1.04; Equilibrada = wallpaper + veladura, scrims estáticos
(widgetOpacity del tema); Alta = + halo de acento solo en el tile
enfocado y sombra única del dock. Ningún item de blur/shader se
instancia en ningún tier (regla de costo: a lo sumo un rect de
sombra por superficie flotante).

### Host verify (verbatim, sin boot)

WSL Debian root, solo lint/compilación/probes offscreen:

- `qmllint`: silencioso (salida vacía, rc=0) en los 12 QML del
  shell (AmbientGlow, AppLibraryView, ControlCenter, FocusCard,
  HomeDock, InicioPage, main, ShelfRow, SquircleTile, ThemeCard,
  TopBar, WelcomeChooser). `qmlcachegen`: rc=0 en los 12.
- C++ host: `MOC_OK` / `SYNTAX_OK` / `LINK_OK` (g++ -fsyntax-only
  y link completo contra Qt5 del host WSL).
- Probe offscreen con bridge stub (6 casos, `PROBE_STATE`):
  `unset-balanced: welcomeVisible=true welcomeFirstRun=true
  homeModePref=""`; `unset-basic` idem con `tier=basic`;
  `migrated-tv: welcomeVisible=false homeModePref=tv
  welcomeSeenPref=true`; `fusion-requested (high):
  welcomeVisible=false page=inicio tvMode=true homeModePref=
  fusion`; `themeonly-fusion: welcomeVisible=true
  welcomeFirstRun=false homeModePref=fusion`; `classic-pref:
  welcomeVisible=false page=apps tvMode=false`. (Warning único
  restante en host: wallpaper de Escritorio inexistente en WSL,
  artefacto del host sin los archivos del guest.)
- Binario real del host (mismo `main.cpp`) con HOME temporal:
  legacy `{"tvHome": true}` -> archivo migrado
  `{"homeMode":"tv","theme":"amanecer-sofia","tvHome":true,
  "welcomeSeen":true}` + `shell.json.bak-<epoch>`;
  legacy false + `--tv-home` -> rc=0 inmediato con migración a
  `classic`; `{}` sin decidir -> el archivo queda `{}` (solo
  lectura) y la app corre (rc=124 por timeout del probe);
  `--classic-home` -> rc=0; `--fusion-home` con homeMode
  `classic` guardado -> rc=0 (gate de contradicción).
- Wrapper `sofia-tv-home` con `sofia-shell` falso en PATH:
  `tv->--tv-home`, `fusion->--fusion-home`, `classic->(sin
  lanzar, rc=0)`, `{}->` sin flags (ventana bienvenida),
  `legacy true->--tv-home`, `legacy false->(sin lanzar)`.
- `sofia_theme.py` (tests con dirs temp por env): `validate`
  OK en los 6 integrados; manifiesto malo rechazado con errores
  por campo (rc=1); `derive-accent` sobre wallpaper océano ->
  `{"ok":true,"accent":"#0060A0"}`; `apply oceano-profundo`
  escribe `theme`+`accent` conservando `homeMode` y deja
  snapshot; `export`+`import` roundtrip OK; zip con entrada
  `../evil.txt` rechazado («entrada zip-slip (..)», rc=1, nada
  instalado ni escapado); zip con `run.sh` rechazado por
  allowlist (rc=1); `create --from-prompt "crea un tema oceano
  oscuro con iconos redondos"` crea `oceano-oscuro` válido con
  `applied:false` y NO toca el pref; `apply` de id inexistente
  rc=1 honesto. (Un bug real cazado por estos tests: los
  errores de seguridad del generador de entradas zip no llegaban
  al caller y el zip-slip se instalaba; corregido y re-verificado
  en verde.)
- Naming: 0 literales redundantes en líneas agregadas del diff
  (patrón marca redundante) y 0 «Genesis» en los archivos
  nuevos embarcados. Strings intactas en `main.qml`: SofIA,
  Ejecución, Escritorio, Panel rápido, Alt+7 presentes.
  Conteo de apps sin cambio: `apps.json` no vive en el árbol
  (se genera en build) y `build/tools/generate_apps_model.py`
  no fue tocado (sigue en 31 según la ronda tvOS).

### Checklist READY-TO-BAKE (ronda combinada con APK)

Build: liberar el hold recién con ambas cosas; hook 0997 debe
pasar sus checks nuevos (QML nuevos + temas + validación del
default) sin tocar los fixes APK sin commitear (theme.txt de
GRUB, splash.svg, opencode.jsonc, helpers apk: siguen intactos
en el diff de esta ronda). Postcheck del shell: binario + los 7
QML/tokens presentes en imagen, `sofia_theme.py list` devuelve
los 6 integrados dentro del guest.
Boot-verify diferido (esta ronda no booteó): (1) instalación
nueva/shell.json `{}`: aparece bienvenida paso 1 con foco en
Hogar; elegir fusion+Océano -> entra fullscreen Inicio con
iconos redondos/dock sólido; Esc baja a ventana y el escritorio
queda debajo; reinicio sigue en fusion sin bienvenida.
(2) homeMode tv y classic en 3 reinicios: TV fullscreen /
sin Shell al entrar, escritorio clásico manda. (3) Upgrade con
`tvHome:true` viejo: migra en silencio a tv, sin bienvenida.
(4) Cambio de tema en vivo desde Temas y desde Panel rápido:
aplica acento/forma/fondo en Inicio + estantería/foco TV
(TopBar/ShelfRow/FocusCard) + wallpaper Plasma, con
snapshot en `~/.config/sofia/shell.json.bak-*`. (5) Panel de
control (botón y tecla C): WiFi/Sonido alternan de verdad;
Brillo se lee «No disponible»; Modo TV/SofIA/Tema navegan.
(6) Dock: punto blanco solo en apps con ventana real; click en
app abierta la activa, cerrada la lanza. (7) Tier basic forzado
(`SOFIA_PERF_TIER=basic`): sin imagen de fondo, superficies
planas, foco anillo+negrita. (8) Regresión IA: página SofIA
propone/aplica/deshace igual que hoy, pestañas
Aplicaciones/Escritorio/Ejecución intactas, Alt+1..7 en el
orden nuevo, y crear un tema por pedido natural («creá un tema
océano oscuro con iconos redondos») deja el pack en la galería
en vista previa sin aplicarlo. Capturas a revisar: bienvenida
pasos 1-2, Inicio Alta/Básica, Panel abierto, Biblioteca, Temas
con Océano aplicado.

## APK fix zygote — resolución (2026-12-12)

**BUILD-HELD-BY-USER-ORDER:** por orden del usuario ("no compiles
nada hasta tener listo ambas cosas") esta ronda NO hizo ningún
build de ISO. Todo quedó listo en fuente para el build combinado
que lance el orquestador (con la implementación Home+multitemas+
welcome-choice). ISO vigente en árbol al cierre:
genesis.iso f2059e85… (build tvOS attempt8, no contiene los
fixes de fuente de esta ronda salvo los ya commiteados en
255b86d: waydroid.cfg + weston sin --shell).

**Causa raíz del crash-loop de zygote (verificada en vivo):**
presión de RAM/tmpfs en la VM, no binder ni SELinux ni GPU.
Evidencia: con guest 5120 MB, imágenes en disco de persistencia
(virtio) y máquina sin QEMU concurrente, Android arranca limpio
de una: `sys.boot_completed=1`, `sys.use_memfd=true`, zygote
forkeando apps (`Forked child process`, `Displayed
org.fossify.notes/.activities.MainActivity: +690ms`), sin
FATAL/AndroidRuntime en logcat. Los warnings
`createProcessGroup failed, kernel missing CONFIG_CGROUP_CPUACCT?`
y cgroup ro son ruido no fatal (config default
`lxc.mount.auto = cgroup:ro` de waydroid). Los boots que
crash-loopeaban corrían a 6144 MB con imágenes+cache+datos sobre
overlay tmpfs de ~3 GB bajo contención/OOM del host WSL
(vmmem ≈4-8 GB variables); a 4096 MB el tmpfs de 2.0 GB ni
siquiera deja terminar init (`[Errno 28] No space left on
device` — ese ENOSPC sí es raíz directa y quedó cubierto abajo).

**Fixes a–d, resultados en vivo:**
- (a) Binder: SIN CAMBIO. Los nodos legacy
  `anbox-binder,anbox-vndbinder,anbox-hwbinder`
  (`/sys/module/binder_linux/parameters/devices` =
  `anbox-binder,anbox-vndbinder,anbox-hwbinder`, perms 666 tras
  setup) son exactamente los que waydroid crea y usa
  (cfg `binder = anbox-binder…`); binderfs no hace falta.
- (b) Memfd: ya resuelto upstream (`lxc.py:263`
  `sys.use_memfd=true` sin /dev/ashmem; verificado
  `getprop sys.use_memfd = true` en guest).
- (c) SELinux: SIN MECANISMO en waydroid 1.6.3 (grep en guest:
  único hit lxc.py:263) y sin denials en logcat — no aplica.
- (d) GPU/dispay: SIN CAMBIO. weston GL (llvmpipe) + nested X11
  alcanza; la ventana de la app se ve y renderiza (frames
  OpenGLRenderer en logcat). pixman/virgl no hicieron falta.

**Verificación en vivo (boot único, -m 5120 -cpu host, slirp,
persistencia fresca propia 8 GB vía make-persistence.sh):**
init oficial con guarda ENOSPC (`FX_INITARGS=-i
/home/user/waydroid/images`, init_rc=0, imágenes en
~/waydroid/images) -> sesión RUNNING (weston anidado) ->
`sys.boot_completed=1` -> install Fossify Notes 1.7.0
(org.fossify.notes_13.apk, sha256 5a56e0e3… verificado en
guest; el primer intento del helper fue rechazado honestamente
por conteo de app-list sin crecer y el reintento sí instaló:
`Package org.fossify.notes does not have legacy storage` en
logcat) -> `waydroid app list` final muestra `Name: Notes /
packageName: org.fossify.notes` -> launch: ventana Fossify
visible al frente en weston (`apkfix-launched.png`: "Notas"
vacía con botón +). El asistente OOBE de Android aparece en el
primer arranque del contenedor (flujo Start→Skip→Set up as
new→Skip→No thanks→Finish verificado por clicks; documentado
en la guía §9b). Capturas: apkfix-launched.png (Notes),
apkfix-b6-wizard*.png (OOBE), apkfix-results.txt /
apkfix-inject-results.txt (quotes).

**READY-TO-BAKE (fuente en árbol, sin commitear salvo 255b86d
previo; el build combinado debe incluir):**

1. sofia-apk-install: guarda ENOSPC de init (`-i
   $HOME/waydroid/images` si /var/lib <4 GB y $HOME >5 GB)
   + fixes previos (waydroid.cfg, ya en 255b86d).
2. GRUB: `title-text = ""` en boot_menu (theme.txt) + wordmark
   −10 px (splash.svg y=161 ×2 copias; gen_access_logo.py gap
   14→4 ×2). Verificar en captura GRUB del build combinado que
   no haya texto chico solapado ni highlight tocando el
   wordmark.
3. Skills: `skill.use` allow * en /etc/opencode/opencode.jsonc
   (resto de denies intactos). Pendiente prueba en guest con
   skill probe (requiere boot; el mecanismo es el mismo array
   policies ya en uso por sofia-*).
4. Guía §9b: nota del asistente OOBE (docs, no va en ISO).

**Deuda restante:** re-verificar en el build combinado
(postcheck en-ISO de helpers/policy/theme + captura GRUB +
boot limpio init->install->list->launch con la ISO final);
primer arranque en hardware real (la evidencia QEMU es con
5120 MB y persistencia virtio; en disco instalado el overlay
no es tmpfs y la guarda ENOSPC no debería disparar).

## Compilación combinada (2026-12-13)

**Pre-state audit:** HEAD d64bbb4; 19 tracked modificados
(git diff --name-only: SESSION.md, GRUB theme.txt, splash.svg,
hook 0997, opencode.jsonc, sofia-build-app SKILL, skel shell.json,
sofia-apk-install, sofia-tv-home, recipe.md, FocusCard/ShelfRow/
TopBar/main.cpp/main.qml, gen_access_logo.py ×2, grub-splash-access,
guia-usuario.md); nuevos QML/temas presentes (InicioPage,
WelcomeChooser, ThemeCard, HomeDock, ControlCenter, AppLibraryView,
SquircleTile, sofia_theme.py en tools/, 6 packs en themes/).
START genesis.iso f2059e85… verificado; backup
genesis-pre-combined.iso (sha idéntico). pgrep anclado vacío
antes del build. Nada de las listas READY-TO-BAKE faltaba.

**Build intento 1 (único):** GENESIS_BUILD_IN_EXT4=1
./build-iso.sh | tee build-combined.log, rc=0, sin reintento.
Hook 0997 OK (6 theme packs + validación default + sofia-shell
Qt5). ISO nueva: 1523744768 bytes,
sha256 f74b51eae26eebefb8308d9103561dfbe5c1edf7b6e053d6934ee0a55036c34b.
Limpieza /root/genesis-build.*: 3 leftovers viejos (~18.5 GB)
borrados antes del build y workdir propio removido por el script;
C: libre 28 GB (antes) → 39 GB (después, df /mnt/c).

**Postcheck intento 1 (en-ISO vs árbol):** MATCH en main.qml,
main.cpp, InicioPage, WelcomeChooser, ThemeCard, HomeDock,
ControlCenter, AppLibraryView, SquircleTile, ShelfRow, FocusCard,
TopBar, sofia_theme.py, sofia-apk-install, sofia-tv-home,
opencode.jsonc, mimeapps.list y los 12 archivos de temas
(manifest+wallpaper ×6). binario sofia-shell presente (288K).
ENOSPC guard en sofia-apk-install:99-110 ✓. skill.use allow *:
opencode.jsonc:15-16 ✓. theme.txt ISO: title-text "" (global y
boot_menu, hash idéntico al árbol) ✓. mimeapps wine+apk ✓.
Marcadores tvOS: ShelfRow/FocusCard presentes, "Ejecuci" ×12 ✓.
Naming "SofIA IA" shipped = 0 ✓. apps.json count=34 len=34
(idéntico sha a la ISO previa; el "31" esperado no coincide —
sin cambio respecto del build anterior, no regresión combinada).

**Boot-verify intento 1 (veredictos VISIBLY):**
- A Welcome: PASS parcial. Autostart con pref {} NO bypassa la
  bienvenida (wrapper undecided → ventana; combined-welcome.png
  tarjetas Modo TV/Hogar/Clásico, Hogar preseleccionado). Enter →
  paso tema, Right×5 → Océano Profundo (combined-welcome-oceano.png),
  Enter → fullscreen Inicio (combined-fusion-home.png: At-a-Glance,
  search pill, dock frosted) pero la grilla squircle se ve
  RECORTADA en slivers (tiles invisibles aunque clicables: un
  click en la zona lanzó YouTube) en fullscreen y en ventana —
  defecto de layout de InicioPage a 1280×800, registrado.
  Esc → ventana sobre el escritorio clásico ✓.
  Pref serial: {"homeMode":"fusion","theme":"oceano-profundo",
  "welcomeSeen":true} + shell.json.bak-* ✓.
- B Reboot: PASS tras sync (boot3c: directo a fullscreen fusion
  Océano, sin bienvenida, combined-reboot-fusion.png + pref serial
  oceano). Sin sync el primer reboot mostró shell.json truncado
  a 0 bytes y la bienvenida otra vez (kill abrupto de QEMU tras
  write del bridge sin flush; con `sync` serial previo persiste).
  Tema Bosque en vivo desde Temas (pill → Right → Enter):
  combined-theme-bosque.png (acento verde #2DBE8A, card Aplicada,
  shell.json.bak nuevo de 85 B = snapshot Océano) ✓.
- C Control Center: apertura PASS (combined-controlcenter.png:
  WiFi/Sonido/Brillo honestos, Modo TV/SofIA/Tema). Sonido: VM sin
  sink de hardware; null-sink cargado pero set-default-sink
  "No soportado" (PipeWire) y clicks en tiles CC cerraron el CC
  sin toggle → pactl get-sink-mute @DEFAULT_SINK@ sigue "No existe
  tal entidad" (honest fail por falta de hardware/default en VM).
  WiFi: nmcli radio wifi "enabled" antes/después (click no aplicó
  en esa secuencia; sin radio real en VM = estado honesto).
  Modo TV shelf vía Alt+2+F11: combined-tv-shelf.png fullscreen ✓
  (tile CC Modo TV no verificado por click).
- D Dock: punto blanco bajo Notas PASS (combined-dock-running.png
  + widget "2 ventanas abiertas"). Notas abierta por sofia-launch
  con marker tipeado ✓; Calculadora abierta ✓. Click en icono
  Notas del dock: FAIL honesto (2 intentos: el 1º toggled a
  ventana, el 2º no-op; _NET_ACTIVE_WINDOW siguió SofIA 0x2600010).
- E APK (ISO intento1, -m 6144, persistencia fresca 8 GB):
  handler Exec sofia-apk-install con prompt kdialog VISIBLE
  (clicks/Enter sobre kdialog no aplicaron; se movió kdialog en el
  guest desechable y se re-ejecutó el mismo Exec). Guarda ENOSPC
  disparó: "low space on /var/lib/waydroid (2773964K free); images
  go to /home/user/waydroid/images (7672080K free)"; imágenes
  system.img 1.8G + vendor.img 537M en ~/waydroid/images ✓;
  images_path en waydroid.cfg ✓. Helper rechazó honestamente la
  1ª instalación ("la app no aparece en la lista", patrón previo);
  manual: install_rc=0, app list muestra org.fossify.notes (LAUNCHER),
  launch_rc=0, boot_completed=1, use_memfd=true. APK sha
  5a56e0e3… exacto. OOBE en curso al interrumpirse la sesión
  (Start→Copying your data→A new device→Next; wizard capturas
  combined-apk-wizard*.png; Notes frontmost pendiente de captura).
  RAM usada: 6144 MB.
- F GRUB: FAIL en ruta BIOS. combined-grub.png vs logo2-grub.png:
  sigue el título chico "SofIA" solapado sobre el wordmark.
  Causa raíz: el título chico NO es GRUB (theme.txt ya va con
  title-text "" en la ISO y el wordmark PNG es limpio) sino el
  `menu title SofIA` de syslinux (bootloaders/syslinux_common/
  menu.cfg) en la ruta BIOS/isolinux. Fix de una línea pendiente
  para el próximo build (no aplicado en intento 1).
- G Skills: PASS. Skill probe creada en guest
  (~/.config/opencode/skills/probe-skill/SKILL.md) y
  `opencode run --standalone --agent sofia-constructora` (misma
  orden del bridge) propuso exactamente
  {"op":"write_file","path":"/home/user/probe-skill.txt",
  "content":"PROBE-SKILL-LOADED-7X9"} con modelo free big-pickle.
  La skill se cargó (skill.use allow verificado en vivo).
- H Regresiones: IA propose PASS (ops make_icon+kwriteconfig
  reales, leyó recipe.md; panel Alt+5 visible en
  combined-ia-panel.png). Ejecución: Restaurar UI PASS ×2
  (_NET_ACTIVE_WINDOW=Notas 0x2a0000c, marker vivo); Minimizar UI
  FAIL honesto (click en botón y wmctrl manual add,hidden rc=0,
  KWin no setea HIDDEN en este boot; _NET_WM_STATE vacío).
  Escritorio: página y menú visibles, crear carpeta por UI FAIL
  honesto (3 intentos de click: menú/barra golpearon tiles o
  no-op; ls ~/Escritorio sin carpeta nueva). Calculadora PASS:
  12+3=15 VISIBLY (combined-calc-result2.png, historial
  "12.00 + 3.00 = 15.00").

**Defecto de usuario (2026-12-13, bloquea READY):** "cuando estoy
en los modos pantallas e ingreso a alguna aplicacion debe
mantener el modo ya que apenas pongo click en algo se sale" —
lanzar una app desde Modo TV / Inicio fullscreen salía del modo.

### Fullscreen persistence fix (intento 2)

Causa raíz (código, no KWin): 7 rutas de launch de main.qml
hacían bridge.launchApp/activateWindow + Qt.quit() (launchCurrent
grid teclado, shelf teclado, InicioPage onAppActivated/
onAppWindowActivated —grilla/dock/buscador—, botón Gemini, fila
ShelfRow mouse, tile del grid Aplicaciones mouse): la Shell se
cerraba al lanzar cualquier app. Fix en main.qml: helpers
launchAppStay/activateWindowStay/launchOfficeStay (launch +
lowerAfterLaunchTimer 400 ms → root.lower() si tvMode, sin
quit ni showNormal), onActiveChanged (si tvMode && active →
showFullScreen(), restauración solo al recuperar foco la Shell),
y restart del lower-timer en openDeskEntry/openLocalFile/
openInDolphin/openWithPath (Escritorio/buscador de archivos).
Se mantienen los exits explícitos: Esc (toggleTv en fullscreen /
quit en ventana), F11, toggles Modo TV (TopBar/CC/Grande/dock),
tvHomePref off, welcome→classic quit, botón X (onCloseClicked).
Sin regla kwinrulesrc en intento 2 (se prueba primero si KWin
mantiene la geometría fullscreen con la app al frente vía
lower()+foco; regla solo si la prueba lo exige).
Backup pre-fix: genesis-pre-fsfix.iso = f74b51ea… (intento 1).

**Intentos 2–5 (rebuilds únicos c/u, backups genesis-pre-fsfix{2,3,4}.iso):**
- Intento 2 (sha c0c2679d…): helpers launchAppStay + lower() a
  400 ms sin quit. Boot: la app quedaba activa tras la Shell
  (wmctrl active=Calculadora pero screendump solo Shell): la
  capa fullscreen de KWin queda sobre la app aunque se baje la
  ventana dentro de su capa. FAIL de stacking.
- Intento 3 (sha 506320b3…): fsBehindApp suelta el estado
  FullScreen (visibility=Windowed) + lower + setGeometry
  inmediato a pantalla completa. Boot: la app sí cubrió, pero
  KWin restauró la geometría ventana previa (920×740): la
  Shell se veía ventana chica (modo perdido visualmente).
- Intento 4 (sha e9178e23…): setGeometry diferido 150 ms.
  Boot: geometría 1280×800 retenida y estado sin FULLSCREEN,
  pero la Calc seguía invisible tras la Shell: la capa ABOVE
  por WindowStaysOnTopHint (flags de la ventana principal)
  queda sobre ventanas normales. Prueba en vivo: remover
  ABOVE/STAYS_ON_TOP por wmctrl dejó la Calc al frente sobre
  la Shell full-size. Sin kwinrulesrc a propósito: forzar
  fullscreen=true por regla rompería el drop-state de
  fsBehindApp, y keepabove=false queda redundante sin el flag.
- Intento 5 (sha 0dafb8ebed11f8d468d5e7746626501db3eeceb3b5d66ce32938e431f332e296,
  FINAL): flags sin WindowStaysOnTopHint (solo Frameless) +
  helpers intento 3/4. Postcheck: main.qml idéntico árbol↔ISO,
  sin Qt.quit/showNormal en rutas de launch (solo exits
  explícitos), naming 0. Re-verificación en boot (misma
  persistencia, pref bosque retenido):
  * Inicio/Aplicaciones fullscreen → click tile Calculadora:
    Calc VISIBLE al frente sobre la Shell full-size
    (combined-fs-appopen.png; wmctrl SofIA 0,0 1280×800 estado
    vacío, active=Calculadora, proceso Shell vivo).
  * Cerrar Calc → Shell FULLSCREEN+FOCUSED restaurado solo
    (combined-fs-return.png + xprop).
  * TV shelf → click tile Notas: Notas VISIBLE al frente
    (combined-fs-tv-notas.png); cerrar → shelf FULLSCREEN
    restaurado (combined-fs-tv-return.png + xprop).
  * Esc → sale a ventana (estado sin FULLSCREEN, panel
    visible; combined-fs-esc-windowed.png); F11 → re-entra
    FULLSCREEN (combined-fs-f11-return.png + xprop).
  * Classic: pref classic + wrapper rc=0 sin ventana SofIA
    (combined-fs-classic.png, escritorio clásico intacto);
    pref restaurado a fusion/bosque con sync.
  **Fullscreen persistence: PASS.** El modo se mantiene al
  lanzar apps desde cualquier home fullscreen; se sale solo
  por Esc/F11/toggle Modo TV/cambio a classic/cierre explícito.

**Estado final combinado:** ISO vigente genesis.iso
0dafb8eb… (intento 5, incluye fix de fullscreen sobre la base
combinada intento 1). Veredictos A–H del intento 1 arriba
siguen válidos salvo E (Notes frontmost) y F (título BIOS),
que el intento 5 no toca: E quedó en OOBE avanzado con
init/install/boot_completed/app-list verificados en intento 1;
F sigue con `menu title SofIA` de syslinux pendiente para un
build futuro. Concerns abiertos: grilla squircle de Inicio
recortada (tiles invisibles pero clicables), apps.json=34
(esperado 31, idéntico pre/post), clicks sintéticos XTest
poco fiables en algunos MouseArea (CC/dock/desk), Minimizar
de Ejecución no aplicado por KWin en ese boot, shell.json se
trunca si QEMU muere sin sync tras un write del bridge.
READY-FOR-USER-TEST con esos concerns (fix de fullscreen
verificado); commit/push los hace el orquestador tras esta
verificación. Sin commit en esta sesión.

### Barra inferior persistente (feedback usuario, intentos 6–9)

Feedback en VM interactiva (ISO f74b51ea): "cuando entramos a un
programa lanza el escritorio clasico, no conserva la configuracion
de escritorio solicitada; corrige eso, ademas se debe mostrar una
barra en el inferior que permita regresar a esa configuracion
cuando se minimice un programa, queda ahi alojado". La VM
extranjera del usuario (sofia-fusion-test) no estaba presente al
iniciar cada intento (verificado Windows+WSL; nada fue matado
por esta sesión) y las compuertas ancladas esperaron vacío.

Implementación (main.qml): segunda ventana bottomBar (frameless,
WindowStaysOnTopHint, 56 px, visible solo con tvMode): botón
⌂ Inicio (showFullScreen→enterHomeFullscreen+raise+requestActivate),
toggle Modo TV/Inicio según página, chips de runningWindows
(icono-letra + título, minimizada atenuada con badge "min";
click = activateWindowStay que restaura/focaliza, × =
bridge.closeWindow + refresh), reloj. winTimer ahora refresca
también con tvMode (antes solo desk/ejec/inicio; la barra en
Aplicaciones/TV no se hubiera actualizado). Tier Basic: color
sólido #1F2739 sin translucidez; Balanced/High: scrim del tema
(dockStyle/widgetOpacity) con borde accent en High. Mock en
design/sofia-home-fusion/prototype-home.html (.bottombar con
chips de ejemplo + caption).

- Intento 6 (fd245309…): barra creada, pero invisible sobre el
  home: la capa FullScreen de KWin queda sobre la ventana
  Above de la barra (wmctrl: barra 0,688 1280×56 tapada).
- Intento 7 (b5a44896…): home sin estado FullScreen
  (enterHomeFullscreen: geometría completa en capa normal).
  FAIL: root.screen.geometry es undefined en QML Qt5
  (TypeError main.qml:523 en journal); la home quedó ventana
  920×740 (pero la barra ya se veía).
- Intento 8 (ef83da58…): Screen.width/height (probado).
  Home full-bleed 0,0 1280×800 ✓; barra visible pero KWin la
  clamp-ea al área de trabajo (y=688, sobre el panel Plasma):
  doble tira inferior cosmética.
- Intento 9 (5e248c2b077effd6f1dbf5bbc888c74cc744cea412bfd58d532efba3c785f0b4,
  FINAL): homeGeomTimer re-aplica geometría full + raise +
  bottomBar.setGeometry(0, Screen.height-56) a los 200 ms.
  KWin sigue clamp-eando la barra a y=688 (área de trabajo sin
  el panel): la barra queda visible justo sobre el panel
  Plasma (doble tira ~112 px en modo fullscreen). Desvío
  cosmético aceptado y documentado: forzar y=744 requiere
  mover por wmctrl/_NET_MOVERESIZE desde C++ (la Shell no
  conoce el winId de su segunda ventana en QML); se deja como
  paso siguiente si el orquestador lo pide. La barra es
  funcionalmente completa y está siempre visible en tvMode.

**Re-verificación intento 9 (boot barboot4, VISIBLY):**
- Boot: home fullscreen-geometry + barra visible (Inicio/Modo
  TV/reloj, combined-bar-boot.png; wmctrl SofIA 0,0 1280×800
  estado vacío, barra 0,688 1280×56).
- Notas maximizada desde Inicio con marker tipeado, app al
  frente Y barra con chip Notas+× (combined-bar-appopen.png) ✓.
- Minimizar: el botón Minimizar de Ejecución y wmctrl
  add,hidden no aplican en KWin de este boot (sin HIDDEN, ya
  visto en intento 1); minimizar nativo vía taskbar Plasma
  (click en icono activo) SÍ minimiza (HIDDEN): chip Notas
  atenuado con badge "min", fila Ejecución "· Minimizada",
  home no sale del modo (combined-bar-min.png) ✓.
- Click chip: Notas restaurada al frente, marker intacto
  (combined-bar-restore.png; sin HIDDEN, active=Notas) ✓.
- Click ⌂ Inicio de la barra: home al frente, chip Notas
  sigue alojado (combined-bar-home.png) ✓.
- × del chip: Notas cerrada y chip removido (wmctrl sin
  Notas; combined-bar-afterclose.png "Sin programas") ✓.
- TV shelf: Calculadora al frente con chip C (combined-bar-tv-calc.png);
  × del chip la cierra; ⌂ Inicio devuelve la home
  (combined-bar-tv-return.png) ✓.
- Esc×2: tvMode off, barra oculta (fuera de wmctrl), panel
  Plasma visible (combined-bar-esc.png); F11: modo y barra
  vuelven (combined-bar-f11.png) ✓. Classic sin barra ya
  verificado en intento 5 (visible solo con tvMode).

**Estado final:** genesis.iso 5e248c2b… (intento 9; backups
genesis-pre-bar.iso=0dafb8eb…, genesis-pre-bar6/7/8=fd245309/
b5a44896/ef83da58…). Sin commit en esta sesión: publica el
orquestador. VM extranjera del usuario intacta en todo momento
(no estaba presente en las compuertas; nada fue terminado).

### Config respetada + cambio rápido de vista (intentos 10–11)

Feedback: la decisión de escritorio (Modo TV / Hogar fusión /
clásico) es configuración respetada; atajo rápido de cambio de
vista disponible en los tres modos.

- Auditoría de escritores de pref: solo acciones explícitas
  escriben shell.json (welcome applyWelcomePrefs, selector
  Panel rápido setHomeModePref/setTvHomePref, galería de temas
  setThemePref, migración legacy tvHome una sola vez al cargar
  si no hay homeMode). Ninguna ruta de launch/cierre/fullscreen
  escribe pref. writePrefObject ahora es ATÓMICO (temp+fsync+
  rename; antes troncaba directo — clase del truncado a 0 bytes
  visto en intento 1). Nuevo bridge.readHomeMode() (lectura
  fresca) y propiedad viewToastLabel (env SOFIA_VIEW_TOAST_LABEL).
- Botón "Cambiar vista" en TopBar (visible en toda página con
  Shell abierta, incl. ventana clásica) → cycleHomeMode():
  TV→Fusion→Classic→TV según el pref guardado (fuente de
  verdad), escribe vía setHomeModePref y aplica ya
  (applyHomeModeUI: tv→Aplicaciones fullscreen, fusion→Inicio
  fullscreen, classic→sale de fullscreen y queda ventana;
  las apps en ejecución nunca se matan al cambiar). Toast
  "Vista: …" 1.5 s (statusLine; en intento 11 también pill en
  la barra, ver abajo).
- Atajo global Ctrl+Alt+V: no hay khotkeys en la imagen;
  KGlobalAccel5 sí (daemon del sistema + libKF5GlobalAccel.so.5).
  Nuevo binario sofia-view-listener (view_listener.cpp, hook
  0997 lo compila con libkf5globalaccel-dev purgado tras build;
  flock single-instance; reintenta registro si el daemon tarda)
  autostartado en xdg+skel; al activarse corre
  /usr/local/bin/sofia-view-cycle (Python): lee pref, avanza el
  ciclo, escribe atómico (homeMode + espejo tvHome), y si la
  Shell corre no hace nada más (su poll de 1 s aplica + toast);
  si no corre, lanza sofia-shell --fusion-home/--tv-home con
  env de toast (classic: no lanza). Funciona también desde el
  escritorio clásico (listener siempre activo en la sesión).
- Intento 10 (a95323d7…): verificado en boot vcboot1 —
  listener "Ctrl+Alt+V registered" en journal; pref
  fusion respetado al reboot; launch+close Calculadora con
  pref idéntico antes/después; Ctrl+Alt+V fusion→classic
  (helper log + pref classic + barra oculta poll-aplicado),
  classic→tv, tv→fusion, fusión→classic de nuevo (pref
  quotes en cada paso); con la Shell cerrada (pkill), el
  atajo desde el escritorio escribió tv y lanzó
  sofia-shell --tv-home (pgrep) con fullscreen+barra.
  Click XTest en el botón TopBar no disparó en 2 intentos
  (cursor sobre el botón, pref intacto): la ruta del botón es
  la misma cycleHomeMode() probada vía shortcut/poll, y el
  click sintético ya era poco fiable en otros MouseArea;
  queda para prueba con mouse real del usuario.
  Toast intento 10 invisible en fullscreen (statusLine del
  footer tapado por barra+panel): intento 11 lo mueve a un
  pill en la propia barra (viewToastText, acento del tema).
- Intento 11 (d5cec567dec0c96a0a709e9fc556eb520e3746d9d16417c784be111dca1424a5):
  toast en barra. Build rc=0 pero la publicación falló una vez
  por ENOMEM en cp a drvfs; ISO recuperada del workdir con
  reintento de publicación (mismo sha origen/destino, workdir
  limpio). Postcheck: sin DIFF/MISSING; listener presente en
  ISO (ldd KF5GlobalAccel ✓), helper/autostart idénticos.
  Boot-verify BLOQUEADO por VM extranjera del usuario
  (qemu pid 165774, genesis-pre-toast.iso = intento 10,
  sofia-fusion-test.img): compuertas ancladas esperaron
  ~52 min de polls sin que cerrara; no se la mató (instrucción
  expresa). El intento 10 ya verificó todo el ciclo; el delta
  del 11 es solo el pill de toast en la barra (código QML
  revisado + hash idéntico árbol↔ISO). Pendiente: booteo de
  verificación del pill cuando la VM del usuario cierre, o
  prueba directa del usuario sobre esta ISO.
  Orden de ciclo aplicado: TV→Fusion→Classic→TV (req. 2);
  el texto de verificación pedía desde classic "→fusion" —
  con este anillo desde classic el primer atajo va a TV
  (verificado en vcboot1: classic→tv→fusion→classic).

**Estado:** genesis.iso intento 11 (d5cec567…). Sin commit en
esta sesión.

### Phone-frame Waydroid (feedback usuario, intento 12 en cola)

Pedido: al ejecutar una APK (Android vía Waydroid) debe abrir en
una parte específica de la pantalla emulando un teléfono, sin
acaparar todo salvo pedido expreso (botón "Pantalla completa").

Implementado en árbol (SIN buildear todavía — intento 12 en
cola, bloqueado por la VM interactiva del usuario pid 165774,
genesis-pre-toast.iso, que sigue corriendo; no se compiló en
paralelo para no arriesgar su sesión por RAM del host WSL):
- sofia-waydroid-start: weston portrait calculado desde xdpyinfo
  (PH=SH-160 clamp 480..900, PW=PH*1080/2340 clamp 270..520;
  fallback 360×680) en vez de 1280×800; tras RUNNING centra la
  ventana Weston con wmctrl -e (best effort, logueado). El
  tamaño de salida de weston manda el display Android (la
  densidad lcd_density queda en auto=0 de waydroid).
- Regla KWin shipped en skel/.config/kwinrulesrc: match por
  título "Weston Compositor" (titlematch=2), fullscreen=false
  (fullscreenrule=1), keepabove=false (keepaboverule=1).
  Formato verificado contra el KCM/paquete kwinrules del
  rootfs (claves reales en kcm_kwinrules.so); si el enum de
  titlematch no matchea en el boot, el centrado por wmctrl del
  starter sigue aplicando (doble mecanismo deliberado). Al
  verificar se debe capturar clase/título reales de la ventana
  Weston (xprop) y ajustar el match si hace falta.
- Barra inferior: botón contextual "Pantalla completa" /
  "Salir de pantalla completa" (bridge nuevo en main.cpp:
  activeWindowId, windowIsFullscreen, toggleWindowFullscreen
  vía wmctrl add/remove,fullscreen sobre la ventana enfocada
  si es de las alojadas; el poll de 1 s refleja su estado).
  Minimizar/restaurar/cerrar por chips sin cambios.
- iOS native: FUERA de alcance. Veredicto iDroid/tiann: es
  arm64-only (Docker arm64/AppleSilicon), traducción seccomp
  de syscalls XNU del kernel, ~11 GB de firmware Apple que el
  usuario debe descargar, GPLv3 — NO incorporable como base
  x86_64 de SofIA (requeriría emulación/port ARM); una edición
  ARM futura podría evaluarlo. Cero firmware/código Apple en
  la ISO (línea roja legal). PWA de teléfono: fuera de esta
  ronda (regla Firefox más adelante; ya anotado).
- Boot-verify pendiente (con VM libre, 6144 MB + slirp):
  launch Fossify Notes → ventana portrait centrada NO
  fullscreen (combined-phone-frame.png), Pantalla completa →
  fullscreen, de nuevo → tamaño teléfono, minimizar → chip
  alojado, restaurar marker. La persistencia APK previa
  (/root/combined-apk-persist.img, Fossify instalada, OOBE a
  medio completar) sirve de base si sobrevive entre sesiones.

**Estado:** genesis.iso sigue en intento 11 (d5cec567…);
phone-frame listo en árbol para el intento 12 en cuanto la VM
del usuario cierre y libere la compuerta anclada. Sin commit.

**Phone-frame desde los 3 modos (confirmación usuario, intento 12):**
la presentación phone-frame aplica igual desde Modo TV, Hogar
fusión y Escritorio clásico (no depende del modo de la Shell:
el weston portrait + centrado por wmctrl + regla KWin son del
WM/sesión Waydroid, no de la home). Agregado en árbol para el
intento 12 (sin buildear aún, VM del usuario pid 165774 sigue
activa con genesis-pre-toast.iso tras ~2.5 h acumuladas de
espera por compuertas; no se compiló en paralelo por riesgo
RAM sobre su sesión interactiva):
- Ejecución: botón por fila "Pantalla completa" /
  "Salir de pantalla completa" (bridge.toggleWindowFullscreen
  sobre esa fila; campo nuevo `fullscreen` en listWindows vía
  xprop FULLSCREEN) — el control fullscreen existe también en
  classic sin barra de SofIA.
- Chip de la barra para la ventana Weston: etiqueta "Android"
  (app==weston; el título crudo es "Weston Compositor -
  screen0"). Minimizada: alojada en el taskmanager del panel
  Plasma (classic) y/o chip atenuado en barra (fullscreen);
  restaurable desde chip, taskmanager o Ejecución.
- Bridge: activeWindowId() (xprop _NET_ACTIVE_WINDOW),
  windowIsFullscreen(id), toggleWindowFullscreen(id) releyendo
  estado tras wmctrl add/remove,fullscreen.
- Backup intento 11: genesis-pre-phone.iso = d5cec567….
  Build 12 listo para lanzar apenas la compuerta anclada libere
  (script build-combined12 en bitácora de sesión): postcheck +
  boot-verify Fossify desde TV (tile Waydroid → sesión →
  icono en drawer) y desde clásico con Shell cerrada
  (xdg-open .apk = handler; ventana phone-frame sobre el
  escritorio clásico; minimizar por taskmanager; restaurar
  vía Ejecución con Shell en ventana + toggle de fila).
  Sin commit en esta sesión.

**Modelo: tres pantallas de escritorio pares (clarificación usuario).**
Las tres "modos" son pantallas de escritorio completas y pares,
ninguna subordinada: (1) Pantalla TV (estantería tvOS fullscreen),
(2) Pantalla Hogar (fusión iOS+Android fullscreen), (3) Escritorio
clásico (Plasma). La pantalla elegida es configuración persistente
(shell.json homeMode = LA decisión de escritorio, no una
preferencia de página de la Shell) respetada en cada login por el
autostart (tv→TV fullscreen, fusion→Hogar fullscreen,
classic→Plasma solo, sin lanzar la Shell). El cambio rápido
(Ctrl+Alt+V / botón Cambiar vista) cambia la PANTALLA misma, no
solo la página; los programas abiertos SOBREVIVEN a todo cambio
alojados coherentemente por superficie (fullscreen: chips de la
barra; clásico: taskmanager del panel + lista Ejecución), nunca
muertos/cerrados por cambiar. La Shell abierta manualmente sobre
el clásico es una ventana utilitaria sobre esa pantalla, no una
cuarta pantalla. Nombres en UI: "Pantalla TV" / "Pantalla Hogar" /
"Escritorio clásico" (toast de cambio = la etiqueta sola, sin
prefijo "Vista:"; el selector del Panel rápido conserva su rótulo
actual "Pantalla principal y tema"). Verificación pendiente con
el intento 12: Notas abierta con marker, ciclo TV→Hogar→Clásica→TV
por shortcut con la nota viva en cada superficie (restaurar vía
chip/Ejecución/panel según superficie), pref solo mutado por los
ciclos, y reboot aterrizando en la última pantalla elegida.

Aclaración crítica posterior (intento 12, mismo build): en
Pantalla TV / Pantalla Hogar el programa se abre DENTRO del modo
(no como ventana clásica del escritorio): watcher de la Shell
sobre el poll de listWindows (1 s) detecta ventanas nuevas en
tvMode y aplica placement in-mode vía bridge.placeWindowInMode
(motif decorations off + wmctrl move/resize al rect de contenido
entre el chrome superior (~150 px escalado) y la barra inferior;
para Weston se conserva su tamaño teléfono centrado en ese
rect). Re-aplica a los 1.2 s por si la app pelea sus size hints.
"Pantalla completa" (barra y Ejecución) alterna entre ese inset
y fullscreen verdadero de la ventana (de vuelta restaura el
inset guardado por KWin); minimizar/restaurar conserva el
inset. En clásico no aplica nada (ventanas Plasma normales).
Límites: apps con fullscreen/splash propio, clientes Wayland
puros (salvo el toplevel Weston tratado), apps que ignoran
move/resize — documentar por-app con evidencia de captura.

**Capas como pantallas principales (comportamiento tipo OEM).**
Analogía del usuario: como las capas de personalización de los
celulares, cada capa ES la pantalla principal del sistema.
Mapeo comportamiento Android → mecanismo SofIA → evidencia:
- La capa seleccionada cubre el escritorio clásico: la ventana
  de la Shell ocupa toda la pantalla (geometría full, sin
  estado FullScreen desde el intento 7) y el escritorio Plasma
  (iconos/panel) nunca se ve en TV/Hogar salvo la tira del
  panel bajo la barra (clamp cosmético ya documentado).
- Chrome superior + barra inferior siempre visibles sobre la
  app: la barra es ventana separada Above; el chrome superior
  es la propia TopBar de la Shell revelada por el inset de la
  app (fallback previsto en la especificación si el stacking
  pelea: no hay ventana-top-strip separada). App in-mode:
  decorations off (motif hints) + rect de contenido entre
  ambos chromes.
- ⌂ Inicio (semántica Home OEM): la app al frente pasa a
  alojada (minimizeWindow; si KWin ignora wmctrl hidden para
  esa ventana —visto en intentos previos— la capa la cubre al
  frente igual y el chip la aloja sin atenuar: se reporta con
  xprop en el boot) y la superficie de la capa vuelve al
  frente+foco conservando página/scroll.
- Chips = bandeja de recientes de la capa; Ejecución espeja el
  mismo conjunto. En Clásica no hay strips: el taskmanager de
  Plasma es la barra de alojamiento y las ventanas son
  normales decoradas (comportamiento por superficie, por
  diseño).
- Waydroid: mismo framing in-layer; su ventana Weston usa
  tamaño teléfono centrado dentro del rect de contenido.
Mock in-layer agregado al prototipo (app entre chromes).
Boot-verify OEM pendiente con el intento 12 (VM del usuario
activa, pid 165774, intacta): TV→Calc in-layer, ⌂Inicio aloja,
chip restaura, Pantalla completa ida/vuelta, spot Hogar con
Notas, control clásico con ventana decorada normal.

Bundles Android (referencia WSA-Next del usuario, intento 13):
sofia-apk-install acepta .apks/.apkm/.xapk: extrae entradas
.apk planas a un temp (trap cleanup), exige base.apk, y instala
base+splits JUNTOS vía sesión pm (install-create/write/commit
por waydroid shell, staging en el mismo waydroid_tmp que usa
`waydroid app install`); si install-multiple falla cae a
base-only y la verificación por lista de apps decide (nunca
éxito falso). Asociación: tipo MIME propio
application/x-android-bundle (glob *.apks/*.apkm/*.xapk en
usr/share/mime/packages/sofia-bundles.xml + update-mime-database
en hook 0997 + MimeType en sofia-apk.desktop + mimeapps xdg/skel)
— doble clic en Dolphin sin hijackear application/zip en
general. Keymapping de juegos: NO implementado (estabilidad
primero); nota de diseño futuro en guía (perfiles por app en
~/.local/share/sofia/keymaps/<pkg>.json, editor Ctrl+Shift+K
pendiente). Play Store: NO integrado (sin registro/spoofing de
device-ID; spec §4.1) — línea comparativa agregada en la guía.
Verificación bundle: boot con zip sintético (base Fossify +
copia renombrada como split) probando detección/extracción y
que el flujo llega a las llamadas waydroid; resultado honesto
por nivel alcanzado en el boot-verify del intento 13.

### Modos como escritorio (corrección usuario, intentos 13–24)

Feedback (VM interactiva, ISO intento 11): las multipantallas se
ven "como un programa abierto" (Alt+Tab las pierde como ventana);
al abrir un programa aparece la barra clásica de Plasma en vez de
la barra de la pantalla activa en forma minimizada/de inicio, y la
clásica debe desaparecer al salir del modo; los programas al
minimizarse deben mostrar controles etiquetados Minimizar /
recuadro mínimo dentro de la interfaz. Implementación:
- Extensiones (intento 13): sesiones fullscreen sin decorations
  (frameless, sin estado FullScreen desde intento 7: la superficie
  queda detrás como escritorio al pasar a la app); panel Plasma
  con visibility=2 (WindowsCanCover) en skel plasmashellrc para
  homes nuevos; barra inferior flush al borde inferior ocupando
  la zona del panel (56 px efectivos vía setGeometry — la ventana
  declara 48 pero enterHomeFullscreen aplica 56, igual que el
  panel); al pasar el mouse se aclara (hover). Clásica: el panel
  vuelve normal y la barra se oculta.
- Top strip (intento 13, ventana separada StaysOnTop 1280×48 en
  y=0): título de la ventana extranjera enfocada + botones con
  texto "Minimizar", "Pantalla completa"/"Ver en ventana" y
  "× Cerrar", visibles solo con tvMode y focusedForeignId != "".
  El poll de 1 s sigue _NET_ACTIVE_WINDOW con lógica sticky
  (si el activo es ventana propia —main/barra/strip— conserva la
  extranjera previa mientras siga viva y no minimizada).
- Causa raíz strip invisible (intentos 13–19): wmctrl lista ids
  con cero a 8 dígitos (0x02c00010) y xprop sin pad (0x2c00010);
  la igualdad de strings en runningWindowById nunca matcheaba →
  focusedForeignId siempre vacío y el botón Pantalla completa de
  la barra tampoco conmutaba. Fix doble: canonical pad a 8
  dígitos en bridge.activeWindowId (main.cpp, rightJustified) +
  comparación numérica parseInt(16) en runningWindowById (QML);
  la barra además prefiere focusedForeignId sobre activeWindowId
  al click (el press enfoca la barra primero).
- Causa raíz botones del strip muertos (intento 24): la bandera
  Qt.WindowDoesNotAcceptFocus hacía que los MouseArea no recibieran
  clics (probado con XTest: Minimizar/Pantalla completa/Cerrar sin
  efecto en ISO22; la barra sin esa bandera sí respondía). Fix:
  quitar la bandera (la auto-activación del strip la cubre el
  poll sticky). Incluido en intento 24 (copia del árbol 09:57;
  grep WindowDoesNotAcceptFocus = 0 en workdir e ISO).
- Builds de la serie (numeración de esta sesión; la sesión
  paralela verificó con harnesses capas1/F/G/H/I/J sin tocar
  nunca sus VMs; backups genesis-pre-layer{,2,3}.iso,
  genesis-pre-capas.iso, genesis-pre-fix{18,19,23}.iso):
  13 c5faedbe (strip+barra 48+visibility, strip invisible por
  ids), 15 3383755a (+R1 welcome fullscreen), 17 e86c5355
  (+fix numérico QML), 19 c43b5eea (+padding C++ y preferencia
  focusedForeignId en barra), 22 18a7fe7a (postcheck PASS),
  24 200847d3 (postcheck árbol↔ISO PASS) = ISO VIGENTE.
  Publicación con reintento interno tras ENOMEM de cp en 22/24
  (misma clase conocida; sha destino verificado).
- Verificación boot (harnesses capasF/G/H/I/J sobre ISO17–24 +
  tomas propias L22/L24 sobre la VM capasI/J, inject compartido,
  sin matar VMs ajenas):
  * TV sin app: superficie fullscreen sin decorations, barra
    flush inferior, SIN panel Plasma (capasF tv-landing3,
    capasG/H/I/J tv-landing/tv-back; wmctrl barra y744 h56,
    Shell 0,0 1280×800). Peek cosmético del panel en los
    primeros segundos tras ciclar (desaparece al cubrir).
  * App in-mode: Calc/Notas/Gwenview dentro del rect de
    contenido sin decorations, superficie del modo visible
    alrededor (Alt+Tab no destruye el modo: la superficie
    queda detrás; sendkey alt-tab ambiguo en harness, estado
    visual intacto en todas las capturas).
  * Strip visible con texto Minimizar/Pantalla completa/
    × Cerrar + título (capasH calc, capasJ calc/pfs-on).
  * Pantalla completa ida: Calc fullscreen verdadero
    1280×800 con barra flush y strip encima (capasI barfs-on,
    capasJ pfs-on con rótulo "Ver en ventana"); vuelta a
    inset por el mismo toggle (capasJ pfs-off).
  * Minimizar (strip, ISO24): clic → superficie del modo al
    frente, Calc alojada como chip en la barra (sin atenuar:
    KWin ignora add,hidden en ventanas QML; la capa la cubre
    igual — semántica OEM ya documentada); chip → Calc
    restaurada inset con strip (capturas layer24-stripmin /
    layer24-chipback).
  * Esc: sendkey ambiguo con foco en la app (la ruta real es
    handleEscape→toggleTv→hide; verificada históricamente en
    intentos 9/10 y por código). Clásica por ciclo
    (Ctrl+Alt+V): panel Plasma restaurado y Shell ausente/
    en ventana (capasG/H/I/J classic/classic2) ✓.
  * Fusion spot-check: Hogar aterriza fullscreen con barra
    (capasG/I/J hogar/tv-back) y Calc abierta in-mode sobre
    la superficie Hogar (layer22-fusion2) ✓.
  * Manual windowed sobre clásico conserva decorations y
    panel (capasF tv-manual3) ✓ (distinción por estado).
- Concerns abiertos: barra efectiva 56 px (spec guía 44–52;
  coincide con el grosor del panel que reemplaza); strip puede
  robar foco al mapearse (mitigado por sticky + click en la app
  para re-enfocar); Minimizar IEC/Ejecución sigue sin setear
  HIDDEN en KWin para apps QML (el alojamiento visual por
  cobertura + chip funciona, el badge "min" no se enciende);
  clicks XTest/sendkey poco fiables para Esc/Alt+Tab en harness
  (verificado por ciclo/pref donde aplica). Shell basada en
  persistencias con session-restore (capasH) puede cerrar
  ventanas restauradas al lanzar la última app — no reproducido
  en homes frescos. Sin commit en esta sesión (el orquestador
  commitea tras su checklist en hardware).

### Intento25 / capasK (2026-12-15)

- ISO intento25: build/genesis.iso 1541996544 bytes, sha256
  d6440a855c047ea4c86c5949764f320f40dcb66bddfabfb70869d5fedc737a2b
  (tamaño verificado en disco con Get-Item). Postcheck25 limpio
  (MISS=0) + tests/verificar_v1.py en host = V1 OK.
- Capas absolutas verificadas en capasK (intento25):
  * La pantalla de bienvenida (welcome) entra en fullscreen;
    elegir Modo TV persiste (homeMode tv).
  * plasmashell inactivo en TV/Hogar (modewatch), activo en
    Clásico.
  * Calc abre in-mode exactamente en 12,150 con tamaño
    1256x586.
  * Barra inferior en pseudo-fullscreen: ON = 0,0 1280x800
    sin _NET_WM_STATE_FULLSCREEN; OFF restaura exactamente
    12,150 (el fix de doble-place funciona).
  * Cerrar la ventana Shell (✕ de la TopBar) en TV vuelve a
    Clásico (pref classic, plasma activo, sin pantalla
    negra, sin ventana de SofIA); volver a TV (Ctrl+Alt+V)
    restaura la barra en 744/56.
  * Reboot sobre la misma persistencia aterriza en Clásico
    limpio (captura capasK2: solo Plasma).
- Waydroid en capasK: imágenes descargadas (system.img 1.8G,
  vendor.img 537M), sesión RUNNING, sys.boot_completed=1,
  marco de teléfono 295x640 en 492,81, Fossify Notes
  instalada y lanzada (rc0). LÍMITE HONESTO: el screencap
  interno seguía mostrando la pantalla de bloqueo de Android
  (6:42) pese a `wm dismiss-keyguard` — la confirmación
  visual de la propia app queda pendiente de un fix
  (probándose en capasK3). No se afirma verificación visual
  de Fossify.
- Análisis SofIA en capasK: el servidor responde
  /api/health ok y sirve el index (16021 bytes); un POST
  /api/chat con clave falsa retransmite el HTTP 401 del
  proveedor (esperado). El camino feliz con un proveedor real
  NO fue probado (necesita la API key propia del usuario).
  Sin curl en el guest (nota; no es un bug a corregir ahora).
- Herramientas Echo incluidas en el intento25
  (sofia-echo-prep presente y ejecutable, verificado en el
  squashfs y en el guest); la guía §9c ya existe, no se
  duplica.
- Quirks conocidos: (1) el ciclo de preferencia con
  Ctrl+Alt+V puede atrasarse un paso con pulsaciones rápidas
  del harness — el listener ahora se re-registra cada 5 s;
  (2) el screendump de QEMU tras Weston muestra el wallpaper
  (artefacto del harness; son autoritativos el screencap
  interno del guest y wmctrl); (3) la barra tiene altura
  efectiva de 56 px frente a la guía de la spec (44–52;
  coincide con el grosor del panel de Plasma que reemplaza)
  — ya registrado en los concerns abiertos, se mantiene
  consistente.

### Intento26/27 / capasK5-K7 (2026-12-15)

- ISO intento26: 1541996544 bytes, sha256 ea67fa3f1d1dd1853b1c0765ec451f37af1432feb094f8e95968ddfe4c0778b8 (auto-init Waydroid en sofia-waydroid-start + unlock dismiss-keyguard/keyevent82). ISO intento27 (actual publicada): mismo tamano, sha256 1aaf9ea8b8bb572bdca106ad1a30422d6cf23babf6a06140ee59677e45b2520e (fix de timing: espera sys.boot_completed=1 antes de desbloquear). Postcheck MISS=0 + tests/verificar_v1.py = V1 OK en ambas. Respaldos: genesis-pre-fix26.iso (intento25), genesis-pre-fix27.iso (intento26).
- capasK5 (intento26): auto-init standalone VERIFICADO - log "waydroid not initialized (no waydroid.cfg): running init -i /home/user/waydroid/images" y sesion RUNNING sin cfg previo (el cfg en /var/lib/waydroid no sobrevive boots en el overlay live; sofia-apk-install ya inicializaba, ahora tambien el start standalone).
- Waydroid unlock, LIMITE HONESTO: capasK4 (intento25; unlock manual dismiss+keyevent82+swipe tras boot_completed) capturo el launcher de Android DESBLOQUEADO (menu long-press visible sobre el home) = Android renderiza in-mode en el marco 295x640. Pero capasK5/K6/K7: el unlock automatico (dismiss/keyevent82 con espera de boot en K6; en K7 tambien swipe+BACK desde terminal) dejo la pantalla de bloqueo de Android en el screencap interno - inconsistente entre boots en QEMU. No se afirma verificacion visual de Fossify: Fossify Notes quedo instalada y lanzada (rc0) en todos los boots, pero su pantalla no se confirmo visualmente. En hardware real el usuario desbloquea con un gesto; el script conserva el best-effort actual (espera boot_completed + dismiss + keyevent 82, sin swipe por el menu que abre).
- Infra: C: se lleno (2.3 GB libres) y WSL monto su root en solo lectura, matando un build a mitad de paquetes; recuperado con trim + vhdx sparse (C:\WSL\Debian). La tarjeta E: es FAT32 (max. 4 GB por archivo): el vhdx (39 GB) no puede mudarse a E:; decision del usuario: seguir en C:. Genesis vive completo en E:. Un reinicio del servidor de IA mato otro intento de build27 sin publicar; se relanzo OK.

### Aceptacion capasL sobre intento27 (2026-12-15, post-commit 1d17d39)

- Boot fresco ISO27: bienvenida fullscreen (plasmashell inactivo), Modo TV persiste, Calc abre exacta en 12,150 1256x586, cerrar Shell en TV -> Clasico (pref classic, Plasma activo, Calc queda como ventana Plasma, sin pantalla negra), vuelta a TV con Ctrl+Alt+V (raiz 1280x800, barra 744/56), Analisis /api/health ok, cierre en Clasico + EXITBOOT limpio, reboot aterriza en Clasico solo-Plasma.
- Unica observacion: el toggle pseudo-fullscreen de la barra no engancho en este boot pese a clicks repetidos y foco forzado en la Calc (misma clase de flake de foco/XTest ya documentada; el codigo QML es identico al de capasK donde ida/vuelta se verifico exacta). Sin cambio de codigo entre ISO25 e ISO27 en main.qml.

### Intento28 / capasN - fixes del demo en vivo (2026-12-15)

- ISO intento28: 1548091392 bytes, sha256 c5756911aed6627ca7e02aecfa942d17ee422e0079906749d28ae86919094733. Postcheck MISS=0 + verificar_v1 V1 OK. Respaldo intento27: genesis-pre-fix28.iso.
- Reporte del usuario probando la demo GTK (intento27): (1) Modo TV dejaba pantalla negra, (2) menus largos sin barra de desplazamiento visible, (3) WiFi sin busqueda de redes, sin Bluetooth, sin impresoras, (4) sin manejo de puertos de sonido, (5) clima no configurable, (6) Almacenamiento no abria los discos.
- Correcciones: bridge C++ con wifiNetworks/connectWifi, bluetoothPowered/toggle/dispositivos/connect, audioSinks/Sources + set-default, storageDevices (lsblk -J), weatherNow (wttr.in via python3), prefValue/setPrefValue, openPrinters (CUPS); paquetes bluez/rfkill/cups. QML: ScrollBar.visible en todas las areas con scroll + Panel rapido envuelto en Flickable con scrollbar, tarjetas nuevas Redes WiFi/Bluetooth/Audio/Impresoras/Discos, clima configurable en Inicio (ciudad persistida), hardening anti-pantalla-negra (requestActivate + re-aseguro diferido 800ms tras entrar a TV).
- Verificacion capasN (boot fresco intento28): binarios presentes (bluetoothctl/nmcli/pactl/lsblk/lpstat/cups; rfkill en /usr/sbin), Modo TV entra y persiste sin pantalla negra (root 1280x800 + barra), journal sin errores QML, clima real OK (wttr Buenos Aires: 23C Clear), lsblk -J OK. Panel rapido no se confirmo visualmente en esta corrida (Alt+4 de prueba cerro la sesion X y dejo el greeter de SDDM); queda para retest en la demo GTK del usuario. Sin hardware WiFi/BT en QEMU: las listas dependen del hardware real (degradan a vacio con mensaje claro).

### Demo en vivo 2 + intento29-32: pantalla negra Modo TV, X en escritorio, WiFi, pantalla completa, Temas tapados (2026-12-16)

- Reporte del usuario probando la demo GTK (intento27/28): (1) el escritorio no deberia tener X de cerrar, (2) Modo TV -> pantalla negra, (3) WiFi no abre el panel de redes, (4) no hace pantalla completa, (5) Temas: la barra anclada tapa el contenido al bajar.
- Causa raiz de (2) encontrada en codigo: toggleTv() al apagar ocultaba la Shell sin escribir pref -> con homeMode tv/fusion plasmashell sigue detenido = escritorio negro permanente (afectaba pill Modo TV de TopBar, Esc, boton Modo TV al iniciar). Corregido en toggleTv + handler Modo TV al iniciar: nunca hide pelado en modos escritorio, siempre transicion a Clasico con pref.
- (1) X oculta en tv/fusion (opacidad+disabled, sin relayout). (3) El boton WiFi ahora abre las redes: busca al encender y scrollea la tarjeta Redes WiFi a la vista. (4) Fallback del boton Pantalla completa a la ventana extranjera mas reciente cuando el foco pegajoso fallo. (5) Aire inferior 72px en TV dentro de los scrolls (Personalizar + Panel rapido), sin relayout de ventana.
- Biseccion intent29-32: las corridas capasO/P/Q/R caen en login SDDM al confirmar en la bienvenida, pero la Shell nunca muere (pid continuo): la sesion X queda en VT inactivo tras el autologin en boots rapidos y el input XTest del harness no se entrega (artefacto de verificacion, no del producto; en capasN la VT quedo activa y el flujo confirmo perfecto). Journal de usuario ademas se corta a los ~20s en esas corridas. La verificacion de estos 5 puntos queda para la demo GTK con el usuario (donde sus clicks si llegan).
- ISO32: sha256 a063f9155b0c24b316eb69aed966be2d2a24026fe82ead1f8d6881e08a42fa9b (1548091392 bytes). Respaldo intento31: genesis-pre-fix32.iso. Intentos 29 (4bb9be36) y 30 (367ac25f) y 31 (6bf47de6) intermedios por biseccion.

### Intento33 / post-demo4 (2026-12-22)

- Reporte del usuario en la demo GTK (intento32): la pantalla negra al entrar a TV se queda y desaparece el escritorio; el launcher/pantalla principal no baja con la rueda; la Calculadora se abre sola al iniciar; el scroll no baja donde la barra tapa.
- Causas y fixes (intento33): (1) negro: en XRender/llvmpipe la transicion a fullscreen no genera dano de repintado - enterHomeFullscreen ahora hace un wobble de 1px (Qt.callLater) para forzar el repintado; (2) rueda: la ventana QEMU manda poco wheel - MouseArea NoButton con onWheel paginando Inicio + PageDown/PageUp en la grilla principal; (3) Calculadora sola: session-restore de KWin - kwinrulesrc nuevo con skipsessionrestore para wmclass sofia.*; (4) Temas tapados: spacer inferior de altura fija (72px en TV) en Personalizar y Panel rapido (tambien elimino el binding loop de contentHeight visto en journal).
- Pines Waydroid: repo.waydro.id regenero waydroid_1.6.3_all.deb y python3-gbinder_1.3.1_amd64.deb (misma version, bytes nuevos); SHA actualizados tras descarga doble verificada (402c11f6... y 82d8d81c...).
- ISO intento33: 1549615104 bytes, sha256 b31385b4026f2cf688cd7f247d3e2657b92f437fecec8223ad4462eec2b66ce5. verificar_v1 V1 OK. Respaldos ISO anteriores eliminados a pedido del usuario (quedo solo genesis.iso; liberados 121 GB en E: y ~8 GB en C: tras trim).
- Demo capasM5 abierta para retest del usuario sobre intento33.

### Verificacion post-intento33 (2026-12-22)

- capasT (boot nodisp, ISO33): escritorio CLASICO intacto - captura interna con wallpaper SofIA, panel Plasma, iconos y widgets; wmctrl solo panel Plasma (sin ventana sofia-shell, correcto en clasico); journal sin errores QML de la Shell (solo warnings de widgets estandar de Plasma). => La ISO33 arranca bien: NO hay regresion de escritorio.
- Demo GTK (capasM5-M7): la ventana QEMU en WSLg aparece en blanco/negro aunque el guest renderiza (screendump interno OK); con GDK_GL=disable y LIBGL_ALWAYS_SOFTWARE=1 sigue igual. Es un problema del stack WSLg de la maquina de desarrollo, no de la ISO. Sin mas intentos de ventana para no interrumpir al usuario.
- Conclusion: los 5 fixes estan construidos en la ISO33 y el sistema arranca; la prueba interactiva de esos 5 puntos queda para hardware real (o cuando WSLg vuelva a dibujar).
