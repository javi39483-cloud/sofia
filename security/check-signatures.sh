#!/bin/sh
# check-signatures.sh -- read-only, fully offline signature sanity checker.
#
# Checks (no network calls at all):
#   (a) Flatpak remotes: `flatpak remote-list --show-details` when
#       flatpak exists; flags the official Flathub URL and whether a
#       GPG fingerprint field is visible in the output.
#   (b) apt: `apt-cache policy` sanity + a note on `signed-by=`
#       usage in local apt source files and the Debian keyring.
#   (c) Optional Authenticode: when osslsigncode exists AND a file
#       path is passed as $1, runs `osslsigncode verify <file>` and
#       reports the tool's honest verdict (verified / unsigned /
#       invalid / inconclusive). It NEVER fixes, re-signs, or strips
#       a signature.
#
# Exit status: 0 when the checks ran to completion (even when a
# verdict is WARN/UNKNOWN). Non-zero only on script error.

printf '%s\n' "== Genesis check-signatures (read-only, offline) =="

# --- (a) Flatpak remotes ----------------------------------------------
printf '%s\n' "-- (a) Flatpak remotes --"
if command -v flatpak >/dev/null 2>&1; then
    printf '%s\n' "INFO: flatpak found at $(command -v flatpak)"
    flatpak_out=$(flatpak remote-list --show-details 2>&1)
    flatpak_rc=$?
    if [ "$flatpak_rc" -ne 0 ]; then
        printf '%s\n' "WARN: 'flatpak remote-list --show-details' exited $flatpak_rc:"
        printf '%s\n' "$flatpak_out"
    else
        printf '%s\n' "INFO: flatpak remote-list --show-details output:"
        printf '%s\n' "$flatpak_out" | while IFS= read -r line; do
            printf '%s\n' "  | $line"
        done
        case "$flatpak_out" in
            *"https://dl.flathub.org/repo/flathub.flatpakrepo"*|*"dl.flathub.org/repo/flathub.flatpakrepo"*)
                printf '%s\n' "PASS: official Flathub remote URL present (https://dl.flathub.org/repo/flathub.flatpakrepo)"
                ;;
            *"flathub"*|*"Flathub"*)
                printf '%s\n' "WARN: a remote named like Flathub is present but the official dl.flathub.org URL was not found verbatim in the listing -- inspect the URL above before trusting it"
                ;;
            *)
                printf '%s\n' "WARN: official Flathub remote not found in local listing -- Genesis default is the official Flathub URL with Flatpak's pinned GPG key (see INTEGRATION.md)"
                ;;
        esac
        case "$flatpak_out" in
            *fingerprint*|*Fingerprint*|*GPG*|*gpg*|*Key:*)
                printf '%s\n' "INFO: a GPG/fingerprint field is visible in the remote listing above (presence only; the fingerprint itself is printed verbatim for the user to compare)"
                ;;
            *)
                printf '%s\n' "UNKNOWN: no GPG fingerprint field visible in 'remote-list --show-details' output on this Flatpak version -- this alone does not mean the remote is unverified; Flatpak still verifies against the key pinned at remote-add time"
                ;;
        esac
    fi
else
    printf '%s\n' "WARN: flatpak not found -- cannot list remotes; install flatpak and add the official Flathub remote at build time (see INTEGRATION.md), not from the live session"
fi

# --- (b) apt sanity + signed-by note -----------------------------------
printf '%s\n' "-- (b) apt (local metadata only, no network) --"
if command -v apt-cache >/dev/null 2>&1; then
    apt_policy_out=$(apt-cache policy 2>&1)
    apt_policy_rc=$?
    if [ "$apt_policy_rc" -eq 0 ]; then
        printf '%s\n' "PASS: apt-cache policy ran successfully (exit 0)"
    else
        printf '%s\n' "WARN: apt-cache policy exited $apt_policy_rc -- apt metadata may be inconsistent"
    fi
    printf '%s\n' "INFO: apt-cache policy output:"
    printf '%s\n' "$apt_policy_out" | while IFS= read -r line; do
        printf '%s\n' "  | $line"
    done
else
    printf '%s\n' "WARN: apt-cache not found -- cannot perform the apt sanity check"
    apt_policy_out=""
fi

