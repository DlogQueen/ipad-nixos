#!/usr/bin/env bash
#
# android-integrity-scan.sh
#
# A READ-ONLY self-audit for YOUR OWN Android device, run from Termux.
# It looks for the traces an implant / spyware / stalkerware app leaves behind,
# plus the hidden-file and name-vs-metadata anomalies you may be worried about.
#
# It changes NOTHING. It only reads settings, lists apps, and inspects files
# in storage you can already see. Run it, then read the report.
#
#   HONEST LIMITS (read these):
#   - Termux is an ordinary app with NO ROOT. It cannot read other apps'
#     private files, see their processes, or see their network sockets.
#   - So a *clean* result is reassuring but NOT proof of a clean device.
#   - The strongest checks here are the app / accessibility / device-admin
#     enumeration, because that is how spyware actually gets its power on
#     Android, and those we CAN see without root.
#   - If after this you still believe the device is compromised, the reliable
#     fix is: back up your personal files, factory reset, and change your
#     account passwords FROM A DIFFERENT, TRUSTED DEVICE. See the notes at end.
#
# Usage (in Termux):
#     pkg install file iproute2        # one-time: needed by a couple of checks
#     termux-setup-storage             # one-time: lets it scan shared storage
#     bash android-integrity-scan.sh
#
# A copy of the output is saved to ~/integrity-report-<timestamp>.txt
#
# License: same as the containing repository.

# Do not abort the whole scan if one check fails.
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
info()    { printf '  %s[info]%s  %s\n'  "$C_DIM"  "$C_RESET" "$1"; }
ok()      { printf '  %s[ ok ]%s  %s\n'  "$C_GRN"  "$C_RESET" "$1"; }
check()   { printf '  %s[check]%s %s\n'  "$C_YEL"  "$C_RESET" "$1"; }
flag()    { printf '  %s[FLAG]%s  %s\n'  "$C_RED$C_BOLD" "$C_RESET" "$1"; }
skip()    { printf '  %s[skip]%s  %s\n'  "$C_DIM"  "$C_RESET" "$1"; }

# ---------------------------------------------------------------------------
# Run an Android system binary that may live in /system/bin and may refuse
# without root/adb. Prints stdout; on failure returns non-zero and we say why.
# ---------------------------------------------------------------------------
have() { command -v "$1" >/dev/null 2>&1; }

android_bin() {
  # echo the path to an android binary, preferring /system/bin
  local name="$1"
  if [ -x "/system/bin/$name" ]; then echo "/system/bin/$name"; return 0; fi
  if have "$name"; then command -v "$name"; return 0; fi
  return 1
}

# get a single "settings" value; args: namespace key.
# If the 'settings' binary is unavailable, return "null" (i.e. "nothing to
# report") rather than a sentinel that later checks would misread as a finding.
setting() {
  local ns="$1" key="$2" bin out
  bin="$(android_bin settings)" || { echo "null"; return 0; }
  out="$("$bin" get "$ns" "$key" 2>/dev/null)"
  if [ -z "$out" ]; then echo "null"; else echo "$out"; fi
}

# ---------------------------------------------------------------------------
# Report file
# ---------------------------------------------------------------------------
STAMP="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo now)"
REPORT="${HOME:-.}/integrity-report-$STAMP.txt"

