#!/bin/bash
# Merge seasonal_forecast_monthly files

set -eou pipefail

DATASET=seasonal_forecast_monthly

if [ -z "${1:-}" ]; then
    echo "usage: ./src/merge/$DATASET.sh ISO3"
    exit 1
fi

ISO3="$1"
OUTPUT=output/merged/$ISO3-$DATASET.zs.nc

(for year in {2015..2025}; do
    echo output/zs/$ISO3-$year-$DATASET.{t2m,rh,tp,mx2t24,mn2t24}.zs.nc
done) | geoglue merge -o "$OUTPUT"
geoglue stats "$OUTPUT"
