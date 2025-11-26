#!/bin/bash
# Download GADM data
#
set -eou pipefail
GADM_ROOT=https://geodata.ucdavis.edu/gadm/gadm4.1/shp

if [ "$#" -lt 2 ]; then
    echo "usage: gadm.sh <ISO3> <admin>"
    exit 1
fi
ISO3="$(echo $1 | tr [:lower:] [:upper:])"
dir="$(mktemp -d -t gadm-XXXXX)"
echo "Downloading data for $ISO3"
file="gadm41_${ISO3}_shp.zip"
url="$GADM_ROOT/$file"
pushd "$dir" > /dev/null
  wget --quiet "$url" 
  unzip "$file" > /dev/null
popd > /dev/null
mv "$dir/"gadm41_${ISO3}_$2.* data/geometry
rm -r "$dir"
ls data/geometry/gadm41_${ISO3}_$2*
