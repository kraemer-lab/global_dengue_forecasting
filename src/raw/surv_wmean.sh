#!/bin/bash
# Download arbo_riskmaps data
#
URL=https://github.com/ahyoung-lim/Arbo_riskmaps_public/raw/refs/heads/main/outputs/Rasters/Surveillance_map_wmean.tif
wget "$URL" -O data/raw/Surveillance_map_wmean.tif
