# Process global urban rural settlement data
# Convert to a binary mask with urban=1 rural=0 NaN=127

import numpy as np
import rasterio
from netCDF4 import Dataset
from tqdm import tqdm

src_path = "data/raw/GURS_2015.tif"
nc_path = "data/processed/WLD-2015-urban.nc"

OUT_NODATA = 127
OUT_DTYPE = np.uint8

with rasterio.open(src_path, "r") as src:
    band_index = 1
    height = src.height
    width = src.width
    transform = src.transform

    a = transform.a
    e = transform.e
    c = transform.c
    f = transform.f

    # pixel-center longitude, latitude
    longitude = c + (np.arange(width) + 0.5) * a
    latitude = f + (np.arange(height) + 0.5) * e

    nc = Dataset(nc_path, "w", format="NETCDF4")

    nc.createDimension("latitude", height)
    nc.createDimension("longitude", width)

    # coordinate variables
    lat_var = nc.createVariable("latitude", "f8", ("latitude",))
    lon_var = nc.createVariable("longitude", "f8", ("longitude",))

    lat_var[:] = latitude
    lon_var[:] = longitude

    lat_var.units = "degrees_north"
    lon_var.units = "degrees_east"

    try:
        _, first_win = next(src.block_windows(band_index))
        y_chunk, x_chunk = first_win.height, first_win.width
    except Exception:
        y_chunk, x_chunk = 512, 512

    var = nc.createVariable(
        "urban",
        "u1",
        ("latitude", "longitude"),
        zlib=True,
        complevel=4,
        chunksizes=(y_chunk, x_chunk),
        fill_value=OUT_NODATA,
    )
    var.long_name = "Urban fraction"
    var.nodata = OUT_NODATA

    # iterate windows and write
    for _, window in tqdm(src.block_windows(band_index), desc="Processing data chunks"):
        arr = src.read(band_index, window=window)

        # map values
        out = np.full_like(arr, OUT_NODATA, dtype=OUT_DTYPE)
        out[arr == 1] = 1
        out[arr == 2] = 0

        ro, co = window.row_off, window.col_off
        h, w = window.height, window.width
        var[ro : ro + h, co : co + w] = out

    nc.close()

print(nc_path)