main() {

cat <<'BANNER'
+-------------------------------------------------------------+
|  Android device self-audit  (read-only, no changes made)    |
|  For checking a device YOU own for signs of tampering.      |
+-------------------------------------------------------------+
BANNER
info "Report will be saved to: $REPORT"

# ---------------------------------------------------------------------------
section "0. Environment"
# ---------------------------------------------------------------------------
if [ -n "${TERMUX_VERSION:-}" ] || echo "${PREFIX:-}" | grep -q com.termux; then
  ok "Running inside Termux (Termux ${TERMUX_VERSION:-?})."
else
  check "This does not look like Termux. It may still work but paths assume Termux."
fi
for tool in file ss find stat; do
  if have "$tool"; then :; else
    skip "'$tool' not installed — some checks will be limited. Install with: pkg install file iproute2"
  fi
done

# ---------------------------------------------------------------------------
section "1. Device & OS"
# ---------------------------------------------------------------------------
GP="$(android_bin getprop)"
if [ -n "$GP" ]; then
  info "Manufacturer : $("$GP" ro.product.manufacturer 2>/dev/null)"
  info "Model        : $("$GP" ro.product.model 2>/dev/null)"
  info "Device       : $("$GP" ro.product.device 2>/dev/null)"
  info "Android ver  : $("$GP" ro.build.version.release 2>/dev/null)"
  PATCH="$("$GP" ro.build.version.security_patch 2>/dev/null)"
  info "Security patch: ${PATCH:-unknown}"
  if [ -n "$PATCH" ]; then
    # Flag if the security patch level is older than ~18 months.
    py_now="$(date +%s 2>/dev/null)"
    p_epoch="$(date -d "$PATCH" +%s 2>/dev/null)"
    if [ -n "$p_epoch" ] && [ -n "$py_now" ]; then
      age_days=$(( (py_now - p_epoch) / 86400 ))
      if [ "$age_days" -gt 550 ]; then
        check "Security patch is ~${age_days} days old. An out-of-date device is easier to attack; update if updates are still offered."
      else
        ok "Security patch is reasonably recent (~${age_days} days old)."
      fi
    fi
  fi
  info "Build        : $("$GP" ro.build.fingerprint 2>/dev/null)"
else
  skip "getprop not available."
fi

# Root status (root itself is not malware, but it removes the sandbox that
# would otherwise contain a hostile app, so it is worth knowing.)
ROOTED=no
for p in /system/bin/su /system/xbin/su /sbin/su /su/bin/su /magisk /data/adb/magisk; do
  [ -e "$p" ] && ROOTED=yes
done
have su && ROOTED=yes
if [ "$ROOTED" = yes ]; then
  check "Device appears to be ROOTED (su / Magisk present). If you did not root it yourself, treat that as a serious red flag."
else
  ok "No obvious root (su/Magisk) found from here."
fi

# SELinux
GE="$(android_bin getenforce)"
if [ -n "$GE" ]; then
  mode="$("$GE" 2>/dev/null)"
  if [ "$mode" = "Enforcing" ]; then ok "SELinux: Enforcing (normal / good)."
  else check "SELinux: ${mode:-unknown} (should normally be 'Enforcing')."; fi
fi

# ---------------------------------------------------------------------------
section "2. Remote-access & debugging exposure"
# ---------------------------------------------------------------------------
adb="$(setting global adb_enabled)"
if [ "$adb" = "1" ]; then flag "USB debugging (adb) is ON. Turn it off in Settings > Developer options unless you are actively using it."
else ok "USB debugging (adb) is off."; fi

adbwifi="$(setting global adb_wifi_enabled)"
if [ "$adbwifi" = "1" ]; then flag "WIRELESS debugging is ON — this can allow adb access over the network. Turn it off unless you are using it right now."
else ok "Wireless debugging is off."; fi

dev="$(setting global development_settings_enabled)"
if [ "$dev" = "1" ]; then check "Developer options are enabled. Not dangerous by itself, but disable it if you never use it."
else ok "Developer options are disabled."; fi

proxy="$(setting global http_proxy)"
if [ -n "$proxy" ] && [ "$proxy" != "null" ] && [ "$proxy" != ":0" ]; then
  flag "A global HTTP proxy is set: '$proxy'. A proxy can route/intercept your traffic. If you did not set this, clear it."
else ok "No global HTTP proxy set."; fi

vpn="$(setting secure always_on_vpn_app)"
if [ -n "$vpn" ] && [ "$vpn" != "null" ]; then
  check "Always-on VPN app is set: '$vpn'. Fine if it is a VPN you chose; a red flag if you do not recognise it (it can see all traffic)."
else ok "No always-on VPN app configured."; fi

# ---------------------------------------------------------------------------
section "3. Surveillance vectors  (how spyware actually spies — HIGH signal)"
# ---------------------------------------------------------------------------
info "These grant an app the power to read your screen, your notifications, or"
info "your keystrokes. Legit apps use them too, so REVIEW each entry and make"
info "sure YOU installed it and know why it needs this."

acc="$(setting secure enabled_accessibility_services)"
if [ -z "$acc" ] || [ "$acc" = "null" ]; then
  ok "No Accessibility services enabled."
else
  flag "Accessibility services are ENABLED:"
  echo "$acc" | tr ':' '\n' | sed 's/^/         - /'
  info "  ^ An Accessibility service can read everything on screen and act as you."
  info "    Review at: Settings > Accessibility > Installed/Downloaded apps."
fi

nl="$(setting secure enabled_notification_listeners)"
if [ -z "$nl" ] || [ "$nl" = "null" ]; then
  ok "No notification-listener apps enabled."
else
  check "Apps allowed to read ALL notifications:"
  echo "$nl" | tr ':' '\n' | sed 's/^/         - /'
  info "  Review at: Settings > Notifications > Device & app notifications /"
  info "  Notification access. Remove anything you do not recognise."
fi

ime="$(setting secure default_input_method)"
if [ -n "$ime" ] && [ "$ime" != "null" ]; then
  info "Active keyboard (input method): $ime"
  case "$ime" in
    *com.google.android.inputmethod*|*com.touchtype.swiftkey*|*com.samsung*|*com.motorola*|*com.android.inputmethod*|*com.sec.android*)
      ok "  Looks like a well-known keyboard." ;;
    *)
      check "  This keyboard is not one of the usual ones. A malicious keyboard can log everything you type — confirm you installed it on purpose." ;;
  esac
