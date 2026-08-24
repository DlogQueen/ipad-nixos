# Screencast Blocker (Android)

Blocks screenshots, screen recording, and screen mirroring/casting on an
Android device.

This is a standalone Android app, unrelated to the iPad NixOS boot project
in the rest of this repository — kept in its own directory.

## How it works

- **Device-wide blocking**: uses `DevicePolicyManager.setScreenCaptureDisabled()`,
  the only public, non-root Android API that disables screenshots, screen
  recording, and casting/mirroring across *all* apps on the device, not just
  this one. It requires the user to grant this app Device Admin rights
  (Settings → Security → Device admin apps), which the app requests directly.
- **Per-app fallback**: the app's own window also sets `WindowManager.LayoutParams.FLAG_SECURE`,
  so its own content is protected even before admin rights are granted.
- **Isolate an App**: pick any installed app from a list, and the app launches
  it with the device-wide screencast block guaranteed on, then walks you
  through enabling Android's built-in **Screen Pinning** for it (Recents →
  long-press the app's card → Pin). While pinned, the OS itself prevents
  switching to any other app or bringing another app's window over it, so
  combined with the capture block the pinned app is both unrecordable and
  untouchable by anything else running on the device.

## Honest limitations

- **Device Admin vs. Device Owner**: this app requests plain Device Admin
  (no special provisioning needed — just install and grant it in Settings).
  Stock Android and most OEM builds honor `setScreenCaptureDisabled()` for
  any active admin. However, on some OEM skins the restriction is only
  fully enforced when the app is provisioned as **Device Owner** (or an
  affiliated Profile Owner in a managed-device setup), which requires
  either enrolling via MDM or setting the app as owner on a freshly
  factory-reset device with no accounts added — not something a normal
  installed app can do to itself.
- **Not root, not a rootkit**: this deliberately doesn't attempt to hook
  system services, patch SurfaceFlinger, or otherwise force blocking
  without the user's explicit Device Admin grant. That would require root
  and would be fragile/unsafe.
- **The user can always revoke** Device Admin from Settings, which lifts
  the block — this is standard Android behavior for any admin app and is
  not bypassable from within the app.
- **Screen Pinning is not programmatic**: forcing another app into lock-task
  mode without user interaction (`DevicePolicyManager.setLockTaskPackages`)
  also requires Device Owner. As a plain Device Admin, this app can launch
  the target app and guide you to Android's Screen Pinning UI, but can't
  flip it on for you — the OS requires that one manual step (or a
  long-press) as its own anti-hijacking safeguard.

## Building

Standard Gradle/Android Studio project:

```
cd android-screencast-blocker
./gradlew assembleDebug
```

(Gradle wrapper jar is not checked in — open the project in Android Studio
once, or run `gradle wrapper` locally, to generate it.)

## Usage

1. Install and open the app.
2. Tap **Grant Device Admin** and accept the prompt.
3. Tap **Block Screencasting** to disable screenshots/recording/casting
   device-wide. Tap again to unblock.
4. Tap **Isolate an App…**, pick an app from the list, and follow the
   on-screen prompt to pin it via Android's Screen Pinning.
