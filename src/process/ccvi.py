import os
import fire
import pandas as pd
from pathlib import Path

from geoglue.util import fix_lonlat

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "processed").mkdir(exist_ok=True)

INPUT = data / "raw" / "ccvi-full-2025-3" / "index-full.parquet"


def output_path(year: int):
    return data / "processed" / f"WLD-{year}-ccvi.nc"


def process():
    file = INPUT
    print(f"Reading {file}...")
    try:
        df = pd.read_parquet(file)
    except Exception as e:
        print(f"Error reading parquet file: {e}")
        return

    print("Data loaded. Shape:", df.shape)

    df = df.reset_index()

    # Create datetime column from year and quarter
    print("Creating time dimension...")
    df["month"] = (df["quarter"] - 1) * 3 + 1
    df["day"] = 1
    df["time"] = pd.to_datetime(df[["year", "month", "day"]])

    if "lat" not in df.columns or "lon" not in df.columns:
        print("Error: 'lat' or 'lon' columns not found.")
        return

    columns_to_drop = ["year", "quarter", "month", "day"]
    columns_to_drop = [c for c in columns_to_drop if c in df.columns]
    df = df.drop(columns=columns_to_drop)

    print("Setting index to [time, lat, lon]...")
    # Drop duplicates just in case, though there shouldn't be any for a valid grid
    df = df.drop_duplicates(subset=["time", "lat", "lon"])

    df_indexed = df.set_index(["time", "lat", "lon"])

    print("Converting to xarray Dataset...")
    ds = df_indexed.to_xarray()

    ds.attrs["description"] = "CCVI Index Full converted from Parquet"
    ds.attrs["source"] = str(file)

    ds = ds[
        [
            "VUL_socioeconomic_deprivation",
            "VUL_socioeconomic_health",
            "VUL_socioeconomic_inequality",
            "VUL_socioeconomic_agriculture",
            "VUL_environmental_deforestation",
        ]
    ].astype("float32")
    ds = ds.rename({"lon": "longitude", "lat": "latitude"})
    ds = ds.isel(latitude=slice(None, None, -1))
    ds = fix_lonlat(ds)

    outputs = []
    for year, ds_y in ds.groupby("time.year"):
        if year > 2023:
            # no VUL_socioeconomic_inequality data in 2025, skip year entirely
            # no VUL_socioeconomic_health data in 2024, skip year entirely
            continue
        opath = output_path(year)
        ds_y.to_netcdf(opath)
        outputs.append(opath)

    print("\n".join(map(str, outputs)))


if __name__ == "__main__":
    fire.Fire(process)
