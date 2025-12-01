# Merge volumetric soil moisture data
# Clips values to (0,1) before concatenating

from pathlib import Path

import fire
import xarray as xr

from geoglue.merge import combine_attrs

INPUT_PATH=Path("output/zs")
OUTPUT_PATH=Path("output/merged")


def merge_datasets(iso3: str):
    iso3 = iso3.upper()
    files = sorted(INPUT_PATH.glob(f"{iso3}-*-swvl1.zs.nc"))
    da = xr.open_dataarray(files[0])
    for file in files[1:]:
        da = xr.concat(
                [da, xr.open_dataarray(file)],
                dim="time",
                combine_attrs=combine_attrs,
            )
    da_c = da.clip(0, 1)
    da_c.to_netcdf(OUTPUT_PATH / f"{iso3}-swvl1.zs.nc")
    return OUTPUT_PATH / f"{iso3}-swvl1.zs.nc"

if __name__ == "__main__":
    fire.Fire(merge_datasets)
    
