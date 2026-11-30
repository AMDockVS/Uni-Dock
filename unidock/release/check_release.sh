#!/bin/bash
# Checks on this machine's GPU that a Uni-Dock binary runs and that its seeded results repeat,
# however the ligands are batched. Compares complete output files.
#
# Usage: check_release.sh <unidock> [number of ligands, 400 by default]
#        check_release.sh <unidock> <receptor.pdbqt> <folder of ligand PDBQT> <x> <y> <z> [size]
# The first form docks ligands of the DEF set in example/screening_test.
# Results go to a new folder unidock_check_* where it is run. It takes about 13 docking runs.
set -u
if [ $# -ne 1 ] && [ $# -ne 2 ] && [ $# -lt 6 ]; then sed -n 2,9p "$0"; exit 2; fi
bin="$(realpath "$1")"
if [ $# -ge 6 ]; then
  receptor="$(realpath "$2")"; ligands="$(realpath "$3")"
  box=(--center_x "$4" --center_y "$5" --center_z "$6" --size_x "${7:-22}" --size_y "${7:-22}" --size_z "${7:-22}")
else
  data="$(cd "$(dirname "${BASH_SOURCE[0]}")/../example/screening_test/indata" && pwd)" || exit 2
  count="${2:-400}"; receptor="$data/def.pdbqt"; ligands=""
  box=(--center_x -36.0095 --center_y 25.6285 --center_z 67.492 --size_x 17.201 --size_y 14.375 --size_z 12.24)
fi
out="$(mktemp -d "$PWD/unidock_check_XXXX")"; cd "$out" || exit 2
if [ -z "$ligands" ]; then  # every n-th ligand of the set, so that all sizes are in
  tar tf "$data/def.tar.bz2" | grep '\.pdbqt$' | LC_ALL=C sort > set.txt
  every=$(( $(wc -l < set.txt) / count )); [ "$every" -ge 1 ] || every=1
  awk -v n="$every" -v c="$count" 'NR % n == 1 || n == 1 { if (k++ < c) print }' set.txt > picked.txt
  tar xf "$data/def.tar.bz2" -T picked.txt
  ligands="$PWD/$(dirname "$(head -1 picked.txt)")"
fi
find "$ligands" -maxdepth 1 -name '*.pdbqt' ! -name '*_out.pdbqt' ! -samefile "$receptor" | LC_ALL=C sort > all.txt
total=$(wc -l < all.txt); failed=0
[ "$total" -ge 4 ] || { echo "needs at least 4 ligands, found $total"; exit 2; }

{ nvidia-smi --query-gpu=name,driver_version,memory.total,memory.free --format=csv,noheader
  "$bin" --version; sha256sum "$bin"; echo "ligands: $total"; } | tee summary.txt
say() { echo "$*" | tee -a summary.txt; }
dock() { # <folder> <index> <threads> [options]
  local to="$1" index="$2" threads="$3"; shift 3; mkdir -p "$to"
  OMP_NUM_THREADS="$threads" "$bin" --receptor "$receptor" --ligand_index "$index" --dir "$to" "${box[@]}" \
    --search_mode fast --num_modes 9 --energy_range 3 --cpu 1 "$@" >> "$to.log" 2>&1
  local code=$?
  [ $code -eq 0 ] || { say "FAIL  $to: exit code $code, see $out/$to.log"; failed=1; }
}
check() { if eval "$2"; then say "PASS  $1"; else say "FAIL  $1"; failed=1; fi; }
same() { diff -rq "$1" "$2" > /dev/null; }
seed=(--seed 261124)

start=$(date +%s); dock base all.txt 1 "${seed[@]}"; say "first run: $(($(date +%s) - start)) s"
check "every ligand has poses" '[ "$(grep -l "VINA RESULT" base/*_out.pdbqt | wc -l)" -eq "$total" ]'
dock repeat all.txt 1 "${seed[@]}";    check "same run repeated" 'same base repeat'
dock threads all.txt 8 "${seed[@]}";   check "8 threads" 'same base threads'
tac all.txt > reversed.txt
dock reversed reversed.txt 1 "${seed[@]}"; check "reversed order" 'same base reversed'
dock memory all.txt 1 "${seed[@]}" --max_gpu_memory 1500
check "memory limited to 1500 MiB" 'same base memory'
split -n l/4 -a 1 all.txt part_
for part in part_?; do dock parts "$part" 1 "${seed[@]}"; done
check "in 4 separate runs" 'same base parts'
head -1 all.txt > one.txt; dock alone one.txt 1 "${seed[@]}"
name="$(basename "$(cat one.txt)" .pdbqt)_out.pdbqt"
check "one ligand alone" 'cmp -s "alone/$name" "base/$name"'
dock other all.txt 1 --seed 7;         check "another seed gives other results" '! same base other'
dock free1 all.txt 1; dock free2 all.txt 1
check "runs without a seed differ" '! same free1 free2'
printed="$(grep -ohE 'random seed: -?[0-9]+' free1.log | head -1 | sed 's/.*: //')"
dock replay all.txt 1 --seed="$printed"; check "printed seed repeats its run" 'same free1 replay'
say "batches: first run $(grep -c '^Batch .*running time' base.log), limited memory $(grep -c '^Batch .*running time' memory.log)"
say "results: $(cat base/*_out.pdbqt | sha256sum | cut -c1-16)"
if [ $failed -eq 0 ]; then say "ALL PASSED"; else say "SOMETHING FAILED"; fi
echo "Report: $out/summary.txt"
exit $failed
