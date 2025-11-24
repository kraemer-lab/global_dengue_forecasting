# Process surface soil moisture data
# Input data is in ZIP files, which contain one timeslice per NetCDF file
# CDR = Climate data record
# ICDR = Intermediate climate data record
# See-Also: https://cds.climate.copernicus.eu/datasets/satellite-soil-moisture?tab=download

import os
import tempfile
from pathlib import Path
from typing import Literal

import xarray as xr
from tqdm import tqdm
from geoglue.util import set_lonlat_attrs, unpack_file

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "raw").mkdir(exist_ok=True)

data_range = {"cdr": (2015, 2023), "icdr": (2024, 2025)}


def input_path(type_of_record: Literal["cdr", "icdr"]):
    start_year, end_year = data_range[type_of_record]
    return (
        data
        / "raw"
        / f"WLD-{start_year}-{end_year}-surface_soil_moisture_{type_of_record}.zip"
    )

def output_path(year: int) -> Path:
    return data / "processed" / f"WLD-{year}-surface_soil_moisture.nc"

def process_file(file: Path) -> xr.DataArray:
    ds = xr.open_dataset(file)
    ds = ds.rename({"lat": "latitude", "lon": "longitude"})
    set_lonlat_attrs(ds)
    return ds.sm


def unpack_and_combine(type_of_record: Literal["cdr", "icdr"]) -> xr.DataArray:
    with tempfile.TemporaryDirectory(prefix="gdf-") as folder:
        unpack_file(input_path(type_of_record), Path(folder))
        da = xr.concat(map(process_file, tqdm(sorted(Path(folder).glob("*.nc")))), dim="time")
        return da


def process() -> xr.DataArray:
    print("Combining CDR...")
    cdr = unpack_and_combine("cdr")
    print("Combining ICDR...")
    icdr = unpack_and_combine("icdr")
    print("Concatenating CDR and ICDR...")
    da = xr.concat([cdr, icdr], dim="time")
    return da


if __name__ == "__main__":
    da = process()
    start_year, end_year = data_range["cdr"][0], data_range["icdr"][1]
    output = f"data/processed/WLD-{start_year}-{end_year}-surface_soil_moisture.nc"
    print("Writing data to output...")
    outputs = []
    for year, da_y in da.groupby("time.year"):
        path_y = output_path(year)
        da_y.to_netcdf(path_y)
        outputs.append(path_y)
    print("\n".join(map(str, outputs)))
