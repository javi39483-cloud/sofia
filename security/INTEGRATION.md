# Genesis v1 — Security layer integration steps (for the orchestrator)

Status: **NOT integrated yet, by design.** These artefacts live only
in `E:\genesis\security\`. Do not wire them into `build/` until the
current build-defaults round (owned by the build implementer) has
finished and the orchestrator sequences the merge. This unit did
not touch `build/`, did not run QEMU, did not rebuild the ISO, and
did not install anything on the host.

Policy (spec §4.1, `README.md` in this directory) is non-negotiable
during integration: no spoofing/bypass code is to be added as a
"shortcut" while wiring these pieces in.

## 0. Pre-flight (re-verify these artefacts before integrating)

```sh
# inside WSL Debian (root), from the mounted/copied security dir:
sh -n check-secureboot.sh && echo "check-secureboot.sh: syntax OK"
sh -n check-signatures.sh && echo "check-signatures.sh: syntax OK"
sh check-secureboot.sh
sh check-signatures.sh
```

```powershell
# Windows host, read-only:
powershell -NoProfile -ExecutionPolicy Bypass -File E:\genesis\security\check-host.ps1
```

Expected in WSL: Secure Boot = `UNKNOWN` (WSL has no
`/sys/firmware/efi`) is the correct honest result, not a failure.
Expected on the Windows host: a plain-text summary with no error
terminating the script even if cmdlets are missing.

## 1. Packages to add to the image (bookworm — verify names first)

Add the following **to the live-build chroot package list**
(orchestrator to edit the house list used by the build tree, e.g.
`config/package-lists/genesis.list.chroot` — naming per the current
build tree; do not blindly create a second list):

| Debian package | Provides | Used by |
|---|---|---|
| `mokutil` | `mokutil` (`--sb-state`, MOK management) | `check-secureboot.sh` preferred Secure Boot probe |
| `sbsigntool` | `sbverify`, `sbattach`, `sbsign` | shim/kernel signature tooling presence check |
| `osslsigncode` | `osslsigncode verify` | `check-signatures.sh` Authenticode verification (offline, read-only) |
| `libfido2-1` | `libfido2` (CTAP2/FIDO2 client library) | real WebAuthn/passkeys via browser + security keys |
| `pesign` | `pesign` | optional EFI signature database tooling (`check-secureboot.sh` presence probe) |
| `flatpak` | `flatpak` | Flathub remote (step 2); likely already present via Discover — confirm, do not duplicate |

### Package-name verification — important caveat

- On 2026-12-09 this unit ran (read-only, no install)
  `apt-cache policy mokutil sbsigntool osslsigncode libfido2-1 pesign flatpak`
  inside the host's WSL Debian. **That WSL is Debian 13
  (`trixie`), not the bookworm (Debian 12) used for the Genesis
  build** (see `build/SESSION.md`). All six names resolved there
  (candidates: mokutil 0.7.2-1, sbsigntool 0.9.4-3.2+deb13u1,
  osslsigncode 2.9-2, libfido2-1 1.15.0-1+b1, pesign 116-8.1,
  flatpak 1.16.6-1~deb13u4 — trixie versions, **do not pin these**).
- Therefore: **before editing the bookworm package list, re-run
  inside the bookworm build environment/chroot**:

  ```sh
  apt-cache policy mokutil sbsigntool osslsigncode libfido2-1 pesign flatpak
  ```

  and confirm each has a bookworm candidate. If a name does not
  resolve in bookworm, mark it "verify name" in the build notes and
  find the bookworm equivalent — do not copy the trixie version
  numbers above into any pin. (Expected: all names exist in
  bookworm; this is a verification gate, not an assumption.)

## 2. Flatpak official remote — inside a chroot hook, NOT the live session

Add the official Flathub remote **at build time**, system-wide, so
it persists identically for every boot and never depends on the
live session having network or on a user-profile mutation:

Orchestrator to place a live-build chroot hook (house naming in the
build tree; e.g. `config/hooks/normal/0990-genesis-flathub.hook.chroot`)
containing equivalent to:

```sh
#!/bin/sh
# Genesis: official Flathub remote, system-wide, pinned by Flatpak's
# own GPG trust at add time. NO third-party/mirror remote, NO
# Genesis re-signing of Flathub apps.
set -e
if command -v flatpak >/dev/null 2>&1; then
    flatpak remote-add --system --if-not-exist flathub \
        https://dl.flathub.org/repo/flathub.flatpakrepo
