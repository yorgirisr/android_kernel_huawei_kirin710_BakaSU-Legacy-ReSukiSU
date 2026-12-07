# Nova 3i（Kirin 710）DroidSpaces 内核适配

本分支 `DroidSpaces-OSS` 在 `resukisu-4.1.0`（BakaSU/ReSukiSU 4.1.0）的基础上，
为 Huawei nova3i（Kirin 710、EMUI 9.1.0、Linux 4.9.148 非 GKI 内核）补上
[Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) 所需的内核特性。

- 基线分支：`resukisu-4.1.0`（commit `83426c54a`）
- 目标设备：INE-TL00 / INE-LX1R
- 内核版本：Linux 4.9.148（`CONFIG_LOCALVERSION` 为空，banner 显示 `4.9.148+`）
- 当前状态：**内核配置与补丁完成、WSL 内交叉编译通过；尚未刷入真机验证。**
  容器启动、NAT、overlay、资源限制等均需要在设备上逐项实测。

## 1. 改动概览

| 文件 | 改动 |
|------|------|
| `arch/arm64/configs/Nova3i_Kirin710_KSU_defconfig` | 追加 DroidSpaces 所需内核选项，关闭 `ANDROID_PARANOID_NETWORK`，保留 qtaguid |
| `net/netfilter/xt_qtaguid.c` | 移植上游 non-GKI 补丁 01：避免容器 veth 上读取 iface stat 时内核 panic |
| `kernel/cgroup.c` | 移植上游 non-GKI 补丁 02（按 4.9 代码结构调整）：为 `noprefix` 挂载的 cgroup v1 增加带前缀的别名文件 |
| `build_droidspaces_wsl.sh` | 新增：编译 + 校验配置 + 打包 DroidSpaces 镜像 |
| `docs/DROIDSPACES_NOVA3I.md` | 本文档 |

只改了 Nova3i 的 defconfig。Nova4e / 荣耀 8X / 默认 710 的 defconfig 未动；
如需为这些机型构建，可把 Nova3i defconfig 末尾
`# ===== DroidSpaces support` 到文件结尾的整段内容复制过去。

## 2. defconfig 改动

Droidspaces 需要 PID/UTS/IPC/网络命名空间、cgroup、devtmpfs、overlayfs、
veth/bridge/NAT 等能力。原有 EMUI defconfig 关闭了
`CONFIG_NAMESPACES`、`CONFIG_SYSVIPC`、`CONFIG_MEMCG`、`CONFIG_VETH` 等，
容器因此无法启动。

### 2.1 打开的选项

| 类别 | 选项 |
|------|------|
| IPC | `SYSCTL`, `SYSVIPC`, `POSIX_MQUEUE` |
| 命名空间 | `NAMESPACES`, `PID_NS`, `UTS_NS`, `IPC_NS`, `NET_NS`, `USER_NS` |
| Seccomp | `SECCOMP`, `SECCOMP_FILTER`（原本已开） |
| Cgroup | `CGROUPS`, `CGROUP_DEVICE`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `CGROUP_FREEZER`, `CGROUP_NET_PRIO`, `MEMCG`, `MEMCG_SWAP`, `CFS_BANDWIDTH`, `CPUSETS`, `CGROUP_CPUACCT` |
| 文件系统 | `DEVTMPFS`, `OVERLAY_FS`, `TMPFS_POSIX_ACL`, `TMPFS_XATTR` |
| 固件加载 | `FW_LOADER`, `FW_LOADER_USER_HELPER` |
| 网络 | `VETH`, `BRIDGE`, `BRIDGE_NETFILTER`, `NETFILTER`, `NETFILTER_ADVANCED`, `NF_CONNTRACK`, `IP_NF_IPTABLES`, `IP_NF_FILTER`, `NF_NAT`, `NF_TABLES`, `IP_NF_TARGET_MASQUERADE`, `NETFILTER_XT_TARGET_TCPMSS`, `NETFILTER_XT_MATCH_ADDRTYPE`, `NF_CT_NETLINK`, `NF_NAT_REDIRECT`, `IP_ADVANCED_ROUTER`, `IP_MULTIPLE_TABLES`, `NF_CONNTRACK_IPV4`, `NF_NAT_IPV4`, `IP_NF_NAT`, `MACVLAN` |
| IPv6 NAT | `IPV6`, `IPV6_MULTIPLE_TABLES`, `IP6_NF_IPTABLES`, `IP6_NF_FILTER`, `IP6_NF_MANGLE`, `IP6_NF_NAT`, `IP6_NF_TARGET_MASQUERADE`, `NF_CONNTRACK_IPV6`, `NF_NAT_IPV6` |
| 可选（UFW/fail2ban） | `NETFILTER_XT_MATCH_COMMENT/STATE/CONNTRACK/MULTIPORT/HL/RECENT/LIMIT/HASHLIMIT/PKTTYPE/MARK`, `IP_NF_TARGET_REJECT`, `IP6_NF_TARGET_REJECT`, `NETFILTER_XT_TARGET_LOG/MARK/NFLOG`, `IP_SET`, `IP_SET_HASH_IP`, `IP_SET_HASH_NET`, `NETFILTER_XT_SET`, `NETFILTER_NETLINK_QUEUE`, `NETFILTER_NETLINK_LOG` |
| 稀疏镜像 | `BLK_DEV_LOOP`, `EXT4_FS`（原本已开） |

