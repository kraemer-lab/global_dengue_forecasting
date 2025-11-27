#!/bin/bash
# Download global urban-rural settlement data
# Accompanying https://www.nature.com/articles/s41597-024-04195-y

set -eou pipefail

pushd data/raw
wget https://zenodo.org/records/11160893/files/GURS_2015.tif?download=1 -O GURS_2015.tif
wget https://zenodo.org/records/11160893/files/GURS_2020.tif?download=1 -O GURS_2020.tif
popd
