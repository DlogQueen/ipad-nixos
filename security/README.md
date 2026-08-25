# Device integrity self-audit

Tools for checking **a device you own** for signs of tampering, spyware, or an
implant left behind by someone with prior access. Everything here is
**read-only** — it inspects and reports, it never changes your device.

> These tools help you find evidence on **your own** hardware. They are not for
> monitoring anyone else's device or accounts.

## `android-integrity-scan.sh`

A no-root self-audit for an Android phone/tablet, run from
[Termux](https://termux.dev/). Built for the common real-world question:
*"did something get secretly installed on my tablet from outside?"*

### What it checks

| Area | What it looks for |
|------|-------------------|
| Device & OS | Model, Android version, security-patch age, root/Magisk, SELinux mode |
| Remote access | USB & **wireless debugging (adb)**, global HTTP proxy, always-on VPN |
| Surveillance vectors *(highest signal)* | **Accessibility services**, **notification-listener** apps, **device-admin/owner**, the active **keyboard** — the powers spyware actually needs |
| Installed apps | Third-party apps and **where each was installed from** (flags anything not from the Play Store) |
| Hidden files & metadata | Files whose **content doesn't match their extension** (e.g. a `.jpg` that's really an executable), loose `.apk/.dex/.so/.sh`, hidden dot-entries, recently-modified and **future-dated** files in shared storage |
| Termux itself | Startup files that auto-run fetch-and-execute / reverse-shell patterns; Termux's own open sockets |

### How to run it

In Termux:

```sh
pkg install file iproute2     # one-time: used by the file-type and socket checks
termux-setup-storage          # one-time: lets it scan your shared storage, grant the prompt
bash android-integrity-scan.sh
```

A timestamped copy of the report is saved to `~/integrity-report-<time>.txt`.

Output is tagged:

- `[FLAG]` — worth a real look right now.
- `[check]` — review and confirm it's something **you** set up.
- `[ ok ]` — nothing found there (within the limits below).
- `[skip]` — couldn't check (missing tool, or needs root/adb).

### Honest limits (please read)

- Termux is an **ordinary app with no root**. It **cannot** read other apps'
  private files, see their processes, or see their network traffic.
- So a **clean result is reassuring but not proof** of a clean device. A
  well-hidden app can stay out of view.
- The **strongest** checks here are the app / accessibility / device-admin
  enumeration, because that's how spyware gains its power on Android — and those
  are visible without root.

### If real doubt remains

The dependable reset, in order:

1. Back up personal files (photos/docs) to a computer or cloud.
2. **Factory reset** the device (Settings → System → Reset).
3. Set it up fresh; reinstall apps **only** from the Play Store.
4. Change your account passwords **from a different, trusted device**, and turn
   on 2-factor authentication.
5. In your Google account → Security → *Your devices*, sign out anything you
   don't recognise.

If you believe a specific person had physical or account access, consider not
alerting them before you're ready, and reach out to a support resource you
trust.

## `android-adb-forensics.sh`

A **deeper**, read-only forensic collection run from a **computer** (e.g. the
NixOS ThinkPad) with the tablet plugged in over USB — **no root, no wipe.**

### Why this instead of rooting

On most phones/tablets, getting root means **unlocking the bootloader**, which
**factory-resets the device** — destroying the very evidence you wanted to
inspect. ADB's shell user (uid 2000) can already read far more than an on-device
app like Termux, without root and without wiping. Do this pass first; decide
about wiping afterwards.

### What it collects (all read-only, saved onto the computer)

- Device identity + **verified-boot state** (detects an unlocked/custom boot image)
- **Device-admin / device-owner / profile-owner** apps *(Termux can't see this)*
- Enabled **Accessibility services** and **notification listeners**, active keyboard
- Every third-party app's **install source, install/update time, and granted
  high-risk permissions** (mic, camera, SMS, call log, location, accessibility…),
  written to a sortable `app-summary.tsv`
- All running processes, connectivity/network stats, full `settings` dumps
- Optional: copy non-Play **APKs** for offline scanning (`PULL_APKS=1`) and a full
  **bugreport** (`BUGREPORT=1`)

Everything lands in a timestamped `android-forensics-<serial>-<time>/` folder, so
the evidence lives **off** the device.

### Requirements & setup

On the computer, install `adb`:

```sh
nix-shell -p android-tools     # Nix / NixOS
# or: sudo apt install adb      (Debian/Ubuntu)
# or: brew install android-platform-tools   (macOS)
```

On the tablet (one time): Settings → About → tap **Build number** 7× → Developer
options → enable **USB debugging**. Plug in via USB and tap **Allow**.

### Run it

```sh
bash android-adb-forensics.sh                 # collect + analyse
PULL_APKS=1 bash android-adb-forensics.sh      # also copy non-Play APKs
BUGREPORT=1 bash android-adb-forensics.sh       # also grab a full bugreport (large)
ADB_SERIAL=<serial> bash android-adb-forensics.sh   # if several devices attached
```

### Still limited without root

ADB **cannot** read another app's *private* `/data/data` files. If real doubt
remains after this pass, you now have evidence saved off-device — pull suspicious
APKs, scan them offline, and then factory-reset if you want certainty (unlocking
to root would wipe it anyway, with the added downside of permanently lowering the
device's protections).
