#!/bin/bash
# probe_determinism.sh — does this Uni-Dock binary give a ligand the same result
# regardless of how it was batched?
#
# Usage: probe_determinism.sh /path/to/unidock [outdir]
#
# P1 parse order      same set, OMP_NUM_THREADS=1 vs 8
# P2 batch composition same set at 32 / 128 / whole-set pairs per process
# P3 free VRAM        same command with ballast holding ~0 / 1.5 / 3.5 GiB
# P4 alone vs batch   one ligand on its own vs inside the whole-set run
#
# Exit 0 only if every probe passes.

set -u
UD="${1:?usage: probe_determinism.sh <unidock binary> [outdir]}"
SP="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${2:-$SP/probe_run}"

RECEPTOR=/home/mario/Downloads/test_amdockvs/Fig3_InhA/reproducibility/InhA_Seeded_GUI/cache/inputs/4336.pdbqt
LIGS="$SP/ligs"
INDEX="$SP/index.txt"          # 700 prepared InhA decoys, paths relative to $LIGS
SEED=261124
BOX="--center_x 8.8 --center_y 32.36 --center_z 60.3 --size_x 22 --size_y 22 --size_z 22"
OPTS="--scoring vina --search_mode fast --num_modes 9 --energy_range 3 --cpu 1 --seed $SEED"

for f in "$UD" "$RECEPTOR" "$INDEX"; do
  [ -e "$f" ] || { echo "missing: $f" >&2; exit 2; }
done
[ -d "$LIGS" ] || { echo "missing ligand dir: $LIGS" >&2; exit 2; }

rm -rf "$OUT"; mkdir -p "$OUT"
echo "binary : $UD"
echo "version: $("$UD" --version 2>&1 | head -1)"
echo "outdir : $OUT"
echo

# --- run a whole index file in one process -----------------------------------
# run_whole <tag> <index file> <omp threads> [extra args...]
run_whole() {
  local tag="$1" idx="$2" omp="${3:-1}"; shift 3 || shift $#
  mkdir -p "$OUT/$tag"
  ( cd "$LIGS" && OMP_NUM_THREADS="$omp" OMP_THREAD_LIMIT="$omp" \
      "$UD" --receptor "$RECEPTOR" --ligand_index "$idx" --dir "$OUT/$tag" \
      $BOX $OPTS "$@" ) > "$OUT/$tag.log" 2>&1
}

# --- run an index file split into chunks, one process per chunk ---------------
# run_chunked <tag> <index file> <chunk size>
run_chunked() {
  local tag="$1" idx="$2" size="$3"
  mkdir -p "$OUT/$tag" "$OUT/${tag}_chunks"
  split -l "$size" -d -a 4 "$idx" "$OUT/${tag}_chunks/chunk_"
  : > "$OUT/$tag.log"
  local c
  for c in "$OUT/${tag}_chunks"/chunk_*; do
    ( cd "$LIGS" && OMP_NUM_THREADS=1 OMP_THREAD_LIMIT=1 \
        "$UD" --receptor "$RECEPTOR" --ligand_index "$c" --dir "$OUT/$tag" \
        $BOX $OPTS ) >> "$OUT/$tag.log" 2>&1
  done
}

# --- collect "<ligand> <best affinity>" pairs from a result dir --------------
scores() {
  local dir="$1"
  python3 - "$dir" <<'PY'
import sys, os, re
d = sys.argv[1]
rows = []
for fn in sorted(os.listdir(d)):
    if not fn.endswith("_out.pdbqt"):
        continue
    best = None
    with open(os.path.join(d, fn)) as fh:
        for line in fh:
            # first REMARK VINA RESULT line is the top-ranked pose
            m = re.match(r"REMARK VINA RESULT:\s+(-?\d+\.\d+)", line)
            if m:
                best = m.group(1)
                break
    if best is not None:
        rows.append(f"{fn[:-10]} {best}")
print("\n".join(rows))
PY
}

# --- compare two result dirs -------------------------------------------------
# diff_dirs <dir a> <dir b> [restrict-to-ligand]
# prints: "<n compared> <n differing> <max abs delta>"
diff_dirs() {
  local a="$1" b="$2" only="${3:-}"
  scores "$a" > "$OUT/.sa"; scores "$b" > "$OUT/.sb"
  python3 - "$OUT/.sa" "$OUT/.sb" "$only" <<'PY'
import sys
a, b, only = sys.argv[1], sys.argv[2], sys.argv[3]
def load(p):
    out = {}
    for line in open(p):
        parts = line.split()
        if len(parts) == 2:
            out[parts[0]] = float(parts[1])
    return out
A, B = load(a), load(b)
keys = set(A) & set(B)
if only:
    keys &= {only}
n = len(keys)
diffs = [abs(A[k] - B[k]) for k in keys if A[k] != B[k]]
print(f"{n} {len(diffs)} {max(diffs) if diffs else 0.0:.3f}")
PY
}

# --- record the GPU batch splits a run reported ------------------------------
batches() {
  grep -hoE "^[A-Za-z ]*Batch [0-9]+ size: [0-9]+" "$1" 2>/dev/null | sed 's/^/    /'
}

