#!/bin/bash
# Crop a global dataset to country dataset given a ISO3 code

set -eou pipefail

usage() {
    cat << EOF
crop.sh -- crops world datasets to cover countries

usage: crop.sh ISO3 files... [-n]

Optional parameters
  -n        does not pass the --cover argument to geoglue crop
            default behaviour is to --cover with the population
            raster derived from worldpop
EOF
}

output_file() {
    dataset="$1"
    iso3="$2"
    echo "$(basename "$1" | sed s/WLD/$iso3/g)"
}

# if no_cover=0, passes --cover to geoglue crop
# otherwise skips
no_cover=0

while getopts ":n" opt; do
    case $opt in
        n )
            no_cover=1
        ;;
        ? ) # Invalid option
            echo "[ERROR]: Invalid option: -${OPTARG}"
            exit 1 # Exit with erro
        ;;
    esac
    shift
done

if [ -z "${1:-}" ]; then
    usage
    exit 1
else
    ISO3="$1"
    shift
fi

ISO3="$(echo $ISO3 | tr [:lower:] [:upper:])"
ISO3_lower="$(echo $ISO3 | tr [:upper:] [:lower:])"

OUTPUT_PATH=data/country

for file in "$@"; do
    output="$OUTPUT_PATH/$(output_file "$file" "$ISO3")"
    year="$(basename "$file" | cut -c 5-8)"
    echo "Cropping $file ($year) to $ISO3..."
    if [ $no_cover -eq 1 ]; then
        geoglue crop "$file" "$ISO3" --output "$output"
    else
        geoglue crop "$file" $ISO3 \
            --cover "data/worldpop/${ISO3_lower}_pop_${year}_CN_1km_R2025A_UA_v1.tif" \
            --output "$output"
    fi
done