### 2.2 关闭的选项

- `CONFIG_ANDROID_PARANOID_NETWORK`：Android 的 `AID_INET` 组限制会让容器内
  DHCP/DNS 失败。Droidspaces 文档要求 4.9 等老内核关闭它。
- `CONFIG_NETFILTER_XT_MATCH_OWNER`：它的 Kconfig 与 qtaguid 互斥
  （`depends on NETFILTER_XT_MATCH_OWNER=n`）。EMUI 的流量统计依赖
  `CONFIG_NETFILTER_XT_MATCH_QTAGUID`，所以必须让 xt_owner 保持关闭；
  开启它会让 qtaguid 被 Kconfig 静默丢弃，链接时出现
  `undefined reference to qtaguid_debug_mask`。

### 2.3 与 4.9 / 华为 vendor 树的适配差异

- 4.9 没有 `CONFIG_FW_LOADER_COMPRESS`（4.14+ 才有），因此未启用。
- 4.9 的连接跟踪 netlink 选项名是 `CONFIG_NF_CT_NETLINK`
  （新内核叫 `NF_CONNTRACK_NETLINK`）。
- `CONFIG_NETFILTER_XT_TARGET_MASQUERADE` 在 4.9 由
  `CONFIG_IP_NF_TARGET_MASQUERADE` 自动 `select`，不需要单独写。
- 华为 vendor 树已经启用 `CONFIG_HW_CGROUP_PIDS`，它注册的正是 v1 的
  `pids` 控制器（提供 `pids.max`、`pids.current`，另有 `group_limit` 等
  私有文件）。**不能再打开标准 `CONFIG_CGROUP_PIDS`**：两者都会在
  `include/linux/cgroup_subsys.h` 里注册 `SUBSYS(pids)`，重复定义会导致
  编译失败。Droidspaces 的 `--pids-limit` 直接写 `pids.max`，由 vendor
  控制器承担即可。
- `CONFIG_CGROUP_DEVICE` 打开后，Droidspaces 可用设备 cgroup 限制容器
  对 `/dev` 的访问。

## 3. 内核补丁

### 3.1 `net/netfilter/xt_qtaguid.c`（上游 non-GKI 补丁 01）

Droidspaces/LXC 会读取 `/proc/net/xt_qtaguid/iface_stat_fmt`。原代码对
已 down 的接口（容器 veth 删除后）仍调用 `dev_get_stats()`，可能触发
内核 panic。补丁改为对非 active 接口始终返回全 0 统计。

### 3.2 `kernel/cgroup.c`（上游 non-GKI 补丁 02，4.9 移植）

以 `noprefix` 选项挂载的 cgroup v1 层级只暴露不带前缀的文件名
（如 `limit_in_bytes`），而 LXC/Droidspaces 等用户态按带前缀的名字
（`memory.limit_in_bytes`）访问。补丁在 `cgroup_add_file()` 中额外创建
一个带前缀的符号链接作为别名。