fi

# Device admin apps (usually blocked without root/adb; try, else point to UI)
DP="$(android_bin dumpsys)"
if [ -n "$DP" ]; then
  dpout="$("$DP" device_policy 2>/dev/null)"
  if [ -n "$dpout" ]; then
    admins="$(echo "$dpout" | grep -iE 'admin=|Active admin|Device Owner|Profile Owner' | sed 's/^/         /')"
    if [ -n "$admins" ]; then
      check "Device-admin / owner entries reported:"
      echo "$admins"
      info "  A 'Device Owner' or 'Profile Owner' you did not set up is a strong red flag (it can control the whole device)."
    else
      ok "No device-admin entries reported."
    fi
  else
    skip "Could not read device-admin state without adb/root. Check manually: Settings > Security > Device admin apps."
  fi
fi

# ---------------------------------------------------------------------------
section "4. Installed apps (third-party) & where they came from"
# ---------------------------------------------------------------------------
PM="$(android_bin pm)"
if [ -n "$PM" ]; then
  mapfile -t THIRD < <("$PM" list packages -3 -i 2>/dev/null | sed 's/^package://')
  if [ "${#THIRD[@]}" -eq 0 ]; then
    skip "Could not list third-party apps (pm returned nothing)."
  else
    info "Total third-party (user-installed) apps: ${#THIRD[@]}"
    info "Apps NOT installed from the Play Store are listed below for review."
    info "(installer=null often just means pre-installed by the vendor — not"
    info " automatically bad — but it is also how sideloaded/adb apps look, so"
    info " make sure you recognise each one.)"
    nonplay=0
    for line in "${THIRD[@]}"; do
      pkg="${line%%  installer=*}"; pkg="${pkg%% installer=*}"
      inst="${line#*installer=}"
      case "$inst" in
        com.android.vending) : ;;  # Play Store — normal, skip
        *)
          nonplay=$((nonplay+1))
          printf '         - %-45s (installer=%s)\n' "$pkg" "$inst"
          ;;
      esac
    done
    if [ "$nonplay" -eq 0 ]; then
      ok "Every third-party app was installed from the Play Store."
    else
      check "$nonplay app(s) above did NOT come from the Play Store. Confirm you installed each one deliberately."
    fi
  fi
