# Nova 3i（Kirin 710）DroidSpaces 内核适配

本分支 `DroidSpaces-OSS` 在 `resukisu-4.1.0`（BakaSU/ReSukiSU 4.1.0）基础上，
为 Huawei nova3i（Kirin 710、EMUI 9.1.0、Linux 4.9.148 非 GKI 内核）启用
[Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) 所需内核特性。

- 基线：`resukisu-4.1.0`（`83426c54a`）
- 测试机固件：`9.1.0.239(C01E80R1P7)`，内核 banner `4.9.148+`
- 状态：**内核侧适配完成，已在真机逐项验证**
  - NAT（bridgeless veth）、内存限额、swap 限额、进程数限制、CPU 绑定、
    user namespace 沙箱、cgroup v2/namespace 均可用
  - 未启用：bridge/gateway 模式、macvlan、CPU 带宽限额、SysV IPC

## 1. 最终配置（safe4）

在 Nova3i defconfig 末尾追加，只启用以下项：

| 类别 | 选项 |
|------|------|
| IPC | `SYSCTL`, `POSIX_MQUEUE`（`IPC_NS` 依赖它或 `SYSVIPC`） |
| 命名空间 | `NAMESPACES`, `PID_NS`, `UTS_NS`, `IPC_NS`, `USER_NS`, `NET_NS` |
| 网络 | `VETH`（NAT bridgeless）、原厂 netfilter/iptables/NAT、UFW/fail2ban match |
| Cgroup | `CGROUPS`, `CGROUP_DEVICE`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `CGROUP_FREEZER`, `CPUSETS`, `CGROUP_CPUACCT`, `MEMCG`, `MEMCG_SWAP` |
| 文件系统 | `DEVTMPFS`, `OVERLAY_FS`, `TMPFS_POSIX_ACL`, `TMPFS_XATTR`, `BLK_DEV_LOOP`, `EXT4_FS` |
| 其他 | `SECCOMP(_FILTER)`, `FW_LOADER(_USER_HELPER)`、`ANDROID_PARANOID_NETWORK` 关闭、qtaguid 保持开启（xt_owner 关闭） |

`pids` 控制器由 vendor 已启用的 `CONFIG_HW_CGROUP_PIDS` 提供（`pids.max`）。

### 1.1 明确关闭的项

| 选项 | 原因 |
|------|------|
| `BRIDGE`, `BRIDGE_NETFILTER` | safe2 实测 bootloop；NAT 可用 bridgeless 回退，不需要 |
| `MACVLAN` | safe2 实测 bootloop；本机不用 macvlan |
| `CGROUP_NET_PRIO` | safe2 实测 bootloop；Droidspaces 不需要 |
| `CFS_BANDWIDTH` | 未测试（CPU 限额可选） |
| `SYSVIPC` | 未测试；`IPC_NS` 已由 `POSIX_MQUEUE` 满足 |
| `CGROUP_PIDS` | 与 vendor `HW_CGROUP_PIDS` 重复注册 `SUBSYS(pids)`，会编译失败 |

## 2. 真机 bisect 记录

| 镜像 | 配置 | 结果 |
|------|------|------|
| 首版 | 全量（含 SYSVIPC/MEMCG/CFS/NET_NS/VETH/BRIDGE/MACVLAN/NET_PRIO） | bootloop，panic `__kmalloc_track_caller`（skb freelist 损坏） |
| safe1 | 仅命名空间等基础项 | 开机正常 |
| safe2 | safe1 + NET_NS/VETH/BRIDGE/BRIDGE_NETFILTER/MACVLAN/NET_PRIO | bootloop，netd 在 `__alloc_skb` 崩溃 |
| safe2a | safe1 + NET_NS | 开机正常 |
| safe2b | safe2a + VETH | 开机正常 |
| safe4 | safe2b + MEMCG/MEMCG_SWAP | 开机正常，内存/swap 限额 ✓ |

结论：panic 由 `BRIDGE` / `BRIDGE_NETFILTER` / `MACVLAN` / `CGROUP_NET_PRIO`
之一引起（NET_NS、VETH、MEMCG 单独均正常），这些项已排除；`safe3`（纯 MEMCG）
因此未再单独测试。

## 3. 内核补丁

1. `net/netfilter/xt_qtaguid.c`：非 active 接口不再调用 `dev_get_stats()`，
   避免容器 veth 删除后 panic。
2. `kernel/cgroup.c`：`noprefix` 挂载的 cgroup v1 额外创建带前缀的别名文件
   （4.9 版 `cgroup_add_file()` 移植）。

## 4. 构建（WSL）

```bash
cd /home/sorado/nova3i-kirin710-bakasu/android_kernel_huawei_kirin710_BakaSU-Legacy-ReSukiSU
git switch DroidSpaces-OSS
BUILD_JOBS=16 ./build_droidspaces_wsl.sh
```

脚本会编译、校验 required/forbidden 选项，再打包：

- `Kirin710_EMUI_9.1.0_DroidSpaces-enforcing.img`
- `Kirin710_EMUI_9.1.0_DroidSpaces-permissive.img`

首版全量镜像（13,264,896 字节）已删除，请勿再刷。

## 5. 真机验证结果（safe4 配置）

`droidspaces check`（v7.3.0）：

- `[MUST HAVE]` 全部 ✓：root、Linux、PID/mount/UTS/IPC 命名空间、pivot_root、
  /proc、/sys、seccomp。
- `[RECOMMENDED]` ✓：epoll、signalfd、PTY、devpts、loop、ext4、cgroup v2、
  cgroup namespace、devtmpfs；`new mount API` ✗（4.9 正常）。
- `[OPTIONAL]` ✓：FUSE、OverlayFS、**Network namespace**、**Veth pair**、
  IPv6 NAT、**Memory limit**、**Swap limit**、CPU 用量统计、**Process limit**、
  **CPU pinning**、**Sandboxing（user ns）**。
- `[OPTIONAL]` ✗：Bridge（仅 gateway 模式需要）、Macvlan、CPU limit（CFS）、
  TUN/TAP（`CONFIG_TUN=y` 但 `/dev/net/tun` 节点不存在，属 userspace 节点）。

Droidspaces 默认 `--net=nat` 使用 bridgeless veth 回退，因此 NAT 可用。

## 6. 已知限制

- 无 bridge/gateway 模式（`BRIDGE` 关闭）。
- 无 macvlan。
- 无 `--cpus` CPU 带宽限额（`CFS_BANDWIDTH` 未启用）。
- 无 SysV IPC；部分依赖共享内存/信号量的程序可能报错。
- 4.9 无 new mount API，systemd 259+ 走 seccomp 回退。
- 容器内 VPN 需要自行创建 `/dev/net/tun`（`mknod /dev/net/tun c 10 200`）。

## 7. 回退

```bash
git switch resukisu-4.1.0
git switch EMUI9.1.0
```

刷机回退使用仓库根目录的
`Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img` / `-permissive.img`。

## 8. 提交历史

- `8505132d8` 首版全量配置（bootloop，历史记录）
- `d5ad0ca81` 构建脚本与文档
- `98d88e357` 收敛为 safe1
- `631f935cc` pstore 定位与 safe1 验证文档
- 本次提交：safe4 最终配置 + 构建脚本校验更新 + 文档
