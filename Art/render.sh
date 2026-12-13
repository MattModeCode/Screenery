#!/bin/bash
set -euo pipefail
mkdir -p build/art
clang++ -O3 -std=c++17 Art/Paint.cpp -framework CoreGraphics -framework ImageIO -framework CoreFoundation -o build/paint
pids=()
for i in 0 1 2 3; do
    build/paint "$i" "${1:-2.4}" "build/art/$i.jpg" &
    pids+=($!)
done
for id in "${pids[@]}"; do wait "$id"; done