4.9 的 `cgroup_add_file()` 没有 4.13+ 的 `cgroup_file_kn_lock` 代码块，
补丁按 4.9 的实际结构插入，逻辑与上游一致。

## 4. 构建（WSL）

```bash
cd /home/sorado/nova3i-kirin710-bakasu/android_kernel_huawei_kirin710_BakaSU-Legacy-ReSukiSU
git switch DroidSpaces-OSS
BUILD_JOBS=16 ./build_droidspaces_wsl.sh
```

脚本会：

1. 建立 `drivers/kernelsu -> ../ReSukiSU/kernel` 软链接；
2. 用仓库自带的 `aarch64-linux-android-4.9` 工具链编译（`HOSTCFLAGS=-fcommon`）；
3. 校验 `out/.config` 里的关键选项，缺失就中止；
4. 打包两个镜像：
   - `Kirin710_EMUI_9.1.0_DroidSpaces-enforcing.img`
   - `Kirin710_EMUI_9.1.0_DroidSpaces-permissive.img`

镜像和 `Image.gz` 都被 `.gitignore` 忽略，不会污染仓库。

参考体积：`Image.gz` 13,064,080 → 13,262,229 字节（约 +198 KB），
刷入前请确认 boot 分区余量。

## 5. 真机验证清单

1. 先刷 **permissive** 镜像，确认能正常开机、ReSukiSU 管理器和 Wi-Fi 正常。
2. 安装 Droidspaces APK 与后端，重启后在
   *Settings → Requirements → Check Requirements* 中检查：
   - `[MUST HAVE]` 应全部通过：root、Linux ≥ 3.10、PID/mount/UTS/IPC
     命名空间、`pivot_root`、`/proc`、`/sys`、seccomp。
   - `[RECOMMENDED]` 中 `loop`、`ext4`、`devtmpfs`、`cgroup namespace`、
     `veth/bridge`、IPv6 NAT、macvlan、overlayfs 应通过；
     `cgroup2` 与 `new mount API` 在 4.9 上显示 ✗ 属正常。
3. 启动一个 Debian/Alpine 容器，确认 PID 1、`/proc`、`pivot_root` 正常。
4. 网络：先用 host 模式，再测 NAT 模式（`veth` + `MASQUERADE`），
   确认容器内能 `ping`/`curl`，DNS 正常。
5. 资源限制：`--memory`（memcg）、`--cpus`（CFS bandwidth）、
   `--pids-limit`（vendor pids 控制器）、`--cpuset-cpus` 逐项验证。
6. overlay 易失模式（`OVERLAY_FS`）与稀疏镜像（`BLK_DEV_LOOP` + ext4）。
7. Enforcing 镜像下若容器启动失败，抓 `dmesg | grep -i avc`：
   EMUI 的 sepolicy 可能不允许 su domain 做某些 `mount`/`unshare`。
   可先用 `--selinux-permissive` 或 permissive 镜像定位问题，再决定是否
   需要补 sepolicy。

## 6. 已知限制

- 4.9 没有完整 cgroup v2，systemd 258+ 需要
  [droidspaces-backports](https://github.com/Droidspaces/droidspaces-backports)；
  建议先用 systemd ≤ 257 的发行版（Ubuntu 22.04 / Debian 12）或 OpenRC。
- 没有 5.2+ 的 new mount API，Droidspaces 7.2+ 会自动回退。
- EMUI 9.1 的 seccomp/sepolicy 对容器运行时的影响需要真机实测。
- 本文档不声称任何运行时功能已通过验证；在完成第 5 节前，本分支只算
  “内核侧准备完成”。

## 7. 回退

```bash
git switch resukisu-4.1.0     # 回到只有 ReSukiSU 4.1.0 的分支
git switch EMUI9.1.0          # 回到未集成 ReSukiSU 的原始内核
```

刷机回退仍使用仓库根目录已有的
`Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img` / `-permissive.img`
（这两个文件是 ReSukiSU 4.1.0 基线，本分支没有重新生成）。
