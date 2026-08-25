#!/usr/bin/env bash
#
# android-adb-forensics.sh
#
# Deeper, READ-ONLY forensic collection from an Android device over ADB,
# run from a COMPUTER (e.g. the NixOS ThinkPad) with the tablet plugged in
# via USB. No root and no wipe required.
#
# Why this instead of rooting: on most phones/tablets, getting root means
# UNLOCKING THE BOOTLOADER, which FACTORY-RESETS the device and destroys the
# evidence you wanted to inspect. ADB's shell user (uid 2000) can already read
# far more than an on-device app like Termux — device-admin state, every app's
# permissions and install source, all running processes, logs — WITHOUT root
# and WITHOUT wiping. Do this first; decide about wiping afterwards.
#
# What it does: pulls a timestamped evidence folder onto THIS computer and
# prints a summary of anything worth a closer look. It only reads; it changes
# nothing on the device.
#
# Requirements (on the computer):
#   - adb (Android platform-tools).  Nix:  nix-shell -p android-tools
#                                    Debian: sudo apt install adb
#                                    macOS:  brew install android-platform-tools
#
# On the tablet (one time):
#   Settings > About > tap "Build number" 7x to unlock Developer options,
#   then Settings > System > Developer options > enable "USB debugging".
#   Plug in via USB and tap "Allow" on the "Allow USB debugging?" prompt.
#
# Usage:
#   bash android-adb-forensics.sh            # collect + analyse
#   PULL_APKS=1 bash android-adb-forensics.sh   # also copy flagged apps' APKs
#   BUGREPORT=1 bash android-adb-forensics.sh    # also grab a full bugreport (large)
#   ADB_SERIAL=XXWXXXX bash android-adb-forensics.sh   # pick a device if several
#
# License: same as the containing repository.

set +e
set -u

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RESET=$'\033[0m'; C_DIM=$'\033[2m'; C_BOLD=$'\033[1m'
  C_RED=$'\033[31m'; C_YEL=$'\033[33m'; C_GRN=$'\033[32m'; C_CYA=$'\033[36m'
else
  C_RESET=""; C_DIM=""; C_BOLD=""; C_RED=""; C_YEL=""; C_GRN=""; C_CYA=""
fi
section() { printf '\n%s==== %s ====%s\n' "$C_BOLD$C_CYA" "$1" "$C_RESET"; }
info()  { printf '  %s[info]%s  %s\n' "$C_DIM" "$C_RESET" "$1"; }
ok()    { printf '  %s[ ok ]%s  %s\n' "$C_GRN" "$C_RESET" "$1"; }
check() { printf '  %s[check]%s %s\n' "$C_YEL" "$C_RESET" "$1"; }
flag()  { printf '  %s[FLAG]%s  %s\n' "$C_RED$C_BOLD" "$C_RESET" "$1"; }
skip()  { printf '  %s[skip]%s  %s\n' "$C_DIM" "$C_RESET" "$1"; }

FLAG_COUNT=0
note_flag() { FLAG_COUNT=$((FLAG_COUNT+1)); flag "$1"; }

# ---------------------------------------------------------------------------
# ADB plumbing
# ---------------------------------------------------------------------------
if ! command -v adb >/dev/null 2>&1; then
  echo "adb not found. Install Android platform-tools first (see header)." >&2
  exit 1
fi

SER_ARGS=()
[ -n "${ADB_SERIAL:-}" ] && SER_ARGS=(-s "$ADB_SERIAL")

adb start-server >/dev/null 2>&1

# How many devices are connected & authorised?
mapfile -t DEVS < <(adb devices | awk 'NR>1 && $2=="device"{print $1}')
UNAUTH="$(adb devices | awk 'NR>1 && $2=="unauthorized"{print $1}')"
if [ -n "$UNAUTH" ]; then
  echo "Device $UNAUTH is connected but UNAUTHORISED." >&2
  echo "Unlock the tablet and tap 'Allow' on the USB-debugging prompt, then re-run." >&2
  exit 1
fi
if [ "${#DEVS[@]}" -eq 0 ]; then
  echo "No authorised device found. Plug in via USB, enable USB debugging, tap Allow." >&2
  exit 1
fi
if [ "${#DEVS[@]}" -gt 1 ] && [ -z "${ADB_SERIAL:-}" ]; then
  echo "Several devices connected: ${DEVS[*]}" >&2
  echo "Re-run with:  ADB_SERIAL=<serial> bash $0" >&2
  exit 1
