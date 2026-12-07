# Huawei nova3i (Kirin 710) ReSukiSU / BakaSU 适配

本仓库为 **Huawei nova3i (INE-TL00 / INE-LX1R 等 Kirin 710 机型)** 提供基于自定义内核的 **BakaSU 4.1.0 (ReSukiSU)** 适配。

> 适配基于内核源码仓库 [Asserzayed/android_kernel_huawei_kirin710_KSU](https://github.com/Asserzayed/android_kernel_huawei_kirin710_KSU) 进行。

## 📌 适配前的现状与痛点

华为 nova3i 的分区布局将 **ramdisk 放置在 recovery 分区**，这带来了一系列连锁问题：

- 免拆深刷解锁后的机型，**必须先按住电源上键启动到 eRecovery**，再通过界面上那个**假的"恢复出厂设置"按钮**重启进入 Recovery，才能加载 Magisk。
- 非官方 Recovery（如 TWRP）**没有权限清空 data 分区**。若要清空 data 刷入其他系统（如 GSI），必须**反复重新刷写官方 recovery 分区**，刷机与维护极其不便。
- 刷入 Magisk 后启动的官方 recovery，**关机后存在异常高耗电**问题。

此外，Kirin 710 平台过于小众，nova3i 这款机型也相当冷门，但仍有人维护内核源码并在此基础上加以适配。由于内核版本为 **4.9.148（非 GKI 内核）**，集成或改动 KernelSU 需要修改代码并进行调试工作。

此前该机型的适配**一直停留在 KernelSU 0.9.5**，缺少部分现代特性的支持。因此本仓库使用 code agent，在已有仓库基础上完成了对 **BakaSU 4.1.0** 的适配。

> 关于版本选择：ReSukiSU 项目经历了**更名与重组**，且截至发行日期 **2026 年 12 月 6 日**，其 release 页面仍停留在 **rc 阶段**，故本仓库**不采用新仓库的 4.2.0 release**。

## ⚠️ 刷入前提示

手机**必须**解锁Bootloader。如果你不知道怎么解锁，请查看[这篇文档](https://www.kdocs.cn/l/cewQdkishGBz?f=201)做准备工作，并在云湖联系某贼大佬，或自行在XDAForums寻找方案。

## ⚠️ 给后续适配者的重要提示

如果本仓库适配的 BakaSU (ReSukiSU) 4.1.0 已过时，打算使用新版本的 SukiSU-Nova 或 BakaSU 整合并修改内核源码，请注意以下问题：

1. **EMUI 9.1.0 的 seccomp 限制**
   EMUI 的 seccomp 规则会在应用进程调用 `reboot` supercall 时**直接发送 SIGSYS**，导致内核钩子根本来不及处理，Manager 因而**无法取得 `[ksu_driver]` fd**。针对 EMUI 9.1.0 适配时务必注意此问题。

2. **保留无线网卡 patch**
   务必**保留专门针对 EMUI 9.1.0 的无线网卡 patch**，否则 WiFi 将无法进行加密验证。

## 刷入截图

<img width="1080" height="2340" alt="ksu-test6" src="https://github.com/user-attachments/assets/22af823c-471f-42ab-94dc-d55386ed736f" />

## 🔭 未来计划

本仓库目前完成了对新版 BakaSU 的适配。

已参照 [xixiaobei-bei大佬的方案](https://github.com/xixiaobei-bei/KernelSU_on_Huawei) 在 `DroidSpaces-OSS` 分支上进行 DroidSpaces 的内核侧适配。首版全量配置刷入后反复重启（EMUI 预编译模块的结构体 ABI 偏移问题），现已收敛为 ABI 安全的 `safe1` 配置（可用 host 网络模式，暂不含 netns/memcg/SysV IPC），构建脚本与说明见 [docs/DROIDSPACES_NOVA3I.md](docs/DROIDSPACES_NOVA3I.md)。真机验证仍在进行。

因机型过于老旧，暂不考虑适配SUSFS。

## 🙏 致谢

感谢以下大佬此前对本项目的辛勤付出：

- [@xixiaobei-bei](https://github.com/xixiaobei-bei/KernelSU_on_Huawei)
- [@Coconutat](https://github.com/Coconutat)
- [@A2L5E0X1](https://github.com/A2L5E0X1)
- [@Iceows](https://github.com/Iceows)
- [@Frax3r](https://github.com/Frax3r)

其中 **@Coconutat** 大佬适配的目标机型为 **INE-LX1R**，但刷入本人的测试机 **INE-TL00** 也可正常工作，其他机型同理。有需要请自行下载测试。
