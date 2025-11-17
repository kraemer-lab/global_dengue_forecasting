import os
import fire
import cdsapi
from pathlib import Path

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "raw").mkdir(exist_ok=True)


def output_path(year: int):
    return data / "raw" / f"WLD-{year}-seasonal_forecast_monthly.grib"


def download(year: int):
    dataset = "seasonal-monthly-single-levels"
    # fmt: off
    request = {
        "originating_centre": "ecmwf",
        "system": "51",
        "variable": [
            "2m_dewpoint_temperature",
            "2m_temperature",
            "maximum_2m_temperature_in_the_last_24_hours",
            "minimum_2m_temperature_in_the_last_24_hours",
            "total_precipitation"
        ],
        "product_type": ["monthly_mean"],
        "year": [str(year)],
        "month": [
            "01", "02", "03",
            "04", "05", "06",
            "07", "08", "09",
            "10", "11", "12"
        ],
        "leadtime_month": [
            "1",
            "2",
            "3",
            "4",
            "5",
            "6"
        ],
        "data_format": "grib"
    }
    # fmt: on

    client = cdsapi.Client()
    client.retrieve(dataset, request).download(output_path(year))
    print(output_path(year))


if __name__ == "__main__":
    fire.Fire(download)
