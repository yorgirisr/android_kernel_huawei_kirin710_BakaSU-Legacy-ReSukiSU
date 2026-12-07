# Nova 3i（Kirin 710）DroidSpaces 内核适配

本分支 `DroidSpaces-OSS` 在 `resukisu-4.1.0`（BakaSU/ReSukiSU 4.1.0）基础上，
为 Huawei nova3i（Kirin 710、EMUI 9.1.0、Linux 4.9.148 非 GKI 内核）启用
[Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) 所需内核特性。

- 基线：`resukisu-4.1.0`（`83426c54a`）
- 测试机：INE-TL00，`9.1.0.239(C01E80R1P7)`，内核 banner `4.9.148+`
- 状态：**内核侧适配完成，真机验证通过**
  - 容器（Debian 13 / systemd）可启动，NAT、DNS、HTTP/HTTPS 正常
  - bridge 模式正常，容器内 Docker 可运行（需容器使用 cgroup v1）
  - 内存/swap 限额、CPU 绑定、user namespace 沙箱、cgroup v2、进程数管理可用
  - 未验证：macvlan、gateway、CPU 带宽限额、SysV IPC、NAT66 实际连通

## 1. 最终内核配置

| 类别 | 选项 |
|------|------|
| IPC | `SYSCTL`, `POSIX_MQUEUE` |
| 命名空间 | `NAMESPACES`, `PID_NS`, `UTS_NS`, `IPC_NS`, `USER_NS`, `NET_NS` |
| 网络 | `VETH`, `BRIDGE`, `BRIDGE_NETFILTER`，原厂 netfilter/iptables/NAT，UFW/fail2ban match |
| Cgroup | `CGROUPS`, `CGROUP_DEVICE`, `CGROUP_SCHED`, `FAIR_GROUP_SCHED`, `CGROUP_FREEZER`, `CPUSETS`, `CGROUP_CPUACCT`, `MEMCG`, `MEMCG_SWAP` |
| 文件系统 | `DEVTMPFS`, `OVERLAY_FS`, `TMPFS_POSIX_ACL`, `TMPFS_XATTR`, `BLK_DEV_LOOP`, `EXT4_FS` |
| 其他 | `SECCOMP(_FILTER)`, `FW_LOADER(_USER_HELPER)`、`ANDROID_PARANOID_NETWORK` 关闭、qtaguid 开启（xt_owner 关闭） |

明确关闭：

| 选项 | 原因 |
|------|------|
| `HW_NETFILTER_MODULE` | 华为预编译 `nf_hw_hook.S` 写死 `struct sock` 偏移（`sk_socket` 744），`NET_NS` 后变 752，运行时会解引用垃圾指针 panic。关闭后只失去华为广告过滤/下载监控 |
| `MACVLAN`, `CGROUP_NET_PRIO` | 未测试；Docker/NAT 不需要 |
| `CFS_BANDWIDTH` | 未测试（CPU 带宽限额） |
| `SYSVIPC` | 未测试；`IPC_NS` 已由 `POSIX_MQUEUE` 满足 |
| `CGROUP_PIDS` | 与 vendor `HW_CGROUP_PIDS` 重复注册 `SUBSYS(pids)`，编译冲突 |

## 2. 内核补丁

1. `net/netfilter/xt_qtaguid.c`：非 active 接口不再 `dev_get_stats()`，避免容器
   veth 删除后 panic。
2. `kernel/cgroup.c`：`noprefix` 挂载的 cgroup v1 增加带前缀别名文件（4.9 移植）。
3. `drivers/block/loop.c`：拒绝 `LOOP_SET_DIRECT_IO`，强制 Droidspaces 走 buffered
   loop。原因：F2FS 后备文件上的 direct I/O 对 ext4 读取 superblock 的小块非对齐
   读返回 EIO，导致 `mount ... Invalid argument`。
4. `ReSukiSU/kernel/supercalls.c` + `throne_tracker.c`：修复管理器掉 root。
   - Manager 每次 prctl 探测都会安装一个新的 `[ksu_driver]` fd（实测 1002 个），
     改为进程内已有 fd 时跳过；
   - reboot 调试兜底不再把任意 uid 提升为 manager（曾把 uid 0 写成 manager，
     导致真正的 Manager uid 10132 被 `permission denied`）；
   - packages.list 解析为空时不再误清除 manager uid；
   - Manager APK 通过 prctl 时可以修正被写错的 manager uid。

