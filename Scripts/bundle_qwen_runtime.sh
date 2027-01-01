#!/bin/bash
set -euo pipefail

app="$1"
identity="$2"
repo="$(cd "$(dirname "$0")/.." && pwd)"
release="3.13.11"
runtime_cache="$repo/build/qwen-runtime"
destination="$app/Contents/Resources/QwenRuntime"
managed="$runtime_cache/python/cpython-$release-macos-aarch64-none"
requirements="$repo/Runtime/Qwen/requirements.txt"
packages="$runtime_cache/packages"
packages_hash="$(shasum -a 256 "$requirements" | awk '{print $1}')"

if ! command -v uv >/dev/null 2>&1; then
  echo "Install uv to bundle the Apple Silicon Qwen runtime." >&2
  exit 1
fi
if [ ! -x "$managed/bin/python3.13" ]; then
  UV_PYTHON_INSTALL_DIR="$runtime_cache/python" uv python install "$release" --no-bin
fi
if [ ! -f "$packages/.requirements-sha256" ] || [ "$(cat "$packages/.requirements-sha256")" != "$packages_hash" ]; then
  temporary="$(mktemp -d "$runtime_cache/packages.XXXXXX")"
  trap 'rm -rf "$temporary"' EXIT
  uv pip install --python "$managed/bin/python3.13" --target "$temporary" --only-binary :all: --no-deps -r "$requirements"
  printf '%s\n' "$packages_hash" > "$temporary/.requirements-sha256"
  rm -rf "$packages"
  mv "$temporary" "$packages"
fi

mkdir -p "$destination/bin" "$destination/lib/python3.13/site-packages"
cp -p "$managed/bin/python3.13" "$destination/bin/python3.13"
find "$managed/lib" -maxdepth 1 -type f -name '*.dylib' -exec cp -p {} "$destination/lib/" \;
rsync -a --exclude 'site-packages/' --exclude '__pycache__/' "$managed/lib/python3.13/" "$destination/lib/python3.13/"
rsync -a --exclude 'bin/' --exclude '__pycache__/' --exclude '.requirements-sha256' "$packages/" "$destination/lib/python3.13/site-packages/"
if [ -d "$managed/share" ]; then cp -R "$managed/share" "$destination/"; fi
cp "$repo/Runtime/Qwen/worker.py" "$destination/worker.py"

python3 "$repo/Scripts/macos_bundle.py" relocate "$destination"

while IFS= read -r -d '' binary; do
  codesign --force --sign "$identity" "$binary"
done < <(find "$destination/lib" -type f \( -name '*.dylib' -o -name '*.so' \) -print0)
codesign --force --sign "$identity" "$destination/bin/python3.13"
"$destination/bin/python3.13" -I -B -c 'import sys, sysconfig, mlx.core; assert sysconfig.get_config_var("BINDIR") == sys.base_prefix + "/bin"; from transformers import AutoTokenizer, WhisperFeatureExtractor'
