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
