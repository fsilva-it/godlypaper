#!/bin/bash
# Runs the test suite with swift-testing.
#
# With full Xcode this is just `swift test`. The Command Line Tools ship
# Testing.framework but don't put it on any default search path (and its
# lib_TestingInterop.dylib lives in a second directory), so we pass the
# paths explicitly. CI (Xcode toolchain) uses plain `swift test`.
set -euo pipefail
cd "$(dirname "$0")/.."

if swift test --list-tests >/dev/null 2>&1; then
    exec swift test "$@"
fi

CLT=/Library/Developer/CommandLineTools
FW="$CLT/Library/Developer/Frameworks"
INTEROP="$CLT/Library/Developer/usr/lib"

exec swift test --disable-xctest --enable-swift-testing \
    -Xswiftc -F -Xswiftc "$FW" \
    -Xlinker -F -Xlinker "$FW" \
    -Xlinker -rpath -Xlinker "$FW" \
    -Xlinker -rpath -Xlinker "$INTEROP" \
    "$@"
