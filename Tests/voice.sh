#!/bin/bash
set -euo pipefail
mac=Libs/tmp/sherpa-onnx-v1.13.2-macos-xcframework-static/sherpa-onnx.xcframework/macos-arm64_x86_64
swiftc -O Sources/Speech.swift Sources/Phrases.swift Tests/voice/main.swift -o /tmp/glos \
  -import-objc-header Pager-Bridging.h -Xcc -I"$mac/Headers" \
  "$mac/libsherpa-onnx.a" Libs/onnxruntime.xcframework/macos-arm64_x86_64/onnxruntime.a -lc++ -framework Foundation -framework CoreML
/tmp/glos
