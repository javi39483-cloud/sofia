#!/bin/sh
# check-secureboot.sh -- read-only Secure Boot / UEFI checker for Genesis.
#
# Target: Linux / WSL guest. POSIX sh. No root required for the
# checks that can run unprivileged; some efivars reads may need root
# and will report UNKNOWN instead of failing when unreadable.
#
# Policy: READ-ONLY. This script never enrolls keys, never toggles
# Secure Boot, never writes to efivars, and makes no network calls.
# UNKNOWN means "this environment cannot tell" (e.g. WSL/container
# without /sys/firmware/efi, or BIOS/CSM boot) -- never a guessed PASS.
#
# Exit status: 0 when the check ran to completion (even if the
# verdict is WARN or UNKNOWN). Non-zero only on script error
# (currently: failure to print, which the shell itself reports;
# there are no other fatal paths by design).

printf '%s\n' "== Genesis check-secureboot (read-only) =="
printf '%s\n' "Host guest kernel: $(uname -s 2>/dev/null) $(uname -r 2>/dev/null)"

# --- 1. UEFI presence -------------------------------------------------
if [ -d /sys/firmware/efi ]; then
    printf '%s\n' "PASS: UEFI firmware interface present (/sys/firmware/efi exists)"
    case "$(uname -s 2>/dev/null)" in
        Linux) ;;
        *) printf '%s\n' "UNKNOWN: non-Linux kernel reported; efivars paths may differ" ;;
    esac
else
    printf '%s\n' "UNKNOWN: /sys/firmware/efi not found -- BIOS/CSM boot, WSL, container, or non-UEFI environment; Secure Boot cannot be assessed from here"
fi

if [ -d /sys/firmware/efi/efivars ]; then
    printf '%s\n' "INFO: efivars mounted/present (/sys/firmware/efi/efivars)"
else
    printf '%s\n' "UNKNOWN: efivars not present (/sys/firmware/efi/efivars missing)"
fi

# --- 2. Secure Boot state ---------------------------------------------
# Preferred: mokutil --sb-state. Fallback: efivars SecureBoot variable
# read via od (4-byte attributes, then 1-byte value: 1=enabled, 0=disabled).
sb_reported=0

if command -v mokutil >/dev/null 2>&1; then
    sb_out=$(mokutil --sb-state 2>&1)
    sb_rc=$?
    printf '%s\n' "INFO: mokutil --sb-state (exit $sb_rc):"
    printf '%s\n' "$sb_out" | while IFS= read -r line; do
        printf '%s\n' "  | $line"
    done
    case "$sb_out" in
        *"SecureBoot enabled"*|*"Secure Boot enabled"*|*"secureboot enabled"*)
            printf '%s\n' "PASS: Secure Boot reported ENABLED by mokutil"
            sb_reported=1
            ;;
        *"SecureBoot disabled"*|*"Secure Boot disabled"*|*"secureboot disabled"*|*"not enabled on this system"*)
            printf '%s\n' "WARN: Secure Boot reported DISABLED by mokutil -- Genesis respects the firmware owner's setting and will not change it"
            sb_reported=1
            ;;
        *"SecureBoot validation is disabled"*|*"validation disabled"*)
            printf '%s\n' "WARN: Secure Boot validation reported disabled by mokutil (rc=$sb_rc) -- treated as DISABLED for reporting; no change attempted"
            sb_reported=1
            ;;
        *)
            printf '%s\n' "UNKNOWN: mokutil ran but output was not recognised as enabled/disabled (raw output above); not guessing"
            sb_reported=1
            ;;
    esac
else
    printf '%s\n' "INFO: mokutil not found; falling back to efivars SecureBoot variable via od"
fi

if [ "$sb_reported" -eq 0 ]; then
    efivar_file="/sys/firmware/efi/efivars/SecureBoot-8BE4DF61-93CA-11D2-AA0D-00E098032B8C"
    if [ -r "$efivar_file" ]; then
        # od -An -t u1 prints decimal bytes; sysfs efivar layout is
        # 4 attribute bytes followed by the 1-byte SecureBoot value.
        efivar_bytes=$(od -An -t u1 -v "$efivar_file" 2>/dev/null)
        efivar_value=""
        _i=0
        for _b in $efivar_bytes; do
            _i=$((_i + 1))
            if [ "$_i" -eq 5 ]; then
                efivar_value="$_b"
                break
            fi
        done
        case "$efivar_value" in
            1)
                printf '%s\n' "PASS: Secure Boot reported ENABLED via efivars SecureBoot variable (od byte 5 = 1)"
                ;;
            0)
                printf '%s\n' "WARN: Secure Boot reported DISABLED via efivars SecureBoot variable (od byte 5 = 0) -- respected as-is, no change attempted"
                ;;
            "")
                printf '%s\n' "UNKNOWN: efivars SecureBoot variable readable but could not be parsed with od; raw bytes: $efivar_bytes"
                ;;
            *)
                printf '%s\n' "UNKNOWN: efivars SecureBoot variable byte 5 was '$efivar_value' (expected 0 or 1); not guessing"
                ;;
        esac
    elif [ -e "$efivar_file" ]; then
        printf '%s\n' "UNKNOWN: efivars SecureBoot variable exists but is not readable (permissions/root); re-run as root or use mokutil"
    else
        printf '%s\n' "UNKNOWN: efivars SecureBoot variable not found and mokutil unavailable -- state cannot be determined in this environment"
    fi
fi

# --- 3. Verification tools: presence only ------------------------------
printf '%s\n' "INFO: shim/kernel signature verification tools (presence only; no verification of any image is run by this checker):"
for tool in sbverify mokutil pesign; do
    tool_path=$(command -v "$tool" 2>/dev/null)
    if [ -n "$tool_path" ]; then
        printf '%s\n' "PASS: tool present: $tool ($tool_path)"
    else
        printf '%s\n' "WARN: tool not found: $tool -- install the owning package (see INTEGRATION.md) to enable manual shim/kernel checks"
    fi
done
printf '%s\n' "INFO: sbverify is provided by sbsigntool; pesign by the pesign package; mokutil by the mokutil package (bookworm names to be re-verified at integration time)."

printf '%s\n' "== end check-secureboot: read-only, no changes made, no auto-disable ever =="
exit 0
