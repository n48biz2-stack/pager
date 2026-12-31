#!/bin/bash
set -euo pipefail
Libs/tmp/py/bin/pip install -q gguf numpy
curl -fsSL --retry 4 -o Libs/tmp/vocab.gguf https://raw.githubusercontent.com/ggml-org/llama.cpp/b13842/models/ggml-vocab-llama-bpe.gguf
Libs/tmp/py/bin/python Tests/tiny.py Libs/tmp/vocab.gguf Libs/tmp/tiny.gguf
fw="$PWD/Libs/llama.xcframework/macos-arm64_x86_64"
swiftc -O Sources/Llama.swift Sources/Parser.swift Sources/When.swift Sources/Lista.swift Sources/Board.swift Sources/Phrases.swift Sources/Talk.swift Tests/llama/main.swift -o /tmp/model -F "$fw" -framework llama -Xlinker -rpath -Xlinker "$fw"
/tmp/model Libs/tmp/tiny.gguf
