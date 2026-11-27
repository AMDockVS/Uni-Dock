#!/bin/bash
# Stock vs patched Uni-Dock, same 700 InhA decoys, same seed, interleaved repeats.
#
# Four configurations, because "the difference" has two parts: what the patch costs per process,
# and what it saves by letting a reproducible run use big batches.
#
#   stock_whole    stock, whole set in one process      -- fast, NOT reproducible
#   stock_98       stock, 98 ligands per process        -- what a seeded AMDockVS run must do today
#   patched_whole  patched, whole set in one process    -- fast AND reproducible
#   patched_98     patched, 98 ligands per process      -- for a like-for-like comparison
#
# Repeats are interleaved (round 1 of every config, then round 2, ...) so thermal drift and
# changes in free VRAM hit every configuration equally instead of landing on whichever ran last.
set -u
SP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STOCK=/home/mario/.amdockvs/tools/docking/unidock/1.2.0/bin/unidock
PATCHED=/home/mario/VSCodeProjects/Uni-Dock/unidock/build/unidock
R=/home/mario/Downloads/test_amdockvs/Fig3_InhA/reproducibility/InhA_Seeded_GUI/cache/inputs/4336.pdbqt
BOX="--center_x 8.8 --center_y 32.36 --center_z 60.3 --size_x 22 --size_y 22 --size_z 22"
OPTS="--scoring vina --search_mode fast --num_modes 9 --energy_range 3 --cpu 1 --seed 261124"
REPEATS="${1:-3}"
OUT="$SP/bench_out"
rm -rf "${OUT:?}"; mkdir -p "${OUT:?}"
RESULTS="$SP/bench_results.tsv"
: > "$RESULTS"

# run_config <name> <binary> <chunk size, or 0 for the whole set> <round>
run_config() {
  local name="$1" bin="$2" size="$3" round="$4"
  local d="$OUT/${name}_r${round}"
  mkdir -p "$d/out"
  local free_before
  free_before=$(nvidia-smi --query-gpu=memory.free --format=csv,noheader,nounits)
  local start end
  if [ "$size" -eq 0 ]; then
    start=$(date +%s.%N)
    ( cd "$SP/ligs" && OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 "$bin" --receptor "$R" \
        --ligand_index "$SP/index.txt" --dir "$d/out" $BOX $OPTS ) > "$d/log" 2>&1
    end=$(date +%s.%N)
  else
    mkdir -p "$d/chunks"
    split -l "$size" -d -a 4 "$SP/index.txt" "$d/chunks/chunk_"
    start=$(date +%s.%N)
    local c
    for c in "$d"/chunks/chunk_*; do
      ( cd "$SP/ligs" && OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 "$bin" --receptor "$R" \
          --ligand_index "$c" --dir "$d/out" $BOX $OPTS ) >> "$d/log" 2>&1
    done
    end=$(date +%s.%N)
  fi
  local wall batches
  wall=$(echo "$end - $start" | bc)
  batches=$(grep -c "Batch [0-9]* size:" "$d/log" 2>/dev/null || echo 0)
  printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$round" "$wall" "$free_before" "$batches" >> "$RESULTS"
  printf '  %-14s round %s  wall=%6.2fs  free_before=%sMiB  gpu_batches=%s\n' \
    "$name" "$round" "$wall" "$free_before" "$batches"
}

echo "700 InhA decoys, Vina/Fast, seed 261124, OMP pinned to 1 thread; $REPEATS interleaved repeats"
echo
for round in $(seq 1 "$REPEATS"); do
  echo "round $round:"
  run_config stock_whole   "$STOCK"   0  "$round"
  run_config patched_whole "$PATCHED" 0  "$round"
  run_config stock_98      "$STOCK"   98 "$round"
  run_config patched_98    "$PATCHED" 98 "$round"
  echo
done

echo "=== summary"
python3 - "$RESULTS" <<'PY'
import sys, statistics as st
from collections import defaultdict
rows = defaultdict(list)
meta = defaultdict(list)
for line in open(sys.argv[1]):
    name, rnd, wall, free, batches = line.split("\t")
    rows[name].append(float(wall))
    meta[name].append((int(free), int(batches)))
order = ["stock_whole", "patched_whole", "stock_98", "patched_98"]
print(f"{'config':<15}{'n':>3}{'mean s':>9}{'min':>8}{'max':>8}{'stdev':>8}   gpu_batches")
for name in order:
    v = rows.get(name)
    if not v:
        continue
    sd = st.stdev(v) if len(v) > 1 else 0.0
    bs = sorted({b for _, b in meta[name]})
    print(f"{name:<15}{len(v):>3}{st.mean(v):>9.2f}{min(v):>8.2f}{max(v):>8.2f}{sd:>8.2f}   {bs}")
m = {k: st.mean(v) for k, v in rows.items() if v}
def pct(a, b):
    return f"{(m[a]/m[b]-1)*100:+.1f}%"
print()
if {"stock_whole", "patched_whole"} <= m.keys():
    print(f"patch cost, same batching (whole set):   {pct('patched_whole','stock_whole')}")
if {"stock_98", "patched_98"} <= m.keys():
    print(f"patch cost, same batching (98/task):     {pct('patched_98','stock_98')}")
if {"stock_98", "patched_whole"} <= m.keys():
    print(f"reproducible run: stock 98/task -> patched whole set: {pct('patched_whole','stock_98')}"
          f"  ({m['stock_98']:.1f}s -> {m['patched_whole']:.1f}s)")
PY
