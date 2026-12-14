#!/usr/bin/env bash

export ND_PRODUCTION_CONTAINER=${ND_PRODUCTION_CONTAINER:-mjkramer/sim2x2:genie_edep.3_04_00.20230912}
export ND_PRODUCTION_SPACK_ENVIRONMENT=${ND_PRODUCTION_SPACK_ENVIRONMENT:-dunesw-10_23_00d01-justin-01_06_05-prototype}
export ND_PRODUCTION_SPACK_VERSION=${ND_PRODUCTION_SPACK_VERSION:-v1.2.2}

source ../util/reload_in_container.inc.sh
source ../util/init.inc.sh

if [[ "$ND_PRODUCTION_CONTAINER" == *"fnal-wn-el9"* ]]; then
    source /cvmfs/dune.opensciencegrid.org/spack/"${ND_PRODUCTION_SPACK_VERSION}"/share/spack/setup-env.sh

    if [[ -n "$ND_PRODUCTION_SPACK_USER_CACHE_PATH" ]]; then
        export SPACK_USER_CACHE_PATH="$ND_PRODUCTION_SPACK_USER_CACHE_PATH"
    fi

    spack env activate "${ND_PRODUCTION_SPACK_ENVIRONMENT}"
fi

dk2nuAll=("$ND_PRODUCTION_DK2NU_DIR"/*.dk2nu*)
dk2nuCount=${#dk2nuAll[@]}
dk2nuIdx=$((ND_PRODUCTION_INDEX % dk2nuCount))
dk2nuFile=${dk2nuAll[$dk2nuIdx]}
echo "dk2nuIdx is $dk2nuIdx"
echo "dk2nuFile is $dk2nuFile"

export GXMLPATH=$PWD/flux            # contains GNuMIFlux.xml
maxPathFile=$PWD/maxpath/$(basename "$ND_PRODUCTION_GEOM" .gdml).$ND_PRODUCTION_TUNE.maxpath.xml
[ -n "${ND_PRODUCTION_MAX_PATH_FILE}" ] && maxPathFile=$PWD/$ND_PRODUCTION_MAX_PATH_FILE
USE_MAXPATH=1
if [ ! -f "$maxPathFile" ]; then
    echo ""
    echo "WARNING!!! .maxpath.xml file not found. Is this what you intended???"
    echo "           I WILL CONTINUE WITH NO maxPathFile"
    echo ""
    USE_MAXPATH=0
fi

genieOutPrefix=$tmpOutDir/$outName

# HACK: gevgen_fnal hardcodes the name of the status file (unlike gevgen, which
# respects -o), so run it in a temporary directory. Need to get absolute paths.

dk2nuFile=$(realpath "$dk2nuFile")
# The geometry file is given relative to the root of 2x2_sim
# ($baseDir is already an absoulte path)
geomFile=$baseDir/$ND_PRODUCTION_GEOM
ND_PRODUCTION_XSEC_FILE=$(realpath "$ND_PRODUCTION_XSEC_FILE")

tmpDir=$(mktemp -d)
pushd "$tmpDir"

rm -f "$genieOutPrefix".*

args_gevgen_fnal=( \
    -e "$ND_PRODUCTION_EXPOSURE" \
    -f "$dk2nuFile,$ND_PRODUCTION_DET_LOCATION" \
    -g "$geomFile" \
    -r "$runNo" \
    -L cm -D g_cm3 \
    --cross-sections "$ND_PRODUCTION_XSEC_FILE" \
    --tune "$ND_PRODUCTION_TUNE" \
    --seed "$seed" \
    -o "$genieOutPrefix" \
    )

[ "${USE_MAXPATH}" == 1 ] && args_gevgen_fnal+=( -m "$maxPathFile" )
[ -n "${ND_PRODUCTION_TOP_VOLUME}" ] && args_gevgen_fnal+=( -t "$ND_PRODUCTION_TOP_VOLUME" )
[ -n "${ND_PRODUCTION_FID_CUT_STRING}" ] && args_gevgen_fnal+=( -F "$ND_PRODUCTION_FID_CUT_STRING" )
[ -n "${ND_PRODUCTION_ZMIN}" ] && args_gevgen_fnal+=( -z "$ND_PRODUCTION_ZMIN" )
[ -n "${ND_PRODUCTION_EVENT_GEN_LIST}" ] && args_gevgen_fnal+=( --event-generator-list "$ND_PRODUCTION_EVENT_GEN_LIST" )
# Requires a gevgen_fnal built with run-genie/patches/gFNALExptEvGen_fluxswap.patch.
# GFlavorMap syntax, e.g. the FD "nue" swap: "map 12:16 -12:-16 14:12 -14:-12"
[ -n "${ND_PRODUCTION_FLUX_SWAP}" ] && args_gevgen_fnal+=( --flux-swap "$ND_PRODUCTION_FLUX_SWAP" )

run gevgen_fnal "${args_gevgen_fnal[@]}"

statDir=$logBase/STATUS/$subDir
mkdir -p "$statDir"
mv genie-mcjob-"$runNo".status "$statDir/$outName.status"
popd
rmdir "$tmpDir"

# use consistent naming convention w/ rest of sim chain
mv "$genieOutPrefix"."$runNo".ghep.root "$genieOutPrefix".GHEP.root

run gntpc -i "$genieOutPrefix".GHEP.root -f rootracker \
    -o "$genieOutPrefix".GTRAC.root

mkdir -p "$outDir/GHEP/$subDir"  "$outDir/GTRAC/$subDir"
mv "$genieOutPrefix.GHEP.root" "$outDir/GHEP/$subDir"
mv "$genieOutPrefix.GTRAC.root" "$outDir/GTRAC/$subDir"
