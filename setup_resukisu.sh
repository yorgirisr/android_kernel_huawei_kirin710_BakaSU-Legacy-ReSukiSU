#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
link="$root/drivers/kernelsu"

test -d "$root/ReSukiSU/kernel"

if [ -e "$link" ] && [ ! -L "$link" ]; then
	echo "$link exists and is not a symlink; refusing to replace it" >&2
	exit 1
fi

ln -sfn ../ReSukiSU/kernel "$link"
echo "drivers/kernelsu -> ../ReSukiSU/kernel"
