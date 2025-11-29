#!/bin/bash

if [ -z "$1" ]; then
    echo "usage: $0 data/country/ISO3-2016-w_piped.nc"
    exit 1
fi

ISO3="$(basename "$1" | awk -F - '{print $1}')"
ISO3_lower="$(echo "$ISO3" | tr [:upper:] [:lower:])"
WEIGHTS="data/worldpop/${ISO3_lower}_pop_2016_CN_1km_R2025A_UA_v1.tif"
OUTPUT="output/merged/$ISO3-w_piped.nc"
TMP="$(mktemp -d -t geoglue-XXXXX)"

geoglue zonalstats "$1" $ISO3 --weights $WEIGHTS --resample sremapbil --output $OUTPUT --tmp "$TMP"
