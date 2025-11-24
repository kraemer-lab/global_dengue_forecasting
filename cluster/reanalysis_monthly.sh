#!/bin/bash
# Generate sbatch script for reanalysis_monthly dataset
tp_resample="remapdis"
tp_operation="area_weighted_sum"

gen_sbatch="$(dirname $0)/gen_sbatch.sh"
for iso3 in $(awk '{print $1}' countries.txt); do
    for year in {2015..2025}; do 
        $gen_sbatch "$iso3" "$year" reanalysis_monthly.t2m
        $gen_sbatch "$iso3" "$year" reanalysis_monthly.rh
        $gen_sbatch "$iso3" "$year" reanalysis_monthly.tp \
            --resample $tp_resample --operation $tp_operation
    done
done
