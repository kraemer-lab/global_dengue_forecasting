#!/bin/bash
# Downloads GDP per capita PPP gridded data from:
# Downscaled gridded global dataset for Gross Domestic Product
# (GDP) per capita at purchasing power parity (PPP) over 1990-2022
#
# Link: https://zenodo.org/records/16741980
#
# Citation:
# Kummu, M., Kosonen, M. & Masoumzadeh Sayyar, S. 2025.
# Downscaled gridded global dataset for gross domestic product (GDP)
# per capita PPP over 1990–2022. Scientific Data 12: 178.
# https://doi.org/10.1038/s41597-025-04487-x

URL="https://zenodo.org/records/16741980/files/rast_adm2_gdp_perCapita_1990_2022.tif?download=1"
wget "$URL" -O data/raw/rast_adm2_gdp_perCapita_1990_2022.tif