else
  skip "pm not available — cannot enumerate apps."
fi

# ---------------------------------------------------------------------------
section "5. Hidden files & name-vs-metadata mismatches in your storage"
# ---------------------------------------------------------------------------
SHARED=""
for cand in "$HOME/storage/shared" "/sdcard" "/storage/emulated/0"; do
  if [ -d "$cand" ] && [ -r "$cand" ]; then SHARED="$cand"; break; fi
done

if [ -z "$SHARED" ]; then
  skip "Shared storage not accessible. Run 'termux-setup-storage' and grant the permission, then re-run."
else
  info "Scanning shared storage: $SHARED  (this may take a minute)"

  # 5a. Files whose real type does not match their extension.
  if have file; then
    info "Checking for files whose CONTENT does not match their NAME/extension..."
    mismatch=0
    # Only look at 'safe-looking' extensions; flag if content is executable code.
    while IFS= read -r f; do
      [ -r "$f" ] || continue
      t="$(file -b "$f" 2>/dev/null)"
      case "$t" in
        *ELF*|*"Dalvik dex"*|*"executable"*|*"shell script"*|*"Android package"*|*"Java archive"*|*"PE32"*)
          ext="${f##*.}"
          case "$ext" in
            jpg|jpeg|png|gif|bmp|webp|pdf|txt|doc|docx|mp3|mp4|m4a|wav|csv|log|dat)
              flag "Name says .$ext but content is: $t"
              printf '         %s\n' "$f"
              mismatch=$((mismatch+1))
              ;;
          esac
          ;;
      esac
    done < <(find "$SHARED" -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.gif' -o -iname '*.pdf' -o -iname '*.txt' -o -iname '*.doc' -o -iname '*.docx' -o -iname '*.mp3' -o -iname '*.mp4' -o -iname '*.m4a' -o -iname '*.wav' -o -iname '*.csv' -o -iname '*.log' -o -iname '*.dat' \) 2>/dev/null)
    if [ "$mismatch" -eq 0 ]; then
      ok "No 'innocent name, executable content' files found in scanned storage."
    else
      check "$mismatch file(s) above have a mismatch. That is a classic disguise — inspect them."
    fi
  else
    skip "'file' not installed (pkg install file) — skipping content/extension mismatch check."
  fi

  # 5b. Executable code sitting in shared storage where it usually should not be.
  info "Looking for executable code (.apk/.dex/.so/.sh/.elf) loose in storage..."
  code_hits="$(find "$SHARED" -type f \( -iname '*.apk' -o -iname '*.dex' -o -iname '*.so' -o -iname '*.sh' -o -iname '*.elf' -o -iname '*.jar' \) 2>/dev/null | head -n 50)"
  if [ -z "$code_hits" ]; then
    ok "No loose executable/code files found in scanned storage."
  else
    check "Executable/code files found in storage (normal for some apps, but review):"
    echo "$code_hits" | sed 's/^/         /'
  fi

  # 5c. Hidden files/dirs (dot-prefixed) at the top levels — where a payload
  #     might hide. Deep dot-dirs (.thumbnails etc.) are normal, so keep it shallow.
  info "Listing hidden (dot-prefixed) entries in the top 2 levels of storage..."
  hidden="$(find "$SHARED" -maxdepth 2 -name '.*' ! -name '.' ! -name '..' 2>/dev/null | head -n 40)"
  if [ -z "$hidden" ]; then
    ok "No unusual hidden entries in the top levels."
  else
    info "Hidden entries (many are normal app data — skim for anything odd):"
    echo "$hidden" | sed 's/^/         /'
  fi

  # 5d. Recently modified files (last 7 days) — useful if you suspect a
  #     specific recent event. Informational only.
  info "Files modified in the last 7 days (most-recent 25):"
  find "$SHARED" -type f -mtime -7 2>/dev/null | head -n 25 | sed 's/^/         /'

  # 5e. Timestamp anomalies: future-dated files.
  now_epoch="$(date +%s 2>/dev/null)"
  if [ -n "$now_epoch" ] && have stat; then
    info "Checking for files dated in the FUTURE (a tampering tell)..."
    future=0
    while IFS= read -r f; do
      m="$(stat -c %Y "$f" 2>/dev/null || echo 0)"
      if [ -n "$m" ] && [ "$m" -gt "$((now_epoch + 86400))" ]; then
        flag "Future timestamp: $(date -d @"$m" 2>/dev/null)  $f"
        future=$((future+1))
      fi
    done < <(find "$SHARED" -maxdepth 3 -type f 2>/dev/null | head -n 4000)
    [ "$future" -eq 0 ] && ok "No future-dated files found."
  fi
fi

# ---------------------------------------------------------------------------
section "6. Termux's own configuration & connections"
# ---------------------------------------------------------------------------
# Startup files that could auto-run something each time you open Termux.
for rc in "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile" "$HOME/.zshrc" "$HOME/.termux/termux.properties"; do
  if [ -f "$rc" ]; then
    # Narrow, high-signal patterns only: fetch-and-run and reverse shells.
    # (Deliberately NOT matching generic eval "$(...)", which is normal in rc files.)
    hits="$(grep -nEi 'curl [^|]*\|[[:space:]]*(sh|bash)|wget [^|]*\|[[:space:]]*(sh|bash)|base64[[:space:]]+-d[^|]*\|[[:space:]]*(sh|bash)|/dev/tcp/|nc[[:space:]]+-[a-z]*e' "$rc" 2>/dev/null)"
    if [ -n "$hits" ]; then
      flag "Suspicious auto-run pattern in $rc:"
      echo "$hits" | sed 's/^/         /'
    fi
  fi
done
ok "Termux startup files scanned (only suspicious lines, if any, shown above)."

# Termux's own live network connections (this only sees Termux, not other apps).
if have ss; then
  info "Termux's own network sockets (does NOT show other apps):"
  ss -tunp 2>/dev/null | sed 's/^/         /' | head -n 30
else
  skip "'ss' not installed (pkg install iproute2) — skipping Termux socket list."
fi

# ---------------------------------------------------------------------------
section "What to do with this"
# ---------------------------------------------------------------------------
cat <<'NEXT'
  Read every [FLAG] and [check] line above.

  - [FLAG]  = worth a real look right now.
  - [check] = review and confirm it is something YOU set up.
  - [ ok ]  = nothing found there (given no-root limits).

  Highest-value manual checks (do these in the Settings app):
    1. Settings > Accessibility        -> turn off anything you don't recognise.
    2. Settings > Notifications > (Notification access) -> remove unknown apps.
    3. Settings > Security > Device admin apps -> disable unknown admins.
    4. Settings > Apps -> see all apps -> uninstall anything you didn't install.
       (Sort by "Recently installed" / check "Last used" if available.)
    5. Settings > Google > Manage your Google Account > Security:
       - "Your devices": sign out any device you don't recognise.
       - "Recent security activity": review recent sign-ins.
    6. Change your important passwords FROM A DIFFERENT, TRUSTED DEVICE,
       and turn on 2-factor authentication.

  Remember the limit: without root, Termux can't see a well-hidden app's own
  files or traffic. If real doubt remains, the dependable reset is:
    - Back up personal files (photos/docs) to a computer or cloud.
    - Factory reset the tablet (Settings > System > Reset).
    - Set it up fresh; reinstall apps only from the Play Store.
    - Change account passwords again afterward, from the clean device.

  If you think a specific person may have had physical or account access to
  this device, consider not tipping them off before you're ready, and reach
  out to a support resource you trust.
NEXT

info "Full report saved to: $REPORT"
}

# Run, teeing everything to the report file (strip color for the file copy).
main 2>&1 | tee >(sed -r 's/\x1b\[[0-9;]*m//g' > "$REPORT")
