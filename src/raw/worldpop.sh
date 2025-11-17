#!/bin/bash
# Download worldpop data
set -eou pipefail
DATA="${DENGUE_HACKATHON_DATA:=data}"
mkdir -p "$DATA/worldpop"
pushd "$DATA/worldpop"
wget -ci ../urls/worldpop.txt
popd
