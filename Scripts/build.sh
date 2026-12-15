#!/bin/bash
# Local ad-hoc build for the current Mac architecture.
set -euo pipefail
cd "$(dirname "$0")/.."
app=".build/LumaGrain.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/AppIcon.iconset
clang++ -std=c++17 -O3 -ffast-math -mmacosx-version-min=14.0 -I Sources -c Sources/Engine.cpp -o .build/Engine.o
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Engine.h \
  Sources/*.swift .build/Engine.o -lc++ -o "$app/Contents/MacOS/LumaGrain"
swift Scripts/Icon.swift
swift Scripts/Chart.swift
cp .build/Calibration.png Resources/Emulsion.h "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
