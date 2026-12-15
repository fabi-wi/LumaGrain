#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
clang++ -std=c++17 -O3 -ffast-math -mmacosx-version-min=14.0 -I Sources -c Sources/Engine.cpp -o .build/Engine.o
swift Scripts/Chart.swift
cp Resources/Emulsion.h .build/
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -import-objc-header Sources/Engine.h Sources/Film.swift Tests/Checks.swift .build/Engine.o -lc++ -o .build/checks
.build/checks
