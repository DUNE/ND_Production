#!/usr/bin/env bash
#
# 2x2 charge-light matching (real DATA) -- .PT-FIRST, IN-PLACE FLOW EDIT.
# Identical logic to run_cl_matching_ND_sim.sh and run_cl_matching_2x2_sim.sh.
#
# Real 2x2 DAQ flow files are NOT produced by ND_Production's run-ndlar-flow
# step; they live on the dune cfs area (or wherever the user points us). The
# input file is therefore identified by env var rather than the production
# IN_NAME / INDEX convention used by sim steps.
#
# Input  : $ND_PRODUCTION_CLMATCH_DATA_FILE (absolute path to a 2x2 reflow file)
#          default = /global/cfs/cdirs/dune/www/data/2x2/reflows/v10/flow/beam/
#                    july10_2024/nominal_hv/packet-0050018-2024_07_10_09_36_12_CDT.FLOW.hdf5
#          Opened r+ and modified IN PLACE if writable. If the reflow is
#          read-only, apply_pt_to_hdf5.py reports a per-field skip reason
#          ("HDF5 not writable"); the .pt is still produced and is the
#          authoritative output.
# Output : run-cl-matching/<OUT_NAME>/PT/<subDir>/<outName>.qlmatch2x2.pt
#          (the ONLY new artifact under this step's output dir)
#
# NOTE: 2x2 DAQ reflow files were built with the old ndlar_flow and don't have
# t_0/t_cluster_id/t_confidence in the compound dtype yet. apply_pt_to_hdf5.py
# silently skips missing fields; the .pt is still the authoritative output.
# Once the reflow chain is updated to the new ndlar_flow dtype, the fill will
# start populating those fields automatically.
#
# Algorithm version (env ND_PRODUCTION_CLMATCH_VERSION):
#   v1.0 (default) = error-matrix small-cluster association
#   v2.0           = region-grow + learned-variance tiebreaker
#
# Requires a 4-GPU node. On Perlmutter:
#   salloc -A dune -q interactive -C gpu --gpus-per-node=4 -N 1 -t 60 \
#     srun -N1 -n1 --gpus-per-node=4 ./run_cl_matching_2x2_data.sh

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

DEFAULT_DATA_FILE=/global/cfs/cdirs/dune/www/data/2x2/reflows/v10/flow/beam/july10_2024/nominal_hv/packet-0050018-2024_07_10_09_36_12_CDT.FLOW.hdf5
inFile=${ND_PRODUCTION_CLMATCH_DATA_FILE:-$DEFAULT_DATA_FILE}

if [[ ! -d "$CLMATCH_REPO" ]]; then
    echo "ERROR: CLMatching repo not found at $CLMATCH_REPO"
    echo "       Run ./install_cl_matching.sh first, or set ND_PRODUCTION_CLMATCH_REPO." >&2
    exit 1
fi
if [[ ! -f "$inFile" ]]; then
    echo "ERROR: input data file not found: $inFile"
    echo "       Set ND_PRODUCTION_CLMATCH_DATA_FILE to point at a 2x2 reflow .FLOW.hdf5." >&2
    exit 2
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
    run env FILE="$inFile" \
        VERSION="$VERSION" \
        OUT_DIR="$workDir" \
        PT_DIR="$workDir/pt_outputs" \
        LOG_DIR="$workDir/logs" \
        PY="$PY" HERE="$CLMATCH_REPO" \
        bash scripts/run_2x2_data.sh

    srcBasename=$(basename "$inFile")
    producedPt="$workDir/pt_outputs/${srcBasename}.qlmatch2x2.pt"
    if [[ ! -f "$producedPt" ]]; then
        echo "ERROR: expected .pt not found at $producedPt" >&2
        ls -la "$workDir/pt_outputs" >&2 || true
        exit 3
    fi
    mv "$producedPt" "$ptFile"
fi

# ---- Stage 2: apply .pt into the INPUT flow file, in place (if writable) ----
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

mkdir -p "$logDir"
if compgen -G "$workDir/logs/worker*.log" > /dev/null; then
    mkdir -p "$logDir/${outName}_worker_logs"
    cp "$workDir/logs"/worker*.log "$logDir/${outName}_worker_logs/" 2>/dev/null || true
fi
[[ -f "$workDir/qlmatch2x2_applier_summary.json" ]] && \
    cp "$workDir/qlmatch2x2_applier_summary.json" "$logDir/${outName}_qlmatch2x2_applier_summary.json"
rm -rf "$workDir"
