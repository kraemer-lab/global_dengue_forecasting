import os
import fire
import cdsapi
from pathlib import Path
from datetime import datetime, timezone
from sys import exit

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "raw").mkdir(exist_ok=True)

# This dataset is small enough that we can download multiple years at once
# GRIB has multiple layers
# stepType = avgad (tp)
# stepType = avgua (t2m, d2m)


def output_path(start_year: int, end_year: int):
    return data / "raw" / f"WLD-{start_year}-{end_year}-reanalysis_monthly.grib"


def download(start_year: int, end_year: int | None = None):
    end_year = end_year or datetime.now(timezone.utc).year
    if start_year > end_year:
        print(f"reanalysis_monthly: error {start_year=} is after {end_year=}")
        exit(1)
    years = [str(y) for y in range(start_year, end_year + 1)]
    print(f"reanalysis_monthly: downloading years {start_year}-{end_year}")
    dataset = "reanalysis-era5-single-levels-monthly-means"
    # fmt: off
    request = {
        "product_type": ["monthly_averaged_reanalysis"],
        "variable": [
            "2m_dewpoint_temperature",
            "2m_temperature",
            "total_precipitation"
        ],
        "year": years,
        "month": [
            "01", "02", "03",
            "04", "05", "06",
            "07", "08", "09",
            "10", "11", "12"
        ],
        "time": ["00:00"],
        "data_format": "grib",
        "download_format": "unarchived"
    }
    # fmt: on

    client = cdsapi.Client()
    output = output_path(start_year, end_year)
    client.retrieve(dataset, request).download(output)
    print(output)


if __name__ == "__main__":
    fire.Fire(download)
