#!/usr/bin/env bash
# One-time setup for convert_hf_apple.py: a Python venv with the pinned packages and llama.cpp at the build Tonamox
# runs, so the GGUF files it writes load in the app. Downloads PyTorch, transformers and the llama.cpp sources
# (several GB) into the ignored work dir tools/convert/.
#
# Usage: scripts/convert/setup.sh [--print-config]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="${REPO_ROOT:-$(cd "$HERE/../.." && pwd)}"
WORK_DIR="${WORK_DIR:-$REPO_ROOT/tools/convert}"
REQUIREMENTS="${REQUIREMENTS:-$HERE/requirements.txt}"
PINNED="$REPO_ROOT/Sources/TonamoxCore/ModelCompatibility/PinnedRuntimes.swift"
PYTHON="${PYTHON:-/opt/homebrew/bin/python3.12}"

# The tag lives only in PinnedRuntimes.llamaCppBuild; a copy here would drift.
LLAMA_CPP_TAG="$(sed -n 's/.*static let llamaCppBuild = "\(b[0-9]*\)".*/\1/p' "$PINNED" | head -1)"
if [ -z "$LLAMA_CPP_TAG" ]; then
    echo "No se encontró llamaCppBuild en $PINNED." >&2
    exit 1
fi

if [ "${1:-}" = "--print-config" ]; then
    echo "llama_cpp_tag=$LLAMA_CPP_TAG"
    echo "work_dir=$WORK_DIR"
    echo "requirements=$REQUIREMENTS"
    exit 0
fi

PIN='^[A-Za-z0-9_.-]+(\[[A-Za-z0-9_,.-]+\])?==[^ ]+'
entries="$(grep -Ev '^[[:space:]]*(#|$)' "$REQUIREMENTS" || true)"
unpinned="$(printf '%s\n' "$entries" | grep -Ev "$PIN" | grep -v '^$' || true)"
if [ -z "$entries" ] || [ -n "$unpinned" ]; then
    echo "$REQUIREMENTS no tiene todas las versiones fijadas (name==version por línea). Genéralo con pip freeze" >&2
    echo "desde el venv que funciona; ver la cabecera del archivo. Sin fijar:" >&2
    printf '%s\n' "${unpinned:-(ninguna línea)}" >&2
    exit 1
fi

if ! "$PYTHON" -c 'import sys; sys.exit(sys.version_info < (3, 10))' 2>/dev/null; then
    echo "Se necesita Python 3.10 o posterior (PYTHON=$PYTHON)." >&2
    exit 1
fi

mkdir -p "$WORK_DIR"
cd "$WORK_DIR"
if [ -d llama.cpp ]; then
    current="$(git -C llama.cpp describe --tags --exact-match 2>/dev/null || echo unknown)"
    if [ "$current" != "$LLAMA_CPP_TAG" ]; then
        echo "llama.cpp en $WORK_DIR/llama.cpp está en $current y la app usa $LLAMA_CPP_TAG. Bórralo y repite." >&2
        exit 1
    fi
fi
if [ ! -d venv ]; then
    "$PYTHON" -m venv venv
fi
# shellcheck disable=SC1091
source venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -r "$REQUIREMENTS"

if [ ! -d llama.cpp ]; then
    git clone --depth 1 --branch "$LLAMA_CPP_TAG" https://github.com/ggml-org/llama.cpp.git llama.cpp
fi
python -m pip install -r llama.cpp/requirements/requirements-convert_hf_to_gguf.txt
cmake -S llama.cpp -B llama.cpp/build -DCMAKE_BUILD_TYPE=Release -DLLAMA_CURL=OFF
# llama-completion (not llama-cli) prints an end-of-text marker, which the EOS smoke check needs.
cmake --build llama.cpp/build --config Release --target llama-quantize llama-completion -j

echo
echo "Listo. Activa el entorno con: source $WORK_DIR/venv/bin/activate"
echo "Para repos con licencia (p. ej. Llama 3.2): hf auth login"
