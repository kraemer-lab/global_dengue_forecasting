# Process GDP per capita raster
from pathlib import Path

import pandas as pd
from geoglue.util import read_geotiff

SOURCE = "https://zenodo.org/records/16741980/files/rast_adm2_gdp_perCapita_1990_2022.tif?download=1"
INPUT_FILE = Path("data/raw/rast_adm2_gdp_perCapita_1990_2022.tif")
START_YEAR=2015

def output_path(year: int) -> Path:
    return Path("data/processed") / f"WLD-{year}-gdp_pc.nc"


def process():
    da = read_geotiff(INPUT_FILE)
    da = (
        da.assign_coords(
            band=pd.date_range("1990", periods=da.sizes["band"], freq="YS")
        )
        .drop_vars("spatial_ref")
        .rename({"band": "time"})
        .rename("gdp_pc")
    )
    da.attrs["source"] = SOURCE
    da.attrs["long_name"] = "GDP per capita by purchasing power parity (PPP)"
    da = da.sel(time=slice(str(START_YEAR), None))

    outputs = []
    for year, da_y in da.groupby("time.year"):
        opath_y = output_path(year)
        da_y.to_netcdf(opath_y)
        outputs.append(opath_y)
    print("\n".join(map(str, outputs)))


if __name__ == "__main__":
    process()
