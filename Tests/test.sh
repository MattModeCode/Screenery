#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/modules
flags=(-swift-version 5 -module-cache-path build/modules)
swiftc "${flags[@]}" Shared/Scene.swift App/Composer.swift Tests/Recipes.swift -o build/tests
build/tests
swiftc "${flags[@]}" Shared/Scene.swift App/Draft.swift Playback/PlaybackStore.swift Tests/Store.swift -o build/store-tests
build/store-tests
if [[ ! -d build/Screenery.app || ! -d build/art ]]; then
    echo 'Run bash package.sh first to generate the app and its artwork.' >&2
    exit 1
fi
swiftc "${flags[@]}" Shared/*.swift App/Desktop.swift Tests/Playback.swift -o build/art/playback
build/art/playback
