#!/usr/bin/env python3
# Converts arbo_riskmaps surveillance file to NetCDF with attributes

from geoglue.util import fix_lonlat, read_geotiff
from pathlib import Path

URL="https://github.com/ahyoung-lim/Arbo_riskmaps_public/raw/refs/heads/main/outputs/Rasters/Surveillance_map_wmean.tif"
INPUT="data/raw/Surveillance_map_wmean.tif"
OUTPUT="data/processed/WLD-surv_wmean.nc"

da = read_geotiff(Path(INPUT)).drop_vars("spatial_ref")
da = fix_lonlat(da)
da.name = "surv_wmean"
da.attrs["source"] = URL
da.to_netcdf(OUTPUT)
print(OUTPUT)
