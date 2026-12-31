#!/bin/sh
# Build the iOS simulator framework and run the AU state restore checks
# inside the booted iPhone simulator.
set -eu
ROOT="$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SIM="${SIMULATOR_UDID:-}"
if [ -z "$SIM" ]; then
    SIM="$(xcrun simctl list devices booted | sed -n 's/.*(\([A-F0-9-]\{36\}\)).*/\1/p' | head -n 1)"
fi
if [ -z "$SIM" ]; then
    echo "No booted iOS simulator. Boot one, or set SIMULATOR_UDID."
    exit 1
fi

DERIVED="${DERIVED_DATA:-/tmp/f16-au-state-tests}"
xcodebuild \
    -project "$ROOT/F16/AudioUnit/F16.xcodeproj" \
    -scheme F16Framework \
    -configuration Debug \
    -destination "platform=iOS Simulator,id=$SIM" \
    -derivedDataPath "$DERIVED" \
    build \
    CODE_SIGNING_ALLOWED=NO \
    CODE_SIGNING_REQUIRED=NO \
    CODE_SIGN_IDENTITY="" >/tmp/f16_au_state_build.log

FRAMEWORK_DIR="$DERIVED/Build/Products/Debug-iphonesimulator"
if [ ! -d "$FRAMEWORK_DIR/F16Framework.framework" ]; then
    echo "F16Framework.framework was not found in $FRAMEWORK_DIR"
    tail -n 40 /tmp/f16_au_state_build.log
    exit 1
fi

SDK="$(xcrun --sdk iphonesimulator --show-sdk-path)"
OUT="/tmp/f16_au_state_restore_test"
xcrun --sdk iphonesimulator clang++ -std=c++17 -fobjc-arc -g \
    -target arm64-apple-ios15.0-simulator \
    -isysroot "$SDK" \
    -framework Foundation \
    -framework AudioToolbox \
    -framework AVFoundation \
    -framework CoreAudioKit \
    -F "$FRAMEWORK_DIR" \
    -framework F16Framework \
    -I "$ROOT/F16/AudioUnit/F16Framework" \
    -Wl,-rpath,"$FRAMEWORK_DIR" \
    "$ROOT/tests/au_state_restore_test.mm" \
    -o "$OUT"

codesign -s - --force "$OUT" >/dev/null
xcrun simctl spawn "$SIM" "$OUT" \
    "$ROOT/tests/f16_1.2.0_fullState.plist" \
    "$ROOT/tests/f16_1.2.0_fullStateForDocument.plist"
