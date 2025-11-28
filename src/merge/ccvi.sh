#!/bin/bash
# Merge Climate Conflict Vulnerability Index files

set -eou pipefail

if [ -z "${1:-}" ]; then
    echo "usage: ./src/merge/ccvi.sh ISO3"
    exit 1
fi

ISO3="$1"
OUTPUT=output/merged/$ISO3-ccvi.zs.nc

(for year in {2015..2023}; do
    echo output/zs/$ISO3-$year-ccvi.VUL_socioeconomic_{deprivation,inequality}.zs.nc
done) | geoglue merge -o "$OUTPUT"
geoglue stats "$OUTPUT"
