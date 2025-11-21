#!/bin/bash
# Copies a folder to ARC
rsync -av "$1"/ arc-gateway:"$CLUSTER_DATA/global_dengue_forecasting/$1/"
