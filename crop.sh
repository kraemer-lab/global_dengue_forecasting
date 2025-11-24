#!/bin/bash
# Crop a global dataset to country dataset

set -eou pipefail

OUTPUT_PATH=data/country

dataset="${1:-}"
if [ -z "$dataset" ]; then
    echo "usage: crop.sh <dataset>"
    exit 1
fi

output_file() {
    dataset="$1"
    iso3="$2"
    echo "$(basename "$1" | sed s/WLD/$iso3/g)"
}

for iso3 in $(awk '{print $1}' countries.txt); do
    output="$OUTPUT_PATH/$(output_file "$dataset" "$iso3")"
    geoglue crop "$dataset" "$iso3" --output "$output"
done
