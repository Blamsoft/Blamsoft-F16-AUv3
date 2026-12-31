#!/bin/sh
# Compile and run the host-free F-16 DSP kernel tests.
# Works on Linux (g++) and macOS (clang++). AddressSanitizer checks leaks
# and reads past the end of an input block.
set -eu
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CXX="${CXX:-g++}"
if ! command -v "$CXX" >/dev/null 2>&1; then
    CXX=clang++
fi

"$CXX" -std=c++17 -DKERNEL_TEST \
    -fsanitize=address,undefined -fno-omit-frame-pointer -g \
    -I"$ROOT/tests/shim" \
    -I"$ROOT/F16/AudioUnit/F16Framework" \
    -x c++ "$ROOT/tests/kernel_block_test.cpp" \
    -x c++ "$ROOT/F16/AudioUnit/F16Framework/vcf.cpp" \
    -x c++ "$ROOT/F16/AudioUnit/F16Framework/circular.cpp" \
    -x c++ "$ROOT/F16/AudioUnit/F16Framework/resample.cpp" \
    -x c++ "$ROOT/F16/AudioUnit/F16Framework/DSPKernel.mm" \
    -lm \
    -o /tmp/f16_kernel_block_test

/tmp/f16_kernel_block_test
