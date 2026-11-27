#!/usr/bin/env bash
# Starts voice typing and resume reading (Runs 143-144, API.md 81):
#   1. whisper.cpp's server with large-v3-turbo on the Apple GPU (:8766)
#   2. the assist service the backend calls (:8765)
# First time only:
#   brew install whisper-cpp
#   mkdir -p ~/.cache/whisper-cpp && curl -L -o ~/.cache/whisper-cpp/ggml-large-v3-turbo-q5_0.bin \
#     https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo-q5_0.bin
#   cd pipeline && /opt/anaconda3/bin/python3 -m venv .venv-assist \
#     && .venv-assist/bin/pip install faster-whisper "av>=13,<16" pypdf python-docx
set -euo pipefail
cd "$(dirname "$0")/../pipeline"
MODEL="${WHISPER_MODEL:-$HOME/.cache/whisper-cpp/ggml-large-v3-turbo-q5_0.bin}"
if command -v whisper-server >/dev/null && [[ -f "$MODEL" ]]; then
  if ! curl -s -o /dev/null http://127.0.0.1:8766/; then
    echo "starting whisper.cpp (large-v3-turbo, GPU) on :8766"
    whisper-server -m "$MODEL" --host 127.0.0.1 --port 8766 --convert -t 4 >/tmp/tio-whisper.log 2>&1 &
  fi
else
  echo "note: whisper.cpp or its model is missing; voice typing uses the slower CPU fallback"
fi
if [[ ! -x .venv-assist/bin/python ]]; then
  echo "pipeline/.venv-assist is missing; see the comment at the top of this script."
  exit 1
fi
exec .venv-assist/bin/python -m talkitout_pipeline.assist_server
