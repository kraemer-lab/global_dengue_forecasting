#!/bin/bash
# Merge reanalysis_monthly files

set -eou pipefail

if [ -z "${1:-}" ]; then
    echo "usage: ./src/merge/reanalysis_monthly.sh ISO3"
    exit 1
fi

ISO3="$1"
OUTPUT=output/merged/$ISO3-reanalysis_monthly.zs.nc

(for year in {2015..2025}; do
    echo output/zs/$ISO3-$year-reanalysis_monthly.{t2m,rh,tp}.zs.nc
done) | geoglue merge -o "$OUTPUT"
geoglue stats "$OUTPUT"
