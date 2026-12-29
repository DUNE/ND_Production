#!/usr/bin/env bash

source ../util/reload_in_container.inc.sh
source ../util/init.inc.sh

source load_mlreco.inc.sh

[ -z "$ND_PRODUCTION_FLOW2SUPERA_CONFIG" ] && export ND_PRODUCTION_FLOW2SUPERA_CONFIG="2x2"

outFile=${tmpOutDir}/${outName}.LARCV.root
inName=${ND_PRODUCTION_IN_NAME}.${globalIdx}
inFile=${ND_PRODUCTION_OUTDIR_BASE}/run-ndlar-flow/${ND_PRODUCTION_IN_NAME}/FLOW/${subDir}/${inName}.FLOW.hdf5
config=$ND_PRODUCTION_FLOW2SUPERA_CONFIG

if [[ ! -e "$inFile" ]]; then
    inName=$(echo "$inName" | sed 's/flow_v2/flow_v2p1/g')
    inFile=$(echo "$inFile" | sed 's/flow_v2/flow_v2p1/g')
    outDir=$(echo "$outDir" | sed 's/flow2supera_v2/flow2supera_v2p1/g')
    tmpOutDir=$(echo "$tmpOutDir" | sed 's/flow2supera_v2/flow2supera_v2p1/g')
    outName=$(echo "$outName" | sed 's/flow2supera_v2/flow2supera_v2p1/g')
    outFile=$(echo "$outFile" | sed 's/flow2supera_v2/flow2supera_v2p1/g')

    mkdir -p "$tmpOutDir"
fi

rm -f "$outFile"

export OMP_NUM_THREADS=1

run install/flow2supera/bin/run_flow2supera.py -o "$outFile" -c "$config" "$inFile"

larcvOutDir=$outDir/LARCV/$subDir
mkdir -p "${larcvOutDir}"
mv "${outFile}" "${larcvOutDir}"
