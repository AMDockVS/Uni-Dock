# Math functions compiled into Uni-Dock

Uni-Dock calls `exp`, `expf`, `pow`, `sinf`, `cosf`, `sincosf` and `acosf` on the CPU, to build the tables and the
starting conformations that the GPU search uses. glibc changes the last digits of these functions from one version to
another, and some of them with the CPU, so the same binary gave other scores on another Linux release. Compiling them in
removes that dependency. `sqrt` and `sqrtf` stay the system's: IEEE 754 fixes their result.

`musl/` holds unmodified files of [musl](https://musl.libc.org) 1.2.5 (`musl-1.2.5.tar.gz`, SHA-256
`a9a118bbe84d8764da0ea0d28b3ab3fae8477fc7e4085d90102b8596fc7c75e4`), under the licenses in `musl/COPYRIGHT`.
They come from `src/math`, except `libm.h` (`src/internal`) and `fp_arch.h` (`arch/generic`).
`shim.h` lets them compile outside musl. Changing these files, or their flags in `CMakeLists.txt`, changes the scores.
