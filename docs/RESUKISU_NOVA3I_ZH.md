# Nova 3i ReSukiSU 集成说明

## 结果

- 设备：华为 Nova 3i，Kirin 710，EMUI 9.1.0.241。
- 内核：Linux 4.9.148，分支基线 `EMUI9.1.0@57c7dc994`。
- 内核侧 ReSukiSU：v4.1.0，提交
  `0d27e685cb9f1b873cd334371c0d8b6ea4c3aea9`。
- 钩子方式：沿用现有内核的手工钩子，配置为
  `CONFIG_KSU_MANUAL_HOOK=y`。
- 未启用 SUSFS、KPM 或 manual su。

## 集成原则

原有 `KernelSU/` 子模块未被删除或覆盖。新版代码位于独立的
`ReSukiSU/kernel/`，通过 `setup_resukisu.sh` 生成
`drivers/kernelsu` 指向它的构建链接。

为兼容 Linux 4.9 / Android 9，新增了：

- `task_work_add`、`kernel_read/write` 和 nofault 用户拷贝的适配。
- `p4d` 普及前的页表遍历路径。
- 4.9 的 `file_operations` 字段，以及 4.9 SELinux policy API。
- Android 8/9 通过 `INIT_SECOND_STAGE` 环境变量进入第二阶段的识别。
- `ksu_path_umount_compat()`，用于补齐内核尚无 `path_umount()` 的模块卸载。

## Wi-Fi 认证补丁保护

EMUI 9.1 的加密 Wi-Fi 认证修复位于现有
`drivers/connectivity/hisi` 驱动树。集成没有修改该目录，也没有修改
`huawei_wifi.dtsi`。构建日志显示该驱动树参与了完整编译。

实际连接加密 Wi-Fi 后的认证仍必须在 Nova 3i 设备上做启动级回归测试；
本机构建只能确认代码和链接完整，不能替代射频与认证流程的设备实测。

## WSL 构建

```sh
cd ~/nove3i-resukisu-work
BUILD_JOBS=12 ./build_resukisu_wsl.sh
```

脚本使用仓库自带 GCC 4.9，将工具链包装器切换到 Python 3，并为主机
工具增加 `-fcommon`。输出：

```text
Image.gz
Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img
Kirin710_EMUI_9.1.0_ReSukiSU-permissive.img
SHA256SUMS
```
