import os
import fire
import xarray as xr
from pathlib import Path
from datetime import datetime, timezone

import metpy.calc as mp
from metpy.units import units

import geoglue.attrs
from geoglue.util import fix_lonlat

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "processed").mkdir(exist_ok=True)


def input_path(start_year: int, end_year: int) -> Path:
    return data / "raw" / f"WLD-{start_year}-{end_year}-reanalysis_monthly.grib"


def output_path(year: int) -> Path:
    return data / "processed" / f"WLD-{year}-reanalysis_monthly.nc"


def process(start_year: int, end_year: int | None = None):
    end_year = end_year or datetime.now(timezone.utc).year
    file = input_path(start_year, end_year)
    instant = fix_lonlat(
        xr.open_dataset(file, engine="cfgrib", filter_by_keys={"stepType": "avgua"})
    ).drop_vars(["number", "step", "surface", "valid_time"])
    # drop extra variables, and assign instant's time coordinate as accum is shifted
    accum = (
        fix_lonlat(
            xr.open_dataset(file, engine="cfgrib", filter_by_keys={"stepType": "avgad"})
        )
        .drop_vars(["number", "step", "surface", "valid_time"])
        .assign_coords({"time": instant.time})
    )

    rh = mp.relative_humidity_from_dewpoint(
        instant.t2m * units.kelvin, instant.d2m * units.kelvin
    ).clip(0, 1)
    rh.name = "rh"
    rh.attrs = geoglue.attrs.relative_humidity

    ds = xr.merge([instant.t2m, rh, accum.tp])
    outputs = []
    for year, ds_y in ds.groupby("time.year"):
        opath = output_path(year)
        ds_y.to_netcdf(opath)
        outputs.append(opath)
    print("\n".join(map(str, outputs)))


if __name__ == "__main__":
    fire.Fire(process)
