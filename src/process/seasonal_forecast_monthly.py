import os
import fire
import xarray as xr
from pathlib import Path
import metpy.calc as mp
from metpy.units import units

import geoglue.attrs
from geoglue.util import fix_lonlat
from geoglue.reshape import collapse_step_to_month, get_durations

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "processed").mkdir(exist_ok=True)


def input_path(year: int):
    return data / "raw" / f"WLD-{year}-seasonal_forecast_monthly.grib"


def output_path(year: int):
    return data / "processed" / f"WLD-{year}-seasonal_forecast_monthly.nc"


def process(year: int):
    file = input_path(year)
    ds = fix_lonlat(xr.open_dataset(file, engine="cfgrib"))
    ds = collapse_step_to_month(ds.mean("number", keep_attrs=True))
    # relative humidity
    rh = mp.relative_humidity_from_dewpoint(
        ds.t2m * units.kelvin, ds.d2m * units.kelvin
    ).clip(0, 1)
    rh.attrs = geoglue.attrs.relative_humidity

    # convert tprate -> tp
    # durations(time, month) contains the number of days from time to n months
    # so for time=2024-01-01, step=31 days would be filled, corresponding to 1 month
    #                         step=60 days would be filled, corresponding to 2 months,
    #                         ... but the duration would be 29
    # in each mont

    durations = get_durations(ds.tprate).astype("float32")
    # durations generally looks like this, for a non-leap year (2015)
    # that is followed by a leap year (2016)
    # time axis starts with 2015-01-01
    # (time, month)
    #   [[31., 28., 31., 30., 31., 30.],
    #    [28., 31., 30., 31., 30., 31.],
    #    [31., 30., 31., 30., 31., 31.],
    #    [30., 31., 30., 31., 31., 30.],
    #    [31., 30., 31., 31., 30., 31.],
    #    [30., 31., 31., 30., 31., 30.],
    #    [31., 31., 30., 31., 30., 31.],
    #    [31., 30., 31., 30., 31., 31.],
    #    [30., 31., 30., 31., 31., 29.],
    #    [31., 30., 31., 31., 29., 31.],
    #    [30., 31., 31., 29., 31., 30.],
    #    [31., 31., 29., 31., 30., 31.]])
    #
    # We can use multiply by duration using xarray's coordinate alignment
    # to get tp for each month.
    tp = ds.tprate * durations * 86400  # seconds in a day, m s-1 -> m
    tp.attrs = geoglue.attrs.total_precipitation

    ds = ds.drop_vars(["d2m", "tprate"]).assign(tp=tp, rh=rh)
    ds.to_netcdf(output_path(year))
    print(output_path(year))


if __name__ == "__main__":
    fire.Fire(process)