printf '%s\n' "INFO: signed-by check (read-only grep of local apt source files):"
signedby_found=""
for apt_src in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
    [ -e "$apt_src" ] || continue
    if grep -q 'signed-by' "$apt_src" 2>/dev/null; then
        signedby_found="$signedby_found $apt_src"
        printf '%s\n' "INFO: signed-by= present in $apt_src:"
        grep 'signed-by' "$apt_src" 2>/dev/null | while IFS= read -r line; do
            printf '%s\n' "  | $line"
        done
    fi
done
if [ -n "$signedby_found" ]; then
    printf '%s\n' "PASS: signed-by= pinning found in:$signedby_found"
else
    printf '%s\n' "INFO: no signed-by= found in local apt source files -- this is normal for stock Debian, which verifies Release files against the distro keyring; Genesis's own repo MUST use signed-by= with genesis-archive-keyring.gpg (see INTEGRATION.md)"
fi
if [ -e /usr/share/keyrings/debian-archive-keyring.gpg ]; then
    printf '%s\n' "INFO: Debian archive keyring present (/usr/share/keyrings/debian-archive-keyring.gpg)"
else
    printf '%s\n' "UNKNOWN: /usr/share/keyrings/debian-archive-keyring.gpg not found (may live under /etc/apt/trusted.gpg.d/ or be provided differently on this derivative)"
fi

# --- (c) Optional Authenticode verification ----------------------------
printf '%s\n' "-- (c) Authenticode (optional, osslsigncode) --"
if [ "$#" -ge 1 ] && [ -n "$1" ]; then
    target_file="$1"
    if [ "$#" -gt 1 ]; then
        printf '%s\n' "INFO: extra arguments ignored; checking only $target_file"
    fi
    if [ ! -f "$target_file" ]; then
        printf '%s\n' "WARN: target file not found: $target_file -- this is a missing-file result, NOT a verification verdict"
    elif command -v osslsigncode >/dev/null 2>&1; then
        printf '%s\n' "INFO: running: osslsigncode verify $target_file"
        osslsigncode_out=$(osslsigncode verify "$target_file" 2>&1)
        osslsigncode_rc=$?
        printf '%s\n' "INFO: osslsigncode output (exit $osslsigncode_rc):"
        printf '%s\n' "$osslsigncode_out" | while IFS= read -r line; do
            printf '%s\n' "  | $line"
        done
        case "$osslsigncode_out" in
            *"not signed"*|*"Not signed"*|*"no signature"*|*"No signature"*|*"unsigned"*)
                printf '%s\n' "WARN: osslsigncode reports the file is UNSIGNED -- reported as-is; Genesis never re-signs (‘fixes’) third-party binaries"
                ;;
            *"Verification failed"*|*"verification failed"*|*"Invalid"*|*"invalid"*)
                if [ "$osslsigncode_rc" -ne 0 ]; then
                    printf '%s\n' "WARN: osslsigncode reports the signature is INVALID/FAILED (exit $osslsigncode_rc) -- reported as-is; no repair attempted"
                else
                    printf '%s\n' "UNKNOWN: osslsigncode output mentions invalid/failure but exit code was 0 -- inconclusive, read the raw output above; not upgraded to verified"
                fi
                ;;
            *)
                if [ "$osslsigncode_rc" -eq 0 ]; then
                    case "$osslsigncode_out" in
                        *erified*|*uccess*)
                            printf '%s\n' "PASS: osslsigncode reports the signature VERIFIED (exit 0) -- verification only; the binary is still run as-is by Wine, never modified"
                            ;;
                        *)
                            printf '%s\n' "UNKNOWN: osslsigncode exited 0 but its output did not clearly say verified/success -- inconclusive from this wrapper; read the raw output above, not upgraded to verified"
                            ;;
                    esac
                else
                    printf '%s\n' "WARN: osslsigncode exited $osslsigncode_rc without a clear unsigned/invalid marker -- treat as NOT verified and read the raw output above"
                fi
                ;;
        esac
    else
        printf '%s\n' "WARN: osslsigncode not found -- cannot verify $target_file; absence of the tool is NOT evidence the file is unsigned"
    fi
else
    printf '%s\n' "INFO: no .exe/.msi path supplied as \$1 -- skipping Authenticode check. Usage: check-signatures.sh /path/to/file.exe"
fi

printf '%s\n' "== end check-signatures: read-only, offline, no signature ever ‘fixed’ =="
exit 0
