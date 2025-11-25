#!/bin/bash
# Download geometries

set -eou pipefail

echo Downloading Brazil geometry...
./src/geometry/brazil-ibge.sh
echo Downloading Mexico geometry...
./src/geometry/gadm.sh MEX 2
echo "Downloading island geometries:"
for ISO3 in DOM PRI BLM GRD BRB SLV CRI SGP; do
    echo "  $ISO3..."
    ./src/geometry/gadm.sh $ISO3 0
done
