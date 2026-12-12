# Genesis v1 — Legitimate security layer (policy & threat model)

Status: **standalone artefacts, not yet wired into the ISO build.**
Integration steps for the orchestrator are in `INTEGRATION.md` in this
directory. Nothing in this directory touches `E:\genesis\build\` yet.

Source of truth for the policy: approved spec
`docs/specs/2026-12-08-genesis-design.md` §4.1
("Seguridades Google/Microsoft (requisito 2026-12-09, implementación
legítima)"). If this README and the spec ever disagree, the spec wins
and this file must be fixed.

## Hard policy (non-negotiable)

Genesis obtains trust the legitimate way — real signatures, real
services, real user credentials — or it reports honestly that it
cannot. It never manufactures a trust verdict belonging to a third
party.

- **No falsification/spoofing, ever.** Never fake a Play Integrity
  verdict, a Play Protect device status, an Authenticode signature,
  a TPM/Secure Boot attestation, or a Microsoft/Google account token.
- **No bypassing signature verification.** No disabling Secure Boot
  by default, no modified GApps, no spoof modules, no
  cracked/patched binaries, no re-signing third-party binaries with
  a Genesis key to make them look publisher-signed.
- **Legitimate mechanisms only:**
  - real Google services inside Waydroid **when the user provides
    GApps lawfully**;
  - real Authenticode *verification* of Windows binaries run under
    Wine (verification, not modification);
  - WebAuthn/passkeys via a real browser and a real security
    key/platform authenticator;
  - Debian/Genesis signed packages (`apt` + signed Genesis repo);
  - Flatpak's official Flathub remote with its pinned GPG key.

## What Genesis guarantees

1. **Signed updates.** Genesis packages are served from a signed apt
   repository. The Genesis public archive keyring
   (`genesis-archive-keyring.gpg`) is published so anyone can verify
   `Release`/`InRelease` signatures. The corresponding **private key
   is never in this repo, never in the ISO, and never on a networked
   build machine** (see the offline key ceremony in `INTEGRATION.md`).
2. **Secure Boot respect.** Genesis boots via the Debian-signed
   shim/kernel chain when Secure Boot is enabled. Checkers *report*
   the state; nothing auto-disables or auto-modifies firmware
   settings. `check-secureboot.sh` (guest) and `check-host.ps1`
   (Windows host) are read-only.
3. **Verified Flatpak remote.** The default remote is the official
   Flathub (`https://dl.flathub.org/repo/flathub.flatpakrepo`) added
   with Flatpak's own pinned GPG key verification — not a mirror
   re-signed by Genesis, and not a remote added silently at runtime
   in the live session.
4. **Real WebAuthn/passkeys.** Passkey ceremonies run in the real
   browser against the real authenticator (platform or roaming
   security key via `libfido2`/CTAP). Genesis adds no passkey
   proxy, no credential sync of its own, and no software
   authenticator impersonating hardware.
5. **Honest integrity reporting.** Checkers print `PASS` / `WARN` /
   `UNKNOWN` with the raw evidence next to the verdict. `UNKNOWN`
   means "this environment cannot tell" (e.g. WSL has no
   `/sys/firmware/efi`), never a guessed `PASS`. An unsigned Windows
   binary is reported unsigned; it is never "fixed" by re-signing.

## Explicit non-goals (each excluded for a concrete reason)

| Non-goal | Why it is excluded |
|---|---|
| Fake/spoof Play Integrity or Play Protect verdicts | That is falsifying Google's attestation about a device Genesis does not control; verdicts must come from the real Play services stack evaluating the real environment. |
| Ship modified/patched GApps or "spoof" modules | Breaks Google's licensing/trust chain and hides the device's true state from apps that rely on it. Users who lawfully provide GApps get the unmodified stack. |
| Forge/borrow Microsoft or Google account tokens/OAuth sessions | Tokens are the user's credentials; fabricating or transplanting them is account impersonation, even "for convenience". Sessions are created by the user in the real browser/Waydroid. |
| Re-sign, strip, or patch Authenticode signatures to make binaries pass | That destroys the publisher's attestation. Genesis verifies (`osslsigncode verify`) and Wine runs binaries as-is; an invalid signature is reported, not repaired. |
| Bypass or auto-disable Secure Boot / TPM checks | Secure Boot is the firmware owner's policy decision. Genesis respects it (signed shim/kernel) and reports state; the user changes firmware settings themselves if they choose to. |
| Ship cracked/patched Windows binaries in Wine prefixes | Illicit redistribution and broken provenance; Wine/Proton run the user's own binaries as provided. |
| Software passkey authenticator impersonating a security key | WebAuthn's security model depends on authenticator attestation; a fake authenticator would be a credential forgery primitive. |
| Commit the Genesis repo signing private key to git/the ISO | A committed private key is a public key: anyone could sign malicious "Genesis updates". Public keyring is published; private key lives only in the offline ceremony. |

## Requirement → mechanism table

