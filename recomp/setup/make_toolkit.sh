#!/bin/bash
# make_toolkit.sh <out.tar.xz>: the compiler and Python an app carries so setup needs nothing else on the player's Mac.
# Open source only: LLVM (Apache 2.0 with LLVM exception), CPython (PSF), Capstone (BSD).
set -euo pipefail
OUT="$1"; ARCH="${TOOLKIT_ARCH:-$(uname -m)}"; CACHE="${TOOLKIT_CACHE:-$HOME/ProjectBuilds/_toolkit/cache}"; mkdir -p "$CACHE"
case "$ARCH" in
  arm64)
    LLVM=LLVM-23.1.5-macOS-ARM64.tar.zst; LLVM_URL=https://github.com/llvm/llvm-project/releases/download/llvmorg-23.1.5/$LLVM
    PY=cpython-3.12.16+20261026-aarch64-apple-darwin-install_only_stripped.tar.gz; PY_URL=https://github.com/astral-sh/python-build-standalone/releases/download/20261026/$PY
    ;;
  x86_64)
    LLVM=LLVM-19.1.7-macOS-X64.tar.xz; LLVM_URL=https://github.com/llvm/llvm-project/releases/download/llvmorg-19.1.7/$LLVM
    PY=cpython-3.12.16+20261211-x86_64-apple-darwin-install_only_stripped.tar.gz; PY_URL=https://github.com/astral-sh/python-build-standalone/releases/download/20261211/$PY
    ;;
  *)
    echo "unsupported toolkit architecture: $ARCH" >&2; exit 1
    ;;
esac
[ -f "$CACHE/$LLVM" ] || curl -fL -o "$CACHE/$LLVM" "$LLVM_URL"
[ -f "$CACHE/$PY" ] || curl -fL -o "$CACHE/$PY" "$PY_URL"
T="$(mktemp -d "${TMPDIR:-/tmp}/toolkit.XXXXXX")"; trap 'rm -rf "${T:?}"' EXIT
mkdir -p "$T/llvm"
extract_llvm() {
  case "$CACHE/$LLVM" in
    *.tar.zst) zstd --long=31 -dc "$CACHE/$LLVM" | tar -xf - -C "$T/llvm" --strip-components=1 "$@" 2>/dev/null || true ;;
    *) tar -xf "$CACHE/$LLVM" -C "$T/llvm" --strip-components=1 "$@" 2>/dev/null || true ;;
  esac
}
extract_llvm \
  --include='*/bin/clang' --include='*/bin/clang-[0-9]*' --include='*/bin/lld' --include='*/bin/ld64.lld' \
  --include='*/lib/clang/*/include/stdint.h' --include='*/lib/clang/*/include/stddef.h' --include='*/lib/clang/*/include/__stddef_*' \
  --include='*/lib/clang/*/include/stdarg.h' --include='*/lib/clang/*/include/__stdarg_*' \
  --include='*/LICENSE.TXT'
[ -x "$T/llvm/bin/clang" ] && [ -x "$T/llvm/bin/ld64.lld" ] || { echo "the compiler didn't unpack"; exit 1; }
# If clang or ld64.lld links dynamically against bundled LLVM/C++ libraries (@rpath/@loader_path), unpack them too.
if otool -L "$T/llvm/bin/clang" "$T/llvm/bin/ld64.lld" | grep -qE '@(rpath|loader_path)/'; then
  extract_llvm --include='*/lib/*.dylib'
fi
"$T/llvm/bin/clang" --version >/dev/null
"$T/llvm/bin/ld64.lld" --version >/dev/null
tar -xf "$CACHE/$PY" -C "$T"
"$T/python/bin/python3" -m pip install -q --disable-pip-version-check --target "$T/python/lib/python3.12/site-packages" capstone==5.0.7
find "$T/python" -name '__pycache__' -type d -prune -exec rm -rf {} +
P="${T:?}/python"; rm -rf "${P:?}/lib/python3.12/test" "${P:?}/lib/python3.12/idlelib" "${P:?}/lib/python3.12/tkinter" "${P:?}/share"
find "$P/lib" -maxdepth 1 \( -name 'tcl*' -o -name 'tk*' -o -name 'itcl*' \) -exec rm -rf {} +
mkdir -p "$(dirname "$OUT")"
tar -C "$T" -cf - llvm python | xz -T0 -6 > "$OUT"
ls -la "$OUT" | awk '{printf "toolkit: %.0f MB\n", $5 / 1048576}'
