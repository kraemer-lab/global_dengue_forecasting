#!/bin/bash
# Merging zonalstats for each country for single variable datasets
VAR="${1:-}"
if [ -z "$VAR" ]; then
    echo "usage: $0 VARIABLE"
    echo "       where VARIABLE is a dataset that only contains one variable"
    exit 1
fi

for i in $(awk '{print $1}' countries.txt); do
    ls output/zs/${i}-*-$VAR.zs.nc | geoglue merge -o output/merged/${i}-$VAR.zs.nc
done
