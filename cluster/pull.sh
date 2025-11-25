#!/bin/bash
# Copies zonalstats output from ARC
rsync -av arc-gateway:"$CLUSTER_DATA/global_dengue_forecasting/output/zs/" output/zs/
