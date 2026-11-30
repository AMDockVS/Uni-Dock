#!/bin/bash
# Builds the Uni-Dock binary that is published: one file for every NVIDIA GPU generation that
# CUDA 12.9 compiles for, needing only glibc >= 2.17 and an NVIDIA driver at run time.
#
# Usage: build_release.sh <output directory>
#
# Needs: Linux x86-64, micromamba (set $MICROMAMBA if it is not on PATH), git, python3, internet.
# The compilers are the ones pinned in toolchain-linux-64.lock, installed in a temporary folder.
set -euo pipefail

out="$(mkdir -p "${1:?usage: build_release.sh <output directory>}" && cd "$1" && pwd)"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source="$(dirname "$here")"
mamba="${MICROMAMBA:-micromamba}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
tools="$work/tools"
build="$work/build"

"$mamba" create -y -q -r "$work/mamba" -p "$tools" --file "$here/toolchain-linux-64.lock"
export PATH="$tools/bin:/usr/bin:/bin"
unset CFLAGS CXXFLAGS LDFLAGS CPPFLAGS NVCC_PREPEND_FLAGS NVCC_APPEND_FLAGS

# Keep the paths of the machine that builds out of the binary.
map=("-ffile-prefix-map=$source=unidock" "-ffile-prefix-map=$build=build" "-ffile-prefix-map=$tools=tools")
cuda_map=()
for flag in "${map[@]}"; do cuda_map+=(-Xcompiler "$flag"); done
gcc="$tools/bin/x86_64-conda-linux-gnu"
gomp="$("$gcc-gcc" -print-file-name=libgomp.a)"

cmake -S "$source" -B "$build" \
  -DCMAKE_BUILD_TYPE=Release -DFETCH_BOOST=ON -DBUILD_SHARED_LIBS=OFF \
  -DCMAKE_C_COMPILER="$gcc-gcc" -DCMAKE_CXX_COMPILER="$gcc-g++" \
  -DCMAKE_CUDA_COMPILER="$tools/bin/nvcc" -DCMAKE_CUDA_HOST_COMPILER="$gcc-g++" \
  -DCMAKE_CUDA_ARCHITECTURES=all \
  -DCMAKE_C_FLAGS="${map[*]}" -DCMAKE_CXX_FLAGS="${map[*]}" \
  -DCMAKE_CUDA_FLAGS="--threads 6 ${cuda_map[*]}" \
  -DCMAKE_EXE_LINKER_FLAGS="-static-libstdc++ -static-libgcc" -DCMAKE_SKIP_RPATH=ON \
  -DOpenMP_CXX_FLAGS=-fopenmp -DOpenMP_CXX_LIB_NAMES=gomp -DOpenMP_gomp_LIBRARY="$gomp"
cmake --build "$build" --target unidock -j "${JOBS:-4}"

binary="$build/unidock"
"$gcc-strip" "$binary"
patchelf --remove-rpath "$binary"
python3 - "$binary" "$tools/lib" <<'PY'
# patchelf drops the RPATH entry but leaves its text in the file.
import sys
path, text = sys.argv[1], sys.argv[2].encode() + b"\0"
data = open(path, "rb").read()
open(path, "wb").write(data.replace(text, b"\0" * len(text)))
PY

# Refuse to hand over a file that would not run elsewhere.
glibc="$("$gcc-objdump" -T "$binary" | grep -o 'GLIBC_[0-9.]*' | sort -Vu | tail -1)"
[ "$glibc" = GLIBC_2.17 ] || { echo "needs $glibc, not GLIBC_2.17" >&2; exit 1; }
extra="$(readelf -d "$binary" | grep NEEDED | grep -vE 'lib(rt|pthread|dl|m|c)\.so|ld-linux' || true)"
[ -z "$extra" ] || { echo "unexpected libraries: $extra" >&2; exit 1; }
math="$(readelf --dyn-syms -W "$binary" | awk '$7 == "UND" { sub(/@.*/, "", $8); print $8 }' |
  grep -xE '(exp|exp2|expm1|log|log2|log10|log1p|pow|sin|cos|sincos|tan|asin|acos|atan|atan2|sinh|cosh|tanh|cbrt|hypot)f?' || true)"
[ -z "$math" ] || { echo "takes math functions from the system, see src/math/README.md: "$math >&2; exit 1; }
if readelf -d "$binary" | grep -qE 'RPATH|RUNPATH'; then echo "has an RPATH" >&2; exit 1; fi
if grep -qaF -e "$work" -e "$source" -e "$HOME/" "$binary"; then echo "has local paths" >&2; exit 1; fi

version="$("$binary" --version | sed 's/^Uni-Dock v//; s/+/-/')"
name="unidock-$version-linux-x86_64"
install -m 755 "$binary" "$out/$name"
(cd "$out" && sha256sum "$name" | tee "$name.sha256")
