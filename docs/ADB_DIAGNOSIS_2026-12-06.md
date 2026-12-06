# Nova 3i ReSukiSU Manager ADB diagnosis

Device: `INE-TL00`, Android 9 / SDK 28, build `9.1.0.239`.

## Observed

- The tested image was Linux `4.9.148+`, built at `2026-12-06 02:30:53`.
- `/proc/version` confirmed that the patched kernel was running.
- `libksud.so` logged `Fatal signal 31 (SIGSYS)` inside the app process.
- The Manager could not start a root shell: `Cannot run program "su": error=13`.
- `KsuLibSu` reported `KsuLibSu not authorized`.
- The 4.1 Manager logged a missing Android framework class
  `android.text.Layout$TextInclusionStrategy`.
- The 4.2 Manager logged a missing Android framework class
  `android.animation.ValueAnimator$DurationScaleChangeListener`.

## Root causes and fixes

1. The manual-hook `reboot` supercall was missing. ReSukiSU 4.x uses it to pass
   the KSU file descriptor to userspace. A `ksu_handle_sys_reboot()` call was
   added to `kernel/reboot.c`.
2. EMUI kept the bootstrap exec hook enabled, so `/system/bin/su` never went
   through the sucompat handler. `ksu_handle_execveat()` now invokes both the
   bootstrap handler and the sucompat handler.
3. Existing 4.9 SELinux rules did not allow init to execute
   `/data/adb/ksud`. Android 8/9 `adb_data_file` permissions were restored.
4. Manager signature checks rejected v3 APKs and did not recognize the local
   Nova 3i release certificate. The 4.1 APK is now v2-signed, and the kernel
   trusts its certificate plus the official ReSukiSU 4.x certificate.
5. Package observation is unreliable on EMUI. `track_throne(false)` now runs
   explicitly during `on_post_fs_data()` to find the installed Manager.

The rebuilt images must be flashed before these fixes take effect. The Android
9 missing-class warnings are Manager UI compatibility issues independent of the
kernel driver; BakaSU/ReSukiSU 4.1 is the safer manager for this device.

## Successful EMUI seccomp bootstrap

Further ADB testing showed that the 4.x Manager falls back to loading
`libksud.so` inside the application process before it owns a driver fd.
EMUI's seccomp policy kills the `reboot()` supercall with `SIGSYS`, so the
reboot hook never sees the request.

The debug kernel now also intercepts `prctl(KERNEL_SU_OPTION)`, registers the
calling Manager UID, and installs the `[ksu_driver]` anonymous fd directly.
The Manager then switches to the normal ioctl interface. A delayed workqueue
scan finds the installed Manager after boot without running the filesystem
scan in an atomic context.

Verified on the device:

- Android boot completed and remained stable.
- Manager displays `Working / Built-in`.
- Full kernel version:
  `v4.1.0-ReSukiSU-0d27e685@v4.1.0`.
- Hook type displays `Manual`.
- Fresh logcat contains no `KsuLibSu not authorized`, `su` permission error,
  or `libksud.so SIGSYS` entries.