fi
[ "${#SER_ARGS[@]}" -eq 0 ] && SER_ARGS=(-s "${DEVS[0]}")

ash()  { adb "${SER_ARGS[@]}" shell "$@" 2>/dev/null; }         # device shell
getp() { ash getprop "$1"; }
setg() { ash settings get "$1" "$2" 2>/dev/null; }             # namespace key

SERIAL="${ADB_SERIAL:-${DEVS[0]}}"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUTDIR="./android-forensics-${SERIAL}-${STAMP}"
RAW="$OUTDIR/raw"
mkdir -p "$RAW"

# Collect a device command's full output into the evidence folder.
collect() { # collect <outfile> <shell command...>
  local out="$RAW/$1"; shift
  ash "$@" > "$out" 2>&1
}

main() {

cat <<BANNER
+-------------------------------------------------------------+
|  Android ADB forensic collection  (read-only, no wipe)      |
|  Device: $SERIAL
+-------------------------------------------------------------+
BANNER
info "Evidence folder: $OUTDIR"

# ---------------------------------------------------------------------------
section "1. Device identity"
# ---------------------------------------------------------------------------
{
  echo "manufacturer : $(getp ro.product.manufacturer)"
  echo "model        : $(getp ro.product.model)"
  echo "device       : $(getp ro.product.device)"
  echo "android      : $(getp ro.build.version.release)"
  echo "sdk          : $(getp ro.build.version.sdk)"
  echo "patch        : $(getp ro.build.version.security_patch)"
  echo "fingerprint  : $(getp ro.build.fingerprint)"
  echo "bootloader   : $(getp ro.boot.verifiedbootstate) (verified boot state)"
} | tee "$RAW/00-identity.txt" | sed 's/^/  /'

vbstate="$(getp ro.boot.verifiedbootstate)"
case "$vbstate" in
  green|"") ok "Verified boot: ${vbstate:-unknown} (locked/verified is normal)." ;;
  *) check "Verified boot state is '$vbstate' — 'orange'/'yellow' means an unlocked or custom boot image. If you didn't do that, ask how it happened." ;;
esac

# ---------------------------------------------------------------------------
section "2. Bulk evidence collection"
# ---------------------------------------------------------------------------
info "Pulling system state into $RAW/ ..."
collect packages-all.txt        pm list packages -f -u -i
collect packages-3rdparty.txt   pm list packages -3 -i
collect packages-disabled.txt   pm list packages -d
collect accessibility.txt       dumpsys accessibility
collect notification.txt        dumpsys notification
collect device_policy.txt       dumpsys device_policy
collect appops.txt              appops get
collect processes.txt           ps -A
collect connectivity.txt        dumpsys connectivity
collect netstats.txt            dumpsys netstats
collect usagestats.txt          dumpsys usagestats
collect settings-secure.txt     settings list secure
collect settings-global.txt     settings list global
collect settings-system.txt     settings list system
ok "Base system state collected."

# ---------------------------------------------------------------------------
section "3. Remote-access & interception exposure"
# ---------------------------------------------------------------------------
v="$(setg global adb_wifi_enabled)"; [ "$v" = "1" ] && note_flag "Wireless debugging (adb over Wi-Fi) is ON." || ok "Wireless debugging off."
v="$(setg global http_proxy)";       { [ -n "$v" ] && [ "$v" != "null" ] && [ "$v" != ":0" ]; } && note_flag "Global HTTP proxy set: $v" || ok "No global HTTP proxy."
v="$(setg secure always_on_vpn_app)";{ [ -n "$v" ] && [ "$v" != "null" ]; } && check "Always-on VPN app: $v (fine if you chose it; suspicious if not)." || ok "No always-on VPN app."
v="$(setg global development_settings_enabled)"; [ "$v" = "1" ] && check "Developer options enabled (expected, since you're using adb)." || info "Developer options flag: ${v:-null}"

# ---------------------------------------------------------------------------
section "4. Surveillance vectors (highest signal)"
# ---------------------------------------------------------------------------
acc="$(setg secure enabled_accessibility_services)"
if [ -z "$acc" ] || [ "$acc" = "null" ]; then ok "No Accessibility services enabled."
else
  note_flag "Accessibility services ENABLED (can read screen & act as you):"
  echo "$acc" | tr ':' '\n' | sed 's/^/           - /'
