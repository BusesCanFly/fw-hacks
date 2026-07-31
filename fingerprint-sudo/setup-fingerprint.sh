#!/usr/bin/env bash
# setup-fingerprint.sh — Framework 13 (Goodix 27c6:609c) fingerprint -> fprintd -> sudo/PAM.
# Idempotent: every step checks first and skips if already done.
# Official path only: fwupd + fprintd + libpam-fprintd + pam-auth-update. No hand-edited PAM.
#
#   ./setup-fingerprint.sh --status              # read-only report, no changes
#   ./setup-fingerprint.sh                       # do whatever is missing
#   ./setup-fingerprint.sh --finger right-index-finger
#   ./setup-fingerprint.sh --rollback            # disable fingerprint auth again
set -euo pipefail

SENSOR_GUID="1e8c8470-a49c-571a-82fd-19c9fa32b8c3"   # USB\VID_27C6&PID_609C
SENSOR_USB="27c6:609c"
PAM_PROFILE="fprintd"
COMMON_AUTH="/etc/pam.d/common-auth"
FINGER="right-index-finger"
SKIP_FIRMWARE=0; ASSUME_YES=0; STATUS_ONLY=0; ROLLBACK=0

VALID_FINGERS="left-thumb left-index-finger left-middle-finger left-ring-finger left-little-finger
right-thumb right-index-finger right-middle-finger right-ring-finger right-little-finger"

say()  { printf '\n== %s\n' "$*"; }
ok()   { printf '   DONE  %s\n' "$*"; }
skip() { printf '   SKIP  %s\n' "$*"; }
warn() { printf '   WARN  %s\n' "$*"; }
die()  { printf '\n   FAIL  %s\n' "$*" >&2; exit 1; }

confirm() {
  [ "$ASSUME_YES" = 1 ] && return 0
  read -r -p "   $1 [y/N] " a </dev/tty
  [[ "$a" =~ ^[Yy]$ ]]
}

while [ $# -gt 0 ]; do
  case "$1" in
    --finger)        FINGER="${2:?--finger needs a name}"; shift 2 ;;
    --skip-firmware) SKIP_FIRMWARE=1; shift ;;
    --yes|-y)        ASSUME_YES=1; shift ;;
    --status)        STATUS_ONLY=1; shift ;;
    --rollback)      ROLLBACK=1; shift ;;
    -h|--help)       sed -n '2,9p' "$0"; exit 0 ;;
    *)               die "unknown arg: $1" ;;
  esac
done

[ "$(id -u)" -eq 0 ] && die "run as your normal user, not root — enrolment stores prints per-user. The script calls sudo itself."
grep -qw "$FINGER" <<<"$VALID_FINGERS" || die "bad finger '$FINGER'. Valid:$(tr '\n' ' ' <<<"$VALID_FINGERS")"

# ---------- state probes ----------
have_pkgs()    { dpkg -s fprintd libpam-fprintd >/dev/null 2>&1; }
pam_enabled()  { grep -q 'pam_fprintd\.so' "$COMMON_AUTH" 2>/dev/null; }
enrolled()     { command -v fprintd-list >/dev/null 2>&1 && fprintd-list "$USER" 2>/dev/null | grep -q -- "- #"; }
has_finger()   { fprintd-list "$USER" 2>/dev/null | grep -q -- "$FINGER"; }
fw_version()   { fwupdmgr get-devices 2>/dev/null | grep -A3 'Fingerprint Sensor:' | awk -F': *' '/Current version/{print $2; exit}'; }

fw_pending() {   # prints the available version, or nothing
  fwupdmgr get-updates --json 2>/dev/null | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: sys.exit(0)
for dev in d.get("Devices",[]):
    if "'"$SENSOR_GUID"'" in dev.get("Guid",[]) or "Fingerprint" in dev.get("Name",""):
        for r in dev.get("Releases",[]):
            print(r.get("Version","")); sys.exit(0)
' 2>/dev/null || true
}

report() {
  printf 'Sensor USB      : %s\n' "$(lsusb 2>/dev/null | grep -i "$SENSOR_USB" || echo 'NOT FOUND')"
  printf 'Firmware        : %s\n' "$(fw_version || echo unknown)"
  printf 'Firmware update : %s\n' "$(p=$(fw_pending); echo "${p:-none pending}")"
  printf 'Packages        : %s\n' "$(have_pkgs && echo installed || echo MISSING)"
  printf 'Enrolled prints : %s\n' "$(fprintd-list "$USER" 2>/dev/null | sed -n 's/^ - #[0-9]*: //p' | paste -sd, - || echo none)"
  printf 'PAM (%s): %s\n' "$COMMON_AUTH" "$(pam_enabled && echo 'pam_fprintd ACTIVE' || echo 'not enabled')"
}

