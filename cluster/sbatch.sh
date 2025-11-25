#!/bin/bash
for file in "$@"; do
    echo "Starting $file"
    sbatch "$file"
done
