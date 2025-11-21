import os
import cdsapi
from pathlib import Path
from typing import Literal

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "raw").mkdir(exist_ok=True)

# This dataset is small enough that we can download multiple years at once
# CDR = Climate data record
# ICDR = Intermediate climate data record

# From https://cds.climate.copernicus.eu/datasets/satellite-soil-moisture?tab=download:
# CDR means that time series of the dataset are of sufficient
# length, consistency, and continuity to determine climate variability.
# ICDR is a continuation of the CDR time series using the same processing
# methods but consistency and continuty with the CDR part were not yet
# completely verified.

# CDR is only available till 2023
CDR_RANGE = 2015, 2023
ICDR_RANGE = 2024, 2025

REQUEST_SHARED = {
    "variable": ["surface_soil_moisture"],
    "type_of_sensor": ["active"],
    "time_aggregation": ["month_average"],
    "month": ["01", "02", "03", "04", "05", "06", "07", "08", "09", "10", "11", "12"],
    "day": ["01"],
    "version": ["v202312"],
}


def output_path(start_year: int, end_year: int, type_of_record: Literal["cdr", "icdr"]):
    return (
        data
        / "raw"
        / f"WLD-{start_year}-{end_year}-surface_soil_moisture_{type_of_record}.zip"
    )


def years_array(start_year: int, end_year: int) -> list[str]:
    return [str(y) for y in range(start_year, end_year + 1)]


def download():
    client = cdsapi.Client()
    dataset = "satellite-soil-moisture"
    request_cdr = {
        **REQUEST_SHARED,
        "year": years_array(*CDR_RANGE),
        "type_of_record": ["cdr"],
    }
    client.retrieve(dataset, request_cdr).download(output_path(*CDR_RANGE, "cdr"))

    request_icdr = {
        **REQUEST_SHARED,
        "year": years_array(*ICDR_RANGE),
        "type_of_record": ["icdr"],
    }
    client.retrieve(dataset, request_icdr).download(output_path(*ICDR_RANGE, "icdr"))

if __name__ == "__main__":
    download()
