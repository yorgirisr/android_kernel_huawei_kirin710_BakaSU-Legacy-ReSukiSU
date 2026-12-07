# Nova 3i（Kirin 710）DroidSpaces 内核适配

本分支 `DroidSpaces-OSS` 在 `resukisu-4.1.0`（BakaSU/ReSukiSU 4.1.0）的基础上，
为 Huawei nova3i（Kirin 710、EMUI 9.1.0、Linux 4.9.148 非 GKI 内核）补上
[Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) 所需的内核特性。

- 基线分支：`resukisu-4.1.0`（commit `83426c54a`）
- 目标设备：INE-TL00 / INE-LX1R（当前测试机固件 `9.1.0.239(C01E80R1P7)`）
- 内核版本：Linux 4.9.148（banner `4.9.148+`）

## 1. 当前状态（2026-12-07）

| 镜像 | 配置 | 结果 |
|------|------|------|
| 首版 `DroidSpaces-*.img` | 全量选项（含 SYSVIPC/MEMCG/NET_NS/CFS） | **bootloop**，已定位为内核 panic |
| `safe1` | 只保留 ABI 安全项 | **已刷入，正常开机并稳定运行**；Droidspaces `check` 全部 MUST HAVE 通过 |
| `safe2`（netns 组） | safe1 + NET_NS/VETH/BRIDGE/MACVLAN | 已构建，待真机验证 |

`safe1` 上 Droidspaces v7.3.0 可以在 **host 网络模式** 下运行容器；暂时没有
NAT/macvlan、内存/CPU 限额和 SysV IPC。

## 2. 首版 bootloop 的定位（pstore 证据）

刷回可启动内核后，从 `/sys/fs/pstore/dmesg-ramoops-0` 读到首版内核的 panic：

```
omx@1.0-service: Unable to handle kernel paging request at virtual address 6b16cbcb02b000
Internal error: Oops: 96000004 [#1] PREEMPT SMP
PC is at __kmalloc_track_caller+0xbc/0x330
Kernel panic - not syncing: Fatal exception
```

这是内核 slab/kmalloc 路径上的内存损坏，不是分区、SELinux 或刷机方式的问题。

同时确认：

- `Modules linked in:` 为空；
- `/vendor/lib/modules` 里只有本仓库编译的 `hisi_dummy_ko.ko`，
  **没有华为预编译模块**。

所以之前“预编译 vendor 模块 ABI 偏移”的推断不成立。首版全量配置里最可疑的是
`CONFIG_MEMCG`：它会改变 `struct page` / `mm_struct` 并启用 memcg kmem 缓存，
而 panic 恰好发生在 kmalloc 的 memcg 缓存选择路径上。`safe1` 去掉 MEMCG 后
稳定运行，也支持这一判断（仍需一次单独的 MEMCG 回归测试确认）。

## 3. `safe1` 配置

### 3.1 启用

| 类别 | 选项 |
|------|------|
| IPC | `SYSCTL`, `POSIX_MQUEUE`（`IPC_NS` 依赖 `SYSVIPC \|\| POSIX_MQUEUE`） |
| 命名空间 | `NAMESPACES`, `PID_NS`, `UTS_NS`, `IPC_NS`, `USER_NS` |
| Seccomp | `SECCOMP`, `SECCOMP_FILTER`（原本已开） |
| Cgroup | `CGROUPS`, `CGROUP_DEVICE`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `CGROUP_FREEZER`, `CPUSETS`, `CGROUP_CPUACCT` |
| 文件系统 | `DEVTMPFS`, `OVERLAY_FS`, `TMPFS_POSIX_ACL`, `TMPFS_XATTR`（原本已开） |
| 固件 | `FW_LOADER`, `FW_LOADER_USER_HELPER`（原本已开） |
| 网络 | 原厂 netfilter/iptables/NAT + UFW/fail2ban 所需 match/target |
| 稀疏镜像 | `BLK_DEV_LOOP`, `EXT4_FS`（原本已开） |
| 其他 | `ANDROID_PARANOID_NETWORK` 关闭；qtaguid 保持开启，xt_owner 必须关闭 |

`pids` 控制器由 vendor 已启用的 `CONFIG_HW_CGROUP_PIDS` 提供。

### 3.2 暂未启用

