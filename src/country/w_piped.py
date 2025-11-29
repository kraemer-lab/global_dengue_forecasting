#!/usr/bin/env python
# Crop data for w_piped
# Not using crop.sh for this as that crops to integer bounds
# that are larger than available data

from pathlib import Path

import fire
import xarray as xr
import geopandas as gpd
from geoglue.config import read_config
from geoglue.types import Bbox

INPUT_ARRAY = xr.open_dataarray("data/processed/WLD-2016-w_piped.nc")


cfg = read_config("geoglue-config.toml")


def crop_country(iso3: str) -> str:
    iso3 = iso3.upper()
    output = Path(f"data/country/{iso3}-2016-w_piped.nc")
    if iso3 not in cfg.region:
        raise KeyError(f"{iso3} region information not found in config")
    shapefile = cfg.region[iso3].file
    geom = gpd.read_file(shapefile)
    bounds = Bbox(*geom.total_bounds)
    da = INPUT_ARRAY.sel(latitude=bounds.lat_slice, longitude=bounds.lon_slice)
    da.to_netcdf(output)
    return str(output)


if __name__ == "__main__":
    fire.Fire(crop_country)
