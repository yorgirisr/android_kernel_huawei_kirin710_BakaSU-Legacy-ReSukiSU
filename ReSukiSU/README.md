# ReSukiSU kernel integration for Huawei Nova 3i

This directory vendors the kernel portion of ReSukiSU v4.1.0
(`0d27e685cb9f1b873cd334371c0d8b6ea4c3aea9`).  The existing `KernelSU/`
submodule is intentionally retained as the original integration reference.

SUSFS is not included.

The Nova 3i kernel is Linux 4.9 and uses manual hooks.  The local changes add:

- Linux 4.9 compatibility wrappers for newer task-work, user-copy and
  kernel file I/O APIs.
- The ReSukiSU 4.x handlers behind the legacy manual-hook entry points already
  present in this kernel tree.
- Android 8/9 `/init` second-stage detection, which is required by EMUI 9.1.

The EMUI Wi-Fi authentication fix lives in the existing
`drivers/connectivity` code and is not modified by this integration.
