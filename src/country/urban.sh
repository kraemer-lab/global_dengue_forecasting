#!/bin/bash

OUTPUT_ROOT=output/merged

if [ -z "${1:-}" ]; then
    echo "usage: $0 FILES..."
    exit 1
fi

for file in $@; do
    if [[ "$file" != *"urban.nc" ]]; then
        echo "skip $file"
        continue
    fi
    iso3="$(basename "$file" .nc | awk -F - '{print $1}')"
    ofile="$(basename "$file" .nc).zs.nc"
    geoglue zonalstats "$file" $iso3 --operation mean --output "$OUTPUT_ROOT/$ofile"
done
