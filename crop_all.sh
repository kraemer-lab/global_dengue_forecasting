#!/bin/bash
# Crop a global dataset for all countries

set -eou pipefail

for iso3 in $(awk '{print $1}' countries.txt); do
    ISO3=$iso3 ./crop.sh $@
done
