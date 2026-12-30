#!/bin/bash
# Pobiera bibliotekę głosu i sam głos. Sumy kontrolne pilnują, żeby pliki były tymi, które sprawdziłem.
set -euo pipefail
base=https://github.com/k2-fsa/sherpa-onnx/releases/download
mkdir -p Libs/tmp
get() { curl -fsSL --retry 4 -o "Libs/tmp/$3" "$base/$1/$3"; echo "$2  Libs/tmp/$3" | shasum -a 256 -c -; }
get v1.13.2 2886a04df4f8d5066c6c8b6e712278d65d7b60fc9e45990223df50262861d38b sherpa-onnx-v1.13.2-ios.tar.bz2
get tts-models 82fa96f91c4ef8abaae3a14a3f4153facf88bed821d1f7331cec2700f432c427 sherpa-onnx-supertonic-3-tts-int8-2026-05-11.tar.bz2
for f in Libs/tmp/*.tar.bz2; do tar xjf "$f" -C Libs/tmp; done
mv Libs/tmp/build-ios/sherpa-onnx.xcframework Libs/
cp -R Libs/tmp/build-ios/ios-onnxruntime/1.17.1/onnxruntime.xcframework Libs/
mv Libs/tmp/sherpa-onnx-supertonic-3-tts-int8-2026-05-11 Libs/glos
ls Libs Libs/glos
python3 -m venv Libs/tmp/py
Libs/tmp/py/bin/pip install -q onnx
Libs/tmp/py/bin/python Tests/strip.py Libs/glos/vocoder.int8.onnx