fi

nl="$(setg secure enabled_notification_listeners)"
if [ -z "$nl" ] || [ "$nl" = "null" ]; then ok "No notification-listener apps."
else
  check "Apps that can read ALL notifications:"
  echo "$nl" | tr ':' '\n' | sed 's/^/           - /'
fi

ime="$(setg secure default_input_method)"
if [ -n "$ime" ] && [ "$ime" != "null" ]; then
  case "$ime" in
    *com.google.android.inputmethod*|*com.touchtype.swiftkey*|*com.samsung*|*com.motorola*|*com.android.inputmethod*|*com.sec.android*)
      ok "Keyboard: $ime (well-known)." ;;
    *) note_flag "Keyboard is unusual: $ime — a malicious keyboard logs everything you type." ;;
  esac
fi

# Device admins / owners — the check Termux could not do without root.
if [ -s "$RAW/device_policy.txt" ]; then
  admins="$(grep -iE 'Device Owner|Profile Owner|admin=|Active admin|ComponentInfo' "$RAW/device_policy.txt" | sed 's/^/           /')"
  owner="$(grep -iE 'Device Owner|Profile Owner' "$RAW/device_policy.txt")"
  if [ -n "$owner" ]; then
    note_flag "A Device/Profile OWNER is set — it can control the whole device:"
    echo "$owner" | sed 's/^/           /'
  fi
  if [ -n "$admins" ]; then
    check "Device-admin entries (review; MDM/Find-My-Device are legit examples):"
    echo "$admins" | head -n 20
  else
    ok "No device-admin/owner entries found."
  fi
fi

# ---------------------------------------------------------------------------
section "5. Third-party apps: source, install time, risky permissions"
# ---------------------------------------------------------------------------
# High-risk permissions worth listing per app.
RISK='RECORD_AUDIO|CAMERA|READ_SMS|RECEIVE_SMS|SEND_SMS|READ_CALL_LOG|PROCESS_OUTGOING_CALLS|ACCESS_FINE_LOCATION|ACCESS_BACKGROUND_LOCATION|READ_CONTACTS|SYSTEM_ALERT_WINDOW|REQUEST_INSTALL_PACKAGES|READ_PHONE_STATE|BIND_ACCESSIBILITY_SERVICE|BIND_NOTIFICATION_LISTENER_SERVICE|PACKAGE_USAGE_STATS'

mapfile -t T3 < <(sed 's/^package://' "$RAW/packages-3rdparty.txt" 2>/dev/null)
if [ "${#T3[@]}" -eq 0 ]; then
  skip "Could not read third-party package list."
else
  info "Third-party (user-installed) apps: ${#T3[@]}. Details -> $OUTDIR/app-details/"
  mkdir -p "$OUTDIR/app-details"
  SUMMARY="$OUTDIR/app-summary.tsv"
  printf 'package\tinstaller\tfirstInstall\tlastUpdate\trisky_perms\n' > "$SUMMARY"
  nonplay=0
  for line in "${T3[@]}"; do
    pkg="${line%% installer=*}"; inst="${line#*installer=}"
    [ "$pkg" = "$line" ] && inst="?"
    d="$OUTDIR/app-details/$pkg.txt"
    ash dumpsys package "$pkg" > "$d" 2>&1
    fi_="$(grep -m1 'firstInstallTime=' "$d" | sed 's/.*firstInstallTime=//')"
    lu_="$(grep -m1 'lastUpdateTime='   "$d" | sed 's/.*lastUpdateTime=//')"
    perms="$(grep -oE "android\.permission\.($RISK)" "$d" | sort -u | sed 's/android.permission.//' | paste -sd, -)"
    printf '%s\t%s\t%s\t%s\t%s\n' "$pkg" "$inst" "$fi_" "$lu_" "$perms" >> "$SUMMARY"
    if [ "$inst" != "com.android.vending" ]; then
      nonplay=$((nonplay+1))
      printf '  %s- %-42s%s (installer=%s)\n' "$C_YEL" "$pkg" "$C_RESET" "$inst"
      [ -n "$perms" ] && printf '      risky perms: %s\n' "$perms"
    fi
  done
  if [ "$nonplay" -eq 0 ]; then ok "All third-party apps came from the Play Store."
  else check "$nonplay app(s) above were NOT installed from the Play Store — confirm each is yours."; fi
  info "Full sortable table (open in a spreadsheet): $SUMMARY"

  # Apps holding the single most abused spyware permissions.
  spy="$(awk -F'\t' 'NR>1 && $5 ~ /RECORD_AUDIO|BIND_ACCESSIBILITY_SERVICE|READ_SMS|READ_CALL_LOG/ {print "           - "$1"  ("$5")"}' "$SUMMARY")"
  if [ -n "$spy" ]; then
    check "Third-party apps holding high-abuse permissions (mic / accessibility / SMS / call log):"
    echo "$spy"
  fi
