#!/bin/bash
# Ten sam silnik, biblioteka i głos co w telefonie, uruchomione w symulatorze iPhone'a.
set -euo pipefail
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
lib=Libs/sherpa-onnx.xcframework/ios-arm64_x86_64-simulator
ort=Libs/onnxruntime.xcframework/ios-arm64_x86_64-simulator
swiftc -O -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator" Sources/Speech.swift Sources/Phrases.swift Tests/voice/main.swift -o /tmp/glos \
  -import-objc-header Pager-Bridging.h -Xcc -I"$lib/Headers" "$lib/libsherpa-onnx.a" "$ort/onnxruntime.a" -lc++ -framework Foundation -framework CoreML
phone=$(xcrun simctl list devices available | grep -E '^ +iPhone' | head -1 | grep -oE '[0-9A-F-]{36}')
xcrun simctl boot "$phone"
xcrun simctl bootstatus "$phone" -b > /dev/null
xcrun simctl spawn "$phone" /tmp/glos "$PWD/Libs/glos"
xcrun simctl shutdown "$phone"
