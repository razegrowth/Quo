#!/bin/zsh
# Run destructive state tests only on a fresh, disposable simulator.
set -euo pipefail
cd "$(dirname "$0")"
xcodegen generate
simulator=$(xcrun simctl create "QuoRegression-$$" "${QUO_DEVICE_TYPE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17}" "${QUO_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-26-5}")
cleanup_simulator() {
    xcrun simctl shutdown "$simulator" 2>/dev/null || true
    xcrun simctl delete "$simulator"
}
trap cleanup_simulator EXIT
xcodebuild test -project Quo.xcodeproj -scheme Quo \
    -destination "platform=iOS Simulator,id=$simulator" -derivedDataPath build-sim \
    -parallel-testing-enabled NO QUO_CLOUDKIT=NO CODE_SIGNING_ALLOWED=NO ENABLE_TESTABILITY=YES
