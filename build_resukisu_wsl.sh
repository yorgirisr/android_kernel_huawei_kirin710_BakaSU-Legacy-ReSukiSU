#!/bin/bash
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

test -f out/arch/arm64/boot/Image.gz

cp out/arch/arm64/boot/Image.gz Image.gz

base_args=(
	--kernel Image.gz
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
	--output Kirin710_EMUI_9.1.0_ReSukiSU-enforcing.img
tools/mkbootimg "${base_args[@]}" --cmdline "$permissive_cmdline" \
	--output Kirin710_EMUI_9.1.0_ReSukiSU-permissive.img

sha256sum Image.gz Kirin710_EMUI_9.1.0_ReSukiSU-*.img > SHA256SUMS
