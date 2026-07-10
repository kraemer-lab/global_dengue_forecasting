import os
import sys
import fire
import xarray as xr
import tomllib as toml
from pathlib import Path

from tqdm import tqdm

from geoglue.util import fix_lonlat

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "processed").mkdir(exist_ok=True)

ConfigT = dict[str, list[int]]

# fmt: off
DEFAULT_CONFIG=dict(
agricultural = [
  10, 11, 12,       # rainfed croplands
  20,               # irrigated/post-flood cropland
  30,               # cropland dominating mosaic
  40                # natural vegetation dominated mosaic
],
urban = [190],
forested = [
  50, 60, 61, 62,  # broadleaved trees
  70, 71, 72,      # needleleaved evergreen
  80, 81, 82,      # needleleaved deciduous
  90,              # mixed tree cover
  160, 170         # flooded tree cover
])
# fmt: on

def input_path(year: int) -> Path:
    return data / "raw" / f"C3S-LC-L4-LCCS-Map-300m-P1Y-{year}-v2.1.1.nc"


def output_path(year: int, category: str) -> Path:
    return data / "processed" / f"WLD-{year}-satellite_land_cover_{category}.nc"


def process_year(year: int, category: str, config: ConfigT):
    input_file = input_path(year)
    ds = xr.open_dataset(input_file)
    da = ds.lccs_class.rename({"lat": "latitude", "lon": "longitude"})
    da = fix_lonlat(da.isin(config[category]))
    da.attrs["category_flags"] = config[category]
    da.attrs["category"] = category
    return da


def load_config(path, all_flags: list[int]) -> ConfigT:
    with open(path, "rb") as fp:
        config: dict[str, list[int]] = toml.load(fp)
    if "other" not in config:
        values = sum(config.values(), [])
        # 0 represents no-data
        config["other"] = [f for f in all_flags if f not in values if f != 0]
    return config


def process(
    start_year: int,
    category: str,
    config_path: str | None = None,
    end_year: int | None = None,
):
    # read flags and set config
    input_file = input_path(start_year)
    da = xr.open_dataset(input_file).lccs_class
    flag_values = [int(x) for x in da.attrs["flag_values"]]
    if config_path:
        config = load_config(config_path, flag_values)
    else:
        config = DEFAULT_CONFIG
    print("Using land cover categories:")
    for c in config:
        print("", c, " ".join(map(str, config[c])), sep="\t")
    if category not in config:
        print(f"ERROR: Configuration does not have {category=}")
        sys.exit(1)

    end_year = end_year or start_year
    for year in tqdm(range(start_year, end_year + 1)):
        da = process_year(year, category, config)
        out = output_path(year, category)
        da.to_netcdf(out)
        print(out)


if __name__ == "__main__":
    fire.Fire(process)
