<#
.SYNOPSIS
    check-host.ps1 -- read-only Windows-host security summary for Genesis.

.DESCRIPTION
    Reports, without making any change:
      * Secure Boot state via Confirm-SecureBootUEFI (when available)
      * TPM presence/readiness via Get-Tpm (when available)
      * A BitLocker status note via Get-BitLockerVolume (when
        available; this cmdlet may require elevation and will be
        reported as UNKNOWN/WARN instead of failing the script)

    Policy: READ-ONLY. No admin changes, no firmware/TPM/BitLocker
    mutation, no network calls. Missing cmdlets produce UNKNOWN
    lines, never script errors. UNKNOWN means "this host/session
    cannot tell", never a guessed PASS.

    Safe to run unprivileged; safe to run repeatedly.
#>
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'

Write-Output "== Genesis check-host (read-only, Windows host) =="
Write-Output ("Computer: {0}" -f $env:COMPUTERNAME)
Write-Output ("PowerShell version: {0}" -f $PSVersionTable.PSVersion)
Write-Output ("User: {0}" -f [System.Security.Principal.WindowsIdentity]::GetCurrent().Name)

# --- Secure Boot -------------------------------------------------------
Write-Output "-- Secure Boot --"
try {
    $sbCmd = Get-Command Confirm-SecureBootUEFI -ErrorAction SilentlyContinue
    if ($null -ne $sbCmd) {
        $sb = Confirm-SecureBootUEFI -ErrorAction Stop
        if ($sb -eq $true) {
            Write-Output "PASS: Secure Boot is enabled (Confirm-SecureBootUEFI returned True)"
        }
        elseif ($sb -eq $false) {
            Write-Output "WARN: Secure Boot is disabled (Confirm-SecureBootUEFI returned False) -- Genesis respects the firmware owner's setting and will not auto-change it"
        }
        else {
            Write-Output ("UNKNOWN: Confirm-SecureBootUEFI returned an unexpected value: {0}" -f $sb)
        }
    }
    else {
        Write-Output "UNKNOWN: Confirm-SecureBootUEFI cmdlet not available on this host/session -- Secure Boot state not determined (no guess made)"
    }
}
catch {
    Write-Output ("UNKNOWN/WARN: Confirm-SecureBootUEFI failed: {0} -- often needs UEFI firmware (not legacy BIOS/CSM) and may behave differently unprivileged; no change attempted" -f $_.Exception.Message)
}

# --- TPM ---------------------------------------------------------------
Write-Output "-- TPM --"
try {
    $tpmCmd = Get-Command Get-Tpm -ErrorAction SilentlyContinue
    if ($null -ne $tpmCmd) {
        $tpm = Get-Tpm -ErrorAction Stop
        if ($null -eq $tpm) {
            Write-Output "UNKNOWN: Get-Tpm returned no object -- TPM presence not determined"
        }
        else {
            # Property names differ across Windows versions
            # (TpmPresent/Present, TpmReady/Ready, ...). Probe both.
            $present = $null
            if ($null -ne $tpm.PSObject.Properties['TpmPresent']) { $present = $tpm.TpmPresent }
            elseif ($null -ne $tpm.PSObject.Properties['Present']) { $present = $tpm.Present }

            $ready = $null
            if ($null -ne $tpm.PSObject.Properties['TpmReady']) { $ready = $tpm.TpmReady }
            elseif ($null -ne $tpm.PSObject.Properties['Ready']) { $ready = $tpm.Ready }

            $enabled = $null
            if ($null -ne $tpm.PSObject.Properties['TpmEnabled']) { $enabled = $tpm.TpmEnabled }
            elseif ($null -ne $tpm.PSObject.Properties['Enabled']) { $enabled = $tpm.Enabled }

            if ($present -eq $true -and $ready -eq $true) {
                Write-Output "PASS: TPM present and ready (Present=$present, Ready=$ready, Enabled=$enabled)"
            }
            elseif ($present -eq $false) {
                Write-Output "WARN: TPM not present on this host (Present=$present, Ready=$ready, Enabled=$enabled) -- reported only; Genesis makes no TPM/attestation claim from this"
            }
            elseif ($null -eq $present -and $null -eq $ready -and $null -eq $enabled) {
                Write-Output "UNKNOWN: Get-Tpm returned no Present/Ready/Enabled values in this session (often requires elevation or a TPM the OS has not initialised) -- TPM state not determined, no guess made"
            }
            else {
                Write-Output ("INFO: TPM Present={0} Ready={1} Enabled={2} -- relayed verbatim from Get-Tpm; Genesis never fakes TPM/Secure Boot attestation" -f $present, $ready, $enabled)
            }
            foreach ($prop in @('ManufacturerIdTxt', 'ManufacturerVersion', 'SpecVersion')) {
                if ($null -ne $tpm.PSObject.Properties[$prop] -and $null -ne $tpm.$prop) {
                    Write-Output ("INFO: TPM {0}: {1}" -f $prop, $tpm.$prop)
                }
            }
        }
    }
    else {
        Write-Output "UNKNOWN: Get-Tpm cmdlet not available on this host/session -- TPM presence not determined (no guess made)"
    }
}
catch {
    Write-Output ("UNKNOWN/WARN: Get-Tpm failed: {0} -- no change attempted" -f $_.Exception.Message)
}

# --- BitLocker note ----------------------------------------------------
Write-Output "-- BitLocker (note only) --"
try {
    $blCmd = Get-Command Get-BitLockerVolume -ErrorAction SilentlyContinue
    if ($null -ne $blCmd) {
        $volumes = @(Get-BitLockerVolume -ErrorAction Stop)
        if ($volumes.Count -eq 0) {
            Write-Output "UNKNOWN: Get-BitLockerVolume returned no volumes -- BitLocker status not determined in this session"
        }
        else {
            foreach ($v in $volumes) {
                Write-Output ("INFO: Volume {0} ProtectionStatus={1} VolumeStatus={2}" -f $v.MountPoint, $v.ProtectionStatus, $v.VolumeStatus)
            }
            Write-Output "NOTE: Genesis live USB does not modify Windows, its BitLocker state, or the internal disk; this is a report only."
        }
    }
    else {
        Write-Output "INFO/UNKNOWN: Get-BitLockerVolume cmdlet not available -- BitLocker status not checked. NOTE: Genesis live USB does not modify Windows BitLocker or the internal disk."
    }
}
catch {
    Write-Output ("UNKNOWN/WARN: Get-BitLockerVolume failed: {0} -- often requires elevation; BitLocker status not determined, and no change was attempted (Genesis never touches Windows BitLocker)" -f $_.Exception.Message)
}

Write-Output "== end check-host: read-only summary, no admin changes made =="
