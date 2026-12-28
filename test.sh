#!/bin/zsh
# Runs the scanner, cleanup and safety checks in a temporary folder.
set -e
cd "${0:h}"
mkdir -p build
swiftc -O -wmo -swift-version 5 Sources/Core/*.swift Tests/main.swift -o build/tests
build/tests
