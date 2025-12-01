# Calculate population count and population density from Worldpop rasters

import shlex
from pathlib import Path

import fire
import xarray as xr
import geopandas as gpd
import pandas as pd
import exactextract
from tqdm import tqdm

from geoglue.config import ZonalStatsConfig, read_config, ShapefileConfig
from geoglue.util import read_geotiff

worldpop = Path("data/worldpop")
gcfg = read_config("geoglue-config.toml")
years = range(2015, 2026)
output_folder = Path("output/merged")
output_folder.mkdir(parents=True, exist_ok=True)


def pop_path(iso3: str, year: int) -> Path:
    return worldpop / f"{iso3.lower()}_pop_{year}_CN_1km_R2025A_UA_v1.tif"


def get_region(iso3: str) -> ShapefileConfig:
    iso3 = iso3.upper()
    if iso3 not in gcfg.region:
        raise KeyError(f"Country {iso3!r} not found in geoglue config")
    return gcfg.region[iso3]


def popcounts_year(iso3: str, year: int) -> xr.DataArray:
    iso3 = iso3.upper()
    infile = pop_path(iso3, year)
    da = read_geotiff(pop_path(iso3, year))
    region = get_region(iso3)
    geom = gpd.read_file(region.file)
    df = exactextract.exact_extract(
        exactextract.raster.XArrayRasterSource(da), geom, "sum", output="pandas"
    )
    da = xr.DataArray(df["sum"].values, coords={"region": geom[region.pk]}).expand_dims(
        time=[pd.Timestamp(str(year))]
    )
    cfg = ZonalStatsConfig(
        raster=infile,
        shapefile=region.file,
        shapefile_id=region.pk,
        output=Path("/tmp/{iso3}-{year}-popcount.zs.nc"),
        operation="sum",
    )
    da.name = "pop_count"
    da.attrs["long_name"] = "Population count"
    da.attrs["units"] = "1"
    da.attrs["geoglue_config"] = str(cfg)
    return da


def area(iso3: str, epsg: int = 8857) -> xr.DataArray:
    """
    Converts geometry to EPSG:8857 (by default) which is a
    equal-area projection for area calculation
    """
    region = get_region(iso3)
    geom = gpd.read_file(region.file).to_crs(epsg=epsg)
    da = xr.DataArray(geom.geometry.area / 1e6, coords={"region": geom[region.pk]})
    da.name = "area"
    da.attrs["long_name"] = f"Area after conversion to EPSG:{epsg}"
    da.attrs["source"] = str(region.file)
    da.attrs["units"] = "km^2"
    return da


def create_population_dataset(iso3: str, epsg: int = 8857):
    iso3 = iso3.upper()
    _pop = xr.concat(
        [popcounts_year(iso3, y) for y in tqdm(years, desc=iso3)], dim="time"
    )
    _area = area(iso3, epsg)
    _pop_density = _pop / _area
    _pop_density.name = "pop_density"
    _pop_density.attrs["long_name"] = "Population density"
    _pop_density.attrs["units"] = "km^{-2}"
    _pop_density.attrs["geoglue_config"] = _pop.attrs["geoglue_config"]
    ds = xr.Dataset({"pop_count": _pop, "area": _area, "pop_density": _pop_density})
    output_path = output_folder / f"{iso3}-population.zs.nc"
    ds.to_netcdf(output_path)
    print(output_path)


if __name__ == "__main__":
    fire.Fire(create_population_dataset)