`SYSVIPC`、`MEMCG`、`MEMCG_SWAP`、`CFS_BANDWIDTH`、`NET_NS`、`VETH`、
`BRIDGE`、`MACVLAN`、`CGROUP_NET_PRIO`、`CGROUP_PIDS`。

## 4. 真机验证结果（safe1）

Droidspaces v7.3.0 `droidspaces check`：

- `[MUST HAVE]` 全部通过：root、Linux ≥ 3.10、PID/mount/UTS/IPC 命名空间、
  `pivot_root`、`/proc`、`/sys`、seccomp。
- `[RECOMMENDED]` 通过：epoll、signalfd、PTY、devpts、loop、ext4、
  cgroup v2、cgroup namespace、devtmpfs；`new mount API` ✗（4.9 正常）。
- `[OPTIONAL]` 通过：FUSE、OverlayFS、IPv6 NAT、swap limit、CPU 用量统计、
  进程数限制（vendor pids）、CPU 绑定、Sandboxing（user namespaces）。
- `[OPTIONAL]` 缺失：TUN/TAP（`CONFIG_TUN=y`，但 `/dev/net/tun` 节点不存在，
  属 userspace 节点问题）、NET_NS/bridge/veth/macvlan、内存限额、CPU 限额。

## 5. 内核补丁

1. `net/netfilter/xt_qtaguid.c`：容器 veth 删除后，对非 active 接口不再调用
   `dev_get_stats()`，避免内核 panic。
2. `kernel/cgroup.c`：`noprefix` 挂载的 cgroup v1 额外创建带控制器前缀的别名
   文件（4.9 版 `cgroup_add_file()` 移植）。

## 6. 构建（WSL）

```bash
cd /home/sorado/nova3i-kirin710-bakasu/android_kernel_huawei_kirin710_BakaSU-Legacy-ReSukiSU
git switch DroidSpaces-OSS
BUILD_JOBS=16 ./build_droidspaces_wsl.sh
```

产物（git-ignored）：

- `Kirin710_EMUI_9.1.0_DroidSpaces-enforcing.img`
- `Kirin710_EMUI_9.1.0_DroidSpaces-permissive.img`

测试镜像：

| 镜像 | 大小 | sha256 |
|------|------|--------|
| `Kirin710_EMUI_9.1.0_DroidSpaces-safe1-permissive.img` | 13,129,728 | `45eefc1d8f896374b510ba09dd9b3043a14afbb58f2e09767323588c221aa85b` |
| `Kirin710_EMUI_9.1.0_DroidSpaces-safe2-netns-permissive.img` | 13,199,360 | `81b80958fbc1d25abee67527632d70074877460f602f5ea4aeca0d8ea0534ba6` |

> 首版全量镜像（`13,264,896` 字节）已删除，请勿再刷。

## 7. 后续增量计划

1. **safe2**：加回 `NET_NS`/`VETH`/`BRIDGE`/`BRIDGE_NETFILTER`/`MACVLAN`/
   `CGROUP_NET_PRIO`，目标打通 `--net=nat` 与 macvlan。
2. **safe3**：单独加回 `MEMCG`/`MEMCG_SWAP`，验证 panic 是否复现。
   若复现，说明该 vendor 内核与 memcg 不兼容，保持无内存限额。
3. **safe4**：单独加回 `CFS_BANDWIDTH`（CPU 限额）。
4. **safe5**：按需加回 `SYSVIPC`。

每次只加一组；保留可启动的 `ReSukiSU` 镜像用于回退。

## 8. 已知限制

- 当前为 host 网络模式；NAT/macvlan 待 safe2 验证。
- 无内存/CPU 限额（MEMCG/CFS 未启用）。
- 无 SysV IPC。
- `/dev/net/tun` 节点缺失（`CONFIG_TUN=y`），容器内 VPN 需要自行创建节点。
- 4.9 无 new mount API，systemd 259+ 会走 seccomp 回退。

## 9. 回退

```bash
git switch resukisu-4.1.0     # 只有 ReSukiSU 4.1.0 的分支
git switch EMUI9.1.0          # 未集成 ReSukiSU 的原始内核
```

刷机回退使用仓库根目录的
`Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img` / `-permissive.img`。

## 10. 变更记录

- `8505132d8` 首版全量配置（bootloop，仅历史记录）
- `d5ad0ca81` 构建脚本与文档
- `98d88e357` 收敛为 `safe1`（ABI 安全子集）
- 本次提交：`docs` 更新 pstore 定位与真机验证结果
