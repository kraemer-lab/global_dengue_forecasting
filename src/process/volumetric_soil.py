import os
import fire
import xarray as xr
from pathlib import Path
from datetime import datetime, timezone

from geoglue.util import fix_lonlat

dset = "volumetric_soil"
variable = "swvl1"
data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "processed").mkdir(exist_ok=True)


def input_path(start_year: int, end_year: int) -> Path:
    return data / "raw" / f"WLD-{start_year}-{end_year}-{dset}.grib"


def output_path(year: int) -> Path:
    return data / "processed" / f"WLD-{year}-{variable}.nc"


def process(start_year: int, end_year: int | None = None):
    end_year = end_year or datetime.now(timezone.utc).year
    file = input_path(start_year, end_year)
    ds = fix_lonlat(xr.open_dataset(file, engine="cfgrib"))
    da = ds.drop_vars(["number", "step", "depthBelowLandLayer", "valid_time"])[variable]
    outputs = []
    for year, da_y in da.groupby("time.year"):
        opath = output_path(year)
        da_y.to_netcdf(opath)
        outputs.append(opath)
    print("\n".join(map(str, outputs)))


if __name__ == "__main__":
    fire.Fire(process)
