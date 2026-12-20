#!/usr/bin/env bash
#
# 2x2 charge-light matching (simulation) -- .PT-FIRST, IN-PLACE FLOW EDIT.
# Identical logic to run_cl_matching_ND_sim.sh.
#
# Input : run-ndlar-flow/<IN_NAME>/FLOW/<subDir>/<inName>.FLOW.hdf5
#         (a 2x2-configured flow file; opened r+ and modified in place)
# Output: run-cl-matching/<OUT_NAME>/PT/<subDir>/<outName>.qlmatch2x2.pt
#         (the ONLY new artifact under this step's output dir; no FLOW/ subdir
#          is created -- CL matching only fills the reserved t_0 /
#          t_cluster_id / t_confidence fields in the input flow file)
#
# Workflow (per file):
#   1. Check if the .pt exists at <outDir>/PT/<subDir>/<outName>.qlmatch2x2.pt.
#      If yes -> skip the pipeline entirely (the .pt is the source of truth).
#      If no  -> run the pipeline reading the input flow file directly, then
#                move the produced .pt to that canonical path.
#   2. Apply the .pt into the INPUT flow file in place (writing t_0,
#      t_cluster_id, t_confidence into charge/calib_prompt_hits AND
#      calib_final_hits).
#
# NOTE: for 2x2 sim files that PRE-DATE the ndlar_flow t_0-f4 dtype bump, the
# HDF5 has no reserved fields to fill; apply_pt_to_hdf5.py silently skips each
# missing field (the .pt is still the authoritative output). Regenerate the 2x2
# flow file with the current ndlar_flow to get real fill.
#
# Algorithm version (env ND_PRODUCTION_CLMATCH_VERSION):
#   v1.0 (default) = error-matrix small-cluster association (greedy, unit-var)
#   v2.0           = region-grow + learned-variance tiebreaker
#
# Requires a 4-GPU node. On Perlmutter:
#   salloc -A dune -q interactive -C gpu --gpus-per-node=4 -N 1 -t 60 \
#     srun -N1 -n1 --gpus-per-node=4 ./run_cl_matching_2x2_sim.sh

source ../util/reload_in_container.inc.sh
source ../util/init.inc.sh

# See run_cl_matching_ND_sim.sh for the rationale; keeping the wrappers
# consistent: force python/3.13 back so the pytorch env's user-site (with
# plotly and other v1 deps) is reachable.
if [[ "$LMOD_SYSTEM_NAME" == "perlmutter" ]]; then
    module load python/3.13-26.11.0 2>/dev/null || true
fi

CLMATCH_REPO=${ND_PRODUCTION_CLMATCH_REPO:-"$ND_PRODUCTION_INSTALL_DIR/CLMatching_AlphaRelease"}
PY=${PY:-/global/common/software/nersc9/pytorch/2.8.0/bin/python}
VERSION=${ND_PRODUCTION_CLMATCH_VERSION:-v1.0}

if [[ ! -d "$CLMATCH_REPO" ]]; then
    echo "ERROR: CLMatching repo not found at $CLMATCH_REPO"
    echo "       Run ./install_cl_matching.sh first, or set ND_PRODUCTION_CLMATCH_REPO." >&2
    exit 1
fi

inDir=${ND_PRODUCTION_OUTDIR_BASE}/run-ndlar-flow/$ND_PRODUCTION_IN_NAME
inName=$ND_PRODUCTION_IN_NAME.$globalIdx
inFile=$(realpath $inDir/FLOW/$subDir/${inName}.FLOW.hdf5)

if [[ ! -e "$inFile" ]]; then
    echo "$inFile not found; bailing"
    exit 1
fi

ptDstDir=$outDir/PT/$subDir
ptName=${outName}.qlmatch2x2.pt
ptFile=$ptDstDir/$ptName
workDir=$tmpOutDir/${outName}_work
rm -rf "$workDir"

set -o errexit
mkdir -p "$ptDstDir" "$workDir"

# ---- Stage 1: ensure the .pt exists ----
if [[ -f "$ptFile" ]]; then
    echo "CLMatching .pt found, algorithm output already exists at $ptFile"
else
    echo "CLMatching .pt not found, running the full algorithm"
    cd "$CLMATCH_REPO"
    # 2x2 pipeline reads $inFile read-only; the aggregator emits the .pt at
    # $workDir/pt_outputs/<inFile basename>.qlmatch2x2.pt.
    run env FILE="$inFile" \
        VERSION="$VERSION" \
        OUT_DIR="$workDir" \
        PT_DIR="$workDir/pt_outputs" \
        LOG_DIR="$workDir/logs" \
        PY="$PY" HERE="$CLMATCH_REPO" \
        bash scripts/run_2x2_sim.sh

    # The aggregator names the .pt as '<full basename incl. .hdf5>.qlmatch2x2.pt'
    # (it keeps the .hdf5 in the .pt filename).
    srcBasename=$(basename "$inFile")
    producedPt="$workDir/pt_outputs/${srcBasename}.qlmatch2x2.pt"
    if [[ ! -f "$producedPt" ]]; then
        echo "ERROR: expected .pt not found at $producedPt" >&2
        ls -la "$workDir/pt_outputs" >&2 || true
        exit 2
    fi
    mv "$producedPt" "$ptFile"
fi

# ---- Stage 2: apply .pt into the INPUT flow file, in place ----
echo "CLMatching .pt at $ptFile, filling the flow file in place at $inFile"

applier_summary="$workDir/qlmatch2x2_applier_summary.json"
run "$PY" "$ND_PRODUCTION_DIR/run-cl-matching/apply_pt_to_hdf5.py" \
    --pt "$ptFile" \
    --hdf5 "$inFile" \
    --summary-json "$applier_summary"

"$PY" - "$applier_summary" "$ptFile" <<'PY'
import json, sys
sp, ptp = sys.argv[1], sys.argv[2]
d = json.load(open(sp))
res = d.get("result", {})
skipped, wrote = [], []
for section in ("prompt", "final"):
    sec = res.get(section, {}) or {}
    for f, why in (sec.get("skipped_fields") or {}).items():
        skipped.append(f"{section}.{f} ({why})")
    for f in (sec.get("wrote_fields") or []):
        wrote.append(f"{section}.{f}")
if skipped:
    print("flow file does not contain the required field(s):")
    for s in skipped:
        print(f"  - {s}")
    if wrote:
        print(f"  (some fields were filled OK: {', '.join(wrote)})")
    else:
        print(f"  skipping the fill-in stage. .pt file completed at {ptp}")
PY

# preserve worker logs / applier summary; drop bulky shards.
mkdir -p "$logDir"
if compgen -G "$workDir/logs/worker*.log" > /dev/null; then
    mkdir -p "$logDir/${outName}_worker_logs"
    cp "$workDir/logs"/worker*.log "$logDir/${outName}_worker_logs/" 2>/dev/null || true
fi
[[ -f "$workDir/qlmatch2x2_applier_summary.json" ]] && \
    cp "$workDir/qlmatch2x2_applier_summary.json" "$logDir/${outName}_qlmatch2x2_applier_summary.json"
rm -rf "$workDir"
