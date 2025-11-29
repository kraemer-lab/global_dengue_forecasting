# Access to drinking water and sanitation facilities
# Link: https://ghdx.healthdata.org/sites/default/files/record-attached-files/IHME_LMIC_WASH_2000_2017_INFO_SHEET_Y2020M06D02.PDF
# Authentication: yes

from pathlib import Path

import xarray as xr
import pandas as pd
from geoglue.util import read_geotiff

OUTPUT = Path("data/processed/WLD-2016-w_piped.nc")


def input_path(year: int) -> Path:
    return Path(
        f"data/raw/IHME_LMIC_WASH_2000_2017_W_PIPED_PERCENT_MEAN_{year}_Y2020M06D02.TIF"
    )


def read_year(year: int) -> xr.DataArray:
    da = read_geotiff(input_path(year)).drop_vars(["spatial_ref", "band"])
    da.name = "w_piped"
    return da.expand_dims(time=[pd.Timestamp(str(year))])


def process():
    da = xr.concat([read_year(y) for y in [2015, 2016, 2017]], dim="time")
    mda = da.mean(dim="time")
    mda.to_netcdf(OUTPUT)
    print(OUTPUT)


if __name__ == "__main__":
    process()