PASS=0; FAIL=0
verdict() { # verdict <name> <compared> <differing> <maxdelta>
  local name="$1" n="$2" d="$3" m="$4"
  if [ "$n" -eq 0 ]; then
    echo "  $name: INCONCLUSIVE (no ligands compared)"; FAIL=$((FAIL+1)); return
  fi
  if [ "$d" -eq 0 ]; then
    echo "  $name: PASS ($n ligands identical)"; PASS=$((PASS+1))
  else
    echo "  $name: FAIL ($d/$n differ, max ${m} kcal/mol)"; FAIL=$((FAIL+1))
  fi
}

# ============================ P1 — parse order ===============================
echo "P1 parse order (OMP_NUM_THREADS 1 vs 8)"
run_whole p1_omp1 "$INDEX" 1
run_whole p1_omp8 "$INDEX" 8
read -r n d m <<<"$(diff_dirs "$OUT/p1_omp1" "$OUT/p1_omp8")"
verdict "P1" "$n" "$d" "$m"
echo "  batches (omp1):"; batches "$OUT/p1_omp1.log"
echo "  batches (omp8):"; batches "$OUT/p1_omp8.log"
echo

# ========================= P2 — batch composition ============================
echo "P2 batch composition (32 / 128 / whole set per process)"
run_chunked p2_c32  "$INDEX" 32
run_chunked p2_c128 "$INDEX" 128
# p1_omp1 is already the whole set in one process at OMP=1 — reuse it
read -r n d m <<<"$(diff_dirs "$OUT/p2_c32" "$OUT/p2_c128")"
verdict "P2 (32 vs 128)" "$n" "$d" "$m"
read -r n d m <<<"$(diff_dirs "$OUT/p2_c32" "$OUT/p1_omp1")"
verdict "P2 (32 vs whole)" "$n" "$d" "$m"
echo "  batches (whole set):"; batches "$OUT/p1_omp1.log"
echo

# ============================= P3 — free VRAM ================================
echo "P3 free VRAM (ballast 0 / 1536 / 3584 MiB)"
run_with_ballast() {
  local tag="$1" mib="$2"; shift 2
  if [ "$mib" -gt 0 ]; then
    python3 "$SP/filler.py" "$mib" 900 > "$OUT/$tag.ballast.log" 2>&1 &
    local bpid=$!
    # wait for the allocation to be reported before starting the dock
    local i
    for i in $(seq 1 60); do
      grep -q "alloc rc" "$OUT/$tag.ballast.log" 2>/dev/null && break
      sleep 0.5
    done
    grep -q "alloc rc 0" "$OUT/$tag.ballast.log" || echo "  WARNING: ballast $mib MiB did not allocate"
    nvidia-smi --query-gpu=memory.free --format=csv,noheader | sed "s/^/    free with ${mib}MiB ballast: /"
    run_whole "$tag" "$INDEX" 1 "$@"
    kill "$bpid" 2>/dev/null; wait "$bpid" 2>/dev/null
  else
    nvidia-smi --query-gpu=memory.free --format=csv,noheader | sed 's/^/    free with no ballast: /'
    run_whole "$tag" "$INDEX" 1 "$@"
  fi
}
run_with_ballast p3_b0    0
run_with_ballast p3_b1536 1536
run_with_ballast p3_b3584 3584
read -r n d m <<<"$(diff_dirs "$OUT/p3_b0" "$OUT/p3_b1536")"
verdict "P3 (0 vs 1536)" "$n" "$d" "$m"
read -r n d m <<<"$(diff_dirs "$OUT/p3_b0" "$OUT/p3_b3584")"
verdict "P3 (0 vs 3584)" "$n" "$d" "$m"
for t in p3_b0 p3_b1536 p3_b3584; do echo "  batches ($t):"; batches "$OUT/$t.log"; done
echo

# ============ P3d — free VRAM, with the budget declared (--max_gpu_memory) ===
# A declared budget is the point of --max_gpu_memory: the batches should then be the same
# whatever else is on the card. On stock 1.2.0 the flag is overwritten and this fails too.
echo "P3d free VRAM with --max_gpu_memory 2500 (ballast 0 / 1536 MiB)"
run_with_ballast p3d_b0    0    --max_gpu_memory 2500
run_with_ballast p3d_b1536 1536 --max_gpu_memory 2500
read -r n d m <<<"$(diff_dirs "$OUT/p3d_b0" "$OUT/p3d_b1536")"
verdict "P3d (declared budget, 0 vs 1536)" "$n" "$d" "$m"
for t in p3d_b0 p3d_b1536; do echo "  batches ($t):"; batches "$OUT/$t.log"; done
echo

# ========================= P4 — alone vs in a batch ==========================
echo "P4 alone vs inside the whole-set run"
FIRST_LIG="$(head -1 "$INDEX")"
MID_LIG="$(sed -n "$(( $(wc -l < "$INDEX") / 2 ))p" "$INDEX")"
for lig in "$FIRST_LIG" "$MID_LIG"; do
  base="$(basename "$lig" .pdbqt)"
  printf '%s\n' "$lig" > "$OUT/.one_$base.txt"
  run_whole "p4_$base" "$OUT/.one_$base.txt" 1
  read -r n d m <<<"$(diff_dirs "$OUT/p4_$base" "$OUT/p1_omp1" "$base")"
  verdict "P4 ($base alone vs in 700)" "$n" "$d" "$m"
done
echo

echo "=============================================="
echo "passed: $PASS   failed: $FAIL"
[ "$FAIL" -eq 0 ] || exit 1
