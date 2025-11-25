#!/bin/bash
# Copies a folder to ARC
for folder in "$@"; do
    echo "PUSH $folder..."
    rsync -av "$folder"/ arc-gateway:"$CLUSTER_DATA/global_dengue_forecasting/$folder/"
done
