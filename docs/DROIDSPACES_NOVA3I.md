# Nova 3i（Kirin 710）DroidSpaces 内核适配

本分支 `DroidSpaces-OSS` 在 `resukisu-4.1.0`（BakaSU/ReSukiSU 4.1.0）的基础上，
为 Huawei nova3i（Kirin 710、EMUI 9.1.0、Linux 4.9.148 非 GKI 内核）补上
[Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) 所需的内核特性。

- 基线分支：`resukisu-4.1.0`（commit `83426c54a`）
- 目标设备：INE-TL00 / INE-LX1R
- 内核版本：Linux 4.9.148（banner 显示 `4.9.148+`）
- 当前状态：**第一版全量配置刷机后反复重启（无法进入系统）**；已改为
  ABI 安全的 `safe1` 配置并构建出测试镜像，**等待真机验证**。

## 1. 第一版镜像 bootloop 的原因分析

第一版镜像启用了 Droidspaces 文档里的全套选项，其中这些会改变核心结构体
的布局：

| 选项 | 改变的结构体 |
|------|--------------|
| `CONFIG_SYSVIPC` | `task_struct` 增加 `sysvsem` / `sysvshm` 字段 |
| `CONFIG_MEMCG` + `MEMCG_SWAP` | `struct page` 增加 `mem_cgroup` 指针，`mm_struct` 等变大 |
| `CONFIG_NET_NS` | `struct sock`（`skc_net`）与 `struct net_device`（`nd_net`）变大 |
| `CONFIG_CGROUP_NET_PRIO` | `struct net_device` 增加 `priomap` |
| `CONFIG_CFS_BANDWIDTH` | `task_group` / `cfs_rq` 变大 |

Droidspaces 文档说“非 GKI 内核没有 ABI 需要保护”，前提是**整机所有内核模块
都从同一份源码重新编译**。EMUI 的 vendor 分区里还有华为预编译的模块（GPU、
相机等），它们是按原厂结构体偏移编译的。偏移一变，模块加载或访问
`task_struct` / `struct page` / `net_device` 时就会崩溃，表现就是反复重启。

这与 Droidspaces 官方文档对 GKI 的警告是同一个问题：
<https://github.com/ravindu644/Droidspaces-OSS/blob/main/Documentation/Kernel-Configuration.md>

因此 `safe1` 只保留**不改变上述结构体布局**的选项。

> 说明：这是目前最合理的解释，还需要真机日志确认。若 `safe1` 仍 bootloop，
> 下一步再逐项排除命名空间/补丁。

## 2. 改动概览

| 文件 | 改动 |
|------|------|
| `arch/arm64/configs/Nova3i_Kirin710_KSU_defconfig` | 追加 ABI 安全的 DroidSpaces 选项 |
| `net/netfilter/xt_qtaguid.c` | 上游 non-GKI 补丁 01：容器 veth 上读 iface stat 不再 panic |
| `kernel/cgroup.c` | 上游 non-GKI 补丁 02（4.9 移植）：`noprefix` cgroup v1 增加带前缀别名 |
| `build_droidspaces_wsl.sh` | 编译 + 配置校验（含 ABI 黑名单）+ 打包 |
| `docs/DROIDSPACES_NOVA3I.md` | 本文档 |

只改了 Nova3i 的 defconfig，其他机型 defconfig 未动。

## 3. `safe1` defconfig

### 3.1 启用（不改变核心结构体布局）

| 类别 | 选项 |
|------|------|
| IPC | `SYSCTL`, `POSIX_MQUEUE`（`IPC_NS` 依赖 `SYSVIPC \|\| POSIX_MQUEUE`，选不改 `task_struct` 的 mqueue） |
| 命名空间 | `NAMESPACES`, `PID_NS`, `UTS_NS`, `IPC_NS`, `USER_NS` |
| Seccomp | `SECCOMP`, `SECCOMP_FILTER`（原本已开） |
| Cgroup | `CGROUPS`, `CGROUP_DEVICE`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `CGROUP_FREEZER`, `CPUSETS`, `CGROUP_CPUACCT` |
| 文件系统 | `DEVTMPFS`, `OVERLAY_FS`, `TMPFS_POSIX_ACL`, `TMPFS_XATTR`（原本已开） |
| 固件 | `FW_LOADER`, `FW_LOADER_USER_HELPER`（原本已开） |
| 网络 | 保持原厂 netfilter/iptables/NAT 能力，另加 UFW/fail2ban 所需 match/target |
| 稀疏镜像 | `BLK_DEV_LOOP`, `EXT4_FS`（原本已开） |
| 其他 | `ANDROID_PARANOID_NETWORK` 关闭（容器内 DHCP/DNS 需要）；qtaguid 保持开启（xt_owner 必须关闭） |

