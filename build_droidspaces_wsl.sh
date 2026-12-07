#!/bin/bash
# Build a DroidSpaces-enabled kernel for the Huawei nova3i (Kirin 710).
# Runs entirely inside WSL/Linux; the packed images are git-ignored.
# See docs/DROIDSPACES_NOVA3I.md for the full adaptation notes.
set -euo pipefail

root=$(cd -- "$(dirname -- "$0")" && pwd)
cd "$root"

./setup_resukisu.sh

export PATH="$root/aarch64-linux-android-4.9/bin:$PATH"
export CROSS_COMPILE=aarch64-linux-android-
export ARCH=arm64
export GCC_COLORS=auto
export HOSTCFLAGS="${HOSTCFLAGS:-} -fcommon"

defconfig=${HW_DEFCONFIG:-Nova3i_Kirin710_KSU_defconfig}
jobs=${BUILD_JOBS:-$(nproc)}

make ARCH=arm64 O=out "$defconfig"
make ARCH=arm64 O=out HOSTCFLAGS=-fcommon -j"$jobs"

# Refuse to pack an image whose resolved config lost a required option.
# Only ABI-safe options are required: EMUI loads prebuilt vendor modules, so
# anything that resizes task_struct/struct page/struct sock/net_device must
# stay off (see docs/DROIDSPACES_NOVA3I.md).
required="NAMESPACES PID_NS UTS_NS IPC_NS POSIX_MQUEUE USER_NS \
NET_NS VETH BRIDGE BRIDGE_NETFILTER MEMCG MEMCG_SWAP \
CGROUPS CGROUP_DEVICE CGROUP_FREEZER DEVTMPFS OVERLAY_FS TMPFS_XATTR \
NETFILTER NF_NAT IP_NF_TARGET_MASQUERADE IP6_NF_NAT BLK_DEV_LOOP EXT4_FS"
# MACVLAN and CGROUP_NET_PRIO are untested, CFS_BANDWIDTH/SYSVIPC are
# untested. HW_NETFILTER_MODULE must stay off while NET_NS is on: its
# precompiled assembly uses struct sock offsets from the stock config.
forbidden="SYSVIPC MACVLAN CGROUP_NET_PRIO CFS_BANDWIDTH CGROUP_PIDS \
HW_NETFILTER_MODULE"

missing=0
for sym in $required; do
	if ! grep -qx "CONFIG_${sym}=y" out/.config; then
		echo "missing kernel option: CONFIG_${sym}" >&2
		missing=1
	fi
done
for sym in $forbidden; do
	# A symbol that is not mentioned at all is off too: Kconfig removes some
	# options when their dependency (for example BRIDGE) is disabled.
	if grep -qE "^CONFIG_${sym}=[ym]$" out/.config; then
		echo "ABI-risky option must stay off: CONFIG_${sym}" >&2
		missing=1
	fi
done
if ! grep -qx "# CONFIG_ANDROID_PARANOID_NETWORK is not set" out/.config; then
	echo "CONFIG_ANDROID_PARANOID_NETWORK must stay off for container networking" >&2
	missing=1
fi
[ "$missing" -eq 0 ] || { echo "DroidSpaces kernel config check failed" >&2; exit 1; }

test -f out/arch/arm64/boot/Image.gz

base_args=(
	--kernel out/arch/arm64/boot/Image.gz
	--base 0x0
	--tags_offset 0x07A00000
	--kernel_offset 0x00080000
	--ramdisk_offset 0x07c00000
	--header_version 1
	--os_version 9
	--os_patch_level 2019-05-05
)

enforcing_cmdline="loglevel=4 initcall_debug=n page_tracker=on unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 androidboot.selinux=enforcing buildvariant=user"
permissive_cmdline="loglevel=4 initcall_debug=n page_tracker=on unmovable_isolate1=2:192M,3:224M,4:256M printktimer=0xfff0a000,0x534,0x538 androidboot.selinux=permissive buildvariant=user"

tools/mkbootimg "${base_args[@]}" --cmdline "$enforcing_cmdline" \
	--output Kirin710_EMUI_9.1.0_DroidSpaces-enforcing.img
tools/mkbootimg "${base_args[@]}" --cmdline "$permissive_cmdline" \
	--output Kirin710_EMUI_9.1.0_DroidSpaces-permissive.img

ls -l out/arch/arm64/boot/Image.gz Kirin710_EMUI_9.1.0_DroidSpaces-*.img
