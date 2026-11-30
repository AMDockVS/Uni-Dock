# Uni-Dock

> [!IMPORTANT]
> **This is a modified version of Uni-Dock**, maintained by the [AMDockVS](https://github.com/AMDockVS) developers.
> Uni-Dock was created by DP Technology and its contributors; the original project is
> [dptech-corp/Uni-Dock](https://github.com/dptech-corp/Uni-Dock).
> This fork is not affiliated with or endorsed by them.
> See [what is different](#about-this-fork) and [how to credit the authors](#citation).

<picture><source media="(prefers-color-scheme: dark)" srcset="./unidock/assets/logo-dark.svg"><source media="(prefers-color-scheme: light)" srcset="./unidock/assets/logo.svg"><img alt="Uni-Dock logo" src="./unidock/assets/logo.svg"></picture>

[![DeepModeling](https://img.shields.io/badge/DeepModeling-Incubating_Project-blue)](https://github.com/deepmodeling)

## About this fork

### Why it exists

In Uni-Dock 1.2.0, repeating a GPU batch run with the same `--seed` can give different scores and poses.
A ligand's result depends on which ligands share its GPU batch, and the batches depend on the free GPU memory
and on the order in which parallel threads finish reading the ligands.
This fork removes those dependencies, so that a seeded screen can be repeated.

### What changed

The fork starts from upstream commit [`ebde3b4`](https://github.com/dptech-corp/Uni-Dock/commit/ebde3b4a22c8b2c7b26e523cc15109aab815be21) (version 1.2.0 plus later fixes).

| Area | Upstream | This fork | File (in `unidock/`) |
|---|---|---|---|
| Ligand order | Order in which threads finish parsing | Input order | `src/main/main.cpp` |
| `--max_gpu_memory` | Overwritten with 95% of the free GPU memory | Used when given; otherwise 95% of the free GPU memory | `src/main/main.cpp` |
| GPU random numbers | Depend on the pose's position in the batch | Depend on the pose's position within its own ligand | `src/cuda/monte_carlo.cu` |
| Starting conformations | Drawn from one sequence shared by the batch | Sequence restarted from the seed for each ligand | `src/cuda/monte_carlo.cu` |
| No seed given (or `--seed 0`) | GPU random numbers always use seed 0, so the printed seed cannot repeat the run | All random numbers use the printed seed, so passing it as `--seed` repeats the run | `src/lib/vina.h` |
| Search depth | Largest value in the batch | Each ligand's own value | `src/lib/vina.h`, `src/lib/monte_carlo.h`, `src/cuda/monte_carlo.cu` |
| Local optimization (BFGS) steps | Value of the last ligand in the batch | Each ligand's own value | `src/lib/vina.h`, `src/lib/monte_carlo.h`, `src/cuda/monte_carlo.cu` |
| CPU math functions (`exp`, `sinf`, ...) | Taken from the system's glibc, so scores change with its version | Compiled in, from musl 1.2.5 | `src/math/`, `CMakeLists.txt` |
| `-DFETCH_BOOST=ON` | Does not compile | Missing Boost headers added | `CMakeLists.txt` |

The scoring functions and the search algorithm are not changed.
The original code, without these changes, is in the `main` branch.

### Getting it

Download the Linux binary from [Releases](https://github.com/AMDockVS/Uni-Dock/releases), make it executable with
`chmod +x`, and run it. Always pass a nonzero `--seed` to be able to repeat a run.

### Building and checking it

`unidock/release/build_release.sh <folder>` builds the binary for every NVIDIA GPU generation that CUDA 12.9 supports
(Maxwell to Blackwell), with the compilers pinned in `toolchain-linux-64.lock`. The binary needs x86-64 Linux with
glibc 2.17 or newer and an NVIDIA driver. It does not need conda, Boost or the CUDA toolkit.

`unidock/release/check_release.sh <binary>` checks that it runs on your GPU and that its seeded results repeat there.
It docks 400 ligands of the DEF example set 13 times or so, and prints `ALL PASSED` at the end.

### What to expect

- **Results differ from upstream batch runs**, even with the same seed. Do not mix the two in one analysis.
- **Same result in any batch.** A ligand's poses and scores do not change with the batch size, the order of the ligands,
  the number of threads or the free GPU memory.
- **Same result on any Linux.** They do not change with the system's glibc either (checked from 2.17 to current ones).
- **Reproducible on your GPU.** With the same GPU model, program build, inputs, settings and nonzero `--seed`, a run gives
  the same results. Scores can differ slightly on a different GPU model.
- **Its own version.** The program reports `v1.2.0+amdock.1`, so its logs can be told from upstream's.
- **Small speed cost.** Runs take about 3 to 4% longer than with upstream.

It was tested on a GTX 1060 (Pascal) and an RTX 3060 Ti (Ampere). The code for the other GPU generations is included but has
not been run; `check_release.sh` tells whether it works on yours.

### Limitations

- The changes cover GPU batch docking (`--gpu_batch` and `--ligand_index`). Paired batch docking still does not repeat.
- Vina, Vinardo and AD4 scoring, and the `fast`, `balance` and `detail` modes with Vina, were tested. Bias was not.
- GPU docking with flexible residues can write no poses and report no error, as in upstream.
- `--max_gpu_memory` must be at least what one ligand needs and no more than the GPU has free, or the run can fail.
- `conda install unidock` installs upstream Uni-Dock, without these changes.

Please do not report problems with these changes to the upstream authors.
The rest of this README is the upstream text, except for the Acknowledgments, License and Citation additions.

---

**Uni-Dock** is a GPU-accelerated molecular docking program developed by DP Technology.
It supports various scoring functions including vina, vinardo, and ad4. Uni-Dock achieves more than 2000-fold speed-up on V100 GPU with high-accuracy compared with the AutoDock Vina running in single CPU core.
The [paper](https://pubs.acs.org/doi/10.1021/acs.jctc.2c01145) has been accepted by JCTC (doi: 10.1021/acs.jctc.2c01145).

**Uni-Dock** joins the DeepModeling community, a community devoted of AI for science, as an incubating level project. [Learn more about DeepModeling](https://github.com/deepmodeling/community)

![Runtime docking performance of Uni-Dock on different GPUs in three modes](./unidock/assets/1.1_docking_box.png)
![Runtime vs performance of Uni-Dock on different GPUs in three modes](./unidock/assets/1.1_vs_bar.png)

Please check [`unidock` folder](./unidock/) for installing instructions, source codes, and usage.

---

**Uni-Dock Tools** is a Python package developed to handle the inputs and outputs of Uni-Dock.
It is committed to support more input formats and scoring functions. We hope it could be an easy-to-use virtual screening workflow for users with diversed backgrounds.

Please check [`unidock_tools` folder](./unidock_tools/) for installing instructions, source codes, and usage.

---

To evaluate the performance and accuracy under a uniform standard, we created **Uni-Dock Benchmarks** based on public datasets and papers.
The benchmarks are publicly available at <https://github.com/dptech-corp/Uni-Dock-Benchmarks>.


## Changelog
- 2025-03-10: Relicense the entire repository under Apache 2.0.
- 2024-02-29: Release [Uni-Dock v1.1](./unidock/README.md#changelog) and [Uni-Dock Tools](./unidock_tools/README.md).
- 2023-08-21: Upload source codes of Uni-Dock.
- 2023-08-14: Add Uni-Dock Tools to support SDF format input for vina and vinardo scoring functions.

## Acknowledgments

Uni-Dock is the work of its [original authors and contributors](https://github.com/dptech-corp/Uni-Dock/graphs/contributors)
at DP Technology and in the DeepModeling community. All credit for the program and its GPU docking method belongs to them.
We thank them for releasing it as open source.

Uni-Dock builds on AutoDock Vina, by Oleg Trott, Arthur J. Olson and the developers at The Scripps Research Institute.
The original copyright and author notices are kept in the source files.

The changes listed in [About this fork](#about-this-fork) were made by the AMDockVS developers,
who are responsible for any errors in them.

## License
Uni-Dock is licensed under the **Apache License 2.0**.

Previously, the `unidock/` directory was licensed under LGPL 3, but as of **March 10, 2025**, the entire repository has been relicensed under Apache 2.0 for better consistency and compatibility.

The changes made in this fork are distributed under the same [Apache License 2.0](./LICENSE).
The files in `unidock/src/math/musl` are from [musl](https://musl.libc.org), under the MIT license and the other permissive
licenses in [its COPYRIGHT file](./unidock/src/math/musl/COPYRIGHT).

## Citation

If you use this fork, please cite the original Uni-Dock paper below. For reproducibility, also state that you used the
modified version from <https://github.com/AMDockVS/Uni-Dock>, with the commit and the seed.

If you used Uni-Dock in your work, please cite:

Yu, Y., Cai, C., Wang, J., Bo, Z., Zhu, Z., & Zheng, H. (2023).
Uni-Dock: GPU-Accelerated Docking Enables Ultralarge Virtual Screening.
Journal of Chemical Theory and Computation.
https://doi.org/10.1021/acs.jctc.2c01145