fi
```

Rules:

- Run it **in the chroot hook during the build only**. Do NOT run
  `flatpak remote-add` from the live session, autostart, or a
  first-boot wizard as the mechanism of record (a live-session add
  would not be in the image for a fresh USB and would silently
  trust whatever network is present at first boot).
- `--if-not-exist` makes rebuilds idempotent.
- After building, verify in the image (chroot or booted system):
  `flatpak remote-list --show-details` shows `flathub` with the
  `dl.flathub.org` URL, and `check-signatures.sh` reports it PASS.

## 3. Firefox WebAuthn policy defaults

Firefox path to confirm **in the built image** (Debian ships
Firefox ESR; the directory differs between `firefox` and
`firefox-esr` packaging):

```sh
ls -d /usr/lib/firefox*/distribution 2>/dev/null
# expected one of:
#   /usr/lib/firefox/distribution/policies.json
#   /usr/lib/firefox-esr/distribution/policies.json
```

Orchestrator to install the policy file at the confirmed path
(via `config/includes.chroot/<path>/policies.json` in the build
tree), with content in this spirit — **validate preference names
against the installed Firefox ESR version before shipping**, and
never include a policy that disables WebAuthn:

```json
{
  "policies": {
    "Preferences": {
      "security.webauth.webauthn": { "Value": true, "Status": "default" },
      "security.webauth.u2f": { "Value": true, "Status": "default" }
    },
    "DisableTelemetry": true
  }
}
```

Notes for the orchestrator:

- Current Firefox enables WebAuthn/passkeys by default; the point
  of the snippet is to *pin the legitimate default* against
  accidental drift and to document that Genesis uses the browser's
  real WebAuthn + CTAP2 (via `libfido2-1`, step 1) with the user's
  real platform/roaming authenticator.
- If the installed ESR has renamed/removed a preference above,
  drop that entry rather than inventing a replacement — and note
  the change in the build notes. Do not disable the password
  manager or add credential-sync policies in this unit.
- Waydroid/Google sign-in is separate: no Firefox policy can or
  should lend a Play Integrity verdict to the host.

## 4. Signed Genesis apt repo — skeleton layout (public artefacts only)

Publish/host layout (a hosting/static-directory decision for the
orchestrator; this unit creates **no repo and no key**):

```
repo/
  genesis-archive-keyring.gpg          # PUBLIC keyring only -- safe to publish/commit
  README.md                            # fingerprint + how to verify (fill at ceremony)
  dists/
    bookworm/
      Release                          # signed metadata
      InRelease                        # inline-signed Release
      Release.gpg
      main/
        binary-amd64/
          Packages
          Packages.gz
          Release
  pool/
    main/
      <initial-letter or component>/
        <package>_<version>_amd64.deb  # Genesis-built .debs only
```

Client side (in the image, via the build tree — orchestrator's
edit, not this unit):

```
# /etc/apt/sources.list.d/genesis.list  (or a .sources stanza)
deb [signed-by=/usr/share/keyrings/genesis-archive-keyring.gpg] <GENESIS_REPO_URL> bookworm main
```

with `genesis-archive-keyring.gpg` installed to
`/usr/share/keyrings/` from the published public keyring.
Clients then get apt's normal behaviour: packages whose `Release`
chain does not verify against that keyring are rejected, not
force-installed.

### Private key: offline generation ceremony (documented, never automated here)

1. On a **dedicated offline (air-gapped) machine**, generate a
   dedicated signing key/subkey for the Genesis archive
   (signing-only subkey preferred; set an expiry; passphrase
   protected). Example shape only — the ceremony operator follows
   current Debian repository-signing guidance for exact commands:

   ```sh
   # OFFLINE MACHINE ONLY. Never on the build host, never in CI,
   # never in git. Private material stays on this machine / offline backup.
   gpg --quick-generate-key "Genesis Archive Signing <archive@genesis.invalid>" ed25519 sign never
   # then add/rotate subkeys per current Debian guidance as needed
   ```

2. Export **only the public keyring**
   (`gpg --export > genesis-archive-keyring.gpg`), record its
   fingerprint in `repo/README.md` and in `security/README.md`
   (update the "signed updates" guarantee with the real
   fingerprint at that time), and publish/commit **only that**.
3. Keep the private half: offline encrypted backup (at least two
   copies, at least one off-site), a revocation certificate
   generated at ceremony time and stored offline, and an access
   log. Signing happens only by carrying the `dists/bookworm/Release`
   metadata (or the repo tree) to the offline machine — or an
   equivalent documented air-gap procedure — never by bringing the
   private key onto a networked builder.
4. **The private key itself must never be committed, copied into
   the ISO, uploaded to the repo host, or stored in CI secrets on a
   networked machine.** A committed private key is a public key.

This unit deliberately generated no key and no signed `Release`:
doing so without the offline ceremony would create exactly the
exposure the policy forbids.

## 5. Optional: ship the checkers in the image

Tiny and read-only; shipping them makes the honest-reporting
promises user-visible. Orchestrator's choice, e.g. via
`config/includes.chroot/usr/local/bin/` in the build tree:

- `check-secureboot.sh` → `/usr/local/bin/genesis-check-secureboot`
- `check-signatures.sh` → `/usr/local/bin/genesis-check-signatures`
- `check-host.ps1` stays a host-side file (copy to the Windows
  USB-creator area only if the orchestrator wants it there; it is
  not a guest artefact).

Ensure `+x` on the `.sh` files in the image and re-run step 0
inside the built system.

## 6. Verification gate after integration (orchestrator)

1. Re-run step 0 in the built image/chroot (not just WSL trixie).
2. `flatpak remote-list --show-details` shows official Flathub.
3. `apt-cache policy` includes the Genesis repo **only if** the
   signed repo (step 4) is actually hosted; until then the image
   must not point apt at a placeholder URL.
4. Boot the ISO once under the orchestrator's normal QEMU/hardware
   routine and paste `genesis-check-secureboot` output into the
   build notes — on real UEFI hardware it should be able to report
   a definite Secure Boot state (unlike WSL's `UNKNOWN`).
5. Confirm no diff touches Windows-partition handling: this layer
   is report/verify only on the host side (`check-host.ps1`).

## Rollback

Remove the step-1 package lines, delete the step-2 chroot hook,
remove the step-3 `policies.json`, and (step 4) remove the apt
source + keyring from the image. The security/ artefacts themselves
are inert files until wired in. No firmware, TPM, BitLocker, or
Windows state is ever mutated by any step above, so no rollback
action exists for the host.

## Explicitly refused during integration (policy)

- Any "make Play Integrity pass" patch, GApps modification, or
  device-profile spoof for Waydroid.
- Re-signing Windows binaries, disabling Secure Boot in the image
  or installer, enrolling MOK keys silently.
- Committing/generating the Genesis signing private key in the
  build tree, CI, or this repo.
- Adding a non-Flathub default Flatpak remote without a documented
  signature/trust story equivalent to Flathub's pinned key.
