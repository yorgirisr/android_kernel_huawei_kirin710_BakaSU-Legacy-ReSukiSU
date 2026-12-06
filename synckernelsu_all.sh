#!/bin/sh
set -eu

# Keep the original KernelSU submodule as a reference.  The build uses the
# pinned ReSukiSU v4.1.0 source in ReSukiSU/kernel.
exec "$(dirname "$0")/setup_resukisu.sh"
