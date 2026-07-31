⚠️🚨 This is entirely vibe code slop, but it was useful so I wanted to share 🥀 🚨⚠️
# Framework Laptop 13 Fingerprint Sudo (Linux)

Enrol the Goodix fingerprint sensor and use it to authenticate `sudo`.

Stock packages only — `fwupd`, `fprintd`, `libpam-fprintd`, `pam-auth-update`. No hand-edited PAM files.

## Prerequisites

- Framework Laptop 13 with the fingerprint reader (Goodix `27c6:609c`)
- Debian/Ubuntu-family distro (built and run on Pop!_OS 24.04, `libfprint` 1.94.7)
- sudo rights

## Setup

```bash
chmod +x setup-fingerprint.sh
./setup-fingerprint.sh --status   # read-only, shows what is already done
./setup-fingerprint.sh
```

The script will:
1. Flash the sensor firmware from LVFS if an update is pending (asks first)
2. Install `fprintd` and `libpam-fprintd`
3. Enrol a finger (default `right-index-finger`)
4. Enable the `fprintd` PAM profile with `pam-auth-update`
5. Verify the enrolled print matches

Every step checks its own state first and skips if already done, so re-running is safe.

Firmware comes before enrolment on purpose. This is a match-on-chip sensor: flashing it wipes stored prints.

## Options

| Flag | Effect |
|------|--------|
| `--status` | Print current state and exit. No changes, no sudo. |
| `--finger NAME` | Enrol a specific finger, e.g. `--finger left-thumb`. Run once per finger. |
| `--skip-firmware` | Leave the sensor firmware alone. |
| `--yes` | Skip the confirmation prompt before flashing firmware. |
| `--rollback` | Disable the PAM profile. Enrolled prints are kept. |

## Verify

```bash
sudo -k && sudo -v
```

Expect `Place your finger on the fingerprint reader`. A password still works as fallback — press Enter to skip the print and type it instead.

```bash
fprintd-list "$USER"      # which fingers are enrolled
fprintd-verify            # match test without invoking sudo
```

## Scope

The profile is written to `/etc/pam.d/common-auth`, which is included by `sudo`, polkit and the greeter, so all three accept a fingerprint.

It does not cover:

- LUKS disk unlock — runs before userspace, no fprintd
- SSH — no reader on the remote end

## Troubleshooting

**Enrolment fails repeatedly:**
Clean the sensor and press-lift rather than swiping. Firmware older than `01000334` on the AMD 7040 board enrols unreliably; check with `fwupdmgr get-devices | grep -A3 Fingerprint`.

**`sudo` never asks for a finger:**
Confirm the module is active, then confirm a print exists for your user.

```bash
grep pam_fprintd /etc/pam.d/common-auth
fprintd-list "$USER"
```

**Prints disappeared after a firmware flash:**
Expected. The sensor stores templates itself and the flash clears them. Re-run `./setup-fingerprint.sh --skip-firmware`.

**Sensor missing from `lsusb`:**
Check it is enabled in BIOS. The script aborts early if `27c6:609c` is absent.

**Undo everything:**

```bash
./setup-fingerprint.sh --rollback   # password-only auth
fprintd-delete "$USER"              # also wipe enrolled prints
```

Backups of `/etc/pam.d/common-auth` are written as `common-auth.bak.<timestamp>` before any change.

## Credits

- [fprintd](https://fprint.freedesktop.org/) and libfprint's `goodixmoc` driver
- Sensor firmware published by Framework via [LVFS](https://fwupd.org/)