if [ "$STATUS_ONLY" = 1 ]; then report; exit 0; fi

if [ "$ROLLBACK" = 1 ]; then
  say "Rollback: disabling fingerprint PAM profile"
  sudo pam-auth-update --disable "$PAM_PROFILE"
  pam_enabled && die "pam_fprintd still in $COMMON_AUTH — check backups in /etc/pam.d/"
  ok "password-only auth restored. Enrolled prints kept (wipe with: fprintd-delete $USER)"
  exit 0
fi

lsusb 2>/dev/null | grep -qi "$SENSOR_USB" || die "Goodix $SENSOR_USB not on USB — wrong machine, or sensor disabled in BIOS."
say "Priming sudo (one password prompt for the whole run)"; sudo -v

# ---------- 1. firmware ----------
if [ "$SKIP_FIRMWARE" = 1 ]; then
  skip "firmware (--skip-firmware)"
else
  say "1/4 Sensor firmware  (current: $(fw_version || echo unknown))"
  sudo fwupdmgr refresh --force >/dev/null 2>&1 || true
  NEWFW="$(fw_pending)"
  if [ -z "$NEWFW" ]; then
    skip "firmware already current"
  else
    warn "flashing $(fw_version) -> $NEWFW. Match-on-chip sensor: this WIPES enrolled prints."
    warn "Signed payload, Framework-tested on Ubuntu 24.04, recoverable flash. ~10s."
    if confirm "flash it?"; then
      sudo fwupdmgr update "$SENSOR_GUID" --assume-yes --no-reboot-check
      ok "firmware now $(fw_version)"
    else
      skip "firmware flash declined"
    fi
  fi
fi

# ---------- 2. packages ----------
say "2/4 Packages"
if have_pkgs; then
  skip "fprintd + libpam-fprintd already installed"
else
  sudo apt-get update -qq
  sudo apt-get install -y fprintd libpam-fprintd
  ok "installed"
fi
[ -f "/usr/share/pam-configs/$PAM_PROFILE" ] || die "/usr/share/pam-configs/$PAM_PROFILE missing — libpam-fprintd did not install cleanly."

# ---------- 3. enrol ----------
say "3/4 Enrol $FINGER"
if has_finger; then
  skip "$FINGER already enrolled"
else
  echo "   Touch and lift ~8 times. Ctrl-C aborts."
  for try in 1 2 3; do
    if fprintd-enroll -f "$FINGER"; then break; fi
    [ "$try" = 3 ] && die "enrolment failed 3x. Clean the sensor, then: fprintd-enroll -f $FINGER"
    warn "retry $((try+1))/3"
  done
  ok "enrolled: $(fprintd-list "$USER" 2>/dev/null | sed -n 's/^ - #[0-9]*: //p' | paste -sd, -)"
fi

# ---------- 4. PAM ----------
say "4/4 PAM profile"
if pam_enabled; then
  skip "pam_fprintd already active in $COMMON_AUTH"
else
  sudo cp -a "$COMMON_AUTH" "$COMMON_AUTH.bak.$(date +%Y%m%d-%H%M%S)"
  sudo pam-auth-update --enable "$PAM_PROFILE"
  pam_enabled || die "pam-auth-update ran but $COMMON_AUTH has no pam_fprintd — restore the .bak and run 'sudo pam-auth-update' by hand."
  ok "enabled (backup: $COMMON_AUTH.bak.*)"
fi
grep -n 'pam_fprintd' "$COMMON_AUTH" | sed 's/^/   /'

# ---------- verify ----------
say "Verify: touch the sensor"
if fprintd-verify -f "$FINGER" 2>&1 | grep -q 'verify-match'; then
  ok "sensor matches your print"
else
  warn "no match this time — re-run 'fprintd-verify -f $FINGER' before trusting sudo"
fi

sudo -k
cat <<EOF

STATUS: fingerprint auth active for sudo, polkit and the COSMIC greeter (all read $COMMON_AUTH).
        Password still works as fallback. Not used for LUKS unlock or SSH — no reader there.

NEXT:   sudo -v          # expect "Place your finger on the fingerprint reader"

Undo:   $0 --rollback
Add a finger: $0 --finger left-index-finger
EOF
