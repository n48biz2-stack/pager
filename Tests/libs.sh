#!/bin/bash
# Pobiera bibliotekę głosu i sam głos. Sumy kontrolne pilnują, żeby pliki były tymi, które sprawdziłem.
set -euo pipefail
base=https://github.com/k2-fsa/sherpa-onnx/releases/download
mkdir -p Libs/tmp
get() { curl -fsSL --retry 4 -o "Libs/tmp/$3" "$base/$1/$3"; echo "$2  Libs/tmp/$3" | shasum -a 256 -c -; }
get v1.13.2 2886a04df4f8d5066c6c8b6e712278d65d7b60fc9e45990223df50262861d38b sherpa-onnx-v1.13.2-ios.tar.bz2
get tts-models 845e1f7a0aada0797085ed68364b220dbb35768b30d85412486d2895008d2eb1 vits-piper-pl_PL-jarvis_wg_glos-medium.tar.bz2
curl -fsSL --retry 4 -o Libs/tmp/llama.zip https://github.com/ggml-org/llama.cpp/releases/download/b13842/llama-b13842-xcframework.zip
echo "b373c998a83fb08d96d9848486055759cb692fab52154ad74881fb414a046cd7  Libs/tmp/llama.zip" | shasum -a 256 -c -
unzip -q Libs/tmp/llama.zip -d Libs/tmp
mv Libs/tmp/build-apple/llama.xcframework Libs/
for f in Libs/tmp/*.tar.bz2; do tar xjf "$f" -C Libs/tmp; done
mv Libs/tmp/build-ios/sherpa-onnx.xcframework Libs/
cp -R Libs/tmp/build-ios/ios-onnxruntime/1.17.1/onnxruntime.xcframework Libs/
mv Libs/tmp/vits-piper-pl_PL-jarvis_wg_glos-medium Libs/glos
ls Libs Libs/glos
python3 -m venv Libs/tmp/py
Libs/tmp/py/bin/pip install -q onnx
Libs/tmp/py/bin/python Tests/strip.py Libs/glos/pl_PL-jarvis_wg_glos-medium.onnx