## 3. 构建（WSL）

```bash
cd /home/sorado/nova3i-kirin710-bakasu/android_kernel_huawei_kirin710_BakaSU-Legacy-ReSukiSU
git switch DroidSpaces-OSS
BUILD_JOBS=16 ./build_droidspaces_wsl.sh
```

产物（git-ignored）：

- `Kirin710_EMUI_9.1.0_DroidSpaces-enforcing.img`
- `Kirin710_EMUI_9.1.0_DroidSpaces-permissive.img`

## 4. 真机验证结果

`droidspaces check`（v7.3.0）：MUST HAVE 全部 ✓；cgroup v2/namespace、devtmpfs、
loop、ext4、FUSE、OverlayFS、IPv6 NAT、内存/swap 限额、CPU 绑定、进程限制、
Sandboxing 均 ✓；new mount API ✗（4.9 正常）；macvlan、CPU 限额 ✗。

容器（Debian 13 trixie，systemd）：

| 功能 | 结果 |
|------|------|
| systemd / PID 1 | ✅ |
| PID/mount/UTS/IPC/net/cgroup 命名空间 | ✅ |
| NAT 网络 | ✅（eth0 172.28.160.240/16，网关 172.28.0.1，DNS，HTTP/HTTPS） |
| 宿主 ↔ 容器 | ✅ |
| loop/ext4 镜像 | ✅（buffered loop） |
| 磁盘 I/O | ✅（约 124 MB/s） |
| stop/start/restart | ✅ |
| CPU 绑定 `--cpuset-cpus` | ✅ |
| 内存限额 `--memory` | ✅（cgroup v1 memory，info 显示用量/限额；OOM 正常触发） |
| pids 限额 | ⚠️ 未生效（vendor pids 与 Droidspaces 的 cgroup v2 pids 不匹配） |
| 容器内 Docker | ✅（`--force-cgroupv1` 下 dockerd、bridge、overlay2 正常，容器可运行） |
| Docker Hub 拉取 | ⚠️ 本网络到 registry-1.docker.io 超时（IPv4 199.96.58.105 也不通），需配置镜像源 |
| 内核稳定性 | ✅ 无 panic/oops |

### 4.1 内存限额 OOM 注意

用 900MB tmpfs 写入 768MB 限额容器时，memcg OOM 正常触发，但 OOM killer
选中了容器的 systemd（score 3），容器随即退出。说明限额生效，但 init 没有被
保护；对生产容器建议设置合理的限额并避免 init 参与 OOM 竞争。

### 4.2 容器内 Docker 需要 cgroup v1

在 cgroup v2 下 runc 会调用 `bpf_prog_query(BPF_CGROUP_DEVICE)`，4.9 内核返回
`EINVAL`，Docker 容器起不来。启动容器时加 `--force-cgroupv1`（或配置
`force_cgroupv1=1`）后 Docker 正常。

## 5. 已知限制

- Docker Hub 在本网络不可达；使用镜像加速器或私有 registry。
- pids 限额未生效（vendor `HW_CGROUP_PIDS`）。
- 无 CFS CPU 带宽限额、无 SysV IPC；macvlan/gateway 未验证。
- 容器内 VPN 需要 `/dev/net/tun` 节点（`mknod /dev/net/tun c 10 200`）。
- 管理器掉 root：已定位为 manager uid 被 reboot 调试兜底写成 uid 0，
  以及 prctl bootstrap 的 fd 泄漏（一个进程 1002 个 `[ksu_driver]` fd）。
  修复见补丁 4（safe8 测试镜像）。若仍复现，请在重启前抓 `dmesg`/`logcat`。

## 6. 回退

```bash
git switch resukisu-4.1.0
git switch EMUI9.1.0
```

刷机回退使用仓库根目录的
`Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img` / `-permissive.img`。

## 7. 提交历史

- `8505132d8` 首版全量配置（bootloop，历史记录）
- `d5ad0ca81` 构建脚本与文档
- `98d88e357` 收敛 safe1
- `631f935cc` pstore 定位与 safe1 验证
- `a5cb67858` safe4（netns+veth+memcg）
- 本次提交：bridge + buffered loop + Docker 验证
