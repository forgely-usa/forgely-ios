#!/usr/bin/env bash
# Runs the ForgelyTests unit tests (Epley, conversions, validation, persistence, store, creator stats)
# against the non-UI model layer with a Linux Swift toolchain. The SwiftUI screens need Xcode.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="${1:-$(mktemp -d)}"
mkdir -p "$PKG/Sources/Forgely" "$PKG/Sources/ObsShim/include" "$PKG/Tests/ForgelyTests"
cp "$ROOT"/Forgely/Model/*.swift "$PKG/Sources/Forgely/"
cp "$ROOT"/ForgelyTests/*.swift "$PKG/Tests/ForgelyTests/"
# Some Linux toolchains ship libswiftObservation.so with an unresolved swift::threading::fatal.
cat > "$PKG/Sources/ObsShim/shim.cpp" <<'CPP'
#include <cstdio>
#include <cstdlib>
#include <cstdarg>
namespace swift { namespace threading {
[[noreturn]] void fatal(const char *msg, ...) { va_list ap; va_start(ap, msg); vfprintf(stderr, msg, ap); va_end(ap); abort(); }
} }
extern "C" void obs_shim_anchor(void) {}
CPP
echo 'void obs_shim_anchor(void);' > "$PKG/Sources/ObsShim/include/ObsShim.h"
cat > "$PKG/Package.swift" <<'SWIFT'
// swift-tools-version:5.9
import PackageDescription
let package = Package(name: "Forgely", targets: [
  .target(name: "ObsShim"),
  .target(name: "Forgely", dependencies: ["ObsShim"], swiftSettings: [.unsafeFlags(["-enable-testing"])]),
  .testTarget(name: "ForgelyTests", dependencies: ["Forgely", "ObsShim"])
])
SWIFT
cd "$PKG"
swift build --build-tests
# SampleData.json is looked up in Bundle.main, which is the test binary's folder on Linux.
cp "$ROOT/Forgely/Resources/SampleData.json" "$(swift build --show-bin-path)/"
swift test 2>&1 | tee test.log
grep -Eq "Executed [0-9]+ tests, with 0 failures" test.log