`pids` 控制器由华为 vendor 已启用的 `CONFIG_HW_CGROUP_PIDS` 提供
（`pids.max` / `pids.current`），不能再开标准 `CONFIG_CGROUP_PIDS`。

### 3.2 关闭（ABI 风险）

`SYSVIPC`、`MEMCG`、`MEMCG_SWAP`、`CFS_BANDWIDTH`、`NET_NS`、`VETH`、
`BRIDGE`、`BRIDGE_NETFILTER`、`MACVLAN`、`CGROUP_NET_PRIO`、`CGROUP_PIDS`。

代价：

- 只能先用 **host 网络模式**（`NET_NS` 关闭，NAT/macvlan 不可用）；
- 没有内存 / CPU 带宽限制（`MEMCG`、`CFS_BANDWIDTH` 关闭）；
- 没有 SysV IPC（信号量/共享内存），部分容器内软件可能报错。

## 4. 内核补丁

1. `net/netfilter/xt_qtaguid.c`：容器 veth 删除后，对非 active 接口不再调用
   `dev_get_stats()`，避免内核 panic。
2. `kernel/cgroup.c`：以 `noprefix` 挂载的 cgroup v1 额外创建带控制器前缀的
   别名文件，供 LXC/Droidspaces 按 `memory.limit_in_bytes` 这类名字访问。
   4.9 的 `cgroup_add_file()` 没有 4.13+ 的 `cgroup_file_kn_lock` 代码块，
   补丁按 4.9 结构插入。

## 5. 构建（WSL）

```bash
cd /home/sorado/nova3i-kirin710-bakasu/android_kernel_huawei_kirin710_BakaSU-Legacy-ReSukiSU
git switch DroidSpaces-OSS
BUILD_JOBS=16 ./build_droidspaces_wsl.sh
```

脚本会建立 `drivers/kernelsu` 软链接、编译、校验配置（required + ABI 黑名单），
再打包：

- `Kirin710_EMUI_9.1.0_DroidSpaces-enforcing.img`
- `Kirin710_EMUI_9.1.0_DroidSpaces-permissive.img`

已验证的测试镜像（`safe1`）：

- `Kirin710_EMUI_9.1.0_DroidSpaces-safe1-permissive.img`
- 大小 13,129,728 字节
- sha256 `45eefc1d8f896374b510ba09dd9b3043a14afbb58f2e09767323588c221aa85b`

## 6. 真机验证

1. 先刷 `...-safe1-permissive.img` 到 boot 分区，确认能正常开机。
2. 若仍 bootloop：
   - 立即回退到 `Kirin710_EMUI_9.1.0_ReSukiSU-permissive.img`；
   - 保留现场日志（见下），不要断电太久，ramoops 可能还在。
3. 开机后安装 Droidspaces APK/后端，运行 *Check Requirements*：
   - `[MUST HAVE]` 应通过：root、Linux ≥ 3.10、PID/mount/UTS/IPC 命名空间、
     `pivot_root`、`/proc`、`/sys`、seccomp；
   - `cgroup2`、`new mount API` 在 4.9 上显示 ✗ 属正常；
   - 网络命名空间、memcg 会显示缺失（本配置的预期结果）。
4. 用 **host 网络模式** 启动一个 Debian/Alpine 容器，验证 PID 1、`/proc`、
   `pivot_root`、overlay 易失模式、稀疏镜像。

### 抓取 bootloop 日志

刷回可启动内核后，尽快（不要断电）在 WSL 里执行：

```bash
adb shell su -c 'ls -l /sys/fs/pstore'
adb shell su -c 'cat /sys/fs/pstore/console-ramoops*' > pstore.txt
adb shell su -c 'ls -l /vendor/lib/modules'
adb shell getprop ro.build.display.id
```

`/vendor/lib/modules` 是否存在预编译 `.ko` 是判断 ABI 结论的关键。

## 7. 后续增量计划

先确认 `/vendor/lib/modules`：

- **没有预编译模块**：可以逐组加回并测试，每次只加一组：
  1. `MEMCG` + `MEMCG_SWAP`；
  2. `NET_NS` + `VETH` + `BRIDGE`（NAT/macvlan 再单独测）；
  3. `SYSVIPC`（注意 `task_struct` 变化）。
- **有预编译模块**：这些选项不能安全启用。要么放弃对应功能（host 网络、
  无资源限制），要么为 vendor 模块重建/做 kABI padding（工作量大、风险高）。

每次测试保留可启动的 `ReSukiSU` 镜像用于回退。

## 8. 回退

```bash
git switch resukisu-4.1.0     # 只有 ReSukiSU 4.1.0 的分支
git switch EMUI9.1.0          # 未集成 ReSukiSU 的原始内核
```

刷机回退使用仓库根目录的
`Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img` / `-permissive.img`
（本分支没有重新生成这两个基线镜像）。