fi

# ---------------------------------------------------------------------------
section "6. Recently installed / updated apps"
# ---------------------------------------------------------------------------
if [ -f "${SUMMARY:-/nonexistent}" ]; then
  info "Most recently UPDATED third-party apps (newest first):"
  awk -F'\t' 'NR>1 && $4!="" {print $4"\t"$1}' "$SUMMARY" | sort -r | head -n 12 | sed 's/^/           /'
fi

# ---------------------------------------------------------------------------
section "7. Optional deep artifacts"
# ---------------------------------------------------------------------------
if [ "${PULL_APKS:-0}" = "1" ] && [ "${#T3[@]}" -gt 0 ]; then
  info "PULL_APKS=1: copying non-Play APKs for offline analysis..."
  mkdir -p "$OUTDIR/apks"
  for line in "${T3[@]}"; do
    pkg="${line%% installer=*}"; inst="${line#*installer=}"
    [ "$inst" = "com.android.vending" ] && continue
    p="$(ash pm path "$pkg" | sed 's/package://' | head -n1 | tr -d '\r')"
    if [ -n "$p" ]; then
      adb "${SER_ARGS[@]}" pull "$p" "$OUTDIR/apks/$pkg.apk" >/dev/null 2>&1 \
        && info "  pulled $pkg.apk" || skip "  could not pull $pkg"
    fi
  done
  info "APKs in $OUTDIR/apks/ — scan them (e.g. upload hashes to VirusTotal; do NOT upload private files)."
else
  info "Tip: re-run with PULL_APKS=1 to copy non-Play APKs for offline scanning."
fi

if [ "${BUGREPORT:-0}" = "1" ]; then
  info "BUGREPORT=1: capturing full bugreport (can take several minutes, large)..."
  adb "${SER_ARGS[@]}" bugreport "$OUTDIR/bugreport" >/dev/null 2>&1 \
    && ok "bugreport saved under $OUTDIR/" || skip "bugreport failed."
else
  info "Tip: re-run with BUGREPORT=1 for a full system bugreport (big, but thorough)."
fi

# ---------------------------------------------------------------------------
section "Summary"
# ---------------------------------------------------------------------------
if [ "$FLAG_COUNT" -eq 0 ]; then
  ok "No hard red flags were auto-detected (within ADB's no-root limits)."
else
  flag "$FLAG_COUNT item(s) marked [FLAG] above — review each."
fi
cat <<NEXT

  Everything is saved under: $OUTDIR
    raw/               full dumpsys / pm / settings output
    app-details/       per-app dumpsys (permissions, install source, times)
    app-summary.tsv    open in a spreadsheet, sort by install time / permissions

  How to read it:
    - [FLAG]  look now.   [check] confirm it's something you set up.
    - Focus on: enabled accessibility services, notification listeners,
      a device/profile OWNER, non-Play apps, and apps holding mic /
      accessibility / SMS / call-log permissions.

  Still limited without root: ADB cannot read another app's PRIVATE
  /data/data files. If, after reviewing this, you still suspect a hidden
  implant:
    1. You now have the evidence saved OFF the device (this folder) - good.
    2. Pull suspicious APKs (PULL_APKS=1) and scan them offline.
    3. Then, if you want to be certain the device is clean, back up your
       personal files and FACTORY RESET (Settings > System > Reset).
       (Unlocking the bootloader to root would wipe it anyway - so reset is
       the same security benefit without permanently lowering the device's
       protections or tripping banking/DRM apps.)
    4. Afterwards, change account passwords from a different, trusted device.
NEXT
info "Done. Evidence folder: $OUTDIR"
}

main 2>&1 | tee "$OUTDIR/console-report.txt"
