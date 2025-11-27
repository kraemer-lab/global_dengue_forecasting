#!/bin/bash
# Generate arbo_riskmaps surv_wmean for an ISO3 code

set -eou pipefail

if [ -z "${1:-}" ]; then
    echo "usage: $(basename $0) ISO3"
    exit 1
fi

# we use default_value=0 to avoid NaN values in small areas
OP="weighted_mean(coverage_weight=area_spherical_km2,default_value=0,default_weight=0)"

ISO3="$(echo "$1" | tr [:lower:] [:upper:])"
ISO3_lower="$(echo "$ISO3" | tr [:upper:] [:lower:])"
INPUT="data/processed/WLD-2025-surv_wmean.nc"
CROPPED="data/country/$ISO3-2025-surv_wmean.nc"
OUTPUT="output/merged/$ISO3-surv_wmean.zs.nc"
WEIGHTS="data/worldpop/${ISO3_lower}_pop_2025_CN_1km_R2025A_UA_v1.tif"

ISO3="$ISO3" ./crop.sh "$INPUT"
geoglue zonalstats "$CROPPED" $ISO3 --weights "$WEIGHTS" \
    --resample sremapbil --output "$OUTPUT" --operation "$OP"
