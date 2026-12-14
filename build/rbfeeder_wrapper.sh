#!/usr/bin/env bash

# amd64 runs armhf through QEMU; armhf and arm64 run their native binary.
# All command line arguments passed to this script are passed directly to rbfeeder.

if [ "$(dpkg --print-architecture)" = "arm64" ]; then
    rbfeeder_bin=/usr/bin/rbfeeder_arm64
else
    rbfeeder_bin=/usr/bin/rbfeeder_armhf
fi
rbfeeder_preload=/usr/lib/rbfeeder/librbfeeder_fixcputemp.so

if "$rbfeeder_bin" --no-start --version >/dev/null 2>&1; then
    LD_PRELOAD="$rbfeeder_preload" "$rbfeeder_bin" "$@"
elif qemu-arm-static "$rbfeeder_bin" --no-start --version >/dev/null 2>&1; then
    qemu-arm-static -E LD_PRELOAD="$rbfeeder_preload" "$rbfeeder_bin" "$@"
else
    for i in {1..5}; do
        echo "FATAL: Could not run rbfeeder natively or via qemu!" | mawk -W interactive '{printf "%c[34m[radarbox-feeder]%c[0m %s\n", 27, 27, $0}'
    done
    kill 1
    exit 1
fi
