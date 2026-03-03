#!/bin/bash
# Run DRC processing for climate data

population_path() {
  if [ -z "$1" ]; then
      echo "population_path(): needs year parameter"
      exit 1
  fi
  echo data/worldpop/cod_pop_${year}_CN_1km_R2025A_UA_v1.tif
}

cat << EOF
Mpox DRC data processing script (non-static data only)
-------------------------------------------------------------------
Before running this script:

1. Fetch data using src/raw scripts
2. Process data using src/process
3. Crop data using ./crop.sh COD data/process/COD*
4. For static snapshots, use `geoglue zonalstats` from CLI directly
5. After running this script, use scripts in src/merge to pack
   COD-*.zs.nc files into single files
-------------------------------------------------------------------

EOF

echo "zonalstats total precipitation..."
for year in {2022..2025}; do
    geoglue zonalstats data/country/COD-${year}-reanalysis_monthly.tp.nc COD \
    --weights "$(population_path $year)" \
    --operation area_weighted_sum \
    --output output/zs/COD-${year}-reanalysis_monthly.tp.zs.nc \
    --resample remapdis
done

echo "zonalstats temperature..."
for year in {2022..2025}; do
    geoglue zonalstats data/country/COD-${year}-reanalysis_monthly.t2m.nc COD \
    --weights "$(population_path $year)" \
    --operation "weighted_mean(coverage_weight=area_spherical_km2,default_weight=0)" \
    --output output/zs/COD-${year}-reanalysis_monthly.t2m.zs.nc \
    --resample remapbil
done

echo "zonalstats ccvi..."
for year in {2022..2025}; do
  for index in socioeconomic_{deprivation,agriculture,inequality} environmental_deforestation; do
  geoglue zonalstats data/country/COD-${year}-ccvi.VUL_${index}.nc COD \
    --weights "$(population_path $year)" \
    --operation "weighted_mean(coverage_weight=area_spherical_km2,default_weight=0)" \
    --output output/zs/COD-${year}-ccvi.VUL_${index}.zs.nc \
    --resample sremapbil
  done
done
