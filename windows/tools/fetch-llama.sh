#!/bin/bash
# Downloads llama.cpp b13723 for Windows (the same build as the Mac app) into windows/native/
# and checks each zip's SHA-256. Not committed; run once after cloning, and in CI.
#   x64:   Vulkan build (NVIDIA, AMD, Intel GPUs) with every CPU backend
#   arm64: CPU build
set -euo pipefail
cd "$(dirname "$0")/.."

TAG="b13723"
fetch() {
  local name="$1" sha="$2" rid="$3"
  local dest="native/$rid"
  if [ -f "$dest/.tag" ] && [ "$(cat "$dest/.tag")" = "$TAG-$name" ]; then
    echo "llama.cpp $TAG $name already present"
    return
  fi
  local tmp; tmp="$(mktemp -d)"
  local zip="llama-$TAG-bin-$name.zip"
  echo "==> Downloading $zip"
  curl -fL --progress-bar -o "$tmp/$zip" "https://github.com/ggml-org/llama.cpp/releases/download/$TAG/$zip"
  local actual; actual=$(shasum -a 256 "$tmp/$zip" 2>/dev/null | awk '{print $1}' || sha256sum "$tmp/$zip" | awk '{print $1}')
  if [ "$actual" != "$sha" ]; then echo "Digest mismatch for $zip: expected $sha, got $actual" >&2; exit 1; fi
  rm -rf "$dest"; mkdir -p "$dest"
  # Only the libraries the app loads: llama, ggml and its backends, OpenMP.
  if command -v unzip >/dev/null; then
    unzip -q -j "$tmp/$zip" 'llama.dll' 'ggml*.dll' 'libomp*.dll' -d "$dest"
  else
    7z e -y -bso0 "$tmp/$zip" -o"$dest" 'llama.dll' 'ggml*.dll' 'libomp*.dll' >/dev/null
  fi
  rm -f "$dest/ggml-rpc.dll"
  echo "$TAG-$name" > "$dest/.tag"
  rm -rf "$tmp"
  ls "$dest"
}

fetch win-vulkan-x64 739307e99597efa807d3690d4a3ead65d5a2239006b55f6073b507b4a58776a0 win-x64
fetch win-cpu-arm64 40e3019c211d8b07ffbd52aca1476ef9c6e9da045c292cbae55193c8a1ba52f8 win-arm64
