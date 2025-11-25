#!/bin/bash
# Crop a global dataset to country dataset given a ISO3 code

set -eou pipefail

ISO3="${ISO3:-ZZZ}"

if [ "$ISO3" == "ZZZ" ]; then
    echo "usage: ISO3=ART ./crop.sh <files>"
    exit 1
fi

ISO3="$(echo $ISO3 | tr [:lower:] [:upper:])"
ISO3_lower="$(echo $ISO3 | tr [:upper:] [:lower:])"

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

for file in "$@"; do
    output="$OUTPUT_PATH/$(output_file "$file" "$ISO3")"
    year="$(basename "$file" | cut -c 5-8)"
    echo "Cropping $file ($year) to $ISO3..."
    geoglue crop "$file" $ISO3 \
        --cover "data/worldpop/${ISO3_lower}_pop_${year}_CN_1km_R2025A_UA_v1.tif" \
        --output "$output"
done
