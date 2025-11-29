#!/usr/bin/env python3
# Generate sbatch script

from __future__ import annotations

import fnmatch
import argparse
from pathlib import Path
from dataclasses import dataclass
from typing import Literal

DEFAULT_RESAMPLE = "remapbil"
DEFAULT_OPERATION = "weighted_mean(coverage_weight=area_spherical_km2,default_weight=0)"
HIGHMEM_DATASETS = ["sp?01", "sp?03"]
HIGHMEM_COUNTRIES = ["BRA"]
HIGHMEM = "16G"
HIGHTIME_DATASETS = ["seasonal_forecast_monthly.*"]
HIGHTIME = "03:00:00"
SPARSE_REMAPBIL = [
    "ccvi.*",  # Climate Conflict Vulnerability Index
    "gdp_pc",  # GDP per capita by purchasing power parity (PPP)
    "w_piped"  # Access to piped water
]

ResampleType = Literal["remapbil", "remapdis", "sremapbil"]


def wildcard_match(string: str, patterns: list[str]) -> bool:
    return any(fnmatch.fnmatch(string, pattern) for pattern in patterns)


@dataclass
class SlurmJob:
    iso3: str
    year: int
    dataset: str
    file: str
    resample: ResampleType
    operation: str
    time: str = "01:00:00"
    memory: str = ""

    @staticmethod
    def from_file(file: str, resample: ResampleType, operation: str) -> SlurmJob:
        iso3, year, dataset = Path(file).stem.split("-")
        iso3 = iso3.upper()
        return SlurmJob(iso3, int(year), dataset, str(file), resample, operation)

    @property
    def job_name(self) -> str:
        return f"{self.iso3}-{self.year}-{self.dataset}"

    @property
    def abbrev_job_name(self) -> str:
        short_year = self.year % 2000
        short_iso3 = self.iso3[:2]
        if "." not in self.dataset:
            short_dataset = self.dataset[:4]
        else:
            dataset, var = self.dataset.split(".")
            short_dataset = (dataset[0] + var)[:4]
        return f"{short_iso3}{short_year}{short_dataset}"

    def __str__(self) -> str:
        memory_str = (
            "" if self.memory == "" else f"\n#SBATCH --mem-per-cpu={self.memory}"
        )
        return f"""#!/bin/bash
#SBATCH --partition=short
#SBATCH --job-name={self.abbrev_job_name}
#SBATCH --output=out/{self.job_name}.out
#SBATCH --time={self.time}{memory_str}

module load CDO/2.2.2-gompi-2023b Python/3.11.5-GCCcore-13.2.0

source ~/geoglue-venv/bin/activate
pushd "$CLUSTER_DATA/global_dengue_forecasting" > /dev/null
geoglue zonalstats {self.file} {self.iso3} \\
  --weights data/worldpop/{self.iso3.lower()}_pop_{self.year}_CN_1km_R2025A_UA_v1.tif \\
  --operation "{self.operation}" \\
  --output output/zs/{self.job_name}.zs.nc \\
  --resample {self.resample}
popd > /dev/null
"""


def adjust_job(job: SlurmJob):
    "Adjusts parameters according to dataset"

    if job.dataset.endswith(".tp"):
        job.resample = "remapdis"
        job.operation = "area_weighted_sum"
    if wildcard_match(job.dataset, HIGHMEM_DATASETS) and job.iso3 in HIGHMEM_COUNTRIES:
        job.memory = HIGHMEM
        job.time = HIGHTIME
    if wildcard_match(job.dataset, HIGHTIME_DATASETS):
        job.time = HIGHTIME
    if wildcard_match(job.dataset, SPARSE_REMAPBIL):
        job.resample = "sremapbil"


def output_path(j: SlurmJob) -> Path:
    return Path("jobs") / f"{j.job_name}.sh"


def parse_args():
    parser = argparse.ArgumentParser(description="Generate sbatch submission scripts")

    parser.add_argument("files", nargs="+", help="Files to generate sbatch scripts for")

    # --resample option (e.g., --resample 44100)
    parser.add_argument(
        "--resample",
        help="Resampling type",
        choices=["remapbil", "remapdis", "sremapbil"],
        default="remapbil",
    )

    # --operation option (e.g., --operation normalize)
    parser.add_argument(
        "--operation",
        help="exactextract opperation (default=weighted_mean)",
        default=DEFAULT_OPERATION,
    )

    return parser.parse_args()


if __name__ == "__main__":
    args = parse_args()
    for file in args.files:
        job = SlurmJob.from_file(file, args.resample, args.operation)
        print(
            "\033[1mGenerating script for", file, "\033[0mat", opath := output_path(job)
        )
        if job.iso3 == "WLD" or not len(job.iso3) == 3:
            print("Ignoring file", file, "due to malformed ISO3")
            continue
        adjust_job(job)
        print(job)
        opath.write_text(str(job))
