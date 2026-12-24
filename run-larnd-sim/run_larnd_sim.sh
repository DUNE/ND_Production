#!/usr/bin/env bash

# By default (i.e. if ND_PRODUCTION_RUNTIME isn't set), run on the host's venv
source ../util/reload_in_container.inc.sh
source ../util/init.inc.sh

if [[ ( (-z "$ND_PRODUCTION_RUNTIME") || ("$ND_PRODUCTION_RUNTIME" == "NONE") )
      || ( (-n "$ND_PRODUCTION_USE_LOCAL_PRODUCT") && ("$ND_PRODUCTION_USE_LOCAL_PRODUCT" != "0") ) ]]; then
    # Allow overriding the container's /opt/venv
    source "$ND_PRODUCTION_INSTALL_DIR/larnd.venv/bin/activate"
fi

larndfile1="/pscratch/sd/d/dunepro/mkramer/output/SPINE_train_ND_2610/run-larnd-sim/SPINE_train_ND_2610.larnd_v2/LARNDSIM/$subDir/SPINE_train_ND_2610.larnd_v2.$globalIdx.LARNDSIM.hdf5"
larndfile2="/pscratch/sd/d/dunepro/mkramer/output/SPINE_train_ND_2610/run-larnd-sim/SPINE_train_ND_2610.larnd_v2p1/LARNDSIM/$subDir/SPINE_train_ND_2610.larnd_v2p1.$globalIdx.LARNDSIM.hdf5"

if [[ ! -e "$larndfile1" && ! -e "$larndfile2" ]]; then
    echo "Could not find either $larndfile1 or $larndfile2. Bye."
    exit 1
fi

inDir=${ND_PRODUCTION_OUTDIR_BASE}/run-convert2h5/$ND_PRODUCTION_CONVERT2H5_NAME
inName=$ND_PRODUCTION_CONVERT2H5_NAME.$globalIdx
inFile=$(realpath $inDir/EDEPSIM_H5/$subDir/${inName}.EDEPSIM.hdf5)

outFile=$tmpOutDir/${outName}.LARNDSIM.hdf5
rm -f "$outFile"

compression="None"
if [[ "$ND_PRODUCTION_COMPRESS" != "" ]]; then
    echo "Enabling compression of HDF5 datasets with $ND_PRODUCTION_COMPRESS"
    compression="$ND_PRODUCTION_COMPRESS"
fi

cd "$ND_PRODUCTION_INSTALL_DIR"

if [[ "$ND_PRODUCTION_DISABLE_CUPY_MEMPOOL" == "1" ]]; then
    export LARNDSIM_DISABLE_CUPY_MEMPOOL=1
fi

run_logGpuMem() {
    set -m # enable job control so the following gets its own process group:
    ( while true; do nvidia-smi >> "$logFile.NVIDIA_SMI"; sleep 15; done ) &
    memlog_pid=$!
    set +m
    trap 'kill -- -"$memlog_pid"' EXIT

    run "$@"
}

run_logGpuMem python3 larnd-sim/cli/recover_pedestals.py \
    "$inFile" \
    "$outFile" \
    "$ND_PRODUCTION_LARNDSIM_CONFIG" \
    "$seed"

npz_prefix="$tmpOutDir/$outName.LARNDSIM"
tmp_json="$tmpOutDir/$outName.PEDESTALS.json"

python3 npz_to_json.py "$npz_prefix" "$tmp_json"

gzip "$tmp_json"
mkdir -p "$outDir/PEDESTALS/$subDir"
mv "$tmp_json.gz" "$outDir/PEDESTALS/$subDir"

rm -rf "${tmpOutDir}/${outName}.*"

echo "Wrote $outDir/PEDESTALS/$subDir/$(basename "$tmp_json").gz"
