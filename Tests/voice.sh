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
mkdir -p Libs/tmp/proba
xcrun simctl spawn "$phone" /tmp/glos "$PWD/Libs/glos" "$PWD/Libs/tmp/proba"
for i in 0 1 2; do afconvert -f m4af -d aac@22050 -b 32000 -c 1 "Libs/tmp/proba/proba$i.wav" "Libs/tmp/proba/$i.m4a"; echo "PROBA$i $(base64 -i "Libs/tmp/proba/$i.m4a" | tr -d '\n')"; done
xcrun simctl shutdown "$phone"
