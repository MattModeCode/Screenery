#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
for index in 0 1 2 3; do
    if [[ ! -s build/art/$index.jpg ]]; then
        echo "Build the app first to generate build/art/$index.jpg." >&2
        exit 1
    fi
done
swiftc -O -swift-version 5 -module-cache-path build/modules Shared/*.swift Tests/Benchmark.swift -o build/art/benchmark
{
    echo "# macOS $(sw_vers -productVersion), $(uname -m). Leave part of the main desktop visible."
    echo "# GPU n/a means no attributed time. Energy covers this process's CPU, excluding WindowServer."
    echo "preset mode pixels seconds CPU_percent RSS_MiB footprint_MiB CPU_mJ GPU_ms redraws visible battery low_power thermal reduce_motion"
    for index in 0 1 2 3; do
        for mode in play paused redraw; do
            build/art/benchmark "$index" "$mode" "${1:-5}"
        done
    done
} | tee build/benchmark.txt
