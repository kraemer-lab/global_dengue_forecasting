# Process downloaded drought index data
# https://drought.emergency.copernicus.eu/tumbo/gdo/download/
# Drought indices = spa01 spa03 spa06 spa12
#                   spe01 spe03 spe06 spe12

import os
import datetime
from pathlib import Path

import fire
import numpy as np
import xarray as xr
from tqdm import trange

from geoglue.util import fix_lonlat

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
raw = data / "raw"
(data / "processed").mkdir(exist_ok=True)
now = datetime.datetime.now(datetime.timezone.utc)

# 99% of values should be in this range
# This is to avoid -inf propagating as NaN in zonal statistics
# This clip is used by other Python packages such as climate_indices:
# https://github.com/monocongo/climate_indices/blob/master/src/climate_indices/indices.py
MIN_SPEI = -3.09
MAX_SPEI = 3.09


def input_path(var: str, year: int) -> Path:
    # assume only one data file present per year for a drought index
    return next(raw.glob(f"{var}_m_gdo_{year}0101_*.nc"))


def output_path(var: str, year: int) -> Path:
    return data / "processed" / f"WLD-{year}-{var}.nc"


def interpolate_na(da: xr.DataArray) -> xr.DataArray:
    nna = da.isnull().sum().item()
    if nna:
        print("> Detected NaNs:", nna)
        # ensure increasing, interpolate, then flip back to decreasing
        da_interp = (
            da.sortby("latitude").interpolate_na("latitude").interpolate_na("longitude")
        )
        print("> After removal:", da_interp.isnull().sum().item())
        return da_interp.isel(latitude=slice(None, None, -1))
    else:
        return da


def process(var: str, year: int, interpolate: bool = True) -> Path:
    infile = input_path(var, year)
    if not infile.exists():
        raise FileNotFoundError(f"Input file not found {infile}")
    ds = (
        xr.open_dataset(infile)
        .drop_vars("spatial_ref")
        .squeeze()
        .astype("float32")
        .rename({"lon": "longitude", "lat": "latitude"})
    )
    da = fix_lonlat(ds[var])
    if var.startswith("spe"):
        # Clip SPEI within bounds to avoid -inf propagation
        da = da.clip(MIN_SPEI, MAX_SPEI)
    if interpolate:
        da = interpolate_na(da)
    output_p = output_path(var, year)
    da.to_netcdf(output_p)
    return output_p


def process_years(
    var: str, start_year: int, end_year: int | None = None, no_interpolate: bool = False
):
    end_year = end_year or now.year
    interpolate = not no_interpolate
    print(
        "\n".join(
            map(
                str,
                [
                    process(var, y, interpolate)
                    for y in trange(start_year, end_year + 1)
                ],
            )
        )
    )

def test_interpolate_na_lat_and_lon():
    # Coordinates (lat descending, lon ascending)
    lat = np.array([10, 5, 0])
    lon = np.array([0, 1, 2])

    # Data pattern:
    #
    #  lat↓   lon→   0     1     2
    #   10   [[ 1.0,  nan,  3.0 ],
    #    5    [ nan,  nan,  nan ],
    #     0    [ 7.0,  nan,  9.0 ]]
    #
    # Missing values cannot be filled by latitude or longitude alone.
    #
    data = np.array([
        [1.0,  np.nan, 3.0],
        [np.nan, np.nan, np.nan],
        [7.0,  np.nan, 9.0]
    ])

    da = xr.DataArray(
        data,
        coords={"latitude": lat, "longitude": lon},
        dims=("latitude", "longitude")
    )

    out = interpolate_na(da)

    assert np.isnan(out.values).sum() == 0

    # Latitude ordering restored to original (descending)
    np.testing.assert_array_equal(out.latitude.values, lat)

    expected_after = np.array([
        [1.0, 2.0, 3.0],
        [4.0, 5.0, 6.0],
        [7.0, 8.0, 9.0]
    ])
    np.testing.assert_allclose(out.values, expected_after)

if __name__ == "__main__":
    fire.Fire(process_years)