| Requirement (spec §4.1) | Legitimate mechanism in Genesis | What Genesis deliberately does **not** do |
|---|---|---|
| Google Play Integrity / Play Protect evaluation | Real Google services inside Waydroid ("Espacio Android Genesis") when the **user** lawfully supplies GApps; Play services evaluate the real environment and issue whatever verdict they issue. Genesis UI shows status honestly, including "cannot evaluate outside Waydroid". | No spoofed device profile, no patched Play services, no faked verdict, no hiding of unlocked/unknown state. |
| Microsoft Authenticode / SmartScreen concepts | `osslsigncode verify` for offline, read-only verification of `.exe`/`.msi` files the user points at; Wine/Proton execute binaries **as-is** under the user's session. Equivalent web services (Microsoft 365, OneDrive) via browser/PWA with the user's real sign-in. | No re-signing with a Genesis key, no signature stripping, no "click-through" that upgrades an invalid signature to trusted. |
| Secure Boot (UEFI) | Boot through Debian-signed shim + kernel; `check-secureboot.sh` reports UEFI presence, Secure Boot state (`mokutil --sb-state`, else efivars via `od`, else `UNKNOWN`), and presence of verification tools (`sbverify`, `mokutil`, `pesign`). `check-host.ps1` reports the same on the Windows host. | Never auto-disable Secure Boot, never enroll custom MOK keys silently, never report `PASS` from an environment that cannot actually read the firmware state. |
| Passkeys / WebAuthn | Real browser (Firefox/Chromium) WebAuthn + CTAP2 via `libfido2` and platform/roaming authenticators; Firefox policy defaults documented in `INTEGRATION.md` (`distribution/policies.json`). | No Genesis passkey proxy/sync, no software impersonation of hardware authenticators, no credential export. |
| Genesis own updates/packages | Signed apt repo: `Release`/`InRelease` signed with the Genesis archive key; `genesis-archive-keyring.gpg` published in the repo root; clients verify with `signed-by=` pointing at that keyring. Debian packages keep the Debian archive signatures. | Private key never in repo/ISO/CI secrets on a networked machine; unsigned packages are rejected by apt, not force-installed silently. |
| Linux apps (v1 main path) | `.deb` from the signed Genesis/Debian repos + Flatpak from the official Flathub remote with its pinned GPG key; unknown-source installs shown with a warning (spec §4.1 "Seguridad"). Flatpak sandbox / Waydroid permissions per app. | No Genesis re-signing of Flathub apps under a Genesis key; no default third-party remote added without its signature story documented. |

## Threat model (short)

**Assets.** (1) The user's Windows installation and data (Genesis
must not modify it). (2) The user's Google/Microsoft/passkey
credentials. (3) The integrity of Genesis updates distributed to
other users. (4) The host firmware trust state (Secure Boot/TPM).

**Adversaries considered.** Malicious or tampered packages/binaries
from untrusted sources; a compromised mirror serving modified
Genesis packages; an attacker who obtains a *draft/committed*
Genesis signing key if we were careless; prompt/UI confusion that
tricks the user into trusting an unsigned binary.

**Out of scope (by policy).** Defeating Google/Microsoft/Apple
attestation, running kernel-driver/anti-cheat Windows software on
Linux, executing iOS `.ipa`s. These are refused, not "pending"
(see non-goals table).

**Trust boundaries.** Firmware (Secure Boot) → shim/kernel →
Genesis session → Waydroid/Wine sandboxes → network services.
Each boundary is crossed with the third party's own mechanism
(signed chain, real Play services, real Authenticode verify, real
WebAuthn), never with a Genesis-forged token.

**Failure posture.** When verification cannot run (tool missing,
firmware unreadable from WSL, no file argument), the honest word
is `UNKNOWN`/`WARN` with the reason — the checkers exit `0` when
the *check itself* ran successfully, so scripts can distinguish
"check ran, answer unknown" from "checker broke" (non-zero).

## Artefacts in this directory

| File | Purpose |
|---|---|
| `README.md` | This policy & threat model. |
| `check-secureboot.sh` | Read-only POSIX `sh` checker for the Linux/WSL guest: UEFI presence, Secure Boot state, verification-tool presence. |
| `check-signatures.sh` | Read-only, fully offline checker: Flatpak remotes, apt sanity + `signed-by`, optional `osslsigncode verify` of one user-supplied `.exe`/`.msi`. |
| `check-host.ps1` | Read-only PowerShell checker for the Windows host: Secure Boot, TPM, BitLocker note. |
| `INTEGRATION.md` | Exact next steps for the orchestrator to wire this into the build **after** the current build-defaults round finishes. |

## Verification of these artefacts (2026-12-09, this machine)

- `sh -n` on both `.sh` files inside WSL Debian — see the
  implementer report for exact output.
- `check-secureboot.sh` and `check-signatures.sh` run inside WSL
  Debian (root) — WSL has no `/sys/firmware/efi`, so `UNKNOWN`
  there is the *correct* honest answer, not a bug.
- `check-host.ps1` parsed and run on the Windows host (read-only).
