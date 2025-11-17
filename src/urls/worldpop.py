"""
Generates worldpop URL links for 2015-2030 future projections (R2024B)
Actual data download is in src/raw/worldpop.sh
"""

import os
from pathlib import Path

worldpop_base_url = "https://data.worldpop.org/GIS/Population/Global_2015_2030/R2024B"

data = Path(os.getenv("DENGUE_HACKATHON_DATA", "data"))
(data / "urls").mkdir(exist_ok=True)


def worldpop_url(iso3: str, year: int) -> str:
    return f"{worldpop_base_url}/{year}/{iso3}/v1/1km_ua/unconstrained/{iso3.lower()}_pop_{year}_UC_1km_R2024B_UA_v1.tif"


def get_countries():
    with Path("countries.txt").open() as fp:
        return [line.split()[0] for line in fp.readlines()]


years = range(2015, 2026)
output = data / "urls" / "worldpop.txt"
countries = get_countries()
urls = [worldpop_url(iso3, year) for iso3 in countries for year in years]
output.write_text("\n".join(urls))
print(output)
