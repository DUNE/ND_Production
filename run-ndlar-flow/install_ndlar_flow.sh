#!/usr/bin/env bash

set -o errexit

if [[ "$LMOD_SYSTEM_NAME" == "perlmutter" ]]; then
    module unload python 2>/dev/null
    module load python/3.14-26.11.0
fi

installDir=${1:-.}
venvName=flow.venv

if [[ -e "$installDir/$venvName" ]]; then
  echo "$installDir/$venvName already exists; delete it then run me again"
  exit 1
fi

if [[ -e "$installDir/h5flow" ]]; then
  echo "$installDir/h5flow already exists; delete it then run me again"
  exit 1
fi

if [[ -e "$installDir/ndlar_flow" ]]; then
  echo "$installDir/ndlar_flow already exists; delete it then run me again"
  exit 1
fi

staticDir=$(realpath ./static)

mkdir -p "$installDir"
cd "$installDir"

python -m venv "$venvName"
source "$venvName"/bin/activate

pip install --upgrade pip setuptools wheel

pip install pyyaml-include==1.3.2

# install larpix-control (needed for binary->packet conversion of raw data)
git clone -b release https://github.com/larpix/larpix-control.git
cd larpix-control
pip install -e .
cd ..

# install h5flow
git clone -b main https://github.com/DUNE/h5flow.git
cd h5flow
pip install -e .
cd ..

# install ndlar_flow
git clone -b develop https://github.com/DUNE/ndlar_flow.git
cd ndlar_flow
pip install -e .
cd scripts/proto_nd_scripts
./get_proto_nd_input.sh
# AB August 6th 2024: ../ndlar_scripts only exists in development branch at the moment.
if [ -d ../ndlar_scripts ]; then
  cd ../ndlar_scripts
  ./get_ndlar_input.sh
fi
cd ../../..
